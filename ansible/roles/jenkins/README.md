# Role: jenkins

Installs a **Jenkins LTS** controller from `pkg.jenkins.io` on Java 21 and configures port,
listen address and JVM options through a systemd drop-in (package upgrades never overwrite it).

## What it does

- Installs Java (`openjdk-21-jre-headless`) and the Jenkins LTS repository with its 2026 signing key.
- Installs Jenkins (optionally pinned), writes `/etc/systemd/system/jenkins.service.d/override.conf`.
- Starts Jenkins, waits for `/login`, and prints where the setup-wizard password is (never the password itself).

## Variables

| Variable | Default | Description |
|---|---|---|
| `jenkins_version` | `""` | Pinned version (empty = latest LTS) |
| `jenkins_java_package` | `openjdk-21-jre-headless` | Java runtime |
| `jenkins_http_port` | `8080` | HTTP port |
| `jenkins_listen_address` | `0.0.0.0` | Bind address (`127.0.0.1` behind nginx) |
| `jenkins_java_opts` | `-Xmx1g ...` | JVM options |
| `jenkins_repo_key_url` | `.../jenkins.io-2026.key` | Repository signing key |
| `jenkins_wait_for_startup` | `true` | Wait for the UI |

## Example

```yaml
jenkins_listen_address: 127.0.0.1   # nginx on the same host terminates TLS
nginx_sites:
  - name: jenkins
    server_name: ci.example.com
    proxy_pass: http://127.0.0.1:8080
```

## Notes

- Minimum sensible size: 2 vCPU / 4 GiB RAM (`t3.medium`, `Standard_B2als_v2`).
- The signing key rotates every 3 years; if `apt update` reports `NO_PUBKEY`, update `jenkins_repo_key_url`.
- Configure Jenkins itself (plugins, jobs) with Configuration as Code (JCasC), not with this role.
- Tags: `jenkins`.
