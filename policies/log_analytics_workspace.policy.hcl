# The secure defaults of this module's Log Analytics workspaces. In an HCP Terraform or Terraform Enterprise
# policy set they check every azurerm_log_analytics_workspace in a plan, whichever module or resource block it
# comes from.
policy {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 5.0.0, < 6.0.0"
    }
  }
}

resource_policy "azurerm_log_analytics_workspace" "workspace_keys_off" {
  enforcement_level = "advisory"

  enforce {
    condition     = attrs.local_authentication_enabled == false
    error_message = "Set local_authentication_enabled to false, so that a leaked workspace key cannot be used to send false logs. Ignore this only while something still sends logs with a key, such as an old agent, or a Container Apps environment that writes straight to the workspace."
  }
}

resource_policy "azurerm_log_analytics_workspace" "logs_kept_90_days" {
  enforcement_level = "advisory"

  enforce {
    condition     = attrs.retention_in_days != null ? attrs.retention_in_days >= 90 : false
    error_message = "Set retention_in_days to 90 or more, so that the logs are still there when an incident is found late. Ignore this if a privacy rule asks for less, or if the tables that matter have a longer retention of their own."
  }
}
