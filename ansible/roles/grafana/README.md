# Role: grafana

Installs **Grafana OSS** from `apt.grafana.com`, applies a hardened `grafana.ini` (no sign-up,
no anonymous access, no telemetry), provisions data sources and installs plugins.

## What it does

- Adds the Grafana repository (deb822 + signing key) and installs `grafana` (optionally pinned).
- Sets the `grafana.ini` options (`community.general.ini_file`, package defaults stay intact).
- Sets the initial admin password from the vault (`no_log`), provisions data sources from
  `grafana_datasources` (Prometheus on localhost by default), installs `grafana_plugins`.
- Waits for `/api/health`.

## Variables

| Variable | Default | Description |
|---|---|---|
| `grafana_admin_password` | `""` (**required**) | Initial admin password (vault) |
| `grafana_admin_user` | `admin` | Admin login |
| `grafana_http_port` | `3000` | HTTP port |
| `grafana_domain` / `grafana_root_url` | `localhost` / derived | Public URL behind a proxy |
| `grafana_datasources` | Prometheus | Provisioned data sources |
| `grafana_plugins` | `[]` | Plugin IDs |
| `grafana_ini_extra` | `[]` | Extra settings: `section`, `option`, `value` |
| `grafana_package` / `grafana_version` | `grafana` / `""` | OSS or enterprise, pinned version |

## Example

```yaml
grafana_admin_password: "{{ vault_grafana_admin_password }}"
grafana_domain: grafana.example.com
grafana_root_url: https://grafana.example.com/
grafana_plugins: [grafana-piechart-panel]
```

## Notes

- The admin password is only applied on first start (Grafana stores it in its database).
- Put Grafana behind nginx + TLS; do not expose 3000 directly.
- Tags: `grafana`.
