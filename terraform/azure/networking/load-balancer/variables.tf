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
  description = "Azure region of the load balancer and its public IP."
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
  default     = ["Microsoft.Network"]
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
  description = "Existing resource group (create_resource_group = false), e.g. from foundation/resource-group: terraform output -json resource_group_names. With create_resource_group = true: name of the new group, null = \"rg-<project>-<environment>-lb\"."
  default     = null

  validation {
    condition     = var.create_resource_group || var.resource_group_name != null
    error_message = "Set resource_group_name, or set create_resource_group = true."
  }
}

# ---------------------------------------------------------------------------
# Frontend
# ---------------------------------------------------------------------------
variable "frontend_subnet_id" {
  type        = string
  description = "Null = public load balancer with a Standard static public IP. A subnet ID (from foundation/vnet: terraform output -json subnet_ids | jq -r .app) = internal load balancer in that subnet."
  default     = null
}

variable "frontend_private_ip_address" {
  type        = string
  description = "Static private frontend IP for an internal load balancer. Null = dynamic. Ignored for a public load balancer."
  default     = null

  validation {
    condition     = var.frontend_private_ip_address == null || can(cidrhost("${coalesce(var.frontend_private_ip_address, "0.0.0.0")}/32", 0))
    error_message = "frontend_private_ip_address must be an IPv4 address."
  }
}

variable "zones" {
  type        = list(string)
  description = "Availability zones of the frontend (public IP or private frontend). [\"1\", \"2\", \"3\"] = zone-redundant at no extra cost in regions with zones. Empty = no zone."
  default     = []

  validation {
    condition     = alltrue([for z in var.zones : contains(["1", "2", "3"], z)])
    error_message = "zones may only contain \"1\", \"2\" and \"3\"."
  }
}

variable "domain_name_label" {
  type        = string
  description = "Optional DNS label of the public IP: <label>.<location>.cloudapp.azure.com. Null = none."
  default     = null
}

# ---------------------------------------------------------------------------
# Backend pool, probe and rules
# ---------------------------------------------------------------------------
variable "backend_pool_name" {
  type        = string
  description = "Suffix of the backend pool name (bepool-<name>)."
  default     = "web"

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{0,40}$", var.backend_pool_name))
    error_message = "backend_pool_name must be 1-41 lowercase letters, digits and hyphens."
  }
}

variable "health_probe" {
  type = object({
    protocol            = optional(string, "Http")
    port                = optional(number, 80)
    request_path        = optional(string, "/")
    interval_in_seconds = optional(number, 5)
    probe_threshold     = optional(number, 1)
  })
  description = "Health probe of the backend pool. protocol Http/Https checks request_path for a 200; Tcp only checks that the port accepts connections."
  default     = {}

  validation {
    condition     = contains(["Http", "Https", "Tcp"], var.health_probe.protocol)
    error_message = "health_probe.protocol must be Http, Https or Tcp."
  }

  validation {
    condition     = var.health_probe.port >= 1 && var.health_probe.port <= 65535 && var.health_probe.interval_in_seconds >= 5
    error_message = "health_probe.port must be 1-65535 and interval_in_seconds at least 5."
  }
}

variable "lb_rules" {
  type = map(object({
    frontend_port           = number
    backend_port            = number
    protocol                = optional(string, "Tcp")
    idle_timeout_in_minutes = optional(number, 4)
    load_distribution       = optional(string, "Default")
  }))
  description = "Load-balancing rules keyed by name (rule-<key>). All rules use the backend pool and the health probe. load_distribution: Default (5-tuple hash), SourceIP or SourceIPProtocol (session persistence)."
  default = {
    http = {
      frontend_port = 80
      backend_port  = 80
    }
  }

  validation {
    condition     = alltrue([for r in values(var.lb_rules) : contains(["Tcp", "Udp", "All"], r.protocol) && contains(["Default", "SourceIP", "SourceIPProtocol"], r.load_distribution)])
    error_message = "lb_rules protocol must be Tcp, Udp or All; load_distribution Default, SourceIP or SourceIPProtocol."
  }

  validation {
    condition     = alltrue([for r in values(var.lb_rules) : r.idle_timeout_in_minutes >= 4 && r.idle_timeout_in_minutes <= 100])
    error_message = "lb_rules idle_timeout_in_minutes must be between 4 and 100."
  }
}

variable "backend_nic_ip_configurations" {
  type = map(object({
    network_interface_id  = string
    ip_configuration_name = optional(string, "ipconfig1")
  }))
  description = "Existing VM NICs to add to the backend pool, keyed by any label (compute/virtual-machine: terraform output -raw network_interface_id). VM scale sets join through their own load_balancer_backend_address_pool_ids input instead."
  default     = {}
}

# ---------------------------------------------------------------------------
# Outbound and NAT
# ---------------------------------------------------------------------------
variable "enable_outbound_rule" {
  type        = bool
  description = "Public load balancer only: outbound rule so backends in private subnets can reach the internet through the load balancer's public IP (SNAT)."
  default     = true
}

variable "outbound_allocated_ports" {
  type        = number
  description = "SNAT ports per backend instance for the outbound rule (multiple of 8). 1024 supports up to 63 instances per frontend IP."
  default     = 1024

  validation {
    condition     = var.outbound_allocated_ports % 8 == 0 && var.outbound_allocated_ports >= 8 && var.outbound_allocated_ports <= 64000
    error_message = "outbound_allocated_ports must be a multiple of 8 between 8 and 64000."
  }
}

variable "enable_ssh_nat_rule" {
  type        = bool
  description = "Inbound NAT rule for SSH: frontend ports ssh_nat_frontend_port_start.. map to port 22 of each backend. The subnet NSG must still allow 22 from ssh_allowed_cidrs (foundation/nsg). Prefer Azure Bastion."
  default     = false
}

variable "ssh_nat_frontend_port_start" {
  type        = number
  description = "First frontend port of the SSH NAT rule; backend N gets port start + N."
  default     = 50000

  validation {
    condition     = var.ssh_nat_frontend_port_start >= 1024 && var.ssh_nat_frontend_port_start <= 65000
    error_message = "ssh_nat_frontend_port_start must be between 1024 and 65000."
  }
}

variable "ssh_nat_max_backends" {
  type        = number
  description = "Number of frontend ports reserved for the SSH NAT rule (one per backend instance)."
  default     = 10

  validation {
    condition     = var.ssh_nat_max_backends >= 1 && var.ssh_nat_max_backends <= 500
    error_message = "ssh_nat_max_backends must be between 1 and 500."
  }
}
