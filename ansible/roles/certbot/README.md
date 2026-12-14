# Role: certbot

Obtains Let's Encrypt certificates with **certbot** and keeps them renewed (packaged `certbot.timer`
plus a deploy hook that reloads nginx after each renewal).

## What it does

- Installs certbot (and the nginx plugin only when `certbot_authenticator: nginx`).
- Requests each certificate once (`creates: /etc/letsencrypt/live/<name>/fullchain.pem`): idempotent.
- Installs `/etc/letsencrypt/renewal-hooks/deploy/50-ansible.sh` (default: `systemctl reload nginx`).
- Enables `certbot.timer`.

## Variables

| Variable | Default | Description |
|---|---|---|
| `certbot_email` | `""` | Account e-mail (required with certificates) |
| `certbot_certificates` | `[]` | Items: `name`, `domains`, optional `authenticator` |
| `certbot_authenticator` | `webroot` | `webroot` / `nginx` / `standalone` |
| `certbot_webroot` | `/var/www/letsencrypt` | Must match nginx's `nginx_acme_webroot` |
| `certbot_staging` | `false` | Staging CA for tests |
| `certbot_key_type` | `ecdsa` | `ecdsa` / `rsa` |
| `certbot_deploy_hook_command` | `systemctl reload nginx` | Run after renewals |

## Example

```yaml
certbot_email: ops@example.com
certbot_certificates:
  - name: app
    domains: [app.example.com, www.app.example.com]
```

Then point the nginx site at `/etc/letsencrypt/live/app/fullchain.pem` and `privkey.pem`.

## Notes

- DNS must resolve to the host and port 80 must be reachable from the internet (firewall rule) before requesting.
- Try `certbot_staging: true` first: production rate limits are strict.
- Running this role accepts the Let's Encrypt Subscriber Agreement (`--agree-tos`) for the given e-mail.
- Tags: `certbot`.
