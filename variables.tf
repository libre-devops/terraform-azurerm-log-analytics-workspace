variable "location" {
  description = "Azure region for the workspaces and their solutions."
  type        = string
}

variable "log_analytics_workspaces" {
  description = <<-EOT
    Log Analytics workspaces to create, keyed by workspace name. Each workspace may also declare
    solutions, custom log tables, and whether to onboard to Microsoft Sentinel.

    Sentinel: set onboard_to_sentinel = true to enable Sentinel via the onboarding resource. A workspace
    onboarded that way must NOT also list a SecurityInsights or SecurityInsightsFree solution (they
    conflict); use one path or the other.

    Custom table names must end in _CL, and each custom table needs at least one column.

    Public network access: internet_ingestion_access_type and internet_query_access_type take Enabled
    (the default), Disabled, or SecuredByPerimeter (access governed by a Network Security Perimeter).

    Local authentication: off by default (local_authentication_enabled = false), so the workspace
    takes only Microsoft Entra ID authenticated data and queries, and refuses its workspace keys.
    The legacy Log Analytics agent and the HTTP Data Collector API authenticate with those keys and
    stop working; the Azure Monitor Agent, the Logs Ingestion API, diagnostic settings and
    Application Insights with Entra ID keep working. Set local_authentication_enabled = true to
    allow the keys again.

    Identity: each workspace gets a system-assigned managed identity unless identity is set. A
    workspace in a Network Security Perimeter needs a managed identity for intra-perimeter access,
    and Azure Monitor needs one to add or update linked storage accounts. Set
    identity = { type = "UserAssigned", identity_ids = [...] } for user-assigned identities, or
    identity = { type = "None" } for none. azurerm takes one type per workspace, so
    "SystemAssigned, UserAssigned" is refused.

    Timeouts: timeouts (on the workspace, each solution and each custom table) takes optional create,
    read, update and delete durations, and sentinel_timeouts (on the Sentinel onboarding) takes
    create, read and delete, for example "30m". Any left unset keep the provider default.
  EOT
  type = map(object({
    sku                                = optional(string, "PerGB2018")
    retention_in_days                  = optional(number, 90)
    daily_quota_gb                     = optional(number)
    allow_resource_only_permissions    = optional(bool, true)
    local_authentication_enabled       = optional(bool, false)
    cmk_for_query_forced               = optional(bool)
    reservation_capacity_in_gb_per_day = optional(number)
    internet_ingestion_access_type     = optional(string, "Enabled")
    internet_query_access_type         = optional(string, "Enabled")
    # Renamed in 5.0.0. Kept only so that a 4.x value fails loudly: Terraform drops undeclared keys
    # without a word, which would silently turn public access back on.
    internet_ingestion_enabled              = optional(bool)
    internet_query_enabled                  = optional(bool)
    data_collection_rule_id                 = optional(string)
    immediate_data_purge_on_30_days_enabled = optional(bool)

    # Identity. Unset means SystemAssigned; type "None" means no identity.
    identity = optional(object({
      type         = string
      identity_ids = optional(list(string), [])
    }))

    timeouts = optional(object({
      create = optional(string)
      read   = optional(string)
      update = optional(string)
      delete = optional(string)
    }), {})

    onboard_to_sentinel                   = optional(bool, false)
    sentinel_customer_managed_key_enabled = optional(bool, false)
    sentinel_timeouts = optional(object({
      create = optional(string)
      read   = optional(string)
      delete = optional(string)
    }), {})

    solutions = optional(list(object({
      solution_name  = string
      publisher      = string
      product        = string
      promotion_code = optional(string, "")
      timeouts = optional(object({
        create = optional(string)
        read   = optional(string)
        update = optional(string)
        delete = optional(string)
      }), {})
    })), [])

    custom_tables = optional(list(object({
      name                    = string
      description             = optional(string)
      display_name            = optional(string)
      plan                    = optional(string)
      retention_in_days       = optional(number)
      total_retention_in_days = optional(number)
      columns = list(object({
        name         = string
        type         = string
        description  = optional(string)
        display_name = optional(string)
      }))
      timeouts = optional(object({
        create = optional(string)
        read   = optional(string)
        update = optional(string)
        delete = optional(string)
      }), {})
    })), [])
  }))
  default = {}

  validation {
    condition     = alltrue([for ws in values(var.log_analytics_workspaces) : contains(["PerNode", "Premium", "Standard", "Standalone", "Unlimited", "CapacityReservation", "PerGB2018", "LACluster"], ws.sku)])
    error_message = "Each workspace sku must be one azurerm accepts: PerGB2018 (the default), CapacityReservation, LACluster, PerNode, Standalone, Unlimited, or Premium and Standard for existing workspaces only."
  }

  validation {
    # Default is 90 days (a sensible security baseline; the module raises it above Azure's 30). Azure
    # accepts 7 to 730 days. Trivy has no Log Analytics checks, so this guard lives in the module.
    condition     = alltrue([for ws in values(var.log_analytics_workspaces) : ws.retention_in_days >= 30 && ws.retention_in_days <= 730])
    error_message = "Each workspace retention_in_days must be between 30 and 730."
  }

  validation {
    # azurerm's workspace identity takes SystemAssigned or UserAssigned, never both; None is the
    # module's opt-out and leaves the identity block out.
    condition     = alltrue([for ws in values(var.log_analytics_workspaces) : ws.identity == null ? true : contains(["None", "SystemAssigned", "UserAssigned"], ws.identity.type)])
    error_message = "identity.type must be None, SystemAssigned or UserAssigned (leave identity unset for SystemAssigned). azurerm does not accept \"SystemAssigned, UserAssigned\" on a workspace."
  }

  validation {
    condition = alltrue([
      for ws in values(var.log_analytics_workspaces) : ws.identity == null ? true : (
        strcontains(try(ws.identity.type, ""), "UserAssigned") ? length(coalesce(try(ws.identity.identity_ids, null), [])) > 0 : length(coalesce(try(ws.identity.identity_ids, null), [])) == 0
      )
    ])
    error_message = "identity_ids is required for a UserAssigned identity type and not allowed for None or SystemAssigned."
  }

  validation {
    condition = alltrue([
      for ws in values(var.log_analytics_workspaces) : alltrue([
        for t in [ws.internet_ingestion_access_type, ws.internet_query_access_type] : contains(["Enabled", "Disabled", "SecuredByPerimeter"], t)
      ])
    ])
    error_message = "Each workspace internet_ingestion_access_type and internet_query_access_type must be Enabled, Disabled, or SecuredByPerimeter."
  }

  validation {
    condition     = alltrue([for ws in values(var.log_analytics_workspaces) : ws.internet_ingestion_enabled == null && ws.internet_query_enabled == null])
    error_message = "internet_ingestion_enabled and internet_query_enabled were renamed in 5.0.0 (azurerm 5): use internet_ingestion_access_type and internet_query_access_type, where true is \"Enabled\" and false is \"Disabled\"."
  }

  validation {
    condition = alltrue([
      for ws in values(var.log_analytics_workspaces) : ws.onboard_to_sentinel ? !anytrue([
        for s in ws.solutions : contains(local.sentinel_solution_names, s.solution_name)
      ]) : true
    ])
    error_message = "A workspace onboarded to Sentinel (onboard_to_sentinel = true) must not also declare a SecurityInsights or SecurityInsightsFree solution; onboarding and the solution are mutually exclusive."
  }

  validation {
    condition = alltrue([
      for ws in values(var.log_analytics_workspaces) : alltrue([
        for t in ws.custom_tables : endswith(t.name, "_CL")
      ])
    ])
    error_message = "Custom log table names must end in _CL (Azure requirement for custom log tables)."
  }

  validation {
    condition = alltrue([
      for ws in values(var.log_analytics_workspaces) : alltrue([
        for t in ws.custom_tables : length(t.columns) > 0
      ])
    ])
    error_message = "Each custom table needs at least one column."
  }
}

variable "resource_group_id" {
  description = "Resource id of the resource group to create the workspaces in. The name and subscription are parsed from it (pass the rg module's ids output)."
  type        = string

  validation {
    condition     = try(provider::azurerm::parse_resource_id(var.resource_group_id).resource_type, "") == "resourceGroups"
    error_message = "resource_group_id must be a resource group id of the form /subscriptions/<sub>/resourceGroups/<name>."
  }
}

variable "tags" {
  description = "Tags to apply to the workspaces and solutions."
  type        = map(string)
  default     = {}
}
