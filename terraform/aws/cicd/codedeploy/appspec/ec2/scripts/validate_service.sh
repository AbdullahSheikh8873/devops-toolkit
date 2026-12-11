#!/usr/bin/env bash
# ValidateService: fail the deployment (and trigger auto-rollback) when the app is not healthy.
set -euo pipefail

for attempt in $(seq 1 10); do
  if curl -fsS http://127.0.0.1/health >/dev/null; then
    echo "Health check passed (attempt ${attempt})"
    exit 0
  fi
  sleep 3
done

echo "Health check failed" >&2
exit 1
