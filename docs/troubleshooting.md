# Troubleshooting

Errors that can happen in any part of the repository. Errors of one service are in the **Common errors & fixes** table
of that folder's README.

## Terraform: all folders

| Error | Cause | Fix |
|---|---|---|
| `No value for required variable` | There is no `terraform.tfvars` | `cp terraform.tfvars.example terraform.tfvars` and edit it |
| `Unsupported Terraform Core version` | Terraform is older than 1.10 | Upgrade Terraform ([setup](getting-started.md#4-terraform)) |
| `the cached package ... does not match any of the checksums recorded in the dependency lock file` | Your platform is missing in `.terraform.lock.hcl`, or the plugin cache is damaged | Delete `~/.terraform.d/plugin-cache/*` and run `terraform init` again. On another platform, run `terraform providers lock -platform=<os_arch>` |
| `Backend initialization required` | You added or changed `backend.tf` | `terraform init -migrate-state` to move the state, or `-reconfigure` to ignore the old one |
| `Error acquiring the state lock` | Another run is active, or an earlier run crashed | Wait for the other run. If you are sure there is none: `terraform force-unlock <LOCK_ID>` |
| `Output "..." not found` when you read another folder | That folder is not applied, or it uses another backend | Apply it first, and run `terraform output` in its own directory |
| `Saved plan is stale` | The state changed after `terraform plan` | Create a new plan |
| `init` is very slow | Each folder downloads its own provider copy, or the repository is on `/mnt/c` or `/mnt/d` | Use the [plugin cache](getting-started.md#4-terraform) and clone into `~/` |

## AWS

| Error | Cause | Fix |
|---|---|---|
| `No valid credential sources found` | No profile or keys in this shell | `export AWS_PROFILE=<profile>` ([credentials](credentials-setup.md#aws)) |
| `ExpiredToken` or `The SSO session ... has expired` | The session is over | `aws sso login --profile <profile>` |
| `UnauthorizedOperation` or `AccessDenied` | The identity lacks a permission | Check who you are with `aws sts get-caller-identity`, then compare with **Prerequisites** in the README |
| `BucketAlreadyExists` | S3 names are unique worldwide | Leave the name variable `null`, so that a random suffix is added |
| `VcpuLimitExceeded`, `AddressLimitExceeded` | Account quota reached. New accounts start low | Delete unused resources, or ask for more in **Service Quotas** |
| `DependencyViolation` on destroy | Another folder still uses the VPC or security group | Destroy in the reverse of the [apply order](../terraform/aws/README.md#recommended-apply-order) |

## Azure

| Error | Cause | Fix |
|---|---|---|
| `subscription_id is a required provider property` | No subscription is set | `export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)` |
| `MissingSubscriptionRegistration` | The Resource Provider is not registered. azurerm 5.x registers only what the folder lists | Keep the default of `resource_providers_to_register`, or run `az provider register --namespace <ns>` |
| `AuthorizationFailed` on a role assignment | `Contributor` cannot assign roles | Ask for **User Access Administrator** or **Role Based Access Control Administrator** |
| `403` on Key Vault or storage data right after `apply` | New role assignments need a few minutes | Wait five minutes and apply again |
| `SkuNotAvailable` or a quota error | The VM size is not offered in the region, or the quota is 0 | Change the size or `location`, or request quota |
| A name is `already in use` after a destroy | Key Vaults and some other services are soft-deleted | Keep the random suffix, or purge the deleted resource |
| `ScopeLocked` on destroy | `enable_delete_lock = true` | Set it to `false`, apply, then destroy |

## Ansible

| Error | Cause | Fix |
|---|---|---|
| `Ansible is being run in a world writable directory ... ignoring it as an ansible.cfg source` | The repository is on `/mnt/c` or `/mnt/d` | Use `make`, or `export ANSIBLE_CONFIG="$PWD/ansible.cfg"` |
| `couldn't resolve module/action` | The collections are missing | `make install` in `ansible/` |
| `Permission denied (publickey)` | Wrong user or key, or the key is not in `users_list` | Test with `ssh <user>@<host>`. For the first run use the image's user: `ARGS="-u ubuntu"` |
| `Host key verification failed` | A new host has an IP that you used before | `ssh-keygen -R <ip>` |
| `'vault_...' is undefined` | `vault.yml` is missing, or no vault password is set | Create it from `vault.yml.example` and set `ANSIBLE_VAULT_PASSWORD_FILE` |
| Molecule: `No module named 'docker'` or `'requests'` | Molecule uses another Ansible installation | Put its environment first on the PATH ([setup](getting-started.md#12-check-the-setup)) |

More in the [Ansible README](../ansible/README.md#common-errors--fixes).

## Monitoring

| Error | Cause | Fix |
|---|---|---|
| `port is already allocated` | Another Prometheus or Grafana runs on this host | Stop it, or change the published port |
| Grafana rejects the password from `.env` | Grafana stored the password at its first start | `docker compose exec grafana grafana cli admin reset-admin-password '<new>'` |
| A target is `down` with `context deadline exceeded` | Port 9100 is blocked | Allow it from the monitoring host only (ufw, security group or NSG) |
| No alert reaches Slack or e-mail | Placeholder values in `.env` or `alertmanager.yml` | Set real values, then `docker compose up -d --force-recreate alertmanager` |
| `validate.sh` prints `SKIPPED: helm is not installed` | Helm is missing | [Install Helm](getting-started.md#8-helm). The other checks still ran |

More in the [monitoring README](../monitoring/README.md#common-errors--fixes).

## WSL and local tools

| Error | Cause | Fix |
|---|---|---|
| `checkov: command not found` in a script, although it works in the terminal | `~/.local/bin` is not on the PATH of non-interactive shells | [Link the pipx tools into `/usr/local/bin`](getting-started.md#tip-link-the-pipx-tools-into-usrlocalbin) |
| `error: externally-managed-environment` | `pip install` into the system Python | Use `pipx`, or a virtual environment |
| `Cannot connect to the Docker daemon` | Docker is not running | `sudo systemctl start docker`, or turn on systemd ([setup](getting-started.md#7-docker)) |
| `permission denied ... /var/run/docker.sock` | Your user is not in the `docker` group yet | `sudo usermod -aG docker "$USER"`, then `wsl --shutdown` in PowerShell |
| `bad interpreter: /bin/bash^M` | The script has Windows line endings | `git config --global core.autocrlf input`, then clone again |
| `RequestTimeTooSkewed` or `Signature expired` | The WSL clock is wrong after Windows was asleep | `sudo hwclock -s`, or `wsl --shutdown` |
| `API rate limit exceeded` during `tflint --init` | GitHub limits anonymous downloads | Set `GITHUB_TOKEN` and run it again |

## Reading a Terraform error

1. Start with the **first** error. The ones after it are often caused by it.
2. Look at the resource address, for example `aws_s3_bucket.this`, and open that block.
3. For more detail, run `TF_LOG=DEBUG terraform plan 2> debug.log`. The log can contain secrets: do not post it, and
   delete it afterwards.
