# Role: ssh_hardening

Hardens OpenSSH with a validated drop-in, `/etc/ssh/sshd_config.d/10-hardening.conf`: key-only
login, no root login, no forwarding, brute-force limits and modern key exchange / ciphers / MACs.

## What it does

- Installs `openssh-server` and makes sure `sshd_config` includes `sshd_config.d/*.conf`.
- Writes the drop-in. sshd keeps the **first** value it reads, so `10-` wins over cloud-init's `50-cloud-init.conf`.
- Validates every change with `sshd -t` (file and full config) **before** restarting `ssh`.
- Optional banner (`/etc/issue.net`) and `AllowUsers` / `AllowGroups`.

## Variables

| Variable | Default | Description |
|---|---|---|
| `ssh_hardening_port` | `22` | sshd port |
| `ssh_hardening_permit_root_login` | `"no"` | `yes` / `no` / `prohibit-password` |
| `ssh_hardening_password_authentication` | `false` | Password logins |
| `ssh_hardening_allow_tcp_forwarding` | `false` | TCP forwarding (needed for SSH tunnels) |
| `ssh_hardening_max_auth_tries` | `3` | Attempts per connection |
| `ssh_hardening_allow_users` / `_groups` | `[]` | Login allow-lists |
| `ssh_hardening_kex_algorithms` / `_ciphers` / `_macs` | modern lists | Crypto |
| `ssh_hardening_banner_enabled` | `true` | Pre-login banner |

## Example

```bash
make role ROLE=ssh_hardening
make molecule ROLE=ssh_hardening
```

## Notes

- **Do not lock yourself out**: make sure your key works for a sudo user (role `users`) before this runs,
  and keep the current session open until a new login succeeds.
- Changing `ssh_hardening_port`: open it in the firewall first; on 24.04 also restart `ssh.socket`.
- Tags: `ssh_hardening`.
