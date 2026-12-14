# Role: common

Baseline for every Ubuntu 22.04 / 24.04 host: base packages, unattended security upgrades,
journald size limits and kernel parameters. Run it first on every server (it is part of `bootstrap.yml`).

## What it does

- Fails clearly on anything other than Ubuntu 22.04 (jammy) / 24.04 (noble).
- Optionally sets the hostname.
- Installs `common_packages` + `common_extra_packages`; purges `common_removed_packages`.
- Optionally runs `apt dist-upgrade` (off by default: use `playbooks/update-servers.yml`).
- Enables daily unattended security upgrades, with optional automatic reboot at a fixed time.
- Caps journald disk use and retention (`/etc/systemd/journald.conf.d/50-ansible.conf`).
- Persists kernel parameters in `/etc/sysctl.d/60-ansible-common.conf` (written but not applied inside containers).

## Variables

| Variable | Default | Description |
|---|---|---|
| `common_packages` | curl, jq, htop, vim, ... | Base packages |
| `common_extra_packages` | `[]` | Extra packages per group / host |
| `common_removed_packages` | `[]` | Packages to purge |
| `common_apt_upgrade` | `false` | Run `apt dist-upgrade` in this role |
| `common_hostname` | `""` | Hostname to set (empty = unchanged) |
| `common_unattended_upgrades_enabled` | `true` | Daily security upgrades |
| `common_unattended_upgrades_automatic_reboot` | `false` | Reboot automatically when needed |
| `common_unattended_upgrades_reboot_time` | `"03:30"` | Time of that reboot |
| `common_journald_system_max_use` | `500M` | journald disk cap |
| `common_sysctl_settings` | see defaults | Kernel parameters (dict) |

All variables, with comments: [defaults/main.yml](defaults/main.yml).

## Example

```yaml
- name: Baseline
  hosts: all
  become: true
  roles:
    - role: common
      tags: [common]
```

```bash
make role ROLE=common            # playbooks/common.yml
make molecule ROLE=common        # Docker-based test (Ubuntu 22.04 + 24.04)
```

## Notes

- Idempotent and check-mode safe.
- Tags: `common`.
