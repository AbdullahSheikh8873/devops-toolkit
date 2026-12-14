# Role: docker

Installs **Docker CE** (engine, CLI, containerd, buildx and the compose plugin) from the official
Docker APT repository, with log rotation configured in `daemon.json`.

## What it does

- Removes conflicting distro packages (`docker.io`, `podman-docker`, `containerd`, `runc`, ...).
- Adds `download.docker.com` as a deb822 source with its signing key (`/etc/apt/sources.list.d/docker.sources`).
- Installs the packages (optionally pinned with `docker_version`).
- Writes `/etc/docker/daemon.json`, validated with `dockerd --validate` before Docker restarts.
- Enables the service and adds `docker_users` to the `docker` group.

## Variables

| Variable | Default | Description |
|---|---|---|
| `docker_version` | `""` | Pinned engine version (empty = latest at install time) |
| `docker_plugin_packages` | containerd.io, buildx, compose | Extra packages |
| `docker_daemon_options` | json-file, 10m x 3 | `daemon.json` content (dict) |
| `docker_users` | `[]` | Users in the `docker` group (root-equivalent) |
| `docker_remove_conflicting_packages` | `true` | Remove distro packages first |
| `docker_service_enabled` | `true` | Start on boot |

## Example

```yaml
docker_users: [deploy]
docker_daemon_options:
  log-driver: json-file
  log-opts: { max-size: 10m, max-file: "3" }
  live-restore: true      # not with Swarm mode
```

```bash
make role ROLE=docker TARGET=docker_hosts
make molecule ROLE=docker
```

## Notes

- Upgrades: the role never upgrades an installed engine; set `docker_version` or use `update-servers.yml`.
- Published container ports **bypass ufw**; see the firewall role notes.
- Do not combine with the `kubernetes` role on one host (containerd.io vs containerd).
- Tags: `docker`.
