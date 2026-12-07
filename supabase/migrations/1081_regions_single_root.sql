-- 1081_regions_single_root.sql
--
-- WHY. The product is one country with one root region, and until now that was true
-- by accident rather than by rule: public.regions is a plain parent_region_id tree,
-- nothing stops a second row with a NULL parent, and every piece of code that needs
-- "the root" has to guess which row that means.
--
-- Measured before this file was written, read-only, on production at 12:55:28 EET on
-- 2026-12-07: `SELECT count(*) FROM public.regions WHERE parent_region_id IS NULL`
-- returns 1, and the row is 00000000-0000-0000-0000-000000000001, code EG, name
-- Egypt, created 2026-08-15. 1007's header records the same measurement on staging.
-- So this constraint locks a door that is already closed: it changes no behaviour on
-- either database today, and it is written to fail loudly rather than quietly if that
-- ever stops being true.
--
-- WHAT IT IS FOR. Four admin payout doors carry an owner bypass: the queue filter in
-- admin_list_payout_requests (`_is_owner_uid(auth.uid()) OR (region in scope)`,
-- 610:963) and the `IF NOT public._is_owner_uid(auth.uid()) THEN` skip of the region
-- check in admin_review_payout, admin_mark_payout_paid and admin_reverse_payout
-- (610:61, 610:40, 610:44). Once 1022 made all four owner-only, that bypass became the
-- only path any caller can take, so it reads like a shortcut past the region scope.
-- It is not. It is the statement that the owner is the root, and this file is what
-- makes that statement true. The four comments it writes say so at the function, where
-- the person about to delete the bypass will read it.
--
-- Closing the bypass by editing the region predicate instead is not available: the
-- helper short-circuits owners before it reads a region - _region_in_scope returns
-- true for any role = 'owner' (000_baseline.sql:2944-2946) - so an owner is in scope
-- for every merchant whatever region is passed in.
--
-- WHAT IT DOES.
--   1. adds public.regions.root_marker, a generated column that is true exactly on a
--      root row and NULL otherwise, plus a UNIQUE constraint on it. NULLs do not
--      conflict, so the effect is "at most one root".
--   2. the constraint is DEFERRABLE INITIALLY IMMEDIATE, deliberately. 1007's test
--      proves its SCOPE_UNRESOLVED refusal by inserting a second root inside its own
--      transaction (1007_ops_scope_region_single_root_test.sql, case D); a
--      non-deferrable index would make that state impossible to build and the branch
--      untestable. With deferral the branch stays proved, and a second root still
--      cannot be kept: the check runs at commit, and this file's own test proves it by
--      forcing the check early and reading the refusal.
--   3. four COMMENT ON FUNCTION statements, one per door, carrying this file's number.
--
-- WHAT IT DOES NOT DO.
--   * It does not remove _ops_scope_region's "no root returns NULL" behaviour or
--     1007's SCOPE_UNRESOLVED refusal, and it does not remove REGION_UNKNOWN or
--     REGION_FORBIDDEN from the four doors. Those become unreachable rather than
--     wrong, and a refusal that cannot fire today is exactly what fires the day
--     someone drops or defers this constraint.
--   * It does not rewrite any of the four bodies. A fifth rewrite of those four
--     functions is the hazard this lane exists to stop: 1023 rebuilding
--     merchant_request_payout from 417 dropped 1013's changes, and 1055's rollback
--     restoring 610's bodies dropped 971's, 1022's and 1023's. A comment added by
--     rewriting a body pays that price for a sentence.
--   * It does not bind an owner to a region, because with one root it does not need to.
--     If a second root ever comes, that binding is the change: the owner gets a region
--     and the four bypasses go. Written here so the next person reads a decision with
--     its successor named rather than a rule with no reason.
--
-- SHAPE CHECK, because adding a column changes what a reader of the table sees. The
-- ALTER rewrites public.regions and takes an ACCESS EXCLUSIVE lock for the duration;
-- the table holds the Egyptian region tree, so the rewrite is small, but the column is
-- visible to anything that reads the table without naming columns. Checked across the
-- tree before writing: no view is defined over public.regions; no function returns it
-- (no RETURNS public.regions, no SETOF public.regions, no regions%ROWTYPE); nothing
-- selects it with `*` in SQL (the only star is count(*)); and every INSERT into it in
-- the migrations names its columns, so no positional insert changes meaning. The app
-- does read it with a bare `.select()` - six call sites in
-- lib/features/_shared/regions/ and one in the admin member screen - which asks
-- PostgREST for every column; the Region model is a named-field factory that reads the
-- json by key, so an extra key is ignored rather than shifted into the wrong field.
--
-- ORDERING. After 1007, which installs the refusing body of _ops_scope_region, and
-- after 361. Both are lower-numbered, so filename order applies them first; the
-- preflight below refuses rather than assuming it.
--
-- Test: supabase/tests/1081_regions_single_root_test.sql
-- Rollback: supabase/rollback/1081_regions_single_root_rollback.sql

-- ---------- preflight: the state this file is written for, or nothing happens ----------
DO $pre1081$
DECLARE
  v_def    text;
  v_count  integer;
  v_roots  text;
BEGIN
  -- 1007 must be applied. Without it a second root is a silent scope change rather
  -- than a refusal, and this constraint would be the only thing between the two.
  v_def := pg_get_functiondef('public._ops_scope_region(uuid)'::regprocedure);
  IF position('SCOPE_UNRESOLVED' in v_def) = 0 THEN
    RAISE EXCEPTION '1081 aborted: public._ops_scope_region is not 1007''s body (no SCOPE_UNRESOLVED refusal in it). This file sits on top of 1007: 1007 refuses an ambiguous root, and this file makes the ambiguity impossible. Apply 1007 first.';
  END IF;

  SELECT count(*),
         string_agg(format('%s (%s, created %s)', r.id, r.code, r.created_at), '; ' ORDER BY r.created_at, r.id)
    INTO v_count, v_roots
    FROM public.regions r
   WHERE r.parent_region_id IS NULL;

  IF v_count > 1 THEN
    RAISE EXCEPTION '1081 aborted: % root regions exist (%). This file enforces exactly one root, so it cannot be applied to a database that has more. Decide which row is the root, hang the others under it, and run this file again.', v_count, v_roots;
  END IF;
  IF v_count = 0 THEN
    RAISE EXCEPTION '1081 aborted: no root region exists. The constraint this file adds is "at most one root", which a database with none would satisfy - and every comment it writes would then describe a root that is not there. This file is written for the state production and staging are in: exactly one root.';
  END IF;

  -- Re-run safety: the column must be the generated one this file creates. A plain
  -- boolean column with the same name would let the constraint pass while nothing
  -- maintained the value, which is worse than no constraint.
  IF EXISTS (SELECT 1 FROM pg_attribute a
              WHERE a.attrelid = 'public.regions'::regclass
                AND a.attname = 'root_marker'
                AND NOT a.attisdropped
                AND a.attgenerated = '') THEN
    RAISE EXCEPTION '1081 aborted: public.regions.root_marker exists and is not a generated column. This file creates it as GENERATED ALWAYS AS (CASE WHEN parent_region_id IS NULL THEN true END) STORED and will not adopt a column it did not write: a plain boolean would satisfy the constraint while nothing kept it true.';
  END IF;
END
$pre1081$;

-- ---------- the column and the constraint ----------
ALTER TABLE public.regions
  ADD COLUMN IF NOT EXISTS root_marker boolean
    GENERATED ALWAYS AS (CASE WHEN parent_region_id IS NULL THEN true END) STORED;

DO $c1081$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conname = 'regions_single_root'
                    AND conrelid = 'public.regions'::regclass) THEN
    ALTER TABLE public.regions
      ADD CONSTRAINT regions_single_root UNIQUE (root_marker)
      DEFERRABLE INITIALLY IMMEDIATE;
  END IF;
END
$c1081$;

-- ---------- what the four bypasses mean, at the functions ----------
COMMENT ON FUNCTION public.admin_list_payout_requests(text, integer) IS
'1081: the owner is the root. There is exactly one root region - public.regions.root_marker is unique (regions_single_root), so at most one row has no parent - and the `_is_owner_uid(auth.uid()) OR (region in scope)` arm in this queue filter says that the owner is the root, not that the owner skips the scope: there is no second root whose rows this arm could hide. If a second root ever comes, the owner is bound to a region and this arm goes.';

COMMENT ON FUNCTION public.admin_review_payout(uuid, boolean, text) IS
'1081: the owner is the root. There is exactly one root region (regions_single_root), so the `IF NOT public._is_owner_uid(auth.uid()) THEN` skip of the region check below says that the owner is the root rather than that the owner is exempt. REGION_UNKNOWN and REGION_FORBIDDEN inside that skip stay unreachable for as long as one root exists, and they are the refusal that fires if this constraint is ever dropped or deferred. If a second root ever comes, the owner is bound to a region and this skip goes.';

COMMENT ON FUNCTION public.admin_mark_payout_paid(uuid, text, text) IS
'1081: the owner is the root. There is exactly one root region (regions_single_root), so the `IF NOT public._is_owner_uid(auth.uid()) THEN` skip of the region check below says that the owner is the root rather than that the owner is exempt: marking paid is the same money as reviewing it, and the region gate below it stays as the refusal that fires if this constraint is ever dropped or deferred. If a second root ever comes, the owner is bound to a region and this skip goes.';

COMMENT ON FUNCTION public.admin_reverse_payout(uuid, text) IS
'1081: the owner is the root. There is exactly one root region (regions_single_root), so the `IF NOT public._is_owner_uid(auth.uid()) THEN` skip of the region check below says that the owner is the root rather than that the owner is exempt: a reversal moves money back, and the region gate below it stays as the refusal that fires if this constraint is ever dropped or deferred. If a second root ever comes, the owner is bound to a region and this skip goes.';

-- ---------- postcheck: the constraint, the column, and the four comments ----------
DO $post1081$
DECLARE
  v_roots   integer;
  v_fns     text[] := ARRAY['public.admin_list_payout_requests(text,integer)',
                            'public.admin_review_payout(uuid,boolean,text)',
                            'public.admin_mark_payout_paid(uuid,text,text)',
                            'public.admin_reverse_payout(uuid,text)'];
  v_t       text;
  v_missing text := '';
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint c
                  WHERE c.conname = 'regions_single_root'
                    AND c.conrelid = 'public.regions'::regclass
                    AND c.contype = 'u'
                    AND c.condeferrable
                    AND NOT c.condeferred) THEN
    RAISE EXCEPTION '1081 postcheck: regions_single_root is missing, is not UNIQUE, or is not DEFERRABLE INITIALLY IMMEDIATE';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_attribute a
                  WHERE a.attrelid = 'public.regions'::regclass
                    AND a.attname = 'root_marker'
                    AND a.attgenerated = 's') THEN
    RAISE EXCEPTION '1081 postcheck: public.regions.root_marker is not a stored generated column, so nothing maintains the value the constraint reads';
  END IF;
  SELECT count(*) INTO v_roots FROM public.regions WHERE parent_region_id IS NULL;
  IF v_roots <> 1 THEN
    RAISE EXCEPTION '1081 postcheck: % root regions exist after this file; it is written for exactly one', v_roots;
  END IF;
  FOREACH v_t IN ARRAY v_fns LOOP
    IF position('1081:' in COALESCE(obj_description(v_t::regprocedure, 'pg_proc'), '')) = 0
       OR position('the owner is the root' in COALESCE(obj_description(v_t::regprocedure, 'pg_proc'), '')) = 0 THEN
      v_missing := v_missing || v_t || '; ';
    END IF;
  END LOOP;
  IF v_missing <> '' THEN
    RAISE EXCEPTION '1081 postcheck: the owner-is-the-root comment is missing or unnumbered on %', v_missing;
  END IF;
END
$post1081$;
