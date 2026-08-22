# SCOPE — terraform-azurerm-synapse-integration-runtime-azure

## Design intent

Registers one **Azure (fully managed) integration runtime** on a Synapse workspace as the keystone
`azurerm_synapse_integration_runtime_azure` named `this` — the Microsoft-hosted compute a data flow or a
copy activity runs on. The module exists to make four quiet things loud: the provider's own **name error
message is wrong about the rule it states**, `core_count` is a **closed set rather than a range**,
`time_to_live_min` **defaults to no cluster reuse at all** and is validated by nothing, and the three
compute settings **govern data flows only**, so tuning them changes nothing for a copy-only pipeline.

## In scope

- `azurerm_synapse_integration_runtime_azure` — keystone `this` (single).

## Out of scope / consumed by id

- The **Synapse workspace**, consumed by `id` and owned by the `synapse-workspace` module.
- `azurerm_synapse_integration_runtime_self_hosted`, the **self-hosted** runtime. A different resource with
  a different purpose — compute you run yourself, to reach data Azure cannot — owned by
  `terraform-azurerm-synapse-integration-runtime-self-hosted`. The two do not even share a name rule.
- The **pipelines, data flows and linked services** that select this runtime by name. A pipeline names a
  runtime as a string in its own definition; nothing here references one, and nothing here reports that no
  activity uses this runtime.
- The **default runtime** every workspace already has. This resource adds a named one; it does not replace
  or configure the built-in.

## Consumes

| Input | Type | Source module |
|---|---|---|
| `synapse_workspace_id` | `string` | `terraform-azurerm-synapse-workspace` output `id` |

## 🔑 Required Azure RBAC Roles / Permissions

Least-privilege, at the smallest scope that works:

- **`Microsoft.Synapse/workspaces/integrationRuntimes/write`** and **`.../integrationRuntimes/delete`** on
  the target workspace. A custom role scoped to the workspace is enough; **Contributor** on the workspace,
  or on its resource group, covers this more broadly than necessary.
- **`Microsoft.Synapse/workspaces/integrationRuntimes/read`** on the workspace, for the existence check
  before creating and for every refresh.

> ℹ️ **Plan access is not credential access on this resource.** A managed runtime holds no key, and the
> provider marks nothing on it sensitive. That is **not** true of the self-hosted sibling, whose refresh
> reads two authorization keys.

## Azure Prerequisites

- An existing **Synapse workspace** (the `synapse-workspace` module).
- A **region that can host the requested compute**, if `location` is pinned rather than left at
  `AutoResolve`. Nothing here checks that a region can supply the requested `core_count`, and the failure
  arrives when an activity runs rather than at apply.
- A **pipeline or data flow that selects this runtime by name**, if it is to do anything. The registration
  alone runs nothing and costs nothing.
- The caller configures the `provider "azurerm" { features {} }` block, auth, and subscription.

## Emits

| Output | Description | Consumed by |
|---|---|---|
| `id` | Resource ID of the runtime | management locks, role assignments, review |
| `name` | The string a pipeline activity names to select this runtime | pipeline definitions |
| `synapse_workspace_id` | The parent workspace, as Azure holds it | sibling modules |
| `synapse_workspace_name` | Workspace name, parsed from that ID | labelling |
| `resource_group_name` | Resource group, parsed from that ID | sibling modules |
| `location` | Where the compute runs — `AutoResolve` or a normalised region | **residency review** |
| `region_is_resolved_at_run_time` | True when `location` is `AutoResolve` | **residency review** |
| `compute_type` | Data-flow compute shape, as Azure holds it | review |
| `core_count` | Cores for the data-flow compute | **cost review** |
| `time_to_live_min` | Warm-cluster minutes, as Azure holds it | **cost review** |
| `cluster_is_torn_down_after_every_activity` | True when the TTL is 0 | **performance review** |
| `description` | The description as Azure holds it | documentation |
| `name_uses_consecutive_dashes` | True when the name relies on a provider gap | **naming review** |
| `the_two_runtime_types_do_not_share_a_name_rule` | Constant true | naming review |
| `compute_settings_govern_data_flows_only` | Constant true | **design review** |
| `creating_this_starts_no_compute` | Constant true | design review |
| `force_new_fields` | `name`, `synapse_workspace_id`, `location` | change planning |
| `fields_azure_returns_on_read` | The fields in which drift is detectable at all | drift review |
| `this_resource_supports_no_azure_resource_tags` | Constant true | tagging policy |

> No secret is emitted, because this resource holds none.

## Provider gotchas

- **Force-new (verified against the provider source at the pinned 4.x line):** `name`,
  `synapse_workspace_id` and `location`, all declared on the resource itself. The three compute settings and
  the description update in place.
- 🔴 **The provider's name error message states a rule its regular expression does not enforce.** The
  message says "no consecutive dashes"; the pattern permits them — verified against the pattern. The
  three-character minimum the same message claims *is* enforced here.
- 🔴 **The self-hosted sibling carries the same message and a different pattern**, wrong about the opposite
  half: it forbids consecutive dashes and accepts a one-character name.
- **`core_count` is a closed set** — 8, 16, 32, 48, 80, 144, 272 — not a range. An intermediate value is
  rejected rather than rounded.
- **`time_to_live_min` is validated by nothing at all** — no range, no minimum, no maximum — and defaults to
  0, which means no cluster reuse.
- **`compute_type` is case-sensitive PascalCase**: `General`, `ComputeOptimized`, `MemoryOptimized`.
- **`location` accepts the literal `AutoResolve` or a region**, and the region half falls back to a plain
  non-empty check when the provider has not fetched Azure's location list — so the same value can pass in
  one run and fail in another. A region is normalised and diff-suppressed on the normalised form.
- **The three compute settings are sent inside the data-flow properties**, so a copy-only pipeline uses this
  runtime without touching any of them.
- **The resource has a real existence check** on create (`ImportAsExistsError`), unlike some others in this
  family — an apply over an existing runtime fails and tells you to import.
- **Schema version 1 with a state upgrader from v0**, so a state written by a much older provider is
  migrated rather than rejected.
- **No `tags`** — the universal tail is `timeouts` only. The `location` here is where the compute runs, not
  an ARM resource location.
- The provider will not initialize without a caller-side `features {}` block.

## Design decisions

- Per this module suite's standalone-module convention, the single keystone resource is named `this` and the
  Resource ID is emitted first.
- Per this suite's rule to **mirror what the provider enforces and document what it does not**, the name
  validation reproduces the provider's regular expression character for character and does **not** add the
  consecutive-dash rule the provider's message claims. A rule the provider does not enforce may be one Azure
  does not enforce either, and a `validation {}` failure would block `terraform destroy` as well as apply.
  The condition is reported through `name_uses_consecutive_dashes` instead.
- `location` is rejected only for the **near miss** — a differently-cased `autoresolve`, whose acceptance by
  the provider depends on whether a location list was fetched. Every genuine region is accepted in any
  casing, and the region set is never enumerated.
- `time_to_live_min` rejects a negative value, because there is no configuration in which one is meaningful,
  and leaves the upper end alone: the ceiling is a cost decision rather than a published limit.
- The cost and performance consequences of the compute settings are **reported through derived outputs**
  rather than defaulted to something opinionated — the provider's defaults are left in place so that an
  empty call behaves exactly as the provider documents.
- All argument, enum, default and force-new facts are confirmed against the live provider schema and the
  provider source at the pinned 4.x line, and the two name patterns were compared empirically before the
  discrepancy was written down.
