# Role: firewall

Host firewall with **ufw**: default-deny inbound, SSH only from trusted CIDRs, plus your own port rules.

## What it does

- Fails early when `firewall_ssh_allowed_cidrs` is empty (same rule as the Terraform folders:
  SSH sources are always explicit), so enabling ufw cannot lock you out.
- Sets default policies (deny in / allow out / deny routed), adds SSH and extra rules, sets logging, enables ufw.

## Variables

| Variable | Default | Description |
|---|---|---|
| `firewall_enabled` | `true` | Enable ufw |
| `firewall_ssh_allowed_cidrs` | `[]` (**required**) | CIDRs allowed to SSH |
| `firewall_ssh_port` | `22` | SSH port |
| `firewall_ssh_rule` | `allow` | `allow` or `limit` (rate limiting) |
| `firewall_rules` | `[]` | Items: `port`, `proto`, `from`, `rule`, `comment` |
| `firewall_default_incoming` / `_outgoing` / `_routed` | deny / allow / deny | Default policies |
| `firewall_logging` | `low` | ufw log level |

## Example

```yaml
firewall_ssh_allowed_cidrs: ["203.0.113.7/32"]
firewall_rules:
  - { port: "443", proto: tcp, comment: HTTPS }
  - { port: "9100", from: 10.0.0.0/16, comment: node_exporter from Prometheus }
```

## Notes

- Removing an item from the lists does not delete its ufw rule; delete it with `ufw delete` (or add it with `rule: deny`).
- **Docker bypasses ufw** for published container ports (it writes its own iptables rules). Bind containers to
  `127.0.0.1` behind nginx, or filter in the `DOCKER-USER` chain.
- **Kubernetes nodes**: open the kubeadm ports (6443, 10250, CNI ports) or leave ufw off there.
- Tags: `firewall`.
