# Role: kubernetes

Builds **kubeadm** Kubernetes nodes on **containerd**: one role, two modes —
`control_plane` (kubeadm init + CNI) and `worker` (kubeadm join). Use it through
`playbooks/k8s-cluster.yml`, which passes the join command from the control plane to the workers.

## What it does

- Every node: loads `overlay` / `br_netfilter`, sets the bridge / forwarding sysctls, turns swap off
  (now and in `/etc/fstab`), installs containerd with the **systemd cgroup driver**, adds the
  `pkgs.k8s.io` repository for `kubernetes_version`, installs and **holds** kubelet / kubeadm / kubectl.
- Control plane: renders `kubeadm-config.yaml` (v1beta4), runs `kubeadm init` once, installs
  kubeconfigs, applies the CNI manifest (flannel by default) and publishes a join command.
- Worker: runs the join command once (`creates: /etc/kubernetes/kubelet.conf`).

## Variables

| Variable | Default | Description |
|---|---|---|
| `kubernetes_version` | `"1.36"` | Minor version (repository) |
| `kubernetes_package_version` | `""` | Exact package version |
| `kubernetes_node_role` | `worker` | `control_plane` / `worker` |
| `kubernetes_prepare_only` | `false` | Prepare without init / join |
| `kubernetes_pod_network_cidr` | `10.244.0.0/16` | Must match the CNI |
| `kubernetes_service_cidr` | `10.96.0.0/12` | Service range |
| `kubernetes_control_plane_endpoint` | `""` | `host:port` for HA |
| `kubernetes_cni_manifest_url` | flannel latest | CNI manifest (pin it) |
| `kubernetes_kubectl_users` | `[]` | Users that get a kubeconfig |
| `kubernetes_join_command` | `""` | Set by `k8s-cluster.yml` (secret) |

## Example

```bash
# inventory groups: k8s_control_plane (1 host), k8s_workers
ansible-playbook playbooks/k8s-cluster.yml
ssh <control-plane> sudo kubectl get nodes
```

## Notes

- Nodes need 2 vCPU / 2 GiB RAM minimum and unique hostnames / MAC addresses.
- Open the kubeadm ports between nodes (6443, 10250, 2379-2380, CNI: flannel VXLAN 8472/udp) or keep ufw off.
- Do not apply the `swap` or `docker` roles to Kubernetes nodes.
- Upgrades: follow `kubeadm upgrade` (bump `kubernetes_version`, unhold, upgrade node by node).
- The molecule test (container) covers node preparation only; init / join need VMs.
- Tags: `kubernetes`.
