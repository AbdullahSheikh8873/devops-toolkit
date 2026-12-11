#!/usr/bin/env bash
# ApplicationStop: runs the script of the PREVIOUS revision, so it must not fail
# on a fresh instance where nothing is installed yet.
set -uo pipefail

if systemctl list-unit-files nginx.service >/dev/null 2>&1; then
  systemctl stop nginx || true
fi
exit 0
