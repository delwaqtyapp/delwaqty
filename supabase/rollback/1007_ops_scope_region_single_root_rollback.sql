-- 1007_ops_scope_region_single_root_rollback.sql
--
-- Restores 361's body exactly: a NULL region resolves to the oldest root region by
-- created_at, with no check that there is only one. After this runs, a database
-- with two roots silently picks one again.
--
-- The function's signature, volatility, SECURITY DEFINER, search_path and ACL are
-- unchanged by both the migration and this rollback, so the ACL the function
-- already carries is what it keeps. Proved by running the round trip: the body md5
-- before the migration and after the rollback are the same string,
-- 9ca91e55565b7edc7a0b18ab416238f1.
--
-- RUNNING IT MORE THAN ONCE. This file is re-runnable on purpose. Every statement
-- below is idempotent: the preflight accepts either of the two known bodies and
-- refuses anything else, and CREATE OR REPLACE of 361's body is a no-op when 361's
-- body is already installed. That is the recovery path for the case where the 1007
-- row is still in supabase_migrations.schema_migrations: a pending-only deployment
-- will not re-apply 1007 and will not replay this file either, so the operator runs
-- this file directly, in whatever state the function is in, and the ledger notice at
-- the bottom says what to do about the row once it has committed.

-- ---------- preflight: only the two known bodies; refuse anything else ----------
DO $pre1007r$
DECLARE
  v_body text;
  c_361  CONSTANT text := '9ca91e55565b7edc7a0b18ab416238f1';
  c_1007 CONSTANT text := 'a283d18a2f3422ea38a3a788d8dcbe36';
  v_md5  text;
BEGIN
  SELECT p.prosrc INTO v_body
    FROM pg_proc p
   WHERE p.oid = to_regprocedure('public._ops_scope_region(uuid)');

  IF v_body IS NULL THEN
    RAISE EXCEPTION '1007 rollback: public._ops_scope_region(uuid) does not exist, so there is nothing to restore and this is not the database this rollback belongs to. Refusing to create the function here: a CREATE would install 361''s body with an ACL this file does not set, which is a new grant rather than a restore.'
      USING ERRCODE = 'raise_exception';
  END IF;

  v_md5 := md5(v_body);

  IF v_md5 = c_361 THEN
    RAISE NOTICE '1007 rollback: the installed body is already 361''s (md5 %); the restore below is a no-op', c_361;
  ELSIF v_md5 <> c_1007 THEN
    RAISE EXCEPTION '1007 rollback: public._ops_scope_region(uuid) is neither 1007''s body (md5 %, 1125 chars) nor 361''s (md5 %, 259 chars), so this is not a database this rollback may touch: md5 % (% chars). Refusing to overwrite it. Found: %',
      c_1007, c_361, v_md5, length(v_body), left(v_body, 300)
      USING ERRCODE = 'raise_exception';
  END IF;
END
$pre1007r$;

CREATE OR REPLACE FUNCTION public._ops_scope_region(p_region uuid)
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- NULL entity region: scope-check against the root region, which only the
  -- owner and country-level admins cover.
  SELECT COALESCE(p_region, (
    SELECT r.id FROM public.regions r
    WHERE r.parent_region_id IS NULL ORDER BY r.created_at LIMIT 1));
$function$;

-- ---------- what the migration ledger still says ----------
DO $pre1007notice$
BEGIN
  RAISE NOTICE 'ACTION REQUIRED, once this rollback has COMMITTED: it restored 361''s body and did NOT '
    'touch supabase_migrations.schema_migrations. If the 1007 row is still there, the next pending-only '
    'deployment WILL NOT re-apply 1007, so a second root region can appear again and the silent pick '
    'comes back with nothing raising. Remove the 1007 row before the next deployment if you want the '
    'refusal back - but confirm this rollback committed first: if the connection died at COMMIT, '
    'removing the row now leaves 361''s body installed while the ledger says 1007 is applied, and the '
    'next deployment will skip it. This file is re-runnable, so re-run it rather than guessing.';
END
$pre1007notice$;
