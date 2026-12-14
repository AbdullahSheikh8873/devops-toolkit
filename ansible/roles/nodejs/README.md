# Role: nodejs

Installs **Node.js** from NodeSource for a pinned major version (default 24, the Active LTS)
and optional global npm packages.

## What it does

- Adds the NodeSource repository (deb822 + signing key) for `node_<major>.x` and pins it above Ubuntu's `nodejs`.
- Installs `nodejs=<major>.*`: changing `nodejs_major_version` switches versions, patch updates come from apt.
- Installs `nodejs_npm_global_packages` (npm ships with the NodeSource package).

## Variables

| Variable | Default | Description |
|---|---|---|
| `nodejs_major_version` | `"24"` | Major version |
| `nodejs_npm_global_packages` | `[]` | Items: `name`, `version` |
| `nodejs_repo_url_base` / `nodejs_repo_key_url` | NodeSource | Repository / key |

## Example

```yaml
nodejs_major_version: "22"
nodejs_npm_global_packages:
  - name: pm2
  - name: typescript
    version: "5.9.3"
```

## Notes

- Run apps as an unprivileged user (role `users`) under systemd or pm2, behind nginx.
- Tags: `nodejs`.
