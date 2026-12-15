#!/usr/bin/env bash
# Install or upgrade kube-prometheus-stack into the current kubectl context.
#
#   SLACK_WEBHOOK_URL=https://hooks.slack.com/services/... SMTP_PASSWORD=... ./install.sh
#
# Creates two Secrets on the first run and never overwrites them:
#   grafana-admin               random Grafana password
#   alertmanager-notifications  Slack webhook and SMTP password
set -euo pipefail

CHART_VERSION="96.2.2"
NAMESPACE="monitoring"
RELEASE="kube-prometheus-stack"

cd "$(dirname "${BASH_SOURCE[0]}")"

for tool in helm kubectl openssl; do
  command -v "$tool" >/dev/null || { echo "error: $tool is not installed" >&2; exit 1; }
done

echo "Installing into context '$(kubectl config current-context)', namespace '$NAMESPACE'"
kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# Values reach kubectl on stdin, so no secret appears in the process list.
create_secret() {
  local name="$1"
  if kubectl -n "$NAMESPACE" get secret "$name" >/dev/null 2>&1; then
    echo "Secret $name exists, keeping it"
    cat >/dev/null
  else
    kubectl -n "$NAMESPACE" create -f -
  fi
}

b64() { printf '%s' "$1" | base64 | tr -d '\n'; }

create_secret grafana-admin <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: grafana-admin
type: Opaque
data:
  admin-user: $(b64 admin)
  admin-password: $(b64 "$(openssl rand -hex 16)")
EOF

if [[ -z "${SLACK_WEBHOOK_URL:-}" || -z "${SMTP_PASSWORD:-}" ]]; then
  echo "note: SLACK_WEBHOOK_URL or SMTP_PASSWORD is not set; a new alertmanager-notifications Secret gets placeholders" >&2
fi

create_secret alertmanager-notifications <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: alertmanager-notifications
type: Opaque
data:
  slack-webhook-url: $(b64 "${SLACK_WEBHOOK_URL:-https://hooks.slack.com/services/CHANGE/ME/PLEASE}")
  smtp-password: $(b64 "${SMTP_PASSWORD:-CHANGE_ME}")
EOF

helm repo add prometheus-community https://prometheus-community.github.io/helm-charts --force-update
helm upgrade --install "$RELEASE" prometheus-community/kube-prometheus-stack \
  --version "$CHART_VERSION" \
  --namespace "$NAMESPACE" \
  --values values.yaml \
  --wait --timeout 10m

cat <<EOF

Grafana:   kubectl -n $NAMESPACE port-forward svc/$RELEASE-grafana 3000:80    then http://localhost:3000
User:      admin
Password:  kubectl -n $NAMESPACE get secret grafana-admin -o jsonpath='{.data.admin-password}' | base64 -d

Helm does not upgrade CRDs. Before raising CHART_VERSION by a major, read the chart's UPGRADE.md.
EOF
