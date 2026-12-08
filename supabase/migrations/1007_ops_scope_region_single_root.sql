-- 1007_ops_scope_region_single_root.sql
--
-- ORDERING: this file must run AFTER 361_lab_f06_f07_f08_regional_isolation.sql,
-- which installs the current body of public._ops_scope_region. It must NOT be left
-- to filename order: as text, "1007_" sorts before "361_", so a lexicographic walk
-- applies this file first, CREATE OR REPLACE creates the function because nothing
-- is there yet, and 361 then replaces it with the old body. The fix would appear
-- applied and would be gone, with no error anywhere. The preflight below refuses
-- that case rather than allowing it, and it also refuses to overwrite a definition
-- it does not recognise.
--
-- WHY. _ops_scope_region answers one question: when an entity has no region, which
-- region should the scope check use? Since 361 it answers with
--
--   SELECT r.id FROM public.regions r
--   WHERE r.parent_region_id IS NULL ORDER BY r.created_at LIMIT 1
--
-- That is not a definition of the root. It is the oldest row that happens to be a
-- root today. Twenty live policies route through this function (the chat set, the
-- two reservations policies, order_tracking, the three product_inventory
-- scoped-admin arms, merchant_ledger, merchant_payout_requests,
-- driver_obligations), and the RPC layer reaches it through
-- admin_has_row_permission. The day a second root region exists, every one of them
-- silently changes what it grants: the tiebreak moves, no error is raised, and no
-- test fails. A silent change in who can read merchant and member rows is the
-- worst failure shape available, because nothing anywhere reports it.
--
-- Measured before this file was written: exactly one root region on production and
-- on staging (Egypt, 00000000-0000-0000-0000-000000000001), so the tiebreak is
-- invisible today and this migration changes no behaviour on either database.
--
-- WHAT IT DOES. A NULL region now resolves only when exactly one root region
-- exists. If more than one exists the function raises and names every root it
-- found, with its id, so whoever hits this mid-deploy knows which rows to look at.
-- Three behaviours are preserved exactly:
--
--   * a non-NULL region is returned unchanged, without reading the regions table;
--   * NULL with exactly one root returns that root, as before;
--   * NULL with no root at all still returns NULL, as the COALESCE did.
--
-- Only the ambiguous case changes, and it changes from a guess to a refusal.
--
-- WHAT IT DOES NOT DO. It does not decide what a missing region means. Whether a
-- NULL region should mean the root or mean nothing is an open question across 45
-- live policies (25 plain, 20 through this wrapper) with no ADR recording either,
-- and that is the owner's to settle. This file only refuses to guess where a guess
-- would move access.
--
-- Signature, volatility, SECURITY DEFINER and search_path are unchanged, so the
-- existing ACL (postgres, service_role, authenticated) survives CREATE OR REPLACE
-- and no GRANT statement is needed here.
--
-- LANGUAGE DOES CHANGE, from sql to plpgsql, and that is a query-shape change as
-- well as a behaviour change. A SQL-language function cannot RAISE, so the refusal
-- forces plpgsql. The consequence: 361's single-SELECT STABLE LANGUAGE sql body is
-- inlined by the planner into every policy expression that calls it, so the region
-- lookup folds into the plan of the query that triggers the policy; a plpgsql
-- function is never inlined and is called once per row. On the twenty RLS policies
-- that route through this function - the chat set, order_tracking, reservations,
-- product_inventory, merchant_ledger, merchant_payout_requests,
-- driver_obligations - that is a different query shape, not only a different
-- answer, and it is stated here rather than left to be found later from a query
-- plan. It is not a reason to keep the guess: an inlined guess is still a guess.
--
-- DO NOT EDIT THE BODY BELOW CASUALLY. 1116 (sec/1034-admin-scope-guard) pins this
-- function's prosrc at a283d18a / 1142 and refuses to run if it has moved, so a comment
-- change inside the function is not free even when it only corrects a number: it breaks
-- the file after this one and the refusal will name 1116 rather than this file. The three
-- comments inside the body are part of that pinned text.
--
-- Test: supabase/tests/1007_ops_scope_region_single_root_test.sql

-- ---------- preflight: the pre-image is 361's body, or nothing happens ----------
-- The pin is the md5 of the complete prosrc, not a substring test. A LIKE passes a
-- body that keeps the shape and changes the meaning, and the point of this
-- preflight is that 1007 never overwrites a definition it was not written against.
--   c_361  : 361_lab_f06_f07_f08_regional_isolation.sql's approved body, 259 chars
--   c_1007 : this file's own body, 1142 chars - a re-run, which is a no-op
-- Both were read back from the database after the round trip, not copied from the
-- file text, so a whitespace change on either side fails the pin instead of sliding
-- through it.
DO $pre1007$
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
    RAISE EXCEPTION '1007 preflight: public._ops_scope_region(uuid) does not exist, so this file is running before 361_lab_f06_f07_f08_regional_isolation.sql. Creating it here would leave 361 to replace it with the old body and the fix would be silently gone. This file must be applied after 361, in numeric order.'
      USING ERRCODE = 'raise_exception';
  END IF;

  v_md5 := md5(v_body);

  IF v_md5 = c_1007 THEN
    RAISE NOTICE '1007: already applied - the installed body is byte for byte the one this file writes (md5 %, % chars)', c_1007, length(v_body);
  ELSIF v_md5 <> c_361 THEN
    RAISE EXCEPTION '1007 preflight: public._ops_scope_region(uuid) is not the definition 1007 was written against: md5 % (% chars) is neither 361''s approved body (md5 %, 259 chars) nor this file''s own (md5 %, 1142 chars). Refusing to overwrite it. Found: %',
      v_md5, length(v_body), c_361, c_1007, left(v_body, 300)
      USING ERRCODE = 'raise_exception';
  END IF;
END
$pre1007$;

CREATE OR REPLACE FUNCTION public._ops_scope_region(p_region uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_roots uuid[];
  v_named text;
BEGIN
  -- An explicit region is the caller's answer already. Return it untouched and do
  -- not read the regions table: this is the path every scoped policy takes when the
  -- entity does have a region.
  IF p_region IS NOT NULL THEN
    RETURN p_region;
  END IF;

  SELECT array_agg(r.id ORDER BY r.created_at, r.id),
         string_agg(format('%s [%s]', coalesce(r.name_en, r.name_ar), r.id), ', ' ORDER BY r.created_at, r.id)
    INTO v_roots, v_named
    FROM public.regions r
   WHERE r.parent_region_id IS NULL;

  -- No root region at all: the COALESCE returned NULL here and still does.
  IF v_roots IS NULL THEN
    RETURN NULL;
  END IF;

  IF array_length(v_roots, 1) > 1 THEN
    RAISE EXCEPTION
      'SCOPE_UNRESOLVED: ops_scope_region found % root regions (%), so a region-less entity has no single root to scope against',
      array_length(v_roots, 1), v_named
      USING ERRCODE = 'raise_exception',
            HINT = 'Give the extra roots a parent, or have the caller pass an explicit region. Do not reorder by created_at to pick one.';
  END IF;

  RETURN v_roots[1];
END
$function$;

-- ---------- post-pin: what got installed is what this file wrote ----------
-- The preflight pins the body this file was cut against. This pins the body it installs,
-- and it is the only thing that will ever assert it: nothing above 1007 re-emits
-- _ops_scope_region, so a body that went stale after a restore or a hand-edit would
-- otherwise never be noticed. Refusal names actual and expected, the shape 1115 uses.
DO $post1007$
DECLARE
  v_md5 text;
  v_len int;
  c_new CONSTANT text := 'a283d18a2f3422ea38a3a788d8dcbe36';
  c_len CONSTANT int := 1142;
BEGIN
  SELECT md5(p.prosrc), length(p.prosrc) INTO v_md5, v_len
    FROM pg_proc p WHERE p.oid = to_regprocedure('public._ops_scope_region(uuid)');

  IF v_md5 IS DISTINCT FROM c_new OR v_len IS DISTINCT FROM c_len THEN
    RAISE EXCEPTION '1007 post-pin: public._ops_scope_region(uuid) is % / %, expected % / %. The body that got installed is not the one this file wrote - do not record 1007 as applied.',
      coalesce(v_md5, '<missing>'), coalesce(v_len, -1), c_new, c_len;
  END IF;
END
$post1007$;
