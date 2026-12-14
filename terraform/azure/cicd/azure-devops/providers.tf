provider "azurerm" {
  features {}

  # null => ARM_SUBSCRIPTION_ID env var, then the az CLI default subscription.
  # Required for plan/apply, not for `terraform validate`.
  subscription_id = var.subscription_id

  # 5.x registers no Resource Providers by default ("none"). Register only what this folder needs.
  resource_providers_to_register = var.resource_providers_to_register
}

# Organization URL from a variable; the PAT comes from the AZDO_PERSONAL_ACCESS_TOKEN
# environment variable and is never written to a file.
provider "azuredevops" {
  org_service_url = var.azure_devops_org_url
}
