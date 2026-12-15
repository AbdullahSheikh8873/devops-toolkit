# Ansible

Production-grade, reusable Ansible project for **Ubuntu 22.04 / 24.04** servers: 19 self-contained
roles, one playbook per role, full-stack and cluster playbooks, static and dynamic inventories, and
Docker-based Molecule tests. Everything passes `ansible-lint` (production profile, strict) and
`ansible-playbook --syntax-check`.

```text
ansible/
├── ansible.cfg            # inventory, roles path, pipelining, YAML output, host key checking via env
├── requirements.yml       # collections (make install)
├── Makefile               # install, lint, syntax, ping, bootstrap, site, check, role, molecule
├── .ansible-lint          # production profile, strict
├── inventories/
│   ├── dev/  hosts.yml  group_vars/{all.yml, all/vault.yml.example, <group>.yml}  host_vars/
│   ├── prod/ (same layout)
│   ├── aws_ec2.yml        # dynamic: amazon.aws.aws_ec2, groups from tags Role / Environment
│   └── azure_rm.yml       # dynamic: azure.azcollection.azure_rm, groups from tags Role / Environment
├── playbooks/             # one per role + site, bootstrap, k8s-cluster, monitoring, update-servers
└── roles/<role>/          # defaults, vars, tasks, handlers, templates, files, meta, molecule/default, README.md
```

## Prerequisites

Control node (Linux, macOS or WSL Ubuntu). [Getting started](../docs/getting-started.md) has the full setup:

| Tool | Version | Install |
|---|---|---|
| ansible-core | >= 2.17 (tested 2.21) | `pipx install ansible-core` (or the full `ansible` package) |
| ansible-lint | >= 26 | `pipx install ansible-lint` |
| molecule + docker driver | >= 26 | `pipx install molecule && pipx inject molecule 'molecule-plugins[docker]' ansible-core` |
| Docker | any recent | for Molecule only |
| boto3 / azure SDK | — | only for the dynamic inventories (see below) |

Managed hosts: Ubuntu 22.04 or 24.04 with Python 3, SSH access with a key, and a sudo user
(`ubuntu` on AWS images, `azureuser` on the Azure VM folder). Every role fails clearly on anything else.

## Quick start

```bash
cd ansible
make install                                   # collections -> ~/.ansible/collections
cp inventories/dev/group_vars/all/vault.yml.example inventories/dev/group_vars/all/vault.yml
ansible-vault encrypt inventories/dev/group_vars/all/vault.yml
$EDITOR inventories/dev/hosts.yml              # your hosts and groups
$EDITOR inventories/dev/group_vars/all.yml     # firewall_ssh_allowed_cidrs, users_list (your SSH key)
export ANSIBLE_VAULT_PASSWORD_FILE=~/.vault_pass
make ping
make bootstrap ARGS="-u ubuntu"                # common + users + ssh_hardening + firewall
make site                                      # everything, by host group
```

> **WSL on a Windows drive (`/mnt/c`, `/mnt/d`)**: Ansible ignores `ansible.cfg` in a world-writable
> directory. The Makefile exports `ANSIBLE_CONFIG` for you; when calling `ansible-playbook` directly,
> run `export ANSIBLE_CONFIG="$PWD/ansible.cfg"` first.

## Inventories

### Static

`inventories/<env>/hosts.yml` lists hosts by group. Group names are the contract between inventory,
playbooks and dynamic-inventory tags:

| Group | Gets |
|---|---|
| `all` | common, users, ssh_hardening, firewall, fail2ban, timezone_ntp, node_exporter |
| `swap` | swap (never on `k8s_cluster`) |
| `web` | nginx, certbot |
| `docker_hosts` | docker |
| `jenkins` | jenkins |
| `mysql` / `postgresql` | mysql / postgresql |
| `nodejs` / `python` | nodejs / python |
| `monitoring` | prometheus, grafana |
| `k8s_control_plane` / `k8s_workers` (children of `k8s_cluster`) | kubernetes |

Variable precedence: `group_vars/all.yml` < `group_vars/<group>.yml` < `host_vars/<host>.yml` < `-e`.

### Dynamic, with the Terraform folders

Hosts built by `terraform/aws/compute/ec2` (or `asg`) and `terraform/azure/compute/virtual-machine`
(or `vmss`) can be used without typing IPs:

1. Tag the instances with the group they belong to, through the folder's `tags` variable
   (`Environment` is already set by the Terraform default tags):

   ```hcl
   tags = { Role = "web" }
   ```

2. AWS (credentials from `AWS_PROFILE` or env vars; needs boto3 next to Ansible: `pipx inject ansible-core boto3 botocore`):

   ```bash
   ansible-inventory -i inventories/aws_ec2.yml --graph
   ansible-playbook -i inventories/aws_ec2.yml playbooks/bootstrap.yml -u ubuntu
   ```

3. Azure (`az login`; needs the collection's Python requirements):

   ```bash
   pipx runpip ansible-core install -r ~/.ansible/collections/ansible_collections/azure/azcollection/requirements.txt
   ansible-inventory -i inventories/azure_rm.yml --graph
   ansible-playbook -i inventories/azure_rm.yml playbooks/bootstrap.yml -u azureuser
   ```

`Role=web` becomes group `web`, `Environment=dev` becomes group `env_dev` (use `--limit env_dev`).
Hosts are reached on their public IP when they have one, otherwise on their private IP (run from a
bastion / VPN, or through SSM / Azure Bastion). For a single host you can also go static:

```bash
terraform -chdir=../terraform/aws/compute/ec2 output -raw public_ip
terraform -chdir=../terraform/azure/compute/virtual-machine output -raw public_ip
```

## Secrets with ansible-vault

Secrets live **only** in `inventories/<env>/group_vars/all/vault.yml`, encrypted with ansible-vault and
gitignored; only `vault.yml.example` is committed. Plain variables reference them by the `vault_` prefix:

```yaml
# group_vars/mysql.yml
mysql_users:
  - name: app
    password: "{{ vault_mysql_app_password }}"
```

```bash
cp inventories/prod/group_vars/all/vault.yml.example inventories/prod/group_vars/all/vault.yml
ansible-vault encrypt inventories/prod/group_vars/all/vault.yml      # or: ansible-vault create
ansible-vault edit    inventories/prod/group_vars/all/vault.yml
export ANSIBLE_VAULT_PASSWORD_FILE=~/.vault_pass                     # chmod 600, never committed
# separate passwords per environment:
ansible-playbook -i inventories/prod/hosts.yml playbooks/site.yml --vault-id prod@~/.vault_pass_prod
```

Tasks that handle secrets run with `no_log: true`.

## Running one role

```bash
make role ROLE=docker                          # playbooks/docker.yml on its default group
make role ROLE=docker TARGET=app-01            # any host or group
ansible-playbook playbooks/nginx.yml -e target=web --check --diff
ansible-playbook playbooks/site.yml --tags nginx,certbot --limit web-01
```

Every role is tagged with its own name in every playbook.

## Playbooks

| Playbook | What it does |
|---|---|
| `bootstrap.yml` | common + users + ssh_hardening + firewall: first run on new servers |
| `site.yml` | Full stack by host group (imports bootstrap, k8s-cluster and monitoring) |
| `k8s-cluster.yml` | kubeadm init on the first `k8s_control_plane` host, join token handed to the workers, wait for Ready |
| `monitoring.yml` | node_exporter on all hosts, Prometheus + Grafana on `monitoring` |
| `update-servers.yml` | Rolling `apt dist-upgrade`, `serial: 1`, stop on first failure, reboot only if required |
| `<role>.yml` | One role on its default group (`-e target=` to override) |

## Roles

| Role | What it does | Key variables |
|---|---|---|
| [common](roles/common/) | Base packages, unattended security upgrades, journald limits, sysctl | `common_packages`, `common_unattended_upgrades_automatic_reboot`, `common_sysctl_settings` |
| [users](roles/users/) | Users, groups, SSH keys, sudo drop-ins | `users_list`, `users_sudo_nopasswd`, `users_exclusive_ssh_keys` |
| [ssh_hardening](roles/ssh_hardening/) | Key-only, no root, modern crypto, validated sshd drop-in | `ssh_hardening_port`, `ssh_hardening_permit_root_login`, `ssh_hardening_allow_groups` |
| [firewall](roles/firewall/) | ufw: default deny, SSH only from trusted CIDRs | `firewall_ssh_allowed_cidrs` (required), `firewall_rules` |
| [fail2ban](roles/fail2ban/) | sshd jail on the journal, extra jails | `fail2ban_bantime`, `fail2ban_maxretry`, `fail2ban_jails` |
| [docker](roles/docker/) | Docker CE + buildx + compose from download.docker.com | `docker_version`, `docker_users`, `docker_daemon_options` |
| [nginx](roles/nginx/) | Hardened nginx, static / proxy / HTTPS vhosts | `nginx_sites`, `nginx_client_max_body_size` |
| [certbot](roles/certbot/) | Let's Encrypt certificates, renewal timer + reload hook | `certbot_email`, `certbot_certificates`, `certbot_authenticator` |
| [jenkins](roles/jenkins/) | Jenkins LTS on Java 21 | `jenkins_http_port`, `jenkins_listen_address`, `jenkins_java_opts` |
| [kubernetes](roles/kubernetes/) | kubeadm on containerd: control plane (init + CNI) or worker (join) | `kubernetes_version`, `kubernetes_node_role`, `kubernetes_pod_network_cidr` |
| [mysql](roles/mysql/) | MySQL 8.0, tuning drop-in, databases and users | `mysql_databases`, `mysql_users`, `mysql_innodb_buffer_pool_size` |
| [postgresql](roles/postgresql/) | PostgreSQL (Ubuntu or PGDG), pg_hba, roles, databases | `postgresql_version`, `postgresql_users`, `postgresql_databases`, `postgresql_hba_entries` |
| [node_exporter](roles/node_exporter/) | Checksum-verified release, hardened systemd unit | `node_exporter_version`, `node_exporter_enabled_collectors` |
| [prometheus](roles/prometheus/) | Prometheus LTS, inventory-driven targets, alert rules, promtool-validated | `prometheus_version`, `prometheus_node_exporter_group`, `prometheus_alert_rules` |
| [grafana](roles/grafana/) | Grafana OSS, hardened ini, provisioned data sources | `grafana_admin_password` (required), `grafana_datasources`, `grafana_plugins` |
| [nodejs](roles/nodejs/) | Node.js LTS from NodeSource, global npm packages | `nodejs_major_version`, `nodejs_npm_global_packages` |
| [python](roles/python/) | Python toolchain, deadsnakes interpreters, virtualenvs | `python_deadsnakes_versions`, `python_virtualenvs` |
| [swap](roles/swap/) | Swap file (resized on change), swappiness | `swap_file_size_mb`, `swap_swappiness`, `swap_enabled` |
| [timezone_ntp](roles/timezone_ntp/) | Time zone + chrony / systemd-timesyncd | `timezone_ntp_timezone`, `timezone_ntp_service`, `timezone_ntp_servers` |

Every variable is documented in the role's `defaults/main.yml`; each role has its own README.

## Testing

```bash
make lint                     # ansible-lint (production profile, strict) + syntax-check of every playbook
make molecule ROLE=nginx      # create -> check mode -> converge -> idempotence -> verify -> destroy
```

Molecule runs every role on Ubuntu 22.04 and 24.04 containers with systemd as PID 1 (built from the
official `ubuntu` images, see `molecule/default/Dockerfile.j2`). Kernel-level work (sysctl, swap,
kernel modules, time daemons) is configured but not applied inside containers; `kubeadm init/join`
needs VMs, so the kubernetes scenario covers node preparation only. CI (`.github/workflows/ansible-ci.yml`)
runs the lint and syntax checks on every change under `ansible/`, plus Molecule for every role.

## Security notes

- SSH: key-only, no root login, modern algorithms; SSH sources are always an explicit CIDR list.
- Firewall default-deny; Docker-published ports bypass ufw (bind them to 127.0.0.1 behind nginx).
- Secrets only in ansible-vault; `no_log` on every task that handles them; no default passwords anywhere.
- Third-party APT repositories use deb822 sources with their own signing key (no `apt-key`);
  downloaded binaries are verified against the release checksums.
- `host_key_checking` stays on; for freshly created lab hosts use `export ANSIBLE_HOST_KEY_CHECKING=False` once.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| `[WARNING]: Ansible is being run in a world writable directory ... ignoring it as an ansible.cfg source` | Repo on `/mnt/c` or `/mnt/d` in WSL | Use `make ...` or `export ANSIBLE_CONFIG="$PWD/ansible.cfg"` |
| `couldn't resolve module/action 'community.general.ufw'` | Collections not installed for this Python | `make install` (`make install FORCE=1` if the full `ansible` package already bundles them in another venv) |
| `The ... role supports Ubuntu 22.04 (jammy) and 24.04 (noble) only` | Unsupported OS | Use an Ubuntu 22.04/24.04 image |
| `firewall_ssh_allowed_cidrs is empty` | Safety check before enabling ufw | Set your public IP / VPN CIDR in `group_vars/all.yml` |
| `Permission denied (publickey)` after bootstrap | Password login disabled, key not in `users_list` | Add your public key to `users_list[].ssh_keys`, rerun `users` with the cloud default user |
| `'vault_...' is undefined` | Vault file missing or not decrypted | Create `group_vars/all/vault.yml`, set `ANSIBLE_VAULT_PASSWORD_FILE` |
| `Failed to set permissions on the temporary files Ansible needs to create when becoming an unprivileged user` | Becoming `postgres` without ACL support | The postgresql role installs `acl`; keep `pipelining = True` |
| `NO_PUBKEY` on `apt update` for Jenkins | Jenkins rotated its repository key | Update `jenkins_repo_key_url` |
| kubeadm workers fail to join | Join command expired (24 h) or ports blocked | Rerun `k8s-cluster.yml`; open 6443/10250 and the CNI ports between nodes |
