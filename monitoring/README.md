# Monitoring

Metrics, logs, probes and alerts in two flavours:

- **[docker-compose/](docker-compose/)**: the full stack on one Docker host. Start here.
- **[kubernetes/](kubernetes/)**: the same tools from their official Helm charts, for EKS, AKS or kubeadm.

[exporters/](exporters/) shows how to add MySQL, PostgreSQL, Redis and nginx.

## Architecture

```mermaid
flowchart LR
  subgraph hosts["Your servers"]
    NE["node_exporter :9100<br/>(Ansible role)"]
    EP["Websites, APIs, ports"]
  end

  subgraph stack["Docker host: docker compose"]
    LNE["node-exporter"]
    CA["cAdvisor"]
    BB["blackbox-exporter"]
    P["Prometheus"]
    AM["Alertmanager"]
    AL["Alloy"]
    L["Loki"]
    G["Grafana"]
  end

  P -- scrape --> NE
  P -- scrape --> LNE
  P -- scrape --> CA
  P -- probe --> BB --> EP
  P -- alerts --> AM --> N["Slack / e-mail"]
  DL["Container logs, journal,<br/>/var/log"] --> AL --> L
  G --> P
  G --> L
  G --> AM
```

## Quick start

Needs Docker Engine with the Compose plugin on Linux or WSL 2 (tested with Docker 29.1 and Compose 2.40), and about
1 GB of free memory.

```bash
cd monitoring/docker-compose
cp .env.example .env      # set GRAFANA_ADMIN_PASSWORD, SLACK_WEBHOOK_URL, SMTP_PASSWORD
docker compose up -d
docker compose ps
```

Open <http://localhost:3000>, log in as `admin` with the password from `.env` and open
**Dashboards > Infrastructure > Infrastructure Overview**.

Before relying on the alerts, replace the `example.com` addresses and the Slack channels in
[alertmanager.yml](docker-compose/alertmanager/alertmanager.yml) and send a test alert:

```bash
docker compose exec alertmanager amtool alert add TestAlert severity=warning --annotation=summary="Test" --alertmanager.url=http://localhost:9093
```

Stop with `docker compose down`. `docker compose down -v` also **deletes all metrics, logs and Grafana data**.

## Services and ports

Published ports listen on `127.0.0.1` only (`BIND_ADDRESS` in `.env`). Everything else is reachable only inside the
`monitoring` network.

| Service | Image | Port | Published | What it does |
|---|---|---|---|---|
| Grafana | `grafana/grafana:13.4.0` | 3000 | <http://localhost:3000> | Dashboards |
| Prometheus | `prom/prometheus:v3.13.7` (LTS) | 9090 | <http://localhost:9090> | Metrics, rules |
| Alertmanager | `prom/alertmanager:v0.35.1` | 9093 | <http://localhost:9093> | Routing, silences |
| Alloy | `grafana/alloy:v1.23.0` | 12345 | <http://localhost:12345> | Log collection, pipeline UI |
| Loki | `grafana/loki:3.7.11` | 3100 | no | Log storage (7 days) |
| node-exporter | `prom/node-exporter:v1.13.1` | 9100 | no | Metrics of the Docker host |
| cAdvisor | `ghcr.io/google/cadvisor:v0.61.1` | 8080 | no | Metrics of every container |
| blackbox-exporter | `prom/blackbox-exporter:v0.30.0` | 9115 | no | HTTP, TCP and ping probes |

On a remote server, use an SSH tunnel instead of opening ports:

```bash
ssh -L 3000:localhost:3000 -L 9090:localhost:9090 -L 9093:localhost:9093 ubuntu@<server>
```

## Adding targets

Files under [prometheus/targets/](docker-compose/prometheus/targets/) are read live, without a reload. Copy the
`.example` file next to it and edit.

| What | File | Job |
|---|---|---|
| A server with node_exporter | `targets/node/*.yml` or `*.json` | `node` |
| A URL (2xx + certificate expiry) | `targets/blackbox-http/*.yml` | `blackbox-http` |
| A TCP port | `targets/blackbox-tcp/*.yml` | `blackbox-tcp` |
| A host that answers ping | `targets/blackbox-icmp/*.yml` | `blackbox-icmp` |
| An exporter or your own app | `targets/services/*.yml` | set in the file |

Check the result on <http://localhost:9090/targets>.

### Servers managed by Ansible

The [node_exporter](../ansible/roles/node_exporter/) role installs the exporter on port 9100. This stack and the
[prometheus](../ansible/roles/prometheus/) role use the same contract, so dashboards and alerts work with either server:
job `node`, and `instance` equal to the inventory host name.

1. Allow the monitoring host through the firewall, for example in `group_vars/all.yml`:

   ```yaml
   firewall_rules:
     - { port: "9100", from: 192.0.2.50/32, comment: Prometheus }
   ```

2. Install the exporter and generate the target file from the inventory:

   ```bash
   cd ansible
   ansible-playbook playbooks/node-exporter.yml
   ansible-inventory -i inventories/dev/hosts.yml --list \
     | jq '[._meta.hostvars | to_entries[] | {targets: ["\(.value.ansible_host // .key):9100"], labels: {instance: .key}}]' \
     > ../monitoring/docker-compose/prometheus/targets/node/ansible-dev.json
   ```

If the Docker host has the Ansible node_exporter too, scrape it as `host.docker.internal:9100` (its firewall must allow
the Docker bridge) and you also get its network and systemd metrics, which the containerised exporter cannot see.

**Which Prometheus?** Use this stack *or* the Ansible `prometheus` + `grafana` roles on a given host: both use ports
9090 and 3000. An Ansible-managed Prometheus elsewhere can send alerts here: set
`prometheus_alertmanager_targets: ["<this host>:9093"]`, set `BIND_ADDRESS` to a private address, and restrict 9093
to that server. `BIND_ADDRESS` applies to all four UIs.

### Servers built by Terraform

Static, one host:

```bash
terraform -chdir=../terraform/aws/compute/ec2 output -raw private_ip
terraform -chdir=../terraform/azure/compute/virtual-machine output -raw private_ip
```

Put the address into `targets/node/hosts.yml`. Automatic, for a whole account: uncomment `node-ec2` or `node-azure` in
[prometheus.yml](docker-compose/prometheus/prometheus.yml). Both select machines by the `ManagedBy = Terraform` tag that
every Terraform folder sets, and turn the `Name` / VM name into `instance`.

Prometheus must reach port 9100 on the private address (same VPC / VNet, peering or VPN). Allow it in the security
group or NSG **from the monitoring host only**.

## Alerts

| File | Alerts |
|---|---|
| [node-alerts.yml](docker-compose/prometheus/rules/node-alerts.yml) | InstanceDown, HighCPU, HighMemory, DiskWillFillIn4h, HighLoad |
| [container-alerts.yml](docker-compose/prometheus/rules/container-alerts.yml) | ContainerRestarting, ContainerOOMKilled, ContainerGone, ContainerHighMemory, ContainerCPUThrottled |
| [blackbox-alerts.yml](docker-compose/prometheus/rules/blackbox-alerts.yml) | EndpointDown, EndpointSlow, SSLCertExpiringSoon |
| [stack-alerts.yml](docker-compose/prometheus/rules/stack-alerts.yml) | Watchdog and failures of Prometheus / Alertmanager themselves |
| [recording-rules.yml](docker-compose/prometheus/rules/recording-rules.yml) | Series for the overview dashboard |

Routing by `severity`: `critical` goes to Slack and e-mail (repeated hourly), `warning` to Slack (every 12 hours),
`info` and `none` nowhere.

**Add an alert:** put the rule into a file in `prometheus/rules/` with a `severity` label and `summary` + `description`
annotations, add a case to [alerts_test.yml](docker-compose/prometheus/tests/alerts_test.yml), then:

```bash
./validate.sh
curl -X POST http://127.0.0.1:9090/-/reload
```

The five node alerts also exist in the Ansible role and in the Kubernetes values. `validate.sh` fails when they differ.

## Logs

Alloy ships three sources to Loki: Docker containers (`job="docker"`), the systemd journal (`job="journal"`), and files
that never reach the journal (`nginx`, `fail2ban`, `dpkg`). Search them in **Loki Logs Explorer**, or in Explore:

```logql
{compose_service="grafana"} |= "error"
{job="journal", unit="ssh.service"} |~ "Failed|Invalid"
```

## Kubernetes

Needs `kubectl` and Helm 3 or 4, with the right cluster selected (`kubectl config current-context`).

```bash
cd monitoring/kubernetes
SLACK_WEBHOOK_URL=... SMTP_PASSWORD=... ./kube-prometheus-stack/install.sh
./loki/install.sh
./alloy/install.sh

# Optional: sample app with ServiceMonitor and PrometheusRule (the first file creates the namespace)
kubectl apply -f examples/sample-app.yaml
kubectl apply -f examples/servicemonitor.yaml -f examples/prometheusrule.yaml
```

| Folder | Chart | Version |
|---|---|---|
| `kube-prometheus-stack/` | `prometheus-community/kube-prometheus-stack` | 96.2.2 |
| `loki/` | `grafana-community/loki` (monolithic mode) | 22.1.1 |
| `alloy/` | `grafana/alloy` (DaemonSet) | 1.17.0 |

Storage (20 + 2 + 5 + 10 GiB) uses the default StorageClass. On EKS that needs the EBS CSI driver. Turn on the Grafana
ingress with `grafana.ingress.enabled: true`, only together with TLS.

## Validation

```bash
./validate.sh
```

Runs `docker compose config`, `promtool` (config, rules, unit tests), `amtool`, the config checks of Loki, Alloy and the
blackbox exporter, the dashboard JSON check, and `helm lint` + `helm template` if helm is installed. Tools run from the
images pinned in `docker-compose.yml`. [CI](../.github/workflows/monitoring-ci.yml) runs the same script and never
starts the stack.

## Security notes

- **Change the passwords** in `.env` before the first start. Grafana stores its password then; change it later with
  `docker compose exec grafana grafana cli admin reset-admin-password '<new>'`.
- **Never expose 9090, 9093, 3100 or 12345 to the internet.** Prometheus, Alertmanager, Loki and Alloy have no login.
  Anyone who reaches them can read all metrics and logs, or silence alerts. Publish only Grafana, behind nginx + TLS.
- Docker-published ports bypass ufw. Keep `BIND_ADDRESS=127.0.0.1`.
- Alloy and cAdvisor can read the Docker socket, which equals root on the host. Update their images promptly.
- Secrets are mounted as files under `/run/secrets` and do not appear in `docker inspect`.
- Logs may contain personal data or tokens. Retention is 7 days (`retention_period` in `loki/loki.yml`).

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `path / is mounted on / but it is not a shared or slave mount` | `rslave` was added to the `/:/host` mount on WSL | Keep the mount as `/:/host:ro` |
| `Bind for 127.0.0.1:9090 failed: port is already allocated` | Another Prometheus, for example the Ansible role, on this host | Stop it, or change the published port |
| `docker compose ps` shows no health for Loki | Its image has no shell, so it cannot run a healthcheck | Expected. See the `http://loki:3100/ready` probe in Blackbox Probes |
| Grafana rejects the password from `.env` | It was changed after the first start | `grafana cli admin reset-admin-password` (above) |
| `AlertmanagerNotificationsFailing` fires | Placeholder webhook or SMTP settings | Set them in `.env` and `alertmanager.yml`, then `docker compose up -d --force-recreate alertmanager` |
| node-exporter logs `was collected before with the same name and label values` for `/run/user` | WSL mounts that tmpfs twice | Harmless: only this tmpfs is affected |
| A target is `down` with `context deadline exceeded` | Port 9100 blocked | Allow it from the monitoring host (ufw, security group, NSG) |
| No logs from a journal unit | The host keeps no journal | `sudo mkdir -p /var/log/journal && sudo systemctl restart systemd-journald` |
