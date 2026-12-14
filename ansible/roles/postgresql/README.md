# Role: postgresql

Installs **PostgreSQL** (the Ubuntu default version, or any major from the official PGDG repository),
applies server settings through a `conf.d` drop-in, and manages `pg_hba.conf`, roles and databases.

## What it does

- `postgresql_version: ""` -> Ubuntu's version (14 on 22.04, 16 on 24.04); a number -> PGDG packages.
- Writes `conf.d/99-ansible.conf` (listen address, port, memory, scram-sha-256) and restarts on change.
- Manages `pg_hba.conf` entries (reload on change), roles (passwords from the vault, `no_log`) and databases.

## Variables

| Variable | Default | Description |
|---|---|---|
| `postgresql_version` | `""` | Major version (empty = Ubuntu's) |
| `postgresql_listen_addresses` | `localhost` | Listen addresses |
| `postgresql_max_connections` | `100` | Connection limit |
| `postgresql_shared_buffers` | `128MB` | Main memory knob |
| `postgresql_settings` | `{}` | Extra settings |
| `postgresql_hba_entries` | `[]` | Items: `type`, `database`, `user`, `address`, `method`, `state` |
| `postgresql_users` | `[]` | Items: `name`, `password`, `role_attr_flags`, `state` |
| `postgresql_databases` | `[]` | Items: `name`, `owner`, `encoding`, `state` |

## Example

```yaml
postgresql_version: "17"
postgresql_listen_addresses: "*"
postgresql_hba_entries:
  - { type: hostssl, database: app, user: app, address: 10.0.0.0/16 }
postgresql_users:
  - name: app
    password: "{{ vault_postgresql_app_password }}"
postgresql_databases:
  - { name: app, owner: app }
```

## Notes

- Changing `postgresql_version` on an existing host installs a second cluster; migrate with `pg_upgradecluster`.
- Backups are not part of this role (use pgBackRest / `pg_dump` + object storage).
- Tags: `postgresql`.
