#!/usr/bin/env bash
# Install or upgrade Grafana Alloy (pod logs -> Loki) into the current kubectl context.
# Install ../kube-prometheus-stack (ServiceMonitor CRD) and ../loki first.
set -euo pipefail

CHART_VERSION="1.17.0"
NAMESPACE="monitoring"

cd "$(dirname "${BASH_SOURCE[0]}")"

for tool in helm kubectl; do
  command -v "$tool" >/dev/null || { echo "error: $tool is not installed" >&2; exit 1; }
done

echo "Installing into context '$(kubectl config current-context)', namespace '$NAMESPACE'"
helm repo add grafana https://grafana.github.io/helm-charts --force-update
helm upgrade --install alloy grafana/alloy \
  --version "$CHART_VERSION" \
  --namespace "$NAMESPACE" --create-namespace \
  --values values.yaml \
  --wait --timeout 10m

echo "Pod logs are in Grafana: Explore -> Loki -> {namespace=\"$NAMESPACE\"}"
