# Role: python

Installs the **Python 3** toolchain (pip, venv, pipx, build tools), optional extra interpreters
from the deadsnakes PPA, and managed virtual environments.

## What it does

- Installs `python_packages` (system Python: 3.10 on 22.04, 3.12 on 24.04).
- With `python_deadsnakes_versions`, adds `ppa:deadsnakes/ppa` as a deb822 source with its own signing key, and
  installs `pythonX.Y`, `-venv`, `-dev`. A source list from an earlier version of this role is replaced.
- Creates `python_virtualenvs` (owned by the given user) and installs their packages with pip.
  System-wide `pip install` is not offered: Ubuntu marks the system Python as externally managed (PEP 668).

## Variables

| Variable | Default | Description |
|---|---|---|
| `python_packages` | python3, pip, venv, dev, pipx, build-essential | System packages |
| `python_deadsnakes_versions` | `[]` | Extra interpreters, e.g. `["3.13"]` |
| `python_virtualenvs` | `[]` | Items: `path`, `packages`, `python`, `owner` |

## Example

```yaml
python_deadsnakes_versions: ["3.13"]
python_virtualenvs:
  - path: /opt/app/venv
    python: python3.13
    owner: deploy
    packages: [gunicorn==23.0.0]
```

## Notes

- Pin package versions in `packages` for reproducible venvs; the role only ensures they are present.
- `files/deadsnakes.asc` is the PPA's public signing key, fingerprint `F23C5A6CF475977595C89F51BA6932366A755776` (shown on
  its [Launchpad page](https://launchpad.net/~deadsnakes/+archive/ubuntu/ppa)). Replace the file if the PPA changes its key.
- Tags: `python`.
