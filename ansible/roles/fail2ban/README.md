# Role: fail2ban

Installs fail2ban and bans brute-force sources. The `sshd` jail reads the systemd journal
(where sshd logs on Ubuntu 22.04/24.04); add more jails through `fail2ban_jails`.

## What it does

- Installs `fail2ban` and `python3-systemd` (journal backend).
- Writes `/etc/fail2ban/jail.local` (overrides the packaged defaults), tests it with
  `fail2ban-client --test` and restarts the service only when it is valid.

## Variables

| Variable | Default | Description |
|---|---|---|
| `fail2ban_bantime` / `_findtime` / `_maxretry` | `1h` / `10m` / `5` | Ban policy |
| `fail2ban_ignoreip` | localhost | Never banned |
| `fail2ban_backend` | `systemd` | Log backend |
| `fail2ban_banaction` | `iptables-multiport` | `nftables-multiport`, `ufw`, ... |
| `fail2ban_sshd_enabled` | `true` | sshd jail |
| `fail2ban_sshd_mode` | `normal` | `normal` / `ddos` / `extra` / `aggressive` |
| `fail2ban_jails` | `[]` | Extra jails (dict: `name` + options) |

## Example

```yaml
fail2ban_ignoreip: [127.0.0.1/8, "::1", 10.0.0.0/8]
fail2ban_jails:
  - name: nginx-http-auth
    enabled: true
    port: http,https
    backend: auto
    logpath: /var/log/nginx/error.log
```

## Notes

- Check bans: `sudo fail2ban-client status sshd`; unban: `sudo fail2ban-client set sshd unbanip <ip>`.
- Tags: `fail2ban`.
