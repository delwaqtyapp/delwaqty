-- 1035_member_scope_guard_rollback.sql
--
-- Restores public._admin_member_scope's body verbatim: the exact pre-image 1035's
-- preflight pinned by md5 (647b569bdf3d82b9d0fe5ddfce274668), not a re-derivation
-- from the intent. Signature, volatility, SECURITY DEFINER, search_path and ACL are
-- untouched by 1035, so nothing else has to be restored.
--
-- Re-runnable: CREATE OR REPLACE with the same body twice is a no-op. 1034's helper
-- is left in place - it is 1034's to drop, and dropping it here would leave the five
-- policies 1034 rewrote pointing at a function that no longer exists.
--
-- The ledger is not this file's to touch: if the 1035 row stays in
-- supabase_migrations.schema_migrations, a pending-only deployment will not re-apply
-- 1035.

CREATE OR REPLACE FUNCTION public._admin_member_scope(p_user_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT public._admin_write_scope(public._ops_scope_region(public._member_region_id(p_user_id)));
$function$;

DO $pre1035notice$
BEGIN
  RAISE NOTICE 'ACTION REQUIRED, once this rollback has COMMITTED: it restored _admin_member_scope''s pre-1035 body and did NOT touch supabase_migrations.schema_migrations. The ledger row still says 1035 was applied, so a pending-only deployment will not re-apply it, and the twenty-six policies that call this helper are back to raising for a member with no region whenever more than one root exists. KEEP THE ROW. Do not delete it: deleting it does not make this file applicable again (the applier refuses any version at or below its high-water mark, which rolling back never lowers), so the file would be neither recorded nor applicable, and the delete destroys the only record of what actually ran. A rolled-back fix comes back as a new migration number, reviewed with its own pre-image guard, not by re-selecting this file.';
END
$pre1035notice$;
