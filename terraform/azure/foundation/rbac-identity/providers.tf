provider "azurerm" {
  features {}

  # null => ARM_SUBSCRIPTION_ID env var, then the az CLI default subscription.
  # Required for plan/apply, not for `terraform validate`.
  subscription_id = var.subscription_id

  # 5.x registers no Resource Providers by default ("none"). Register only what this folder needs.
  resource_providers_to_register = var.resource_providers_to_register
}

# Entra ID (app registration for GitHub Actions). Uses the same az CLI / ARM_* credentials;
# the tenant is the one of the signed-in identity.
provider "azuread" {}
