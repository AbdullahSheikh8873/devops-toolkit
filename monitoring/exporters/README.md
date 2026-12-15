# Adding exporters

How to monitor MySQL, PostgreSQL, Redis and nginx with the Docker Compose stack. Every exporter takes three steps:

1. Create a **read-only monitoring account** on the service.
2. Add the exporter container to `docker-compose/docker-compose.override.yml`. Docker Compose loads that file
   automatically, and the main file stays untouched. Put all exporters you need under one `services:` key.
3. Add the target to `docker-compose/prometheus/targets/services/services.yml`. Prometheus picks it up without a reload.

```bash
cd monitoring/docker-compose
docker compose up -d
curl -s http://127.0.0.1:9090/api/v1/targets | jq -r '.data.activeTargets[] | "\(.health) \(.labels.job) \(.labels.instance)"'
```

Passwords go into `docker-compose/.env` (gitignored), never into the YAML files. `InstanceDown` already covers every
exporter; the alerts below tell you when the service *behind* a working exporter is down. Put them in a new file
under `docker-compose/prometheus/rules/` and reload Prometheus.

| Exporter | Image | Port | Dashboard to import |
|---|---|---|---|
| [mysqld_exporter](https://github.com/prometheus/mysqld_exporter) | `prom/mysqld-exporter:v0.21.0` | 9104 | [14057](https://grafana.com/grafana/dashboards/14057) |
| [postgres_exporter](https://github.com/prometheus-community/postgres_exporter) | `quay.io/prometheuscommunity/postgres-exporter:v0.21.1` | 9187 | [9628](https://grafana.com/grafana/dashboards/9628) |
| [redis_exporter](https://github.com/oliver006/redis_exporter) | `oliver006/redis_exporter:v1.100.0` | 9121 | [763](https://grafana.com/grafana/dashboards/763) |
| [nginx-prometheus-exporter](https://github.com/nginx/nginx-prometheus-exporter) | `nginx/nginx-prometheus-exporter:1.5.4` | 9113 | [12708](https://grafana.com/grafana/dashboards/12708) |

The examples use the host names and addresses of the Ansible dev inventory (`db-01` = 192.0.2.40, `db-02` = 192.0.2.41).

## MySQL

Account (192.0.2.50 is the monitoring host):

```sql
CREATE USER 'exporter'@'192.0.2.50' IDENTIFIED BY 'a-long-random-password' WITH MAX_USER_CONNECTIONS 3;
GRANT PROCESS, REPLICATION CLIENT, SELECT ON *.* TO 'exporter'@'192.0.2.50';
```

`docker-compose.override.yml`, with `MYSQL_EXPORTER_PASSWORD` in `.env`:

```yaml
services:
  mysqld-exporter:
    image: prom/mysqld-exporter:v0.21.0
    restart: unless-stopped
    networks: [monitoring]
    command:
      - --mysqld.address=192.0.2.40:3306
      - --mysqld.username=exporter
    environment:
      MYSQLD_EXPORTER_PASSWORD: ${MYSQL_EXPORTER_PASSWORD:?set it in .env}
```

`prometheus/targets/services/services.yml`:

```yaml
- targets: ["mysqld-exporter:9104"]
  labels:
    job: mysql
    instance: db-01
```

Alert:

```yaml
groups:
  - name: mysql-alerts
    rules:
      - alert: MySQLDown
        expr: mysql_up == 0
        for: 2m
        labels:
          severity: critical
        annotations:
          summary: "MySQL on {{ $labels.instance }} is down"
          description: "The exporter runs but cannot log in to MySQL on {{ $labels.instance }}."
```

With the Ansible `mysql` role, create the account through `mysql_users` (password from the vault, `host: 192.0.2.50`,
`priv: "*.*:PROCESS,REPLICATION CLIENT,SELECT"`), set `mysql_bind_address`, and allow port 3306 from the monitoring
host in `firewall_rules`.

## PostgreSQL

Account (`pg_monitor` is a built-in read-only role):

```sql
CREATE USER postgres_exporter WITH PASSWORD 'a-long-random-password';
GRANT pg_monitor TO postgres_exporter;
```

`docker-compose.override.yml`, with `POSTGRES_EXPORTER_PASSWORD` in `.env`:

```yaml
services:
  postgres-exporter:
    image: quay.io/prometheuscommunity/postgres-exporter:v0.21.1
    restart: unless-stopped
    networks: [monitoring]
    command:
      # sslmode=disable only on a private network without TLS; prefer verify-full for RDS / Azure Database.
      - --datasource.uri=192.0.2.41:5432/postgres?sslmode=require
    environment:
      DATA_SOURCE_USER: postgres_exporter
      DATA_SOURCE_PASS: ${POSTGRES_EXPORTER_PASSWORD:?set it in .env}
```

`prometheus/targets/services/services.yml`:

```yaml
- targets: ["postgres-exporter:9187"]
  labels:
    job: postgresql
    instance: db-02
```

Alert:

```yaml
groups:
  - name: postgresql-alerts
    rules:
      - alert: PostgreSQLDown
        expr: pg_up == 0
        for: 2m
        labels:
          severity: critical
        annotations:
          summary: "PostgreSQL on {{ $labels.instance }} is down"
          description: "The exporter runs but cannot connect to PostgreSQL on {{ $labels.instance }}."
```

With the Ansible `postgresql` role, use `postgresql_users`, set `postgresql_listen_addresses`, add a
`postgresql_hba_entries` item for the monitoring host and allow port 5432 from it in `firewall_rules`.

## Redis

Account (ACL from the [exporter's README](https://github.com/oliver006/redis_exporter), which also lists variants for
newer commands and Sentinel):

```text
ACL SETUSER exporter on >a-long-random-password -@all +@connection +memory -readonly +strlen +config|get +xinfo +pfcount -quit +zcard +type +xlen -readwrite -command +command|info +client -wait +scard +llen +hlen +get +eval +slowlog +cluster|info +cluster|slots +cluster|nodes -hello -echo +info +latency +scan -reset -auth -asking
```

`docker-compose.override.yml`, with `REDIS_EXPORTER_PASSWORD` in `.env`:

```yaml
services:
  redis-exporter:
    image: oliver006/redis_exporter:v1.100.0
    restart: unless-stopped
    networks: [monitoring]
    environment:
      # rediss:// for TLS (ElastiCache with in-transit encryption, Azure Managed Redis).
      REDIS_ADDR: redis://192.0.2.42:6379
      REDIS_USER: exporter
      REDIS_PASSWORD: ${REDIS_EXPORTER_PASSWORD:?set it in .env}
```

`prometheus/targets/services/services.yml`:

```yaml
- targets: ["redis-exporter:9121"]
  labels:
    job: redis
    instance: cache-01
```

Alert:

```yaml
groups:
  - name: redis-alerts
    rules:
      - alert: RedisDown
        expr: redis_up == 0
        for: 2m
        labels:
          severity: critical
        annotations:
          summary: "Redis on {{ $labels.instance }} is down"
          description: "The exporter runs but cannot connect to Redis on {{ $labels.instance }}."
```

## nginx

nginx has no accounts; expose its status page to the monitoring host only. With the Ansible `nginx` role:

```yaml
nginx_sites:
  - name: status
    server_name: _
    listen: 8080
    extra: |
      location = /stub_status {
        stub_status;
        allow 192.0.2.50;
        deny all;
      }
```

Also allow port 8080 from the monitoring host in `firewall_rules`.

`docker-compose.override.yml`:

```yaml
services:
  nginx-exporter:
    image: nginx/nginx-prometheus-exporter:1.5.4
    restart: unless-stopped
    networks: [monitoring]
    command:
      - --nginx.scrape-uri=http://192.0.2.10:8080/stub_status
```

`prometheus/targets/services/services.yml`:

```yaml
- targets: ["nginx-exporter:9113"]
  labels:
    job: nginx
    instance: web-01
```

Alert:

```yaml
groups:
  - name: nginx-alerts
    rules:
      - alert: NginxDown
        expr: nginx_up == 0
        for: 2m
        labels:
          severity: critical
        annotations:
          summary: "nginx on {{ $labels.instance }} is down"
          description: "The exporter runs but cannot read the stub_status page of {{ $labels.instance }}."
```

## Kubernetes

Use the charts in [prometheus-community/helm-charts](https://github.com/prometheus-community/helm-charts)
(`prometheus-mysql-exporter`, `prometheus-postgres-exporter`, `prometheus-redis-exporter`) with
`serviceMonitor.enabled: true`. `kubernetes/kube-prometheus-stack/values.yaml` already selects every ServiceMonitor.
