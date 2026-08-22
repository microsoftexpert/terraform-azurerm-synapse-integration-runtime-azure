###############################################################################
# Keystone -- azurerm_synapse_integration_runtime_azure
#   An AZURE (fully managed) integration runtime on a Synapse workspace: the
#   Microsoft-hosted compute a data flow or a copy activity runs on.
#
#   READ THIS FIRST.
#
#   1. THE PROVIDER'S OWN NAME ERROR MESSAGE IS HALF WRONG, AND THIS MODULE
#      MIRRORS THE REGEX RATHER THAN THE MESSAGE. The message says the name may
#      contain "no consecutive dashes". Its regex PERMITS them -- verified
#      against the pattern itself. The same message on the self-hosted sibling
#      is wrong about the opposite half. See name_uses_consecutive_dashes.
#
#   2. `core_count` IS A CLOSED SET, NOT A RANGE. 8, 16, 32, 48, 80, 144 or
#      272. Nothing between those values is accepted, so "a bit bigger" means
#      the next step up, which may be a large jump.
#
#   3. `time_to_live_min` DEFAULTS TO 0, WHICH MEANS NO CLUSTER REUSE. Every
#      activity pays a cold start. The provider validates this field with
#      NOTHING at all.
#
#   4. `location` ACCEPTS THE SPECIAL VALUE "AutoResolve" as well as a region,
#      and the region half of that check is best-effort -- it falls back to a
#      plain non-empty check when the provider has not fetched Azure's location
#      list. So the same value can pass in one run and fail in another.
#
#   5. NAME, WORKSPACE AND LOCATION ARE ALL FORCE-NEW. Only the compute
#      settings and the description update in place.
#
#   6. THIS RESOURCE SUPPORTS NO AZURE RESOURCE TAGS. Confirmed field by field
#      against the pinned 4.x schema. The universal tail is `timeouts` only.
###############################################################################

###############################################################################
# Primary identity
###############################################################################

variable "name" {
  description = <<-EOT
    Name of the integration runtime. IMMUTABLE -- ForceNew.

    THE PROVIDER'S PATTERN, MIRRORED EXACTLY: at least 3 characters, first and last a letter or a number,
    and only letters, numbers and dashes in between.

    ITS ERROR MESSAGE ALSO CLAIMS "no consecutive dashes", AND THE PATTERN DOES NOT ENFORCE THAT.
    "ir--prod" is accepted by the provider. This module does not add the missing check, because a rule the
    provider does not enforce may be one Azure does not enforce either -- and a validation failure here would
    block `terraform destroy` as well as apply. The condition is reported instead, through
    name_uses_consecutive_dashes.

    THE SELF-HOSTED SIBLING CARRIES THE SAME MESSAGE AND A DIFFERENT PATTERN, wrong about the opposite half:
    it enforces the consecutive-dash rule and allows a one-character name. Do not assume a name legal on one
    is legal on the other.
  EOT
  type        = string

  validation {
    condition     = can(regex("^([a-zA-Z0-9](-|-?[a-zA-Z0-9]+)+[a-zA-Z0-9])$", var.name))
    error_message = "name must be at least 3 characters, begin and end with a letter or a number, and contain only letters, numbers and dashes. This mirrors the provider's own pattern character for character -- note that the pattern PERMITS consecutive dashes even though the provider's message says otherwise, so a name is not rejected here for that."
  }

  validation {
    condition     = !startswith(var.name, "/subscriptions/")
    error_message = "name looks like a Resource ID. Pass the bare runtime name here, for example \"ir-dataflow-prod\". The runtime's own Resource ID is built from the workspace ID plus this name."
  }
}

variable "synapse_workspace_id" {
  description = <<-EOT
    Resource ID of the Synapse workspace this runtime belongs to -- the synapse-workspace module's `id`
    output. REQUIRED and IMMUTABLE -- ForceNew.

    The provider validates it as a Synapse WORKSPACE ID and nothing more: not that the workspace exists, and
    not that it is reachable.
  EOT
  type        = string

  validation {
    condition     = can(regex("^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft[.]Synapse/workspaces/[^/]+$", var.synapse_workspace_id))
    error_message = "synapse_workspace_id must be a full Synapse WORKSPACE Resource ID, ending at the workspace: /subscriptions/SUB/resourceGroups/RG/providers/Microsoft.Synapse/workspaces/NAME. The pattern is anchored at both ends, so this runtime's own ID -- which extends the same path with /integrationRuntimes/NAME -- is rejected too."
  }
}

variable "location" {
  description = <<-EOT
    Where the managed compute runs. REQUIRED and IMMUTABLE -- ForceNew.

      AutoResolve        let Azure choose the region, based on the sink's location at run time
      an Azure region    pin the compute to one region, for example "eastus2"

    PIN IT WHERE DATA RESIDENCY MATTERS. "AutoResolve" is convenient and it means the compute region is
    decided per run rather than by this configuration -- which is a data-residency decision made somewhere
    other than your Terraform.

    THE REGION CHECK IS BEST-EFFORT. The provider accepts either the exact string "AutoResolve" or a value
    that passes the shared Azure location check -- and that check compares against a list of locations
    fetched from Azure and FALLS BACK TO A PLAIN NON-EMPTY CHECK when the list has not been fetched. The
    same value can therefore pass in one run and fail in another.

    "autoresolve" IS REJECTED BY THIS MODULE, deliberately. The provider's special case is an exact,
    case-sensitive match on "AutoResolve", so a differently-cased spelling skips it and is handed to the
    region check instead, where its acceptance depends on whether that list was fetched. A region name is
    still accepted here in any casing, because the provider normalises it and suppresses diffs on the
    normalised form.
  EOT
  type        = string

  validation {
    condition     = length(trimspace(var.location)) > 0
    error_message = "location must not be empty or whitespace. Pass \"AutoResolve\" or an Azure region such as \"eastus2\"."
  }

  validation {
    condition     = var.location == "AutoResolve" || lower(trimspace(var.location)) != "autoresolve"
    error_message = "location must be spelled \"AutoResolve\" in exactly that casing. The provider's special case is an exact match, and any other spelling is handed to its region check instead -- where acceptance depends on whether the provider has fetched Azure's location list. Any genuine region name is still accepted here in any casing."
  }

  validation {
    condition     = !startswith(var.location, "/subscriptions/")
    error_message = "location looks like a Resource ID. This field takes \"AutoResolve\" or an Azure region name such as \"eastus2\"."
  }
}

###############################################################################
# Compute -- the only settings that update in place
###############################################################################

variable "compute_type" {
  description = <<-EOT
    Shape of the data-flow compute. Optional; the provider defaults it to "General".

      General            balanced, the default
      ComputeOptimized   more cores per unit of memory
      MemoryOptimized    more memory per core

    THE COMPARISON IS CASE-SENSITIVE and the values are PascalCase, so "general" and "memoryoptimized" are
    both rejected by the provider.

    THIS ONLY GOVERNS DATA FLOWS. A copy activity on this runtime does not use the data-flow compute
    settings, so changing this changes nothing for a pipeline that runs no data flow.
  EOT
  type        = string
  default     = null

  validation {
    condition     = var.compute_type == null ? true : contains(["General", "ComputeOptimized", "MemoryOptimized"], var.compute_type)
    error_message = "compute_type must be exactly \"General\", \"ComputeOptimized\" or \"MemoryOptimized\", in PascalCase. The provider compares against these values case-sensitively, so a lower-case spelling is rejected."
  }
}

variable "core_count" {
  description = <<-EOT
    Number of cores for the data-flow compute. Optional; the provider defaults it to 8.

    IT IS A CLOSED SET, NOT A RANGE: 8, 16, 32, 48, 80, 144 or 272. Nothing in between is accepted, so
    scaling up means the next step, and the steps get large -- 80 to 144 is nearly double.

    THIS ONLY GOVERNS DATA FLOWS, like compute_type. It is also the field that decides the bill for one:
    a data-flow cluster is charged per core-hour while it is up, which is what makes time_to_live_min worth
    thinking about rather than leaving at its default.
  EOT
  type        = number
  default     = null

  validation {
    condition     = var.core_count == null ? true : contains([8, 16, 32, 48, 80, 144, 272], var.core_count)
    error_message = "core_count must be one of 8, 16, 32, 48, 80, 144 or 272. The provider enforces exactly this set -- it is not a range, so an intermediate value such as 64 is rejected rather than rounded."
  }
}

variable "time_to_live_min" {
  description = <<-EOT
    How long the data-flow cluster stays warm after an activity finishes, in minutes. Optional; the provider
    defaults it to 0.

    0 MEANS NO REUSE. The cluster is torn down after every activity and the next one pays a cold start,
    which for a data flow is minutes rather than seconds. A pipeline of many short data flows on the default
    spends most of its wall-clock time starting clusters.

    THE PROVIDER VALIDATES THIS FIELD WITH NOTHING AT ALL -- no range, no minimum, no maximum. This module
    rejects a negative value, because there is no configuration in which one is meaningful, and leaves the
    upper end alone: the practical ceiling is a cost decision rather than a published limit, and a warm
    cluster is billed for the whole time it is warm.
  EOT
  type        = number
  default     = null

  validation {
    condition     = var.time_to_live_min == null ? true : var.time_to_live_min >= 0
    error_message = "time_to_live_min must be zero or greater. The provider applies NO validation to this field, so a negative value would be sent to Azure and refused there; 0 is the provider's own default and means the cluster is torn down after every activity."
  }

  validation {
    condition     = var.time_to_live_min == null ? true : var.time_to_live_min == floor(var.time_to_live_min)
    error_message = "time_to_live_min must be a whole number of minutes. The provider types this field as an integer, so a fractional value is a configuration error rather than a rounding instruction."
  }
}

variable "description" {
  description = <<-EOT
    Free-text description of the runtime. Optional, mutable in place, and checked by the provider only for
    being non-empty when supplied.

    Worth using for the thing the record cannot otherwise say: which pipelines or data flows are expected to
    run here, and who owns the cost of a warm cluster. There is no `tags` on this resource to carry either.
  EOT
  type        = string
  default     = null

  validation {
    condition     = var.description == null ? true : length(trimspace(var.description)) > 0
    error_message = "description must not be empty or whitespace when supplied -- the provider enforces a non-empty check on this field. Omit it entirely rather than passing a blank string."
  }
}

###############################################################################
# Universal tail
#   azurerm_synapse_integration_runtime_azure exposes NO `tags` argument in the
#   pinned 4.x schema -- confirmed field by field against it -- so the tail is
#   `timeouts` only. Tag the Synapse workspace instead. `location` here is the
#   compute's region, not an ARM resource location.
###############################################################################

variable "timeouts" {
  description = <<-EOT
    Optional per-operation timeouts as Go duration strings such as "30m" or "1h30m". Leave null for the
    provider defaults, which on this resource are create 30m, read 5m, update 30m and delete 30m.

    A key not declared in this object type is silently DISCARDED by Terraform's type conversion rather than
    reported, so a misspelled key produces no error and no timeout. Check the spelling.

    NONE OF THESE OPERATIONS STARTS A CLUSTER. Creating this record registers a runtime definition; the
    compute is started when an activity runs, and that start time is not covered by any timeout here.
  EOT
  type = object({
    create = optional(string)
    read   = optional(string)
    update = optional(string)
    delete = optional(string)
  })
  default = null

  validation {
    condition = alltrue([
      for v in [
        try(var.timeouts.create, null),
        try(var.timeouts.read, null),
        try(var.timeouts.update, null),
        try(var.timeouts.delete, null),
      ] : v == null ? true : (can(regex("[a-z]$", v)) && !can(regex("[[:space:]]", v)))
    ])
    error_message = "Each timeouts value must be a Go duration string ending in its unit and containing no spaces, such as \"30m\", \"90s\" or \"1h30m\". A bare number like \"30\" or a phrase like \"30 minutes\" is not a duration. This check rejects only those two shapes; the provider parses the string itself."
  }
}
