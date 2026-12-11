data "azurerm_client_config" "current" {}

data "azurerm_kubernetes_service_versions" "current" {
  location        = var.location
  include_preview = false
}

locals {
  common_tags = merge(var.tags, {
    Project     = var.project
    Environment = var.environment
    Owner       = var.owner
    ManagedBy   = "Terraform"
  })

  name_suffix         = "${var.project}-${var.environment}"
  resource_group_name = var.create_resource_group ? azurerm_resource_group.this[0].name : var.resource_group_name

  kubernetes_version = coalesce(var.kubernetes_version, data.azurerm_kubernetes_service_versions.current.latest_version)

  cluster_admins = merge(
    { for id in var.cluster_admin_principal_ids : id => id },
    var.grant_deployer_cluster_admin ? { deployer = data.azurerm_client_config.current.object_id } : {}
  )
}

resource "azurerm_resource_group" "this" {
  count = var.create_resource_group ? 1 : 0

  name     = coalesce(var.resource_group_name, "rg-${local.name_suffix}-aks")
  location = var.location
  tags     = local.common_tags
}

# ---------------------------------------------------------------------------
# Control plane identity: user-assigned, so it can get its subnet role before the cluster exists
# ---------------------------------------------------------------------------
resource "azurerm_user_assigned_identity" "aks" {
  name                = "id-${local.name_suffix}-aks"
  resource_group_name = local.resource_group_name
  location            = var.location
  tags                = local.common_tags
}

# Nodes join the subnet and AKS manages load balancers / NAT on it.
resource "azurerm_role_assignment" "aks_subnet" {
  scope                = var.vnet_subnet_id
  role_definition_name = "Network Contributor"
  principal_id         = azurerm_user_assigned_identity.aks.principal_id
  principal_type       = "ServicePrincipal"
}

# ---------------------------------------------------------------------------
# AKS cluster
# ---------------------------------------------------------------------------
resource "azurerm_kubernetes_cluster" "this" {
  #checkov:skip=CKV_AZURE_6:API server is public with Entra ID auth; set api_server_authorized_ip_ranges or private_cluster_enabled for production.
  #checkov:skip=CKV_AZURE_115:Private clusters need a jump host / VPN; it is a variable (private_cluster_enabled).
  #checkov:skip=CKV_AZURE_116:Azure Policy add-on costs node resources on a 1-node practice cluster; it is a variable (azure_policy_enabled).
  #checkov:skip=CKV_AZURE_117:Customer-managed disk encryption needs a Disk Encryption Set + Key Vault; disks are encrypted with platform keys.
  #checkov:skip=CKV_AZURE_170:The Free tier is the cost-saving default; set sku_tier = "Standard" for the uptime SLA.
  #checkov:skip=CKV_AZURE_172:Secrets Store CSI driver is optional (key_vault_secrets_provider_enabled); rotation is on when it is enabled.
  #checkov:skip=CKV_AZURE_226:Ephemeral OS disks need a VM size with a large enough cache/temp disk; B2als_v2 has none.
  #checkov:skip=CKV_AZURE_227:Encryption at host needs a per-subscription feature registration; it is a variable (host_encryption_enabled).
  #checkov:skip=CKV_AZURE_4:Container Insights is billed per GB; it turns on when log_analytics_workspace_id is set.
  #checkov:skip=CKV_AZURE_168:max_pods comes from system_node_pool (default 110, validation enforces >= 50); checkov cannot resolve optional() defaults.
  #checkov:skip=CKV_AZURE_232:With a single node pool the system pool must also run workloads; enable_user_node_pool taints it CriticalAddonsOnly.
  name                = "aks-${local.name_suffix}"
  resource_group_name = local.resource_group_name
  location            = var.location
  dns_prefix          = "aks-${local.name_suffix}"
  kubernetes_version  = local.kubernetes_version
  sku_tier            = var.sku_tier
  node_resource_group = "rg-${local.name_suffix}-aks-nodes"

  automatic_upgrade_channel = var.automatic_upgrade_channel == "none" ? null : var.automatic_upgrade_channel
  node_os_upgrade_channel   = var.node_os_upgrade_channel

  private_cluster_enabled = var.private_cluster_enabled

  # Entra ID only: no static admin kubeconfig.
  local_account_disabled            = true
  role_based_access_control_enabled = true

  azure_active_directory_role_based_access_control {
    azure_rbac_enabled     = true
    tenant_id              = data.azurerm_client_config.current.tenant_id
    admin_group_object_ids = var.admin_group_object_ids
  }

  oidc_issuer_enabled       = var.oidc_issuer_enabled
  workload_identity_enabled = var.workload_identity_enabled

  azure_policy_enabled  = var.azure_policy_enabled
  image_cleaner_enabled = true
  # Hours between image-cleaner runs (removes unused, vulnerable images from nodes).
  image_cleaner_interval_hours = 48

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.aks.id]
  }

  default_node_pool {
    name                         = "system"
    vm_size                      = var.system_node_pool.vm_size
    vnet_subnet_id               = var.vnet_subnet_id
    auto_scaling_enabled         = var.system_node_pool.auto_scaling_enabled
    node_count                   = var.system_node_pool.auto_scaling_enabled ? null : var.system_node_pool.node_count
    min_count                    = var.system_node_pool.auto_scaling_enabled ? var.system_node_pool.min_count : null
    max_count                    = var.system_node_pool.auto_scaling_enabled ? var.system_node_pool.max_count : null
    max_pods                     = var.system_node_pool.max_pods
    os_disk_size_gb              = var.system_node_pool.os_disk_size_gb
    os_disk_type                 = "Managed"
    os_sku                       = "AzureLinux"
    zones                        = var.system_node_pool.zones
    host_encryption_enabled      = var.host_encryption_enabled
    only_critical_addons_enabled = var.enable_user_node_pool
    temporary_name_for_rotation  = "systemtmp"
    tags                         = local.common_tags

    upgrade_settings {
      max_surge                     = "10%"
      drain_timeout_in_minutes      = 30
      node_soak_duration_in_minutes = 0
    }
  }

  # Required block in azurerm 5.x.
  node_provisioning_profile {
    mode = var.node_provisioning_mode
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_data_plane  = var.network_data_plane
    network_policy      = var.network_data_plane == "cilium" ? "cilium" : "calico"
    pod_cidr            = var.pod_cidr
    service_cidr        = var.service_cidr
    dns_service_ip      = var.dns_service_ip
    outbound_type       = var.outbound_type
    load_balancer_sku   = "standard"
  }

  dynamic "api_server_access_profile" {
    for_each = length(var.api_server_authorized_ip_ranges) > 0 ? [1] : []

    content {
      authorized_ip_ranges = var.api_server_authorized_ip_ranges
    }
  }

  dynamic "oms_agent" {
    for_each = var.log_analytics_workspace_id == null ? [] : [1]

    content {
      log_analytics_workspace_id      = var.log_analytics_workspace_id
      msi_auth_for_monitoring_enabled = true
    }
  }

  dynamic "key_vault_secrets_provider" {
    for_each = var.key_vault_secrets_provider_enabled ? [1] : []

    content {
      secret_rotation_enabled  = true
      secret_rotation_interval = "2m"
    }
  }

  tags = local.common_tags

  depends_on = [azurerm_role_assignment.aks_subnet]
}

# ---------------------------------------------------------------------------
# Optional user node pool
# ---------------------------------------------------------------------------
resource "azurerm_kubernetes_cluster_node_pool" "user" {
  #checkov:skip=CKV_AZURE_227:Encryption at host needs a per-subscription feature registration; it is a variable (host_encryption_enabled).
  count = var.enable_user_node_pool ? 1 : 0

  name                    = var.user_node_pool.name
  kubernetes_cluster_id   = azurerm_kubernetes_cluster.this.id
  mode                    = "User"
  vm_size                 = var.user_node_pool.vm_size
  vnet_subnet_id          = var.vnet_subnet_id
  auto_scaling_enabled    = var.user_node_pool.auto_scaling_enabled
  node_count              = var.user_node_pool.auto_scaling_enabled ? null : var.user_node_pool.node_count
  min_count               = var.user_node_pool.auto_scaling_enabled ? var.user_node_pool.min_count : null
  max_count               = var.user_node_pool.auto_scaling_enabled ? var.user_node_pool.max_count : null
  max_pods                = var.user_node_pool.max_pods
  os_disk_size_gb         = var.user_node_pool.os_disk_size_gb
  os_disk_type            = "Managed"
  os_sku                  = "AzureLinux"
  zones                   = var.user_node_pool.zones
  host_encryption_enabled = var.host_encryption_enabled
  node_labels             = var.user_node_pool.node_labels
  node_taints             = var.user_node_pool.spot ? concat(var.user_node_pool.node_taints, ["kubernetes.azure.com/scalesetpriority=spot:NoSchedule"]) : var.user_node_pool.node_taints

  priority        = var.user_node_pool.spot ? "Spot" : "Regular"
  eviction_policy = var.user_node_pool.spot ? "Delete" : null
  spot_max_price  = var.user_node_pool.spot ? -1 : null

  dynamic "upgrade_settings" {
    # Spot pools do not support surge upgrades.
    for_each = var.user_node_pool.spot ? [] : [1]

    content {
      max_surge = "10%"
    }
  }

  tags = local.common_tags
}

# ---------------------------------------------------------------------------
# Access
# ---------------------------------------------------------------------------
resource "azurerm_role_assignment" "cluster_admin" {
  for_each = local.cluster_admins

  scope                = azurerm_kubernetes_cluster.this.id
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"
  principal_id         = each.value
}

resource "azurerm_role_assignment" "acr_pull" {
  count = var.acr_id == null ? 0 : 1

  scope                = var.acr_id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_kubernetes_cluster.this.kubelet_identity[0].object_id
  principal_type       = "ServicePrincipal"
}
