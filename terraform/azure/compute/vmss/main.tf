locals {
  common_tags = merge(var.tags, {
    Project     = var.project
    Environment = var.environment
    Owner       = var.owner
    ManagedBy   = "Terraform"
  })

  name_suffix         = "${var.project}-${var.environment}-${var.name}"
  resource_group_name = var.create_resource_group ? azurerm_resource_group.this[0].name : var.resource_group_name
  uniform             = var.orchestration_mode == "Uniform"

  custom_data = var.custom_data != null ? var.custom_data : (
    var.enable_nginx_demo ? templatefile("${path.module}/templates/cloud-init.yaml.tftpl", {
      title = "vmss-${local.name_suffix}"
    }) : null
  )
  custom_data_b64 = local.custom_data == null ? null : base64encode(local.custom_data)

  # Application Health extension: the health signal for rolling upgrades, OS upgrades and repairs.
  health_settings = jsonencode(merge(
    { protocol = var.health_check.protocol, port = var.health_check.port },
    var.health_check.protocol == "tcp" ? {} : { requestPath = var.health_check.request_path }
  ))

  vmss_id = local.uniform ? azurerm_linux_virtual_machine_scale_set.this[0].id : azurerm_orchestrated_virtual_machine_scale_set.this[0].id
}

resource "azurerm_resource_group" "this" {
  count = var.create_resource_group ? 1 : 0

  name     = coalesce(var.resource_group_name, "rg-${var.project}-${var.environment}-vmss")
  location = var.location
  tags     = local.common_tags
}

# ---------------------------------------------------------------------------
# Uniform orchestration
# ---------------------------------------------------------------------------
resource "azurerm_linux_virtual_machine_scale_set" "this" {
  #checkov:skip=CKV_AZURE_97:Encryption at host needs a per-subscription feature registration; it is a variable (encryption_at_host_enabled). Disks are always encrypted at rest.
  count = local.uniform ? 1 : 0

  name                = "vmss-${local.name_suffix}"
  resource_group_name = local.resource_group_name
  location            = var.location
  sku                 = var.vm_size
  instances           = var.autoscale.default
  zones               = var.zones
  zone_balance        = length(var.zones) > 1
  # Overprovisioning briefly starts extra VMs; with B-series sizes and a health extension it only adds noise.
  overprovision = false

  admin_username                  = var.admin_username
  disable_password_authentication = true

  admin_ssh_key {
    username   = var.admin_username
    public_key = var.admin_ssh_public_key
  }

  source_image_reference {
    publisher = var.source_image.publisher
    offer     = var.source_image.offer
    sku       = var.source_image.sku
    version   = var.source_image.version
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = var.os_disk_storage_account_type
  }

  encryption_at_host_enabled = var.encryption_at_host_enabled
  secure_boot_enabled        = true
  vtpm_enabled               = true
  custom_data                = local.custom_data_b64

  network_interface {
    name                      = "nic-${local.name_suffix}"
    primary                   = true
    network_security_group_id = var.network_security_group_id
    # azurerm 5.x names (enable_accelerated_networking / enable_ip_forwarding were removed).
    accelerated_networking_enabled = false
    ip_forwarding_enabled          = false

    ip_configuration {
      name                                   = "ipconfig1"
      primary                                = true
      subnet_id                              = var.subnet_id
      load_balancer_backend_address_pool_ids = var.load_balancer_backend_address_pool_ids
    }
  }

  extension {
    name                       = "HealthExtension"
    publisher                  = "Microsoft.ManagedServices"
    type                       = "ApplicationHealthLinux"
    type_handler_version       = "2.0"
    auto_upgrade_minor_version = true
    settings                   = local.health_settings
  }

  health_probe_id = var.health_probe_id
  upgrade_mode    = var.upgrade_mode

  dynamic "rolling_upgrade_policy" {
    for_each = var.upgrade_mode == "Rolling" ? [var.rolling_upgrade] : []

    content {
      max_batch_instance_percent              = rolling_upgrade_policy.value.max_batch_instance_percent
      max_unhealthy_instance_percent          = rolling_upgrade_policy.value.max_unhealthy_instance_percent
      max_unhealthy_upgraded_instance_percent = rolling_upgrade_policy.value.max_unhealthy_upgraded_instance_percent
      pause_time_between_batches              = rolling_upgrade_policy.value.pause_time_between_batches
    }
  }

  # azurerm 5.x names: automatic_os_upgrade_enabled / automatic_rollback_enabled.
  dynamic "automatic_os_upgrade_policy" {
    for_each = var.enable_automatic_os_upgrade && var.upgrade_mode != "Manual" ? [1] : []

    content {
      automatic_os_upgrade_enabled = true
      automatic_rollback_enabled   = true
    }
  }

  dynamic "automatic_instance_repair" {
    for_each = var.enable_automatic_instance_repair ? [1] : []

    content {
      enabled      = true
      grace_period = "PT10M"
    }
  }

  identity {
    type         = length(var.user_assigned_identity_ids) > 0 ? "SystemAssigned, UserAssigned" : "SystemAssigned"
    identity_ids = length(var.user_assigned_identity_ids) > 0 ? var.user_assigned_identity_ids : null
  }

  boot_diagnostics {}

  tags = local.common_tags

  lifecycle {
    # Autoscale owns the instance count after the first apply.
    ignore_changes = [instances]
  }
}

# ---------------------------------------------------------------------------
# Flexible orchestration
# ---------------------------------------------------------------------------
resource "azurerm_orchestrated_virtual_machine_scale_set" "this" {
  count = local.uniform ? 0 : 1

  name                        = "vmss-${local.name_suffix}"
  resource_group_name         = local.resource_group_name
  location                    = var.location
  sku_name                    = var.vm_size
  instances                   = var.autoscale.default
  platform_fault_domain_count = 1
  zones                       = var.zones
  zone_balance                = length(var.zones) > 1

  os_profile {
    custom_data = local.custom_data_b64

    linux_configuration {
      admin_username                  = var.admin_username
      disable_password_authentication = true
      provision_vm_agent              = true

      admin_ssh_key {
        username   = var.admin_username
        public_key = var.admin_ssh_public_key
      }
    }
  }

  source_image_reference {
    publisher = var.source_image.publisher
    offer     = var.source_image.offer
    sku       = var.source_image.sku
    version   = var.source_image.version
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = var.os_disk_storage_account_type
  }

  encryption_at_host_enabled = var.encryption_at_host_enabled

  network_interface {
    name                           = "nic-${local.name_suffix}"
    primary                        = true
    network_security_group_id      = var.network_security_group_id
    accelerated_networking_enabled = false
    ip_forwarding_enabled          = false

    ip_configuration {
      name                                   = "ipconfig1"
      primary                                = true
      subnet_id                              = var.subnet_id
      load_balancer_backend_address_pool_ids = var.load_balancer_backend_address_pool_ids
    }
  }

  extension {
    name                               = "HealthExtension"
    publisher                          = "Microsoft.ManagedServices"
    type                               = "ApplicationHealthLinux"
    type_handler_version               = "2.0"
    auto_upgrade_minor_version_enabled = true
    settings                           = local.health_settings
  }

  upgrade_mode = var.upgrade_mode

  dynamic "rolling_upgrade_policy" {
    for_each = var.upgrade_mode == "Rolling" ? [var.rolling_upgrade] : []

    content {
      max_batch_instance_percent              = rolling_upgrade_policy.value.max_batch_instance_percent
      max_unhealthy_instance_percent          = rolling_upgrade_policy.value.max_unhealthy_instance_percent
      max_unhealthy_upgraded_instance_percent = rolling_upgrade_policy.value.max_unhealthy_upgraded_instance_percent
      pause_time_between_batches              = rolling_upgrade_policy.value.pause_time_between_batches
    }
  }

  dynamic "automatic_instance_repair" {
    for_each = var.enable_automatic_instance_repair ? [1] : []

    content {
      enabled      = true
      grace_period = "PT10M"
    }
  }

  # Flexible scale sets support user-assigned identities only.
  dynamic "identity" {
    for_each = length(var.user_assigned_identity_ids) > 0 ? [1] : []

    content {
      type         = "UserAssigned"
      identity_ids = var.user_assigned_identity_ids
    }
  }

  boot_diagnostics {}

  tags = local.common_tags

  lifecycle {
    ignore_changes = [instances]
  }
}

# ---------------------------------------------------------------------------
# CPU-based autoscale
# ---------------------------------------------------------------------------
resource "azurerm_monitor_autoscale_setting" "this" {
  name                = "autoscale-${local.name_suffix}"
  resource_group_name = local.resource_group_name
  location            = var.location
  target_resource_id  = local.vmss_id

  profile {
    name = "cpu"

    capacity {
      minimum = var.autoscale.minimum
      default = var.autoscale.default
      maximum = var.autoscale.maximum
    }

    rule {
      metric_trigger {
        metric_name        = "Percentage CPU"
        metric_resource_id = local.vmss_id
        time_grain         = "PT1M"
        statistic          = "Average"
        time_window        = var.autoscale.evaluation_window
        time_aggregation   = "Average"
        operator           = "GreaterThan"
        threshold          = var.autoscale.scale_out_cpu
      }

      scale_action {
        direction = "Increase"
        type      = "ChangeCount"
        value     = 1
        cooldown  = var.autoscale.scale_out_cooldown
      }
    }

    rule {
      metric_trigger {
        metric_name        = "Percentage CPU"
        metric_resource_id = local.vmss_id
        time_grain         = "PT1M"
        statistic          = "Average"
        time_window        = var.autoscale.scale_in_eval_window
        time_aggregation   = "Average"
        operator           = "LessThan"
        threshold          = var.autoscale.scale_in_cpu
      }

      scale_action {
        direction = "Decrease"
        type      = "ChangeCount"
        value     = 1
        cooldown  = var.autoscale.scale_in_cooldown
      }
    }
  }

  dynamic "notification" {
    for_each = length(var.autoscale.notification_emails) > 0 ? [1] : []

    content {
      email {
        custom_emails = var.autoscale.notification_emails
      }
    }
  }

  tags = local.common_tags
}
