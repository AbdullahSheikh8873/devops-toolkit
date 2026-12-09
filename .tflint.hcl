# TFLint configuration shared by every Terraform folder.
# Run from a service folder:
#   tflint --init   --config "$(git rev-parse --show-toplevel)/.tflint.hcl"
#   tflint          --config "$(git rev-parse --show-toplevel)/.tflint.hcl"
# Set GITHUB_TOKEN before `tflint --init` to avoid GitHub API rate limits.

config {
  format           = "compact"
  call_module_type = "local"
  force            = false
}

# Core Terraform language rules (naming, typed variables, documented outputs, ...)
plugin "terraform" {
  enabled = true
  preset  = "recommended"
}

plugin "aws" {
  enabled = true
  version = "0.50.0"
  source  = "github.com/terraform-linters/tflint-ruleset-aws"
  # deep_check calls AWS APIs and needs credentials: keep it off for template validation.
  deep_check = false
}

plugin "azurerm" {
  enabled = true
  version = "0.33.0"
  source  = "github.com/terraform-linters/tflint-ruleset-azurerm"
}

# CONVENTIONS.md: every variable has a type and description, every output a description.
rule "terraform_typed_variables" {
  enabled = true
}

rule "terraform_documented_variables" {
  enabled = true
}

rule "terraform_documented_outputs" {
  enabled = true
}

rule "terraform_naming_convention" {
  enabled = true
  format  = "snake_case"
}

rule "terraform_standard_module_structure" {
  enabled = true
}
