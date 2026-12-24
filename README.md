<!--
  Keep the title and badges OUTSIDE the centered <div>: the Terraform Registry's markdown renderer
  does not parse markdown inside an HTML block, so a # heading or [![badge]] in the div renders as
  literal text on the registry. Only the logo (HTML) goes in the div.
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="300">
    </picture>
  </a>
</div>

# Terraform Azure Log Analytics Workspace

Log Analytics workspaces plus their solutions, custom log tables, and Microsoft Sentinel onboarding.

[![CI](https://github.com/libre-devops/terraform-azurerm-log-analytics-workspace/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/terraform-azurerm-log-analytics-workspace/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/libre-devops/terraform-azurerm-log-analytics-workspace?sort=semver&label=release)](https://github.com/libre-devops/terraform-azurerm-log-analytics-workspace/releases/latest)
[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
[![License](https://img.shields.io/github/license/libre-devops/terraform-azurerm-log-analytics-workspace)](./LICENSE)

---

## Overview

Log Analytics workspaces keyed by name, and the pieces that make this more than a workspace wrapper:
per-workspace **solutions**, **custom log tables** (columns sorted for a stable plan), and **Microsoft
Sentinel onboarding**. Sentinel is enabled through `azurerm_sentinel_log_analytics_workspace_onboarding`;
a workspace onboarded that way must not also declare a `SecurityInsights`/`SecurityInsightsFree`
solution (they conflict), which a validation enforces. Custom table names must end in `_CL`. The
resource group is passed by id and parsed. (This module supersedes the separate
`log-analytics-solution` module, which is archived.)

**Local authentication is off** by default: a workspace takes only Microsoft Entra ID authenticated
data and queries and refuses its workspace keys (set `local_authentication_enabled = true` to allow
them; see the upgrade notes).

Every workspace gets a **system-assigned managed identity** by default. A workspace in a Network
Security Perimeter needs a managed identity for intra-perimeter access, and Azure Monitor needs one
to add or update linked storage accounts for saved queries and log alerts. Set
`identity = { type = "UserAssigned", identity_ids = [...] }` for user-assigned identities instead,
or `identity = { type = "None" }` for none. azurerm takes one identity type per workspace, so
`"SystemAssigned, UserAssigned"` is refused. The module assigns the identity no roles.

Public network access for ingestion and for queries is set per workspace with
`internet_ingestion_access_type` and `internet_query_access_type`: `Enabled` (the default),
`Disabled`, or `SecuredByPerimeter` (access governed by an Azure Network Security Perimeter). Every
resource takes optional timeouts: `timeouts` on a workspace, a solution or a custom table (create,
read, update, delete), and `sentinel_timeouts` on a workspace for its Sentinel onboarding (create,
read, delete). A key left unset keeps the provider's default. Every argument and block of the four
resources is exposed.

## Usage

```hcl
module "log_analytics" {
  source  = "libre-devops/log-analytics-workspace/azurerm"
  version = "~> 5.0"

  resource_group_id = module.rg.ids["rg-ldo-uks-prd-001"]
  location          = "uksouth"
  tags              = module.tags.tags

  log_analytics_workspaces = {
    "log-ldo-uks-prd-001" = {
      sku                 = "PerGB2018"
      retention_in_days   = 90
      onboard_to_sentinel = true

      solutions = [
        { solution_name = "ContainerInsights", publisher = "Microsoft", product = "OMSGallery/ContainerInsights" }
      ]

      custom_tables = [
        {
          name    = "MyApp_CL"
          columns = [{ name = "TimeGenerated", type = "dateTime" }, { name = "Message", type = "string" }]
        }
      ]
    }
  }
}
```

## Examples

- [`examples/minimal`](./examples/minimal) - a single workspace with defaults.
- [`examples/complete`](./examples/complete) - a workspace with a system-assigned identity, a solution,
  a custom log table, and Sentinel onboarding.

## Upgrading from 5.3.0

5.4.0 checks `identity_ids` at plan time: it is required for a `UserAssigned` identity type and not
allowed for `None` or `SystemAssigned`. The provider or Azure refused both at apply, so no working
5.3.0 call is affected, and no workspace changes.

## Upgrading from 5.2.0

5.3.0 turns local authentication off by default (`local_authentication_enabled = false`), so a
workspace takes only Microsoft Entra ID authenticated data and queries and refuses its workspace
keys. Microsoft Learn,
[Microsoft Entra authentication for Azure Monitor Logs](https://learn.microsoft.com/azure/azure-monitor/logs/azure-ad-authentication-logs):
the legacy Log Analytics agent and the HTTP Data Collector API authenticate with the workspace key;
opting out of local authentication ensures only telemetry authenticated with managed identities and
Microsoft Entra ID is ingested. Its prerequisite is moving agents to the Azure Monitor Agent.

| Workspace on 5.2.0 | First plan on 5.3.0 | To keep the 5.2.0 result |
|--------------------|---------------------|--------------------------|
| `local_authentication_enabled` unset (keys allowed) | In-place update turning local authentication off | Set `local_authentication_enabled = true` |
| `local_authentication_enabled = false` | No change | Nothing |
| `local_authentication_enabled = true` | No change | Nothing |

Before upgrading, check what still sends with a workspace key: the Log Analytics agent (retired),
the HTTP Data Collector API, and any tool given the `primary_shared_keys` output. The Azure Monitor
Agent, the Logs Ingestion API (data collection rules), diagnostic settings, and Application
Insights with Microsoft Entra ID authentication are unaffected.

## Upgrading from 5.1.1

5.2.0 gives every workspace a system-assigned managed identity unless `identity` is set. Microsoft
Learn's network security perimeter guidance says resources need a managed identity for perimeter
access, and only requests authenticated with a managed identity are allowed within a perimeter;
5.1.1 created workspaces with none.

| Workspace on 5.1.1 | First plan on 5.2.0 | To keep the 5.1.1 result |
|--------------------|---------------------|--------------------------|
| `identity` unset (no identity) | In-place update adding a system-assigned identity | Set `identity = { type = "None" }` |
| `identity = { type = "SystemAssigned" }` | No change | Nothing |
| `identity = { type = "UserAssigned", identity_ids = [...] }` | No change | Nothing |

azurerm changes a workspace's identity in place: the workspace is not replaced, and its data,
resource id and workspace (customer) id stay the same. The new identity is granted no roles.

`identity.type` now accepts `None`, and no longer accepts `"SystemAssigned, UserAssigned"`.
azurerm 5 already refuses that value on a workspace, so no working 5.1.1 call is affected.

## Upgrading from 4.x

Version 5 of this module requires azurerm `>= 5.0.0, < 6.0.0`. A caller must change:

| 4.x input (in `log_analytics_workspaces`) | 5.x input | Change |
|-------------------------------------------|-----------|--------|
| `internet_ingestion_enabled` (bool) | `internet_ingestion_access_type` (string) | `true` becomes `"Enabled"`, `false` becomes `"Disabled"` |
| `internet_query_enabled` (bool) | `internet_query_access_type` (string) | `true` becomes `"Enabled"`, `false` becomes `"Disabled"` |

azurerm 5 removed the two booleans in favour of the access types, which also accept
`SecuredByPerimeter`. Terraform would normally drop an object key the type does not declare without
an error, so an old `internet_ingestion_enabled = false` left in place would quietly fall back to
`Enabled` and reopen public access. The module therefore still declares both old keys, only to fail
the plan with a message naming the new inputs when either is set. The timeout inputs are new and
optional.

The module's validation now matches azurerm's: `sku` no longer accepts `Free`, and
`retention_in_days` must be 30 to 730. azurerm rejected both already, so no working 4.x call is
affected.

azurerm 5 also registers no resource providers by default. The subscription needs
`Microsoft.OperationalInsights` registered (workspaces and custom tables), plus
`Microsoft.OperationsManagement` for solutions and `Microsoft.SecurityInsights` for Sentinel; list
them in the provider's `resource_providers_to_register`, as the examples do.

## Terraform policy

[`policies`](./policies) holds [Terraform policies](https://developer.hashicorp.com/terraform/policy) for
the resources this module manages. In an HCP Terraform or Terraform Enterprise policy set they check
every plan, whichever module or resource block a resource comes from.

| Policy | Resource | What it asks for |
|--------|----------|------------------|
| `workspace_keys_off` | `azurerm_log_analytics_workspace` | Set `local_authentication_enabled` to false, so that a leaked workspace key cannot be used to send false logs. Ignore this only while something still sends logs with a key, such as an old agent, or a Container Apps environment that writes straight to the workspace. |
| `logs_kept_90_days` | `azurerm_log_analytics_workspace` | Set `retention_in_days` to 90 or more, so that the logs are still there when an incident is found late. Ignore this if a privacy rule asks for less, or if the tables that matter have a longer retention of their own. |

They warn and never stop a run, and the module works the same without them. To use them, copy the
folder at a release tag into the repository behind your policy set, and raise `enforcement_level` on
the ones that should stop a run. They need Terraform 1.17 or later. `just policy` checks them with
[`tfpolicy`](https://developer.hashicorp.com/terraform/policy/install), and the
[Terraform policy standards](https://libredevops.org/docs/documents/terraform-policy-standards) say how
they are written.

## Developing

Local work needs **PowerShell 7+** and **[`just`](https://github.com/casey/just)**, because the recipes
wrap the [LibreDevOpsHelpers](https://www.powershellgallery.com/packages/LibreDevOpsHelpers)
PowerShell module (the same engine the `libre-devops/terraform-azure` action runs in CI). Install
just with `brew install just`, or `uv tool add rust-just` then `uv run just <recipe>`.

Run `just` to list recipes: `just update-ldo-pwsh` (install or force-update LibreDevOpsHelpers from
PSGallery), `just validate`, `just scan` (Trivy only), `just pwsh-analyze` (PSScriptAnalyzer only),
`just schema-coverage` (every provider argument and block exposed; needs uv), `just plan`,
`just apply`, `just destroy`, `just e2e`, `just test`, `just policy` (the Terraform policies and
their tests; needs tfpolicy), and `just docs` (the plan/apply/destroy recipes mirror the action,
including the storage firewall dance; `just e2e` applies an example then always destroys it,
defaulting to `minimal`, so nothing is left running). Releasing is also `just`:
`just increment-release [patch|minor|major]` bumps, tags, and publishes a GitHub release, and the
Terraform Registry picks up the tag.

## Security scan exceptions

This module is scanned with [Trivy](https://github.com/aquasecurity/trivy); HIGH and CRITICAL
findings fail the build. Any waiver is a deliberate, reviewed decision, never a way to quiet a
finding that should be fixed. Waivers live in [`.trivyignore.yaml`](./.trivyignore.yaml) (the
machine-applied source of truth, passed to Trivy with `--ignorefile`) and are mirrored in the table
below so the reason is auditable.

| Trivy ID | Resource | Finding | Justification |
|----------|----------|---------|---------------|
| _None_   |          |         |               |

To add an exception: add an entry to `.trivyignore.yaml` (`id`, optional `paths` to scope it, and a
`statement` recording why), then add a matching row here. Where the finding is out of this module's
scope, point the justification at the Libre DevOps module that does address it (for example the
private-endpoint module). Both the file and this table are reviewed in the pull request.

## Reference

The Requirements, Providers, Inputs, Outputs, and Resources below are generated by `terraform-docs`.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | >= 5.0.0, < 6.0.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_azurerm"></a> [azurerm](#provider\_azurerm) | >= 5.0.0, < 6.0.0 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [azurerm_log_analytics_solution.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/log_analytics_solution) | resource |
| [azurerm_log_analytics_workspace.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/log_analytics_workspace) | resource |
| [azurerm_log_analytics_workspace_table_custom_log.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/log_analytics_workspace_table_custom_log) | resource |
| [azurerm_sentinel_log_analytics_workspace_onboarding.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/sentinel_log_analytics_workspace_onboarding) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_location"></a> [location](#input\_location) | Azure region for the workspaces and their solutions. | `string` | n/a | yes |
| <a name="input_log_analytics_workspaces"></a> [log\_analytics\_workspaces](#input\_log\_analytics\_workspaces) | Log Analytics workspaces to create, keyed by workspace name. Each workspace may also declare<br/>solutions, custom log tables, and whether to onboard to Microsoft Sentinel.<br/><br/>Sentinel: set onboard\_to\_sentinel = true to enable Sentinel via the onboarding resource. A workspace<br/>onboarded that way must NOT also list a SecurityInsights or SecurityInsightsFree solution (they<br/>conflict); use one path or the other.<br/><br/>Custom table names must end in \_CL, and each custom table needs at least one column.<br/><br/>Public network access: internet\_ingestion\_access\_type and internet\_query\_access\_type take Enabled<br/>(the default), Disabled, or SecuredByPerimeter (access governed by a Network Security Perimeter).<br/><br/>Local authentication: off by default (local\_authentication\_enabled = false), so the workspace<br/>takes only Microsoft Entra ID authenticated data and queries, and refuses its workspace keys.<br/>The legacy Log Analytics agent and the HTTP Data Collector API authenticate with those keys and<br/>stop working; the Azure Monitor Agent, the Logs Ingestion API, diagnostic settings and<br/>Application Insights with Entra ID keep working. Set local\_authentication\_enabled = true to<br/>allow the keys again.<br/><br/>Identity: each workspace gets a system-assigned managed identity unless identity is set. A<br/>workspace in a Network Security Perimeter needs a managed identity for intra-perimeter access,<br/>and Azure Monitor needs one to add or update linked storage accounts. Set<br/>identity = { type = "UserAssigned", identity\_ids = [...] } for user-assigned identities, or<br/>identity = { type = "None" } for none. azurerm takes one type per workspace, so<br/>"SystemAssigned, UserAssigned" is refused.<br/><br/>Timeouts: timeouts (on the workspace, each solution and each custom table) takes optional create,<br/>read, update and delete durations, and sentinel\_timeouts (on the Sentinel onboarding) takes<br/>create, read and delete, for example "30m". Any left unset keep the provider default. | <pre>map(object({<br/>    sku                                = optional(string, "PerGB2018")<br/>    retention_in_days                  = optional(number, 90)<br/>    daily_quota_gb                     = optional(number)<br/>    allow_resource_only_permissions    = optional(bool, true)<br/>    local_authentication_enabled       = optional(bool, false)<br/>    cmk_for_query_forced               = optional(bool)<br/>    reservation_capacity_in_gb_per_day = optional(number)<br/>    internet_ingestion_access_type     = optional(string, "Enabled")<br/>    internet_query_access_type         = optional(string, "Enabled")<br/>    # Renamed in 5.0.0. Kept only so that a 4.x value fails loudly: Terraform drops undeclared keys<br/>    # without a word, which would silently turn public access back on.<br/>    internet_ingestion_enabled              = optional(bool)<br/>    internet_query_enabled                  = optional(bool)<br/>    data_collection_rule_id                 = optional(string)<br/>    immediate_data_purge_on_30_days_enabled = optional(bool)<br/><br/>    # Identity. Unset means SystemAssigned; type "None" means no identity.<br/>    identity = optional(object({<br/>      type         = string<br/>      identity_ids = optional(list(string), [])<br/>    }))<br/><br/>    timeouts = optional(object({<br/>      create = optional(string)<br/>      read   = optional(string)<br/>      update = optional(string)<br/>      delete = optional(string)<br/>    }), {})<br/><br/>    onboard_to_sentinel                   = optional(bool, false)<br/>    sentinel_customer_managed_key_enabled = optional(bool, false)<br/>    sentinel_timeouts = optional(object({<br/>      create = optional(string)<br/>      read   = optional(string)<br/>      delete = optional(string)<br/>    }), {})<br/><br/>    solutions = optional(list(object({<br/>      solution_name  = string<br/>      publisher      = string<br/>      product        = string<br/>      promotion_code = optional(string, "")<br/>      timeouts = optional(object({<br/>        create = optional(string)<br/>        read   = optional(string)<br/>        update = optional(string)<br/>        delete = optional(string)<br/>      }), {})<br/>    })), [])<br/><br/>    custom_tables = optional(list(object({<br/>      name                    = string<br/>      description             = optional(string)<br/>      display_name            = optional(string)<br/>      plan                    = optional(string)<br/>      retention_in_days       = optional(number)<br/>      total_retention_in_days = optional(number)<br/>      columns = list(object({<br/>        name         = string<br/>        type         = string<br/>        description  = optional(string)<br/>        display_name = optional(string)<br/>      }))<br/>      timeouts = optional(object({<br/>        create = optional(string)<br/>        read   = optional(string)<br/>        update = optional(string)<br/>        delete = optional(string)<br/>      }), {})<br/>    })), [])<br/>  }))</pre> | `{}` | no |
| <a name="input_resource_group_id"></a> [resource\_group\_id](#input\_resource\_group\_id) | Resource id of the resource group to create the workspaces in. The name and subscription are parsed from it (pass the rg module's ids output). | `string` | n/a | yes |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags to apply to the workspaces and solutions. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_custom_table_ids"></a> [custom\_table\_ids](#output\_custom\_table\_ids) | Map of "<workspace>\|<table>" to the custom log table id. |
| <a name="output_identity_principal_ids"></a> [identity\_principal\_ids](#output\_identity\_principal\_ids) | Map of workspace name to its system-assigned identity principal id. Every workspace has one by default; a workspace with identity type None or UserAssigned has none. |
| <a name="output_primary_shared_keys"></a> [primary\_shared\_keys](#output\_primary\_shared\_keys) | Map of workspace name to its primary shared key. With local authentication off (the default), the workspace refuses this key. |
| <a name="output_resource_group_name"></a> [resource\_group\_name](#output\_resource\_group\_name) | Resource group name parsed from resource\_group\_id. |
| <a name="output_secondary_shared_keys"></a> [secondary\_shared\_keys](#output\_secondary\_shared\_keys) | Map of workspace name to its secondary shared key. With local authentication off (the default), the workspace refuses this key. |
| <a name="output_sentinel_onboarding_ids"></a> [sentinel\_onboarding\_ids](#output\_sentinel\_onboarding\_ids) | Map of workspace name to its Sentinel onboarding id (only onboarded workspaces). |
| <a name="output_solution_ids"></a> [solution\_ids](#output\_solution\_ids) | Map of "<workspace>\|<solution>" to the solution id. |
| <a name="output_subscription_id"></a> [subscription\_id](#output\_subscription\_id) | Subscription id parsed from resource\_group\_id. |
| <a name="output_tags"></a> [tags](#output\_tags) | The tags applied to the workspaces. |
| <a name="output_workspace_guids"></a> [workspace\_guids](#output\_workspace\_guids) | Map of workspace name to its workspace (customer) id GUID. |
| <a name="output_workspace_ids"></a> [workspace\_ids](#output\_workspace\_ids) | Map of workspace name to its resource id. |
| <a name="output_workspace_ids_zipmap"></a> [workspace\_ids\_zipmap](#output\_workspace\_ids\_zipmap) | Map of workspace name to a { name, id } object, for passing where both are needed together. |
| <a name="output_workspace_names"></a> [workspace\_names](#output\_workspace\_names) | The workspace names. |
<!-- END_TF_DOCS -->
