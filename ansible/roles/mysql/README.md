# Role: mysql

Installs **MySQL 8.0** from the Ubuntu archive with a tuning drop-in, and manages databases
and users. Root keeps Ubuntu's `auth_socket` login (no root password exists to leak).

## What it does

- Installs `mysql-server` and `python3-pymysql`.
- Writes `/etc/mysql/mysql.conf.d/99-ansible.cnf` (bind address, buffer pool, slow log, extras) and restarts on change.
- Removes the `test` database; creates databases (utf8mb4) and users with privileges, over the unix socket.

## Variables

| Variable | Default | Description |
|---|---|---|
| `mysql_bind_address` | `127.0.0.1` | Listen address |
| `mysql_innodb_buffer_pool_size` | `256M` | Main memory knob |
| `mysql_max_connections` | `151` | Connection limit |
| `mysql_slow_query_log` / `mysql_long_query_time` | `true` / `2` | Slow query log |
| `mysql_extra_config` | `{}` | Extra `[mysqld]` settings |
| `mysql_databases` | `[]` | Items: `name`, `encoding`, `collation`, `state` |
| `mysql_users` | `[]` | Items: `name`, `password`, `host`, `priv`, `state` |
| `mysql_user_update_password` | `on_create` | `always` to enforce passwords on every run |

## Example

```yaml
# group_vars/mysql.yml (password in the vault)
mysql_databases:
  - name: app
mysql_users:
  - name: app
    password: "{{ vault_mysql_app_password }}"
    priv: "app.*:ALL"
```

## Notes

- Passwords only via ansible-vault; the user task runs with `no_log`.
- Backups are not part of this role (use `mysqldump` / xtrabackup + object storage).
- Tags: `mysql`.
