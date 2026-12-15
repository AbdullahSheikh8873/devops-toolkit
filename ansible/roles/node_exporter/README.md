# Role: node_exporter

Installs the Prometheus **node_exporter** from the official GitHub release (SHA-256 verified)
and runs it as a hardened systemd service under its own system user.

## What it does

- Creates the `node_exporter` system user and `/opt/node_exporter/<version>/`.
- Downloads the release tarball, verifies it against the release's `sha256sums.txt`, unpacks it and links
  `/usr/local/bin/node_exporter`. Changing `node_exporter_version` installs the new release and restarts.
- Installs a systemd unit (`ProtectSystem=strict`, `NoNewPrivileges`) with the configured collectors.
- Creates the textfile collector directory for your own `*.prom` metrics.

## Variables

| Variable | Default | Description |
|---|---|---|
| `node_exporter_version` | `"1.10.2"` | Release |
| `node_exporter_listen_address` | `0.0.0.0:9100` | Listen address |
| `node_exporter_enabled_collectors` | `[systemd]` | Extra collectors |
| `node_exporter_disabled_collectors` | `[]` | Collectors to turn off |
| `node_exporter_textfile_dir` | `/var/lib/node_exporter/textfile_collector` | Textfile collector |
| `node_exporter_extra_args` | `[]` | Extra flags |
| `node_exporter_download_base_url` | GitHub releases | Mirror for air-gapped networks |

## Example

```yaml
node_exporter_enabled_collectors: [systemd, processes]
firewall_rules:
  - { port: "9100", from: 10.0.1.10/32, comment: Prometheus }
```

## Notes

- Scraped by the `prometheus` role (all hosts of `prometheus_node_exporter_group`) and by the
  [monitoring](../../../monitoring/) stack.
- Tags: `node_exporter`.
