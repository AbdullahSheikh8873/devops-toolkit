#!/usr/bin/env bash
# BeforeInstall: make sure the runtime is present. Demo: nginx serving /opt/app/public.
set -euo pipefail

if command -v apt-get >/dev/null 2>&1; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -y
  apt-get install -y nginx
elif command -v dnf >/dev/null 2>&1; then
  dnf install -y nginx
else
  echo "Unsupported OS: no apt-get or dnf" >&2
  exit 1
fi
