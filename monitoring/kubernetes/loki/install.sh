#!/usr/bin/env bash
# Install or upgrade Loki into the current kubectl context.
# Install ../kube-prometheus-stack first: it provides the ServiceMonitor CRD and the Grafana data source.
set -euo pipefail

CHART_VERSION="22.1.1"
NAMESPACE="monitoring"

cd "$(dirname "${BASH_SOURCE[0]}")"

for tool in helm kubectl; do
  command -v "$tool" >/dev/null || { echo "error: $tool is not installed" >&2; exit 1; }
done

echo "Installing into context '$(kubectl config current-context)', namespace '$NAMESPACE'"
helm repo add grafana-community https://grafana-community.github.io/helm-charts --force-update
helm upgrade --install loki grafana-community/loki \
  --version "$CHART_VERSION" \
  --namespace "$NAMESPACE" --create-namespace \
  --values values.yaml \
  --wait --timeout 10m

echo "Loki is reachable inside the cluster at http://loki.$NAMESPACE.svc.cluster.local:3100"
