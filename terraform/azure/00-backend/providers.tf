provider "azurerm" {
  features {}

  # null => ARM_SUBSCRIPTION_ID env var, then the az CLI default subscription.
  # Required for plan/apply, not for `terraform validate`.
  subscription_id = var.subscription_id

  # 5.x registers no Resource Providers by default ("none"). Register only what this folder needs.
  resource_providers_to_register = var.resource_providers_to_register

  # Shared keys are disabled on the state account, so any data-plane call must use Entra ID.
  storage_use_azuread = true
}
