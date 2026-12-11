# Container Insights with managed-identity auth: the add-on (oms_agent) sends data according to this
# data collection rule. Only created when log_analytics_workspace_id is set.
resource "azurerm_monitor_data_collection_rule" "container_insights" {
  count = var.log_analytics_workspace_id == null ? 0 : 1

  name                = "MSCI-${var.location}-aks-${local.name_suffix}"
  resource_group_name = local.resource_group_name
  location            = var.location
  kind                = "Linux"
  description         = "Container Insights for aks-${local.name_suffix}. Managed by Terraform."

  destinations {
    log_analytics {
      name                  = "ciworkspace"
      workspace_resource_id = var.log_analytics_workspace_id
    }
  }

  data_flow {
    streams      = ["Microsoft-ContainerInsights-Group-Default"]
    destinations = ["ciworkspace"]
  }

  data_sources {
    extension {
      name           = "ContainerInsightsExtension"
      extension_name = "ContainerInsights"
      streams        = ["Microsoft-ContainerInsights-Group-Default"]
      extension_json = jsonencode({
        dataCollectionSettings = {
          interval               = "1m"
          namespaceFilteringMode = "Off"
          enableContainerLogV2   = true
        }
      })
    }
  }

  tags = local.common_tags
}

resource "azurerm_monitor_data_collection_rule_association" "container_insights" {
  count = var.log_analytics_workspace_id == null ? 0 : 1

  name                    = "ContainerInsightsExtension"
  target_resource_id      = azurerm_kubernetes_cluster.this.id
  data_collection_rule_id = azurerm_monitor_data_collection_rule.container_insights[0].id
  description             = "Links aks-${local.name_suffix} to its Container Insights data collection rule."
}
