# Changelog

All notable changes to this repository. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added

- **Standards:** conventions, pre-commit hooks, shared tflint and terraform-docs configuration, and `scripts/tfdocs.py`
  to generate the README tables.
- **Terraform for AWS:** 37 folders covering remote state, foundation, compute, networking, storage, database, messaging,
  security, monitoring, CI/CD and AI.
- **Terraform for Azure:** 26 folders covering remote state, foundation, compute, networking, storage, database, security,
  messaging, monitoring and CI/CD, on azurerm 5.x.
- **Ansible:** 19 roles with Molecule tests and 24 playbooks for Ubuntu 22.04 and 24.04, with static and dynamic
  inventories.
- **Monitoring:** Docker Compose stack with Prometheus, Alertmanager, Grafana, Loki, Alloy and exporters, and Helm values
  for the same tools on Kubernetes.
- **CI:** Terraform, Ansible and Monitoring workflows. They validate only and never deploy.
- **Docs:** portfolio README, WSL setup, credentials setup, troubleshooting, and the MIT licence.

### Changed

- Provider lock files are committed for `linux_amd64`, `darwin_arm64` and `windows_amd64`.
- The Ansible `python` role adds the deadsnakes PPA with `deb822_repository`, because ansible-core 2.25 removes
  `apt_repository`. Existing hosts are migrated.
- `compute/ecs` on AWS can use the `CODE_DEPLOY` deployment controller for blue/green releases.

### Fixed

- Azure virtual machines default to B-series v2 sizes, because v1 sizes are being retired.
- The Alloy Helm values render valid RBAC rules.

### Removed

- Checkov skips that suppressed no finding: 44 in the AWS folders and 10 in the Azure folders.
