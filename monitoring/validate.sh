#!/usr/bin/env bash
# Validate everything under monitoring/ without starting the stack. CI runs this same script.
#
#   ./validate.sh
#
# Needs docker (with the compose plugin) and python3 with PyYAML (apt install python3-yaml). promtool, amtool, loki, alloy and blackbox_exporter run from
# the exact images pinned in docker-compose.yml, so a config is always checked by the version that will load it.
# The Helm values are rendered when helm is installed and reported as SKIPPED otherwise (REQUIRE_HELM=1 fails instead).
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"
COMPOSE_DIR="$PWD/docker-compose"
K8S_DIR="$PWD/kubernetes"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

step() { printf '\n=== %s\n' "$*"; }

# Offline, read-only container: run_image <image> <entrypoint> <host dir> <mount point> <args...>
run_image() {
  local image="$1" entrypoint="$2" src="$3" dst="$4"
  shift 4
  docker run --rm --network none --entrypoint "$entrypoint" -v "$src:$dst:ro" "$image" "$@"
}

step "docker compose config"
compose=(docker compose --project-directory "$COMPOSE_DIR" --env-file "$COMPOSE_DIR/.env.example" -f "$COMPOSE_DIR/docker-compose.yml")
"${compose[@]}" config --quiet
"${compose[@]}" config --format json >"$TMP/compose.json"
image_of() { python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["services"][sys.argv[2]]["image"])' "$TMP/compose.json" "$1"; }
python3 - "$TMP/compose.json" <<'EOF'
import json, re, sys
for name, svc in json.load(open(sys.argv[1]))["services"].items():
    if not re.search(r":v?\d+\.\d+\.\d+$", svc["image"]):
        sys.exit(f"{name}: image {svc['image']} is not pinned to an exact version")
    print(f"  {name:18} {svc['image']}")
EOF
PROMETHEUS="$(image_of prometheus)"

step "promtool check config (includes the rule files)"
run_image "$PROMETHEUS" /bin/promtool "$COMPOSE_DIR/prometheus" /etc/prometheus check config /etc/prometheus/prometheus.yml

step "promtool check rules"
run_image "$PROMETHEUS" /bin/promtool "$COMPOSE_DIR/prometheus" /etc/prometheus check rules \
  /etc/prometheus/rules/{node-alerts,container-alerts,blackbox-alerts,stack-alerts,recording-rules}.yml

step "promtool test rules"
run_image "$PROMETHEUS" /bin/promtool "$COMPOSE_DIR/prometheus" /etc/prometheus test rules /etc/prometheus/tests/alerts_test.yml

step "amtool check-config"
run_image "$(image_of alertmanager)" /bin/amtool "$COMPOSE_DIR/alertmanager" /etc/alertmanager check-config /etc/alertmanager/alertmanager.yml

step "blackbox_exporter --config.check"
run_image "$(image_of blackbox-exporter)" /bin/blackbox_exporter "$COMPOSE_DIR/blackbox" /etc/blackbox --config.check --config.file=/etc/blackbox/blackbox.yml

step "loki -verify-config"
run_image "$(image_of loki)" /usr/bin/loki "$COMPOSE_DIR/loki" /etc/loki -config.file=/etc/loki/loki.yml -verify-config

step "alloy fmt --test and alloy validate"
run_image "$(image_of alloy)" /bin/alloy "$COMPOSE_DIR/alloy" /etc/alloy fmt --test /etc/alloy/config.alloy
run_image "$(image_of alloy)" /bin/alloy "$COMPOSE_DIR/alloy" /etc/alloy validate /etc/alloy/config.alloy
echo "config.alloy is valid"

step "Configuration embedded in the Kubernetes values and examples"
python3 - "$K8S_DIR" "$TMP" <<'EOF'
import sys, yaml
src, tmp = sys.argv[1:]
load = lambda path: yaml.safe_load(open(f"{src}/{path}"))
kps = load("kube-prometheus-stack/values.yaml")
yaml.safe_dump(kps["alertmanager"]["config"], open(f"{tmp}/alertmanager.yml", "w"))
yaml.safe_dump(kps["additionalPrometheusRulesMap"]["devops-toolkit"], open(f"{tmp}/kps-rules.yml", "w"))
yaml.safe_dump(load("examples/prometheusrule.yaml")["spec"], open(f"{tmp}/example-rules.yml", "w"))
open(f"{tmp}/config.alloy", "w").write(load("alloy/values.yaml")["alloy"]["configMap"]["content"])
EOF
chmod -R a+rX "$TMP" # mktemp makes it private, promtool and amtool run as `nobody`
run_image "$PROMETHEUS" /bin/promtool "$TMP" /check check rules /check/kps-rules.yml /check/example-rules.yml
run_image "$(image_of alertmanager)" /bin/amtool "$TMP" /check check-config /check/alertmanager.yml
run_image "$(image_of alloy)" /bin/alloy "$TMP" /check validate /check/config.alloy
echo "config.alloy is valid"

step "Alert rules match the Ansible prometheus role and the Kubernetes values"
python3 - "$COMPOSE_DIR/prometheus/rules/node-alerts.yml" "$PWD/../ansible/roles/prometheus/defaults/main.yml" "$K8S_DIR/kube-prometheus-stack/values.yaml" <<'EOF'
import sys, yaml
compose, role, kps = (yaml.safe_load(open(p)) for p in sys.argv[1:])
key = lambda rules: {r["alert"]: (r["expr"], r.get("for"), r["labels"]["severity"]) for r in rules}
want = key(compose["groups"][0]["rules"])
ansible = key(role["prometheus_alert_rules"])
k8s = key(kps["additionalPrometheusRulesMap"]["devops-toolkit"]["groups"][0]["rules"])
for name, rule in want.items():
    if ansible.get(name) != rule:
        sys.exit(f"{name}: Ansible role has {ansible.get(name)}, compose has {rule}")
    # The chart ships its own TargetDown alert, so InstanceDown is left out there on purpose.
    if name != "InstanceDown" and k8s.get(name) != rule:
        sys.exit(f"{name}: Kubernetes values have {k8s.get(name)}, compose has {rule}")
    print(f"  same  {name}")
EOF

step "Dashboard JSON"
for f in "$COMPOSE_DIR"/grafana/provisioning/dashboards/json/*.json; do
  python3 -m json.tool "$f" >/dev/null
  echo "  valid  $(basename "$f")"
done

step "Shell scripts"
for f in validate.sh kubernetes/*/install.sh; do bash -n "$f"; done
if command -v shellcheck >/dev/null; then shellcheck validate.sh kubernetes/*/install.sh; else echo "shellcheck not installed, syntax check only"; fi

step "Helm values"
if command -v helm >/dev/null; then
  # render <folder> <repo url> <chart>: lint, then template with the version from install.sh
  render() {
    local version
    version="$(sed -n 's/^CHART_VERSION="\(.*\)"$/\1/p' "$K8S_DIR/$1/install.sh")"
    helm pull "$3" --repo "$2" --version "$version" --untar --untardir "$TMP/charts"
    helm lint "$TMP/charts/$3" --values "$K8S_DIR/$1/values.yaml" --namespace monitoring --quiet
    helm template "$1" "$TMP/charts/$3" --values "$K8S_DIR/$1/values.yaml" --namespace monitoring \
      --api-versions monitoring.coreos.com/v1 >"$TMP/$1.yaml"
    echo "  $3 $version: $(grep -c '^kind:' "$TMP/$1.yaml") objects"
  }
  render kube-prometheus-stack https://prometheus-community.github.io/helm-charts kube-prometheus-stack
  render loki https://grafana-community.github.io/helm-charts loki
  render alloy https://grafana.github.io/helm-charts alloy
elif [[ "${REQUIRE_HELM:-0}" == 1 ]]; then
  echo "error: helm is not installed" >&2
  exit 1
else
  echo "SKIPPED: helm is not installed"
fi

printf '\nAll checks passed.\n'
