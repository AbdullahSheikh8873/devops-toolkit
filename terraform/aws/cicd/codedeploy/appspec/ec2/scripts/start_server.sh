#!/usr/bin/env bash
# ApplicationStart: point nginx at the new revision and start it.
set -euo pipefail

APP_DIR=/opt/app
mkdir -p "${APP_DIR}/public"
[ -f "${APP_DIR}/public/index.html" ] || echo "<h1>Deployed by CodeDeploy at $(date -u)</h1>" > "${APP_DIR}/public/index.html"

cat > /etc/nginx/conf.d/app.conf <<'EOF'
server {
  listen 80 default_server;
  root /opt/app/public;
  location = /health { return 200 "ok\n"; }
}
EOF
# Drop the distribution's default site so ours is the default server.
rm -f /etc/nginx/sites-enabled/default

nginx -t
systemctl enable nginx
systemctl restart nginx
