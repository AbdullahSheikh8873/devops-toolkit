# Getting started: WSL Ubuntu setup

How to install every tool this repository uses on **Ubuntu 24.04 in WSL 2**. The same commands work on a normal Ubuntu
24.04 machine; skip step 1 there.

You do not need everything. Install what matches your work:

| You want to | You need |
|---|---|
| Apply a Terraform folder | Terraform, plus the AWS CLI or the Azure CLI |
| Run the Ansible playbooks | Ansible |
| Run the monitoring stack | Docker |
| Install the Kubernetes charts | Helm and kubectl |
| Change code in this repository | All of the above, plus tflint, Checkov, ansible-lint, Molecule and pre-commit |

Tested versions: Terraform 1.17.1, tflint 0.66.0, Checkov 3.4.14, ansible-core 2.21.7, ansible-lint 26.11.1,
Molecule 26.12.0, Docker 29.1.3 with Compose 2.40.3, AWS CLI 2.36.6, Azure CLI 2.94.1, pre-commit 4.7.0. CI uses
Helm 4.3.3.

## 1. Install WSL Ubuntu

In PowerShell **as Administrator**, then restart Windows if asked:

```powershell
wsl --install -d Ubuntu-24.04
```

Open **Ubuntu** from the Start menu and choose a Linux user name and password. Everything below runs in that terminal.

## 2. Base packages

```bash
sudo apt update
sudo apt install -y git curl wget unzip gnupg jq make lsb-release python3-venv python3-yaml pipx yamllint shellcheck
pipx ensurepath      # puts ~/.local/bin on your PATH; open a new terminal afterwards
```

`python3-yaml`, `yamllint` and `shellcheck` are used by [monitoring/validate.sh](../monitoring/validate.sh) and CI.

## 3. Clone the repository

Clone into the Linux file system (`~/`), not into `/mnt/c` or `/mnt/d`. It is much faster, and file permissions work.

```bash
git config --global core.autocrlf input      # keep LF line endings
cd ~
git clone https://github.com/AbdullahSheikh8873/devops-toolkit.git
cd devops-toolkit
```

## 4. Terraform

```bash
wget -O- https://apt.releases.hashicorp.com/gpg | sudo gpg --dearmor -o /usr/share/keyrings/hashicorp-archive-keyring.gpg
echo "deb [signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com $(lsb_release -cs) main" \
  | sudo tee /etc/apt/sources.list.d/hashicorp.list
sudo apt update && sudo apt install -y terraform
```

Share one provider cache between all folders. Without it, every folder downloads its own copy of the AWS or Azure
provider, which is several hundred megabytes each time:

```bash
mkdir -p ~/.terraform.d/plugin-cache
echo 'plugin_cache_dir = "$HOME/.terraform.d/plugin-cache"' >> ~/.terraformrc
```

## 5. tflint

```bash
cd /tmp
ARCH=$(dpkg --print-architecture)      # amd64 or arm64
curl -fsSLO "https://github.com/terraform-linters/tflint/releases/download/v0.66.0/tflint_linux_${ARCH}.zip"
curl -fsSL https://github.com/terraform-linters/tflint/releases/download/v0.66.0/checksums.txt | sha256sum -c --ignore-missing
sudo unzip -o "tflint_linux_${ARCH}.zip" -d /usr/local/bin
cd ~/devops-toolkit && tflint --init   # downloads the aws and azurerm rulesets from .tflint.hcl
```

## 6. Python tools with pipx

Ubuntu 24.04 blocks `pip install` into the system Python. pipx gives each tool its own virtual environment instead.

```bash
pipx install checkov
pipx install ansible-core
pipx install ansible-lint
pipx install molecule
pipx inject molecule 'molecule-plugins[docker]' ansible-core
pipx install pre-commit
```

Then install the Ansible collections. They go to `~/.ansible/collections`, where `ansible`, `ansible-lint` and
`molecule` all find them:

```bash
make -C ~/devops-toolkit/ansible install
```

Only for the dynamic inventories, add the cloud SDKs to the Ansible environment:

```bash
pipx inject ansible-core boto3 botocore                                                                                    # aws_ec2.yml
pipx runpip ansible-core install -r ~/.ansible/collections/ansible_collections/azure/azcollection/requirements.txt       # azure_rm.yml
```

If you installed the full `ansible` package instead of `ansible-core`, use
`pipx install --include-deps ansible` and replace `ansible-core` with `ansible` in the last two commands.

### Tip: link the pipx tools into `/usr/local/bin`

pipx puts commands in `~/.local/bin`. That folder is only on the PATH of login and interactive shells, because
`~/.profile` and `~/.bashrc` add it. Scripts started in other ways do not see it, for example:

- `wsl -d Ubuntu -- bash script.sh` from Windows,
- git hooks started by a Windows editor or GUI,
- cron jobs and systemd units.

They fail with `checkov: command not found` although the tool works in your terminal. `/usr/local/bin` is on every PATH,
so link the tools there once:

```bash
for tool in checkov pre-commit molecule ansible-lint \
            ansible ansible-config ansible-doc ansible-galaxy ansible-inventory ansible-playbook ansible-vault; do
  sudo ln -sf "$HOME/.local/bin/$tool" "/usr/local/bin/$tool"
done
```

The links keep working after `pipx upgrade`.

## 7. Docker

Molecule and the monitoring stack need it. The Ubuntu packages are enough:

```bash
sudo apt install -y docker.io docker-compose-v2
sudo usermod -aG docker "$USER"
```

Close the terminal, run `wsl --shutdown` in PowerShell and open Ubuntu again, so that the group change takes effect.
Then test it:

```bash
docker run --rm hello-world
docker compose version
```

If you get `Cannot connect to the Docker daemon`, systemd is probably off. Add this to `/etc/wsl.conf` and run
`wsl --shutdown` again:

```ini
[boot]
systemd=true
```

Alternatives: [Docker Engine from Docker's own repository](https://docs.docker.com/engine/install/ubuntu/), or
[Docker Desktop with WSL integration](https://docs.docker.com/desktop/features/wsl/). Use only one of the three.

> Members of the `docker` group have root rights on the machine. That is fine on your own laptop, not on a shared server.

## 8. Helm

Needed for [monitoring/kubernetes](../monitoring/kubernetes/) and for the chart checks in `validate.sh`:

```bash
cd /tmp
ARCH=$(dpkg --print-architecture)
curl -fsSLO "https://get.helm.sh/helm-v4.3.3-linux-${ARCH}.tar.gz"
curl -fsSL "https://get.helm.sh/helm-v4.3.3-linux-${ARCH}.tar.gz.sha256sum" | sha256sum -c
tar xzf "helm-v4.3.3-linux-${ARCH}.tar.gz"
sudo install -m 0755 "linux-${ARCH}/helm" /usr/local/bin/helm
```

To install the charts on a cluster you also need [kubectl](https://kubernetes.io/docs/tasks/tools/).

## 9. AWS CLI

```bash
cd /tmp
curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-$(uname -m).zip" -o awscliv2.zip
unzip -q awscliv2.zip
sudo ./aws/install --update
```

## 10. Azure CLI

```bash
curl -sL https://aka.ms/InstallAzureCLIDeb | sudo bash
```

This runs Microsoft's install script as root. The
[manual steps](https://learn.microsoft.com/cli/azure/install-azure-cli-linux) do the same without a script.

## 11. pre-commit hooks

Only if you want to change code. The hooks run formatting, validation, linting and the security scan before each commit:

```bash
cd ~/devops-toolkit
pre-commit install
pre-commit run --all-files      # the first run is slow: it installs the hook environments
```

The `terraform_docs` hook also needs [terraform-docs](https://github.com/terraform-docs/terraform-docs) on the PATH.
Without it, skip that hook and generate the README tables with the script in this repository:

```bash
SKIP=terraform_docs pre-commit run --all-files
python3 scripts/tfdocs.py terraform/aws/storage/s3
```

## 12. Check the setup

```bash
for tool in terraform tflint checkov ansible ansible-lint molecule docker helm aws az pre-commit; do
  printf '%-13s %s\n' "$tool" "$(command -v "$tool" || echo MISSING)"
done
```

Then try the tools on this repository. None of these commands needs a cloud account:

```bash
cd ~/devops-toolkit/terraform/aws/storage/s3
terraform init -backend=false && terraform validate
tflint --config ~/devops-toolkit/.tflint.hcl
checkov -d . --framework terraform --quiet --compact

make -C ~/devops-toolkit/ansible lint
~/devops-toolkit/monitoring/validate.sh
```

To run a Molecule test, put Molecule's own environment first on the PATH. Otherwise it can pick up the other Ansible
installation, which has no Docker libraries:

```bash
cd ~/devops-toolkit/ansible
PATH="$(pipx environment --value PIPX_LOCAL_VENVS)/molecule/bin:$PATH" make molecule ROLE=nginx
```

## Next steps

1. [Set up AWS or Azure credentials](credentials-setup.md).
2. Run your first folder with the [quick start](../README.md#quick-start).
3. If something fails, look in [troubleshooting](troubleshooting.md).
