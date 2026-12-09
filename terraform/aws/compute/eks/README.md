# AWS — EKS cluster (`compute/eks`)

> **Cost warning:** an EKS control plane costs **~$73/month** whether or not anything runs on it, plus the nodes (one `t3.medium` ≈ $30/month) and a NAT Gateway for the private subnets (~$33/month). Destroy the cluster when you are done practicing.

An EKS cluster with a managed node group, access entries instead of the `aws-auth` ConfigMap, the core add-ons as EKS managed add-ons, EKS Pod Identity plus an IRSA OIDC provider, KMS envelope encryption of Kubernetes secrets and control plane logging.

## What this creates

- **EKS cluster** `<project>-<env>-eks` (Kubernetes `1.35` by default, `STANDARD` support so it never silently moves to 6x-priced extended support), private + public API endpoint (public side limited to `endpoint_public_access_cidrs`), `authentication_mode = "API"`.
- **KMS key** (rotation on, alias `alias/<project>-<env>-eks`) encrypting Kubernetes secrets, or your own `kms_key_arn`.
- **Control plane logs** (`audit`, `authenticator` by default) to `/aws/eks/<cluster>/cluster` with 14-day retention.
- **Managed node group** `<project>-<env>-eks-default`: `t3.medium`, Amazon Linux 2023, ON_DEMAND (or SPOT), min/desired/max `1/1/3`, through a launch template with an encrypted gp3 root volume and IMDSv2 required.
- **Managed add-ons**: `vpc-cni`, `kube-proxy`, `eks-pod-identity-agent` (before the nodes), `coredns` and `aws-ebs-csi-driver` (after the nodes). `bootstrap_self_managed_addons = false`, so EKS does not install unmanaged copies.
- **EKS Pod Identity** association giving the EBS CSI controller its own IAM role (`AmazonEBSCSIDriverPolicy`).
- **IAM OIDC provider** for IRSA (`enable_irsa`), for tools that do not support Pod Identity yet.
- **Access entries** from `access_entries` (cluster-wide or namespace-scoped EKS access policies); the identity running Terraform gets cluster-admin via `bootstrap_cluster_creator_admin_permissions`.
- **IAM roles**: cluster (plus KMS use), nodes (worker, CNI, ECR pull-only, SSM), EBS CSI.

## Architecture

```mermaid
flowchart LR
  you((kubectl<br/>allowed CIDRs)) -->|public endpoint| cp
  subgraph aws[EKS managed]
    cp[Control plane<br/>secrets encrypted with KMS]
  end
  subgraph vpc[VPC private subnets]
    ng[Managed node group<br/>t3.medium AL2023]
    addons[vpc-cni, kube-proxy, coredns,<br/>pod-identity-agent, ebs-csi]
  end
  cp <--> ng
  ng --- addons
  addons -->|Pod Identity| iam[IAM role<br/>EBS CSI]
  cp -->|audit, authenticator| cw[CloudWatch Logs]
  ng -->|NAT| inet((Internet / ECR))
```

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, [kubectl](https://kubernetes.io/docs/tasks/tools/) within one minor version of the cluster.
- Credentials with EKS, EC2, IAM, KMS and CloudWatch Logs permissions.
- Apply first: `terraform/aws/foundation/vpc` with **`enable_nat_gateway = true`** (nodes pull images and join the cluster through it), at least 2 AZs.
- Your public IP for `endpoint_public_access_cidrs`: `curl -s https://checkip.amazonaws.com`.
- The newest Kubernetes version in standard support: `aws eks describe-cluster-versions --query 'clusterVersions[].clusterVersion'`.

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `endpoint_public_access_cidrs` | CIDRs allowed to reach the public API endpoint, e.g. your IP as ["203.0.113.10/32"]. Required; 0.0.0.0/0 is rejected. | `list(string)` | n/a | yes |
| `owner` | Team or person responsible for these resources (used in tags). | `string` | n/a | yes |
| `project` | Short project name, used as the prefix of every resource name. | `string` | n/a | yes |
| `subnet_ids` | Private subnets in at least two AZs for the control plane ENIs and the nodes. From foundation/vpc: terraform output -json private_subnet_ids | `list(string)` | n/a | yes |
| `access_entries` | Extra IAM principals (roles/users) with cluster access. policy is an EKS access policy name (AmazonEKSClusterAdminPolicy, AmazonEKSAdminPolicy, AmazonEKSEditPolicy, AmazonEKSViewPolicy); namespaces empty = cluster-wide. | `map(object({ principal_arn = string policy = optional(string, "AmazonEKSClusterAdminPolicy") namespaces = optional(list(string), []) }))` | `{}` | no |
| `additional_security_group_ids` | Extra security groups for the control plane ENIs. EKS always creates and uses its own cluster security group. | `list(string)` | `[]` | no |
| `addon_versions` | Pin add-on versions, e.g. { coredns = "v1.12.4-eksbuild.1" }. Add-ons not listed get the EKS default for the Kubernetes version. | `map(string)` | `{}` | no |
| `bootstrap_cluster_creator_admin_permissions` | Give the identity that runs terraform apply cluster-admin access. Changing it later replaces the cluster. | `bool` | `true` | no |
| `cluster_log_types` | Control plane log types sent to CloudWatch Logs. All five: api, audit, authenticator, controllerManager, scheduler (api and audit are the noisiest and costliest). | `list(string)` | `["audit", "authenticator"]` | no |
| `deletion_protection` | Block cluster deletion. Off for easy cleanup; turn on for production. | `bool` | `false` | no |
| `enable_irsa` | Create the IAM OIDC provider for IAM Roles for Service Accounts (IRSA), for tools that do not support EKS Pod Identity yet. Free. | `bool` | `true` | no |
| `endpoint_public_access` | Expose the Kubernetes API endpoint publicly (restricted to endpoint_public_access_cidrs). False = reachable only from inside the VPC. | `bool` | `true` | no |
| `environment` | Deployment environment. | `string` | `"dev"` | no |
| `kms_deletion_window_in_days` | Waiting period before the created KMS key is deleted after destroy. | `number` | `7` | no |
| `kms_key_arn` | Existing KMS key ARN for Kubernetes secrets encryption. Null = create a dedicated key with rotation. The cluster role is granted use of it. | `string` | `null` | no |
| `kubernetes_version` | Kubernetes version. Use the newest one in standard support: aws eks describe-cluster-versions --query 'clusterVersions[].clusterVersion'. Upgrade one minor version at a time. | `string` | `"1.35"` | no |
| `log_retention_days` | CloudWatch Logs retention for control plane logs, in days. | `number` | `14` | no |
| `node_ami_type` | EKS-optimized AMI type. Use AL2023_ARM_64_STANDARD or BOTTLEROCKET_ARM_64 with Graviton instance types (t4g, m7g). | `string` | `"AL2023_x86_64_STANDARD"` | no |
| `node_capacity_type` | ON_DEMAND or SPOT (up to ~70% cheaper, nodes can be reclaimed). | `string` | `"ON_DEMAND"` | no |
| `node_desired_size` | Initial number of nodes. Only used at creation: later changes from a cluster autoscaler or Karpenter are kept. | `number` | `1` | no |
| `node_disk_size` | Root volume size of each node in GiB (gp3, encrypted). | `number` | `20` | no |
| `node_instance_types` | Instance types of the managed node group (several types help Spot availability). t3.medium is the smallest practical size (17 pods per node). | `list(string)` | `["t3.medium"]` | no |
| `node_labels` | Kubernetes labels for the nodes. | `map(string)` | `{}` | no |
| `node_max_size` | Maximum number of nodes. | `number` | `3` | no |
| `node_metadata_hop_limit` | IMDSv2 hop limit on the nodes. 2 lets pods reach IMDS (the EKS default); 1 blocks it, which is safer once every workload uses Pod Identity / IRSA. | `number` | `2` | no |
| `node_min_size` | Minimum number of nodes. | `number` | `1` | no |
| `region` | AWS region to deploy the EKS cluster into. | `string` | `"us-east-1"` | no |
| `support_type` | STANDARD: the cluster is upgraded automatically when standard support ends. EXTENDED: stays on the old version but the control plane costs 6x more ($0.60/hour). | `string` | `"STANDARD"` | no |
| `tags` | Extra tags merged into the default tags. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `cluster_arn` | EKS cluster ARN. |
| `cluster_certificate_authority_data` | Base64 CA certificate of the API server (for kubeconfig / the kubernetes and helm providers). |
| `cluster_endpoint` | Kubernetes API server endpoint. |
| `cluster_name` | EKS cluster name. |
| `cluster_security_group_id` | Security group EKS created for the control plane and nodes. Allow it on RDS/ElastiCache security groups to let pods connect. |
| `cluster_version` | Kubernetes version of the control plane. |
| `ebs_csi_role_arn` | IAM role of the EBS CSI driver (EKS Pod Identity). |
| `kms_key_arn` | KMS key encrypting Kubernetes secrets. |
| `node_group_name` | Managed node group name. |
| `node_role_arn` | IAM role of the nodes. |
| `oidc_issuer_url` | OIDC issuer URL of the cluster. |
| `oidc_provider_arn` | IAM OIDC provider ARN for IRSA role trust policies (null when enable_irsa = false). |
| `update_kubeconfig_command` | Command that adds the cluster to ~/.kube/config. |
<!-- END_TF_DOCS -->

## Usage

```bash
cd terraform/aws/compute/eks
cp terraform.tfvars.example terraform.tfvars   # set project, owner, subnet_ids, endpoint_public_access_cidrs
cp backend.tf.example backend.tf                # optional: remote state
terraform init
terraform plan -out tfplan
terraform apply tfplan                          # ~15 minutes
```

Get the inputs from the vpc folder:

```bash
cd ../../foundation/vpc && terraform output -json private_subnet_ids
```

Connect with kubectl:

```bash
aws eks update-kubeconfig --region us-east-1 --name acme-dev-eks   # or: $(terraform output -raw update_kubeconfig_command)
kubectl get nodes -o wide
kubectl get pods -A
```

The EBS CSI driver does not create a default StorageClass. Add an encrypted gp3 one:

```bash
kubectl apply -f - <<'EOF'
apiVersion: storage.k8s.io/v1
kind: StorageClass
metadata:
  name: gp3
  annotations:
    storageclass.kubernetes.io/is-default-class: "true"
provisioner: ebs.csi.aws.com
volumeBindingMode: WaitForFirstConsumer
allowVolumeExpansion: true
parameters:
  type: gp3
  encrypted: "true"
EOF
```

Give an application pod AWS permissions with Pod Identity (no OIDC trust policy needed): create a role trusted by `pods.eks.amazonaws.com` (like `aws_iam_role.ebs_csi` in `iam.tf`) and an `aws_eks_pod_identity_association` for its namespace and service account.

Upgrade: raise `kubernetes_version` by one minor version and apply (control plane, then nodes); then update `addon_versions` or leave them on the EKS default.

## Estimated monthly cost

| Item | Default | Approx. USD / month |
|---|---|---|
| EKS control plane, standard support | on | **$73.00** |
| EKS control plane, extended support (`support_type = "EXTENDED"`) | off | $438.00 |
| 1 x `t3.medium` node On-Demand | on | $30.37 per node |
| `t3.medium` on Spot (`node_capacity_type = "SPOT"`) | off | ~$9-12 per node |
| Node gp3 root volume, 20 GiB | on | $1.60 per node |
| KMS key + requests | on | ~$1.00 |
| Control plane logs (audit, authenticator) | on | $0.50 per GB ingested, usually a few $ for a lab |
| Scale-out to `node_max_size = 3` | on demand | +$64 |
| **Total (defaults)** | | **≈ $106** |

Add ~$33/month for the NAT Gateway in `foundation/vpc`, and any load balancers or EBS volumes Kubernetes creates. Prices are estimates for us-east-1. Check the [AWS Pricing Calculator](https://calculator.aws/) for your usage.

## Destroy

```bash
terraform destroy   # ~10-15 minutes
```

- **First delete what Kubernetes created outside Terraform**: `LoadBalancer` Services (ELBs/NLBs), Ingresses (ALBs) and PersistentVolumeClaims (EBS volumes). Otherwise they keep billing, and their ENIs and security groups block the VPC destroy.

  ```bash
  kubectl delete svc --all-namespaces --field-selector spec.type=LoadBalancer
  kubectl delete ingress --all --all-namespaces
  kubectl delete pvc --all --all-namespaces
  ```

- If `deletion_protection = true`, set it to `false` and apply first.
- The KMS key is scheduled for deletion (7-day window by default), not deleted immediately.

## Security notes

- The public API endpoint only accepts `endpoint_public_access_cidrs` (required, `0.0.0.0/0` rejected); nodes talk to the control plane through the private endpoint. For production, set `endpoint_public_access = false` and reach the API from a VPN or bastion.
- Kubernetes secrets are envelope-encrypted with a KMS key with rotation; access is managed with access entries and IAM, not the `aws-auth` ConfigMap.
- Nodes: IMDSv2 required, encrypted root volumes, no SSH key (use SSM Session Manager), ECR pull-only permissions.
- `node_metadata_hop_limit = 2` (EKS default) lets pods reach the instance metadata service and the node role. Once every workload uses Pod Identity or IRSA, set it to `1`.
- Enable all five `cluster_log_types` and `deletion_protection = true` in production. EBS volumes encrypted with a customer-managed key also need KMS permissions on the EBS CSI role.

## Common errors & fixes

| Error | Cause | Fix |
|---|---|---|
| Node group `CREATE_FAILED: NodeCreationFailure: Instances failed to join the kubernetes cluster` | No NAT Gateway / no route to EKS, ECR and STS from the private subnets | `enable_nat_gateway = true` in `foundation/vpc` (or the full set of EKS interface endpoints) |
| `coredns` add-on stuck `DEGRADED` | No Ready nodes (see above), or nodes cannot run pods | Fix the node group first; `kubectl get nodes`, `kubectl -n kube-system describe pod -l k8s-app=kube-dns` |
| `kubectl`: `the server has asked for the client to provide credentials` | Your IAM identity has no access entry | Add it to `access_entries`, or apply as the identity that created the cluster |
| `kubectl`: `dial tcp ...:443: i/o timeout` | Your IP is not in `endpoint_public_access_cidrs` | Add your current IP (`curl -s https://checkip.amazonaws.com`) and apply |
| `InvalidParameterException: unsupported Kubernetes version` | Version not (or no longer) offered | `aws eks describe-cluster-versions`; upgrades must go one minor version at a time |
| PVC stays `Pending` | No StorageClass, or the EBS CSI driver lacks permissions | Create the gp3 StorageClass above; check `kubectl -n kube-system logs deploy/ebs-csi-controller` |
| `DependencyViolation` when destroying the VPC afterwards | Load balancers / ENIs created by Kubernetes are still there | Delete LoadBalancer Services and Ingresses before `terraform destroy` |
