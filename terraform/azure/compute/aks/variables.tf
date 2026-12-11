# ---------------------------------------------------------------------------
# Standard variables (CONVENTIONS.md 2.4)
# ---------------------------------------------------------------------------
variable "project" {
  type        = string
  description = "Short project name, used as the prefix of every resource name."

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,20}$", var.project))
    error_message = "project must be 2-21 chars: lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "environment" {
  type        = string
  description = "Deployment environment."
  default     = "dev"

  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "environment must be one of: dev, staging, prod."
  }
}

variable "owner" {
  type        = string
  description = "Team or person responsible for these resources (used in tags)."
}

variable "location" {
  type        = string
  description = "Azure region of the cluster (must match the subnet's VNet region)."
  default     = "eastus"

  validation {
    condition     = can(regex("^[a-z0-9]+$", var.location))
    error_message = "location must be an Azure region name without spaces, e.g. eastus or westeurope."
  }
}

variable "tags" {
  type        = map(string)
  description = "Extra tags merged into the default tags."
  default     = {}
}

# ---------------------------------------------------------------------------
# Provider (azurerm 5.x)
# ---------------------------------------------------------------------------
variable "subscription_id" {
  type        = string
  description = "Azure subscription ID. Leave null to use ARM_SUBSCRIPTION_ID or the az CLI default subscription."
  default     = null
}

variable "resource_providers_to_register" {
  type        = list(string)
  description = "Azure Resource Providers to register on plan/apply. Set to [] if they are already registered or you lack permission."
  default = [
    "Microsoft.ContainerService",
    "Microsoft.Compute",
    "Microsoft.Network",
    "Microsoft.ManagedIdentity",
    "Microsoft.Insights",
    "Microsoft.OperationalInsights",
  ]
}

# ---------------------------------------------------------------------------
# Resource group
# ---------------------------------------------------------------------------
variable "create_resource_group" {
  type        = bool
  description = "Create a new resource group for this folder instead of using an existing one."
  default     = false
}

variable "resource_group_name" {
  type        = string
  description = "Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = \"rg-<project>-<environment>-aks\"."
  default     = null

  validation {
    condition     = var.create_resource_group || var.resource_group_name != null
    error_message = "Set resource_group_name, or set create_resource_group = true."
  }
}

# ---------------------------------------------------------------------------
# Cluster
# ---------------------------------------------------------------------------
variable "kubernetes_version" {
  type        = string
  description = "Kubernetes minor version, e.g. \"1.34\" (AKS applies the latest patch). Null = latest GA version in the region (az aks get-versions -l eastus -o table)."
  default     = null

  validation {
    condition     = var.kubernetes_version == null || can(regex("^1\\.[0-9]{2}(\\.[0-9]+)?$", var.kubernetes_version))
    error_message = "kubernetes_version must look like 1.34 or 1.34.2."
  }
}

variable "sku_tier" {
  type        = string
  description = "Control plane tier: Free (no SLA), Standard (99.9-99.95 % SLA, ~$73/month) or Premium (LTS)."
  default     = "Free"

  validation {
    condition     = contains(["Free", "Standard", "Premium"], var.sku_tier)
    error_message = "sku_tier must be Free, Standard or Premium."
  }
}

variable "automatic_upgrade_channel" {
  type        = string
  description = "Cluster auto-upgrade channel: none, patch, stable, rapid or node-image."
  default     = "patch"

  validation {
    condition     = contains(["none", "patch", "stable", "rapid", "node-image"], var.automatic_upgrade_channel)
    error_message = "automatic_upgrade_channel must be none, patch, stable, rapid or node-image."
  }
}

variable "node_os_upgrade_channel" {
  type        = string
  description = "Node OS upgrade channel: None, Unmanaged, SecurityPatch or NodeImage."
  default     = "NodeImage"

  validation {
    condition     = contains(["None", "Unmanaged", "SecurityPatch", "NodeImage"], var.node_os_upgrade_channel)
    error_message = "node_os_upgrade_channel must be None, Unmanaged, SecurityPatch or NodeImage."
  }
}

variable "node_provisioning_mode" {
  type        = string
  description = "node_provisioning_profile.mode (block required in azurerm 5.x): Manual (node pools defined here) or Auto (Node Auto Provisioning / Karpenter; needs Cilium + overlay)."
  default     = "Manual"

  validation {
    condition     = contains(["Manual", "Auto"], var.node_provisioning_mode)
    error_message = "node_provisioning_mode must be Manual or Auto."
  }
}

# ---------------------------------------------------------------------------
# Node pools
# ---------------------------------------------------------------------------
variable "system_node_pool" {
  type = object({
    vm_size              = optional(string, "Standard_B2als_v2")
    node_count           = optional(number, 1)
    auto_scaling_enabled = optional(bool, false)
    min_count            = optional(number, 1)
    max_count            = optional(number, 3)
    os_disk_size_gb      = optional(number, 32)
    max_pods             = optional(number, 110)
    zones                = optional(list(string), [])
  })
  description = "System node pool. Standard_B2als_v2 (2 vCPU, 4 GiB, B-series v2) is the cheapest size that meets the AKS system pool minimum (2 vCPU, 4 GiB). Use 3 nodes across zones for production."
  default     = {}

  validation {
    condition     = var.system_node_pool.node_count >= 1 && var.system_node_pool.min_count >= 1 && var.system_node_pool.min_count <= var.system_node_pool.max_count
    error_message = "system_node_pool needs node_count >= 1 and 1 <= min_count <= max_count."
  }

  validation {
    condition     = var.system_node_pool.max_pods >= 50 && var.system_node_pool.max_pods <= 250
    error_message = "system_node_pool.max_pods must be between 50 and 250."
  }
}

variable "enable_user_node_pool" {
  type        = bool
  description = "Add a separate user node pool for application workloads (system pool then keeps CriticalAddonsOnly workloads)."
  default     = false
}

variable "user_node_pool" {
  type = object({
    name                 = optional(string, "user")
    vm_size              = optional(string, "Standard_B2als_v2")
    node_count           = optional(number, 1)
    auto_scaling_enabled = optional(bool, true)
    min_count            = optional(number, 1)
    max_count            = optional(number, 3)
    os_disk_size_gb      = optional(number, 32)
    max_pods             = optional(number, 110)
    zones                = optional(list(string), [])
    spot                 = optional(bool, false)
    node_labels          = optional(map(string), {})
    node_taints          = optional(list(string), [])
  })
  description = "User node pool settings (used when enable_user_node_pool = true). spot = true uses Spot VMs (up to ~90 % cheaper, can be evicted)."
  default     = {}

  validation {
    condition     = var.user_node_pool.max_pods >= 50 && var.user_node_pool.max_pods <= 250
    error_message = "user_node_pool.max_pods must be between 50 and 250."
  }

  validation {
    condition     = can(regex("^[a-z][a-z0-9]{0,11}$", var.user_node_pool.name))
    error_message = "user_node_pool.name must be 1-12 lowercase letters and digits, starting with a letter."
  }
}

variable "host_encryption_enabled" {
  type        = bool
  description = "Encryption at host for node disks. Needs: az feature register --namespace Microsoft.Compute --name EncryptionAtHost"
  default     = false
}

# ---------------------------------------------------------------------------
# Network (Azure CNI Overlay)
# ---------------------------------------------------------------------------
variable "vnet_subnet_id" {
  type        = string
  description = "Subnet for the nodes. From foundation/vnet: terraform output -json subnet_ids | jq -r .aks"

  validation {
    condition     = can(regex("^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft.Network/virtualNetworks/[^/]+/subnets/[^/]+$", var.vnet_subnet_id))
    error_message = "vnet_subnet_id must be a full subnet resource ID."
  }
}

variable "network_data_plane" {
  type        = string
  description = "cilium (Azure CNI powered by Cilium, eBPF; network policy = cilium) or azure (network policy = calico)."
  default     = "cilium"

  validation {
    condition     = contains(["cilium", "azure"], var.network_data_plane)
    error_message = "network_data_plane must be cilium or azure."
  }
}

variable "pod_cidr" {
  type        = string
  description = "Overlay pod CIDR (not routed in the VNet; must not overlap the VNet, peered networks or service_cidr)."
  default     = "192.168.0.0/16"

  validation {
    condition     = can(cidrnetmask(var.pod_cidr))
    error_message = "pod_cidr must be an IPv4 CIDR."
  }
}

variable "service_cidr" {
  type        = string
  description = "Kubernetes service CIDR (must not overlap the VNet or pod_cidr)."
  default     = "172.16.0.0/16"

  validation {
    condition     = can(cidrnetmask(var.service_cidr))
    error_message = "service_cidr must be an IPv4 CIDR."
  }
}

variable "dns_service_ip" {
  type        = string
  description = "CoreDNS service IP inside service_cidr (not the first address)."
  default     = "172.16.0.10"
}

variable "outbound_type" {
  type        = string
  description = "Egress: loadBalancer (default, AKS-managed outbound IP) or userAssignedNATGateway (the subnet's NAT Gateway from foundation/vnet)."
  default     = "loadBalancer"

  validation {
    condition     = contains(["loadBalancer", "userAssignedNATGateway"], var.outbound_type)
    error_message = "outbound_type must be loadBalancer or userAssignedNATGateway."
  }
}

variable "api_server_authorized_ip_ranges" {
  type        = list(string)
  description = "CIDRs allowed to reach the public API server (your office / VPN / CI egress). Empty = any IP (Entra ID authentication still required)."
  default     = []

  validation {
    condition     = alltrue([for c in var.api_server_authorized_ip_ranges : can(cidrnetmask(c))])
    error_message = "api_server_authorized_ip_ranges must contain IPv4 CIDRs, e.g. 203.0.113.10/32."
  }
}

variable "private_cluster_enabled" {
  type        = bool
  description = "Private API server (reachable only from the VNet / peered networks / VPN). Needs a jump host, Bastion or self-hosted CI runner."
  default     = false
}

# ---------------------------------------------------------------------------
# Identity and access
# ---------------------------------------------------------------------------
variable "oidc_issuer_enabled" {
  type        = bool
  description = "OIDC issuer for the cluster (needed by workload identity). Set explicitly although it defaults to true in azurerm 5.x."
  default     = true
}

variable "workload_identity_enabled" {
  type        = bool
  description = "Microsoft Entra Workload ID: pods get Entra tokens through federated credentials (see foundation/rbac-identity)."
  default     = true

  validation {
    condition     = !var.workload_identity_enabled || var.oidc_issuer_enabled
    error_message = "workload_identity_enabled needs oidc_issuer_enabled = true."
  }
}

variable "admin_group_object_ids" {
  type        = list(string)
  description = "Entra ID groups that get cluster-admin through the AKS-managed Entra integration."
  default     = []
}

variable "cluster_admin_principal_ids" {
  type        = list(string)
  description = "Extra users / groups / service principals (object IDs) that get the Azure Kubernetes Service RBAC Cluster Admin role on the cluster."
  default     = []
}

variable "grant_deployer_cluster_admin" {
  type        = bool
  description = "Give the identity running Terraform Azure Kubernetes Service RBAC Cluster Admin, so kubectl works right after apply (local accounts are disabled)."
  default     = true
}

variable "acr_id" {
  type        = string
  description = "Azure Container Registry ID; the kubelet identity gets AcrPull on it (from storage/acr: terraform output -raw acr_id). Null = no ACR."
  default     = null
}

# ---------------------------------------------------------------------------
# Add-ons
# ---------------------------------------------------------------------------
variable "log_analytics_workspace_id" {
  type        = string
  description = "Log Analytics workspace for Container Insights (from monitoring/log-analytics-monitor). Null = Container Insights off (ingestion is billed per GB)."
  default     = null
}

variable "azure_policy_enabled" {
  type        = bool
  description = "Azure Policy add-on (Gatekeeper). Free, but uses node CPU/memory: worth it on production clusters."
  default     = false
}

variable "key_vault_secrets_provider_enabled" {
  type        = bool
  description = "Secrets Store CSI driver for Azure Key Vault, with secret rotation."
  default     = false
}
