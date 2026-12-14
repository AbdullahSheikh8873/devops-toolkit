# Role: nginx

nginx web server and reverse proxy from the Ubuntu archive: a hardened `nginx.conf`
(no version banner, TLS 1.2/1.3, gzip, WebSocket map), security headers and virtual hosts
for static files, reverse proxying and HTTPS.

## What it does

- Installs nginx, deploys `nginx.conf` (validated with `nginx -t -c`) and a security headers snippet.
- Removes the default site; creates, enables and removes `nginx_sites`.
- A site with `ssl_certificate` gets an HTTPS server on 443 (HSTS) and an HTTP -> HTTPS redirect.
- Every site serves `/.well-known/acme-challenge/` from `nginx_acme_webroot` (for the `certbot` role).
- Every change runs `nginx -t` before the reload, so a bad config never takes the server down.

## Variables

| Variable | Default | Description |
|---|---|---|
| `nginx_sites` | `[]` | Virtual hosts: `name`, `server_name`, `listen`, `root` or `proxy_pass`, `ssl_certificate(_key)`, `extra`, `state` |
| `nginx_worker_connections` | `1024` | Per worker |
| `nginx_client_max_body_size` | `16m` | Upload limit |
| `nginx_server_tokens` | `false` | Show the version |
| `nginx_security_headers_enabled` | `true` | Security headers |
| `nginx_acme_webroot` | `/var/www/letsencrypt` | ACME challenge dir (empty = off) |
| `nginx_remove_default_site` | `true` | Remove the welcome page |

## Example

```yaml
nginx_sites:
  - name: app
    server_name: app.example.com
    proxy_pass: http://127.0.0.1:3000
    # After the certbot role issued the certificate:
    ssl_certificate: /etc/letsencrypt/live/app/fullchain.pem
    ssl_certificate_key: /etc/letsencrypt/live/app/privkey.pem
```

```bash
make role ROLE=nginx TARGET=web
make molecule ROLE=nginx
```

## Notes

- HTTPS flow: run nginx (HTTP only) -> certbot (webroot) -> add `ssl_certificate*` to the site -> run nginx again.
- Removing an item from `nginx_sites` leaves its files; set `state: absent` to delete them.
- Tags: `nginx`.
