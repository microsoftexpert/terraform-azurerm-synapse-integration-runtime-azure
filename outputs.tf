###############################################################################
# Outputs -- azurerm_synapse_integration_runtime_azure
#   The Resource ID first, then identity and compute, then the facts that are
#   consequential, invisible in state, and inferable from nothing else.
#
#   This resource holds no secret and emits none -- unlike its self-hosted
#   sibling, which reads two unredacted authorization keys on every refresh.
###############################################################################

output "id" {
  description = "Resource ID of the integration runtime. Emitted first. Shape: /subscriptions/SUB/resourceGroups/RG/providers/Microsoft.Synapse/workspaces/WORKSPACE/integrationRuntimes/NAME. A pipeline references a runtime by NAME rather than by this ID, so the value is mostly for locks, role assignments and review."
  value       = azurerm_synapse_integration_runtime_azure.this.id
}

output "name" {
  description = "Name of the integration runtime, as created. Immutable -- ForceNew. This is the string a pipeline activity names when it selects a runtime, which makes it the real interface of this module."
  value       = azurerm_synapse_integration_runtime_azure.this.name
}

output "synapse_workspace_id" {
  description = "Resource ID of the parent Synapse workspace. Immutable -- ForceNew. Rebuilt by the provider from the runtime's own Resource ID on every read rather than echoed from the input, so this is Azure's view of the placement."
  value       = azurerm_synapse_integration_runtime_azure.this.synapse_workspace_id
}

output "synapse_workspace_name" {
  description = "Name of the parent Synapse workspace, parsed from the workspace Resource ID the provider reads back. Derived locally by splitting that ID; it is not a field Azure returns for this record, and it is emitted so a composition can label the runtime without re-parsing the ID."
  value       = element(split("/", azurerm_synapse_integration_runtime_azure.this.synapse_workspace_id), length(split("/", azurerm_synapse_integration_runtime_azure.this.synapse_workspace_id)) - 1)
}

output "resource_group_name" {
  description = "Resource group holding the parent Synapse workspace, parsed from the workspace Resource ID. The runtime has no resource group of its own; it is a child record of the workspace."
  value       = element(split("/", azurerm_synapse_integration_runtime_azure.this.synapse_workspace_id), 4)
}

###############################################################################
# Where and how the compute runs
###############################################################################

output "location" {
  description = "Where the managed compute runs, as Azure holds it -- either the literal \"AutoResolve\" or a normalised region such as \"eastus2\". Immutable -- ForceNew. The provider normalises a region before sending it and suppresses diffs on the normalised form, so \"East US 2\" comes back as \"eastus2\"."
  value       = azurerm_synapse_integration_runtime_azure.this.location
}

output "region_is_resolved_at_run_time" {
  description = "True when location is \"AutoResolve\", which means the compute region is chosen per run from the sink's location rather than fixed by this configuration. Worth reviewing where data residency matters: a true here says the residency decision is made somewhere other than your Terraform."
  value       = azurerm_synapse_integration_runtime_azure.this.location == "AutoResolve"
}

output "compute_type" {
  description = "Shape of the data-flow compute as Azure holds it -- \"General\", \"ComputeOptimized\" or \"MemoryOptimized\". Governs data flows only; a copy activity on this runtime does not use the data-flow compute settings at all."
  value       = azurerm_synapse_integration_runtime_azure.this.compute_type
}

output "core_count" {
  description = "Cores allocated to the data-flow compute, as Azure holds it. One of a closed set -- 8, 16, 32, 48, 80, 144, 272 -- rather than a range, so the steps between sizes are large and a scale-up is a real jump. This is also the field that decides the per-core-hour bill for a warm cluster."
  value       = azurerm_synapse_integration_runtime_azure.this.core_count
}

output "time_to_live_min" {
  description = "How long the data-flow cluster stays warm after an activity, in minutes, as Azure holds it. The provider's default is 0, and the provider validates this field with nothing at all."
  value       = azurerm_synapse_integration_runtime_azure.this.time_to_live_min
}

output "cluster_is_torn_down_after_every_activity" {
  description = "True when time_to_live_min is 0 -- the provider's own default -- meaning no cluster reuse at all. Every data-flow activity then pays a cold start measured in minutes rather than seconds, so a pipeline of many short data flows spends most of its wall-clock time starting clusters. False means a warm cluster, which is faster and is billed for the whole time it stays warm."
  value       = azurerm_synapse_integration_runtime_azure.this.time_to_live_min == 0
}

output "description" {
  description = "The description as Azure holds it. Worth populating with what the record cannot otherwise say: which pipelines are expected to run here, and who owns the cost of a warm cluster. There is no tags argument on this resource to carry either."
  value       = azurerm_synapse_integration_runtime_azure.this.description
}

###############################################################################
# What nothing else will tell you
###############################################################################

output "name_uses_consecutive_dashes" {
  description = "True when the name contains two or more dashes in a row. Emitted rather than rejected, and the reason is a defect in the provider: its name error message states that consecutive dashes are not allowed, and its regular expression PERMITS them -- verified against the pattern itself. This module mirrors the pattern, because a rule the provider does not enforce may be one Azure does not enforce either, and a validation failure would block `terraform destroy` as well as apply. A true here means you are relying on that gap; the self-hosted sibling would reject the same name."
  value       = can(regex("--", azurerm_synapse_integration_runtime_azure.this.name))
}

output "the_two_runtime_types_do_not_share_a_name_rule" {
  description = "Constant true. This resource and azurerm_synapse_integration_runtime_self_hosted carry the SAME name error message and DIFFERENT regular expressions, and each message is wrong about the opposite half. This one enforces a three-character minimum and permits consecutive dashes; the self-hosted one forbids consecutive dashes and accepts a single-character name. A naming convention validated against one is not validated against the other."
  value       = true
}

output "compute_settings_govern_data_flows_only" {
  description = "Constant true. compute_type, core_count and time_to_live_min are all sent inside the data-flow properties of the managed runtime. A pipeline that runs copy activities and no data flow uses this runtime without touching any of them, so tuning them changes nothing for that pipeline -- and a cost investigation that starts here will find nothing to explain."
  value       = true
}

output "creating_this_starts_no_compute" {
  description = "Constant true. This record is a runtime definition. The cluster is started when an activity runs, which means an apply here is fast, costs nothing by itself, and proves nothing about whether the compute can actually start -- a region that cannot host the requested core count fails at run time, not at apply."
  value       = true
}

output "force_new_fields" {
  description = "The fields whose change destroys and recreates this record, verified against the provider source at the pinned 4.x line. All three are declared ForceNew on the resource itself rather than inherited from a shared helper -- unusual, and it means a search of the resource file finds them all. The compute settings and the description update in place."
  value       = ["name", "synapse_workspace_id", "location"]
}

output "fields_azure_returns_on_read" {
  description = "The fields the provider repopulates from the Azure API on every read, and therefore the only fields in which drift can be detected. name and synapse_workspace_id are rebuilt from the runtime's own Resource ID rather than from the response body, so they confirm the ID parsed and nothing more -- which leaves the location, the three compute settings and the description as the genuine drift signals."
  value       = ["name", "synapse_workspace_id", "location", "compute_type", "core_count", "time_to_live_min", "description"]
}

output "this_resource_supports_no_azure_resource_tags" {
  description = "Constant true. azurerm_synapse_integration_runtime_azure exposes no tags argument in the pinned 4.x schema -- confirmed field by field against it -- so this module carries no universal tags tail, and there is nothing here to attach a cost centre or an owner to. Use description for that, and tag the Synapse workspace. The location argument here is where the compute runs, not an ARM resource location."
  value       = true
}
