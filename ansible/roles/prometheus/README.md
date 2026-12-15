# Role: prometheus

Installs a **Prometheus** server from the official release (SHA-256 verified), scrapes every
inventory host's node_exporter, loads alerting rules and validates all config with `promtool`
before reloading.

## What it does

- Installs the release under `/opt/prometheus/<version>/`, links `prometheus` and `promtool`.
- Renders `prometheus.yml`: self-scrape, one node target per host of `prometheus_node_exporter_group`
  (`instance` label = inventory hostname), optional Alertmanager, extra `prometheus_scrape_configs`.
- Renders `rules/ansible.yml` from `prometheus_alert_rules` (InstanceDown, HighCPU, HighMemory,
  DiskWillFillIn4h, HighLoad), the same rules as the `monitoring/` stack.
- Both files go through `promtool check` first; config changes are applied with a reload (SIGHUP), not a restart.
- Hardened systemd unit; retention by time and optional size.

## Variables

| Variable | Default | Description |
|---|---|---|
| `prometheus_version` | `"3.13.0"` | Release (LTS line) |
| `prometheus_listen_address` | `0.0.0.0:9090` | Listen address |
| `prometheus_retention_time` / `_size` | `15d` / `""` | Retention |
| `prometheus_node_exporter_group` | `all` | Hosts scraped on `:9100` |
| `prometheus_alertmanager_targets` | `[]` | Alertmanagers |
| `prometheus_scrape_configs` | `[]` | Extra scrape jobs |
| `prometheus_alert_rules` | 5 host rules | Alerting rules (Prometheus templates wrapped in `{% raw %}`) |
| `prometheus_external_labels` | `{}` | External labels |

## Example

```bash
ansible-playbook playbooks/monitoring.yml   # node_exporter everywhere, Prometheus + Grafana on "monitoring"
```

## Notes

- Never expose 9090 to the internet; restrict it with the firewall role.
- For the full container stack (Alertmanager, Loki, dashboards) see [monitoring](../../../monitoring/).
- Tags: `prometheus`.
