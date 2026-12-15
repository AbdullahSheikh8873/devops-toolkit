# Dashboards

`provider.yml` loads every JSON file in `json/` into the Grafana folder **Infrastructure**.

| File | Dashboard | Source |
|---|---|---|
| `infrastructure-overview.json` | Infrastructure Overview: start here | this repository |
| `node-exporter-full.json` | Node Exporter Full | [grafana.com/dashboards/1860](https://grafana.com/grafana/dashboards/1860) revision 46, from [rfmoz/grafana-dashboards](https://github.com/rfmoz/grafana-dashboards), Apache-2.0 (`node-exporter-full.LICENSE`). Only re-indented and `id` cleared |
| `docker-cadvisor.json` | Docker / cAdvisor | this repository |
| `blackbox-probes.json` | Blackbox Probes | this repository |
| `loki-logs-explorer.json` | Loki Logs Explorer | this repository |

- Dashboards are read-only in the UI. To change one: edit it, use **Export > JSON**, replace the file here, run `monitoring/validate.sh`.
- Data sources are referenced by fixed uid (`prometheus`, `loki`, `alertmanager`), the same in Docker Compose and Kubernetes.
- "Infrastructure Overview" reads the recording rules in `prometheus/rules/recording-rules.yml`.
