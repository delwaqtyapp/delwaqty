# Admin permissions and regions

How the admin web decides what an admin may see and do. Enforcement is server-side:
the client hides what the caller cannot use, but every gate below lives in Postgres
(RLS policies and SECURITY DEFINER RPCs).

## Who passes

1. The owner (`_is_owner_uid`) passes every permission check.
2. Otherwise the caller must be an active admin (`users.role = 'admin'` and an
   `admin_management` row with `is_active`).
3. A region-scoped admin only acts inside the regions assigned to them in
   `admin_region_assignments`: `self` is that region alone, `descendants` is it and
   everything under it.
4. The permission itself comes from an explicit row in `admin_permission_grants`, or
   from the default in-scope matrix (`_default_admin_permissions()`).

## Grants carry a region

A grant row may be scoped to one region, and then it counts only for that region and
its descendants. That is true only when a region is passed to the check: the coarse
calls that pass no region (see the end of this page) accept any grant row. An unscoped
grant (`region_id IS NULL`) counts everywhere the admin is in scope.

`has_permission(permission, region)` checks, in order: owner, permission vocabulary,
active admin, the region inside the caller's own scope, the explicit grant, then the
default matrix.

## What "the row's region" means

A merchant's region is derived from its coordinates (`_merchant_region_id` ->
`geo_region_for_point`), not from a stored column. Orders, deliveries and merchant
settings inherit their merchant's region; a ride without a merchant falls back to its
pickup point; a member's region comes from their region preference.

## Rows whose region cannot be resolved

That happens when a merchant has no coordinates or falls outside every admin boundary
(1 of the 6 merchants in production at the time of writing), when a member has no
region preference, or when a ride has neither a merchant nor a pickup point.

**Writes** on such a row are owner and country-admin only. That is not new: every
row-level write policy and write RPC pairs the permission with
`_admin_write_scope(row_region)`, and `_admin_write_scope(NULL)` refuses a regional
admin.

**Reads and permission checks** go through `admin_has_row_permission(permission,
row_region)`. With a resolvable region it is `has_permission`, unchanged. With no
region, the row is treated as sitting at the root region:

- the owner passes;
- a country-level admin is checked against the root, so their unscoped or root-scoped
  grants and the default matrix apply;
- anyone else needs a grant that is **unscoped** or scoped at the root. A grant scoped
  to their own sub-region does not count, and neither does the default matrix.

Before that rule (migration 655) the row-level check fell back to the region-less form,
where any grant row counted and the defaults applied, so a read whose policy did not
also pair a write-scope check was not restricted this way.

## Consequences worth knowing

- Cancelling, dispatching, rejecting, or editing a merchant's settings needs the
  merchant's region to resolve. A NULL-region merchant is owner / country-admin only.
- A regional admin granted a permission for region A cannot use it on a row in region B,
  even when B is inside their own assigned scope. The grant's region wins.
- Money surfaces (payouts, withdrawals, settlements) are country-admin and owner only,
  whatever grants exist.
- `ADMIN_CREATE` is not in the default matrix (migration 649): an admin who creates or
  promotes admins needs an explicit grant from the owner.
- The create-admin action in the admin web is gated on the caller's effective
  `ADMIN_CREATE`, which is per-code: the grant's region is not part of it. An admin whose
  grant covers region A alone still sees the action, and 649 refuses them only when the
  new admin targets region B. The refusal has its own sentence in the create dialog.
- The approval path executes with the approver's authority (migration 658): the approver
  must hold the code the action needs, by an explicit grant, and the supervisor relation
  stays a second condition. The default matrix does not count, so a code that is a default
  (MEMBER_WARN, MEMBER_SUSPEND, MEMBER_RESTRICT) still has to be granted before a
  supervisor can apply it. Deactivate, reactivate, role change, supervisor change and
  member delete pass no region to the check, so only an unscoped grant of ADMIN_SUSPEND /
  ADMIN_ROLE_ASSIGN / ADMIN_SUPERVISOR_ASSIGN / MEMBER_DELETE counts there; a
  region-scoped grant of those is inert. Fail-closed, not a hole.
- A merchant with no coordinates has no resolvable region, so a regional admin gets
  nothing back from `get_merchant_deliveries` and the other region-scoped merchant reads
  for it (1 of the 6 live merchants). Owner and country admins are unaffected. It resolves
  when the merchant gets coordinates.
- Coarse, region-less permission calls remain where the check is only a gate and the
  data is scoped separately: the dashboard / command-center RPCs
  (`_kpi_effective_regions`), the money RPCs (country-admin gate), and the member list
  RPCs (`list_members`, `member_ops_list`, `member_ops_count`, which filter by region in
  their own queries).

## Grant reach: where one permission applies

A grant row is (admin, permission, region). `region_id` NULL means the code
applies everywhere; a region means it applies there and beneath it. The
holder's assigned scope still limits it: when a check passes a region,
`has_permission` fails at the scope gate before it ever reads grants, so a
region-scoped grant cannot widen access to a region outside the holder's own
scope. Calls that pass no region skip that gate and accept any grant row. The
reach is per grant, not per member: one admin can hold `ORDER_VIEW` everywhere
and `FINANCIAL_VIEW` for one governorate.

The member drawer shows every grant with its reach ("Region Scope" card,
owner-only). Adding a reach writes `grant_admin_permission` with that region;
adding "All Egypt" writes it with no region.

Removing a reach is where the semantics bite: `revoke_admin_permission` deletes
the rows whose region equals the one passed, and **every row of that code when
no region is passed** (610 L9). So removing the everywhere grant of a code that
also has region-scoped grants clears those too, and the confirmation lists
every row that will go before it runs. To remove one region and keep the rest,
remove the region rows first.

`get_admin_permissions` reports codes only and is not the source for this
screen; it reads `admin_permission_grants` (permission, region_id) directly,
under the same admin read policy the denials card uses.

Delegate-side reach is not shown yet: a delegate's grants are written per
region by the picker, and the owner-side card is deliberately owner-only
because the codes it manages are owner-only on the write path.
