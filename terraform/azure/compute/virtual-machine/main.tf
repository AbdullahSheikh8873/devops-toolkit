locals {
  common_tags = merge(var.tags, {
    Project     = var.project
    Environment = var.environment
    Owner       = var.owner
    ManagedBy   = "Terraform"
  })

  name_suffix         = "${var.project}-${var.environment}-${var.vm_name}"
  resource_group_name = var.create_resource_group ? azurerm_resource_group.this[0].name : var.resource_group_name

  custom_data = var.custom_data != null ? var.custom_data : (
    var.enable_nginx_demo ? templatefile("${path.module}/templates/cloud-init.yaml.tftpl", {
      title = "vm-${local.name_suffix}"
    }) : null
  )

  identity_type = length(var.user_assigned_identity_ids) > 0 ? "SystemAssigned, UserAssigned" : "SystemAssigned"
}

resource "azurerm_resource_group" "this" {
  count = var.create_resource_group ? 1 : 0

  name     = coalesce(var.resource_group_name, "rg-${var.project}-${var.environment}-vm")
  location = var.location
  tags     = local.common_tags
}

# ---------------------------------------------------------------------------
# Network interface and optional public IP
# ---------------------------------------------------------------------------
resource "azurerm_public_ip" "this" {
  count = var.enable_public_ip ? 1 : 0

  name                = "pip-${local.name_suffix}"
  resource_group_name = local.resource_group_name
  location            = var.location
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = var.zone == null ? [] : [var.zone]
  tags                = local.common_tags
}

resource "azurerm_network_interface" "this" {
  #checkov:skip=CKV_AZURE_119:The public IP is optional and off by default (enable_public_ip); checkov cannot evaluate the try() expression.
  #checkov:skip=CKV2_AZURE_39:Public IP is off by default; serial console needs Entra/Azure RBAC access to the VM. Use Bastion for production.
  name                = "nic-${local.name_suffix}"
  resource_group_name = local.resource_group_name
  location            = var.location

  # B-series sizes do not support accelerated networking; turn it on for D/E/F sizes.
  accelerated_networking_enabled = false
  ip_forwarding_enabled          = false

  ip_configuration {
    name                          = "ipconfig1"
    subnet_id                     = var.subnet_id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = try(azurerm_public_ip.this[0].id, null)
  }

  tags = local.common_tags
}

resource "azurerm_network_interface_security_group_association" "this" {
  count = var.network_security_group_id == null ? 0 : 1

  network_interface_id      = azurerm_network_interface.this.id
  network_security_group_id = var.network_security_group_id
}

# ---------------------------------------------------------------------------
# Linux virtual machine
# ---------------------------------------------------------------------------
resource "azurerm_linux_virtual_machine" "this" {
  #checkov:skip=CKV_AZURE_50:The VM agent and extensions are needed for Azure Monitor Agent, Entra SSH login and patching.
  name                = "vm-${local.name_suffix}"
  computer_name       = "vm-${local.name_suffix}"
  resource_group_name = local.resource_group_name
  location            = var.location
  # CONVENTIONS.md 2.7 names Standard_B1s as the cheapest default. Azure has announced the B-series v1
  # retirement; Standard_B2ats_v2 is the cheaper successor (README, cost section).
  # tflint-ignore: azurerm_linux_virtual_machine_retired_size
  size = var.vm_size
  zone = var.zone

  network_interface_ids = [azurerm_network_interface.this.id]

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
    name                   = "osdisk-${local.name_suffix}"
    caching                = "ReadWrite"
    storage_account_type   = var.os_disk_storage_account_type
    disk_size_gb           = var.os_disk_size_gb
    disk_encryption_set_id = var.disk_encryption_set_id
  }

  encryption_at_host_enabled = var.encryption_at_host_enabled
  secure_boot_enabled        = var.trusted_launch_enabled
  vtpm_enabled               = var.trusted_launch_enabled

  provision_vm_agent         = true
  allow_extension_operations = true
  patch_mode                 = var.patch_mode
  # Periodic assessment shows missing updates in Azure Update Manager at no cost.
  patch_assessment_mode = "AutomaticByPlatform"

  custom_data = local.custom_data == null ? null : base64encode(local.custom_data)

  identity {
    type         = local.identity_type
    identity_ids = length(var.user_assigned_identity_ids) > 0 ? var.user_assigned_identity_ids : null
  }

  # Managed boot diagnostics storage (no storage account to create or pay for separately).
  boot_diagnostics {}

  tags = local.common_tags
}
