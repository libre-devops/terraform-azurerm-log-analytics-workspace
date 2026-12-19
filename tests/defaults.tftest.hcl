# Plan-time tests for the module. The azurerm provider is mocked, so no credentials, no
# features block, and no cloud calls are needed:
#   terraform init -backend=false && terraform test

mock_provider "azurerm" {}

variables {
  resource_group_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001"
  location          = "uksouth"

  log_analytics_workspaces = {
    "log-ldo-uks-tst-001" = {
      sku               = "PerGB2018"
      retention_in_days = 30
    }
  }
}

run "creates_workspace_with_secure_defaults" {
  command = plan

  assert {
    condition     = azurerm_log_analytics_workspace.this["log-ldo-uks-tst-001"].allow_resource_only_permissions == true
    error_message = "allow_resource_only_permissions should default to true."
  }

  assert {
    condition     = azurerm_log_analytics_workspace.this["log-ldo-uks-tst-001"].local_authentication_enabled == false
    error_message = "Local (workspace key) authentication should be off by default."
  }

  assert {
    condition     = output.resource_group_name == "rg-ldo-uks-tst-001"
    error_message = "resource_group_name should be parsed from resource_group_id."
  }
}

run "bundles_solutions_tables_and_sentinel" {
  command = plan

  variables {
    log_analytics_workspaces = {
      "log-ldo-uks-tst-002" = {
        onboard_to_sentinel = true
        solutions = [
          { solution_name = "ContainerInsights", publisher = "Microsoft", product = "OMSGallery/ContainerInsights" }
        ]
        custom_tables = [
          {
            name    = "MyApp_CL"
            columns = [{ name = "Message", type = "string" }, { name = "TimeGenerated", type = "dateTime" }]
          }
        ]
      }
    }
  }

  assert {
    condition     = length(azurerm_log_analytics_solution.this) == 1 && length(azurerm_log_analytics_workspace_table_custom_log.this) == 1 && length(azurerm_sentinel_log_analytics_workspace_onboarding.this) == 1
    error_message = "A solution, a custom table, and a Sentinel onboarding should each be created."
  }
}

run "rejects_sentinel_with_security_insights_solution" {
  command = plan

  variables {
    log_analytics_workspaces = {
      "log-ldo-uks-tst-003" = {
        onboard_to_sentinel = true
        solutions           = [{ solution_name = "SecurityInsights", publisher = "Microsoft", product = "OMSGallery/SecurityInsights" }]
      }
    }
  }

  expect_failures = [var.log_analytics_workspaces]
}

run "rejects_custom_table_without_cl_suffix" {
  command = plan

  variables {
    log_analytics_workspaces = {
      "log-ldo-uks-tst-004" = {
        custom_tables = [{ name = "MyApp", columns = [{ name = "Message", type = "string" }] }]
      }
    }
  }

  expect_failures = [var.log_analytics_workspaces]
}

run "rejects_invalid_sku" {
  command = plan

  variables {
    log_analytics_workspaces = {
      "log-ldo-uks-tst-005" = { sku = "SuperDuper" }
    }
  }

  expect_failures = [var.log_analytics_workspaces]
}

# azurerm 5 replaced the internet_ingestion_enabled and internet_query_enabled booleans with the
# internet_ingestion_access_type and internet_query_access_type strings.
run "internet_access_types_default_to_enabled" {
  command = plan

  assert {
    condition     = azurerm_log_analytics_workspace.this["log-ldo-uks-tst-001"].internet_ingestion_access_type == "Enabled"
    error_message = "internet_ingestion_access_type should default to Enabled."
  }

  assert {
    condition     = azurerm_log_analytics_workspace.this["log-ldo-uks-tst-001"].internet_query_access_type == "Enabled"
    error_message = "internet_query_access_type should default to Enabled."
  }
}

run "passes_internet_access_types_through" {
  command = plan

  variables {
    log_analytics_workspaces = {
      "log-ldo-uks-tst-006" = {
        internet_ingestion_access_type = "Disabled"
        internet_query_access_type     = "SecuredByPerimeter"
      }
    }
  }

  assert {
    condition     = azurerm_log_analytics_workspace.this["log-ldo-uks-tst-006"].internet_ingestion_access_type == "Disabled"
    error_message = "internet_ingestion_access_type should reach the workspace."
  }

  assert {
    condition     = azurerm_log_analytics_workspace.this["log-ldo-uks-tst-006"].internet_query_access_type == "SecuredByPerimeter"
    error_message = "internet_query_access_type should reach the workspace."
  }
}

run "rejects_invalid_internet_access_type" {
  command = plan

  variables {
    log_analytics_workspaces = {
      "log-ldo-uks-tst-007" = { internet_query_access_type = "Private" }
    }
  }

  expect_failures = [var.log_analytics_workspaces]
}

run "passes_timeouts_through" {
  command = plan

  variables {
    log_analytics_workspaces = {
      "log-ldo-uks-tst-008" = {
        timeouts            = { create = "45m", delete = "50m" }
        onboard_to_sentinel = true
        sentinel_timeouts   = { create = "40m" }
        solutions = [
          { solution_name = "ContainerInsights", publisher = "Microsoft", product = "OMSGallery/ContainerInsights", timeouts = { update = "35m" } }
        ]
        custom_tables = [
          { name = "MyApp_CL", columns = [{ name = "Message", type = "string" }], timeouts = { read = "10m" } }
        ]
      }
    }
  }

  assert {
    condition     = azurerm_log_analytics_workspace.this["log-ldo-uks-tst-008"].timeouts.create == "45m" && azurerm_log_analytics_workspace.this["log-ldo-uks-tst-008"].timeouts.delete == "50m"
    error_message = "The workspace timeouts should reach the workspace."
  }

  assert {
    condition     = azurerm_log_analytics_workspace.this["log-ldo-uks-tst-008"].timeouts.read == null
    error_message = "A workspace timeout left unset should stay null, so the provider default applies."
  }

  assert {
    condition     = azurerm_sentinel_log_analytics_workspace_onboarding.this["log-ldo-uks-tst-008"].timeouts.create == "40m"
    error_message = "sentinel_timeouts should reach the Sentinel onboarding."
  }

  assert {
    condition     = azurerm_log_analytics_solution.this["log-ldo-uks-tst-008|ContainerInsights"].timeouts.update == "35m"
    error_message = "A solution's timeouts should reach the solution."
  }

  assert {
    condition     = azurerm_log_analytics_workspace_table_custom_log.this["log-ldo-uks-tst-008|MyApp_CL"].timeouts.read == "10m"
    error_message = "A custom table's timeouts should reach the table."
  }
}

run "rejects_the_4x_internet_flags" {
  command = plan

  variables {
    log_analytics_workspaces = {
      "log-ldo-uks-tst-006" = { internet_ingestion_enabled = false }
    }
  }

  expect_failures = [var.log_analytics_workspaces]
}

run "rejects_retention_below_30_days" {
  command = plan

  variables {
    log_analytics_workspaces = {
      "log-ldo-uks-tst-007" = { retention_in_days = 7 }
    }
  }

  expect_failures = [var.log_analytics_workspaces]
}

# 5.2.0: every workspace gets a system-assigned identity unless the caller says otherwise. A
# workspace in a Network Security Perimeter needs a managed identity for intra-perimeter access.
run "identity_defaults_to_system_assigned" {
  command = plan

  assert {
    condition     = length(azurerm_log_analytics_workspace.this["log-ldo-uks-tst-001"].identity) == 1
    error_message = "A workspace with identity unset should get an identity block."
  }

  assert {
    condition     = azurerm_log_analytics_workspace.this["log-ldo-uks-tst-001"].identity[0].type == "SystemAssigned"
    error_message = "A workspace with identity unset should get a SystemAssigned identity."
  }

  assert {
    condition     = length(azurerm_log_analytics_workspace.this["log-ldo-uks-tst-001"].identity[0].identity_ids) == 0
    error_message = "The default SystemAssigned identity should carry no identity_ids."
  }
}

run "identity_none_opts_out" {
  command = plan

  variables {
    log_analytics_workspaces = {
      "log-ldo-uks-tst-009" = { identity = { type = "None" } }
    }
  }

  assert {
    condition     = length(azurerm_log_analytics_workspace.this["log-ldo-uks-tst-009"].identity) == 0
    error_message = "identity = { type = \"None\" } should leave the identity block out."
  }
}

run "identity_system_assigned_set_explicitly_matches_the_default" {
  command = plan

  variables {
    log_analytics_workspaces = {
      "log-ldo-uks-tst-010" = { identity = { type = "SystemAssigned" } }
    }
  }

  assert {
    condition     = length(azurerm_log_analytics_workspace.this["log-ldo-uks-tst-010"].identity) == 1 && azurerm_log_analytics_workspace.this["log-ldo-uks-tst-010"].identity[0].type == "SystemAssigned"
    error_message = "An explicit SystemAssigned identity should reach the workspace as before."
  }

  assert {
    condition     = length(azurerm_log_analytics_workspace.this["log-ldo-uks-tst-010"].identity[0].identity_ids) == 0
    error_message = "An explicit SystemAssigned identity should carry no identity_ids, the same as the default."
  }
}

run "identity_user_assigned_passes_through" {
  command = plan

  variables {
    log_analytics_workspaces = {
      "log-ldo-uks-tst-011" = {
        identity = {
          type         = "UserAssigned"
          identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-ldo-uks-tst-001"]
        }
      }
    }
  }

  assert {
    condition     = length(azurerm_log_analytics_workspace.this["log-ldo-uks-tst-011"].identity) == 1 && azurerm_log_analytics_workspace.this["log-ldo-uks-tst-011"].identity[0].type == "UserAssigned"
    error_message = "A caller's UserAssigned identity should reach the workspace unchanged."
  }

  assert {
    condition     = azurerm_log_analytics_workspace.this["log-ldo-uks-tst-011"].identity[0].identity_ids == toset(["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-ldo-uks-tst-001"])
    error_message = "A caller's identity_ids should reach the workspace unchanged."
  }
}

# azurerm takes one identity type per workspace; the combined type fails in the provider, so the
# module refuses it first with a clearer message.
run "rejects_combined_identity_type" {
  command = plan

  variables {
    log_analytics_workspaces = {
      "log-ldo-uks-tst-012" = { identity = { type = "SystemAssigned, UserAssigned" } }
    }
  }

  expect_failures = [var.log_analytics_workspaces]
}

run "rejects_user_assigned_identity_without_identity_ids" {
  command = plan

  variables {
    log_analytics_workspaces = {
      "log-ldo-uks-tst-014" = { identity = { type = "UserAssigned" } }
    }
  }

  expect_failures = [var.log_analytics_workspaces]
}

run "rejects_identity_ids_with_identity_type_system_assigned" {
  command = plan

  variables {
    log_analytics_workspaces = {
      "log-ldo-uks-tst-015" = {
        identity = {
          type         = "SystemAssigned"
          identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-ldo-uks-tst-001"]
        }
      }
    }
  }

  expect_failures = [var.log_analytics_workspaces]
}

run "rejects_unknown_identity_type" {
  command = plan

  variables {
    log_analytics_workspaces = {
      "log-ldo-uks-tst-013" = { identity = { type = "Managed" } }
    }
  }

  expect_failures = [var.log_analytics_workspaces]
}

run "local_authentication_can_be_turned_on" {
  command = plan

  variables {
    log_analytics_workspaces = {
      "log-ldo-uks-tst-001" = {
        sku                          = "PerGB2018"
        retention_in_days            = 30
        local_authentication_enabled = true
      }
    }
  }

  assert {
    condition     = azurerm_log_analytics_workspace.this["log-ldo-uks-tst-001"].local_authentication_enabled == true
    error_message = "local_authentication_enabled = true should allow workspace keys again."
  }
}
