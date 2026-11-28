provider "azurerm" {
  features {}

  # azurerm 5 registers no resource providers by default, so name the ones this example needs:
  # workspaces and custom tables, solutions, and Sentinel onboarding.
  resource_providers_to_register = [
    "Microsoft.OperationalInsights",
    "Microsoft.OperationsManagement",
    "Microsoft.SecurityInsights",
  ]

  storage_use_azuread = true
  use_oidc            = true
}
