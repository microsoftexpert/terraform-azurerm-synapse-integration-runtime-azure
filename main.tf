###############################################################################
# terraform-azurerm-synapse-integration-runtime-azure
#   One Azure (fully managed) integration runtime on a Synapse workspace.
#
#   A thin, total renderer. The three compute settings and the description are
#   passed through as supplied, and `null` on any of them means the provider's
#   own default applies -- "General" for compute_type, 8 for core_count, 0 for
#   time_to_live_min, and an absent description.
#
#   Nothing here starts a cluster. This record is a runtime definition; the
#   compute is started when an activity runs.
###############################################################################

resource "azurerm_synapse_integration_runtime_azure" "this" {
  name                 = var.name
  synapse_workspace_id = var.synapse_workspace_id
  location             = var.location

  compute_type     = var.compute_type
  core_count       = var.core_count
  time_to_live_min = var.time_to_live_min

  description = var.description

  dynamic "timeouts" {
    for_each = var.timeouts != null ? [var.timeouts] : []
    content {
      create = timeouts.value.create
      read   = timeouts.value.read
      update = timeouts.value.update
      delete = timeouts.value.delete
    }
  }
}
