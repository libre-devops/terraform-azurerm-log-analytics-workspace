policytest {
  targets = ["log_analytics_workspace.policy.hcl"]
}

# What the module builds when only the required inputs are given.
resource "azurerm_log_analytics_workspace" "module_defaults" {
  attrs = {
    local_authentication_enabled = false
    retention_in_days            = 90
  }
}

resource "azurerm_log_analytics_workspace" "workspace_keys_on" {
  expect_failure = true
  attrs = {
    local_authentication_enabled = true
    retention_in_days            = 90
  }
}

# The provider turns the keys on when the argument is left out.
resource "azurerm_log_analytics_workspace" "workspace_keys_not_set" {
  expect_failure = true
  attrs = {
    local_authentication_enabled = null
    retention_in_days            = 90
  }
}

resource "azurerm_log_analytics_workspace" "longer_retention" {
  attrs = {
    local_authentication_enabled = false
    retention_in_days            = 365
  }
}

resource "azurerm_log_analytics_workspace" "one_day_short" {
  expect_failure = true
  attrs = {
    local_authentication_enabled = false
    retention_in_days            = 89
  }
}

resource "azurerm_log_analytics_workspace" "retention_not_set" {
  expect_failure = true
  attrs = {
    local_authentication_enabled = false
    retention_in_days            = null
  }
}
