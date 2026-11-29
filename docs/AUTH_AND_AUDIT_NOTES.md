# Auth and audit design notes (2026-11-29)

## Redirect allow-list
Exact entries, no wildcards: io.delwaqty://login-callback, io.delwaqty.admin://login-callback, io.delwaqty://login-callback/activated. Site URL: io.delwaqty://login-callback.

## Cashier seeds (#386)
Migration 471 seeds use ON CONFLICT DO NOTHING. A live read-only check on 2026-11-29 found cashier_permission_catalog with the 17 seeded flags and cashier_role_ceiling with all 51 role/flag rows, matching the seed values. Re-run the comparison before changing those tables.

## Design notes
- #414: only the owner manages admins that hold VERIFICATION_GRANT; other admins get a 42501.
- #416: files under <uid>/verification/ can be overwritten by the member on purpose (re-upload uses upsert). A lock keyed on users.verification_status would block that flow.
- #380: Supabase extension-table grants to authenticated stay, and only supabase_admin can revoke them. The fix is a Supabase support ticket to remove the grants.
