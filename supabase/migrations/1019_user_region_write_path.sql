-- 1019_user_region_write_path.sql
--
-- RENUMBERED. This file was written as 1016_user_region_write_path.sql on branch
-- fix/1016-user-region-write-path, whose base was never merged. 1016 is the wallet checkout
-- rollout flag, so this migration, its rollback and its test are renumbered to 1019 here. The
-- body is unchanged except for the number it names in the comments it writes and in the
-- messages it raises; nothing else about the SQL moved.
--
-- It follows 971_user_region_write_path, which installs set_my_region(). This file replaces
-- that function, so 971 is a dependency and is declared as one; the 410/361/408/610 set the
-- first version of this line carried is 971's own requirement and comes through it.
--
-- WHAT THIS DOES
--   1. Closes the direct write path into public.user_region_preferences for the
--      authenticated role and replaces it with set_my_region(), which accepts
--      'manual' or 'detected' only. 'verified' becomes a value only an admin
--      path can write.
--   2. Separates the two questions one table was answering:
--        _member_region_id(uuid)          = DISCOVERY  - where is this member
--        _member_verified_region_id(uuid) = AUTHORITY  - what may be done to
--                                                        this member's money
--      and repoints the money exits at the authority helper.
--   3. Leaves _member_region_id untouched, so admin member lists, the storage
--      document scope, campaigns, complaint assignment and the member profile
--      keep resolving members whose only row is 'detected'.
--
-- WHY
--   user_region_preferences was member-writable (authenticated held INSERT,
--   UPDATE, DELETE; RLS policy "owner rw" allows auth.uid() = user_id) and
--   _member_region_id returned the latest row whatever its source. That helper
--   scopes who may approve a payout, a top-up, a settlement code and a grace
--   grant, so a member could rewrite the fact that decided which admin could
--   approve their money, and could label it 'verified' while doing it.
--
--   A preference is the member's to change. An authority fact is not. This file
--   stops the authority check reading the preference; it does not merge them.
--
-- THE FALLBACK, STATED
--   A member with no verified region resolves to NULL for the money exits.
--   _admin_write_scope(NULL) returns true for the owner and for a country admin,
--   and false for a regional admin and an unassigned one; admin_review_payout
--   returns REGION_UNKNOWN for a non-owner when the region is NULL. So the
--   decision routes to platform-level admin and never to an arbitrary regional
--   admin. Read from both bodies in production before this file was written.
--
-- WHAT THIS DOES NOT DO
--   It does not require a verified region before money moves. It does not touch
--   _member_region_id's semantics. It does not derive a region from an address.
--
-- DRIFT GUARD
--   Every anchor check runs in the preflight block, before the first DDL, so a
--   drifted body cannot leave half a migration applied. The postcheck proves
--   each of the six now calls the authority helper and none still calls the
--   discovery one.
--
-- ROLLBACK
--   supabase/rollback/1019_user_region_write_path_rollback.sql restores the
--   bodies captured from production, then the grant, then drops the two new
--   functions.

DO $migration$
DECLARE
  v_targets regprocedure[] := ARRAY[
    'public.admin_review_payout(uuid,boolean,text)'::regprocedure,
    'public.admin_mark_payout_paid(uuid,text)'::regprocedure,
    'public.admin_reverse_payout(uuid,text)'::regprocedure,
    'public.admin_direct_topup(text,uuid,numeric,text)'::regprocedure,
    'public.admin_create_settlement_code(uuid)'::regprocedure,
    'public.admin_set_grace(uuid,integer,text)'::regprocedure
  ];
  v_rpc constant text := $q$
CREATE OR REPLACE FUNCTION public.set_my_region(
  p_region_id uuid,
  p_source    text DEFAULT 'manual'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_src text := lower(btrim(COALESCE(p_source, 'manual')));
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  -- 'verified' is an admin assertion about authority. A member never produces
  -- it; that is the whole reason this function exists.
  IF v_src NOT IN ('manual', 'detected') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SOURCE_NOT_ALLOWED');
  END IF;
  IF p_region_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.regions r WHERE r.id = p_region_id AND r.is_active
  ) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REGION_INVALID');
  END IF;
  INSERT INTO public.user_region_preferences (user_id, region_id, source, updated_at)
  VALUES (v_uid, p_region_id, v_src, now())
  ON CONFLICT (user_id) DO UPDATE
    SET region_id  = EXCLUDED.region_id,
        source     = EXCLUDED.source,
        updated_at = now();
  RETURN jsonb_build_object('ok', true, 'region_id', p_region_id, 'source', v_src);
END;
$function$;
$q$;
  v_authority constant text := $q$
CREATE OR REPLACE FUNCTION public._member_verified_region_id(p_member_id uuid)
RETURNS uuid
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT region_id FROM public.user_region_preferences
  WHERE user_id = p_member_id
    AND source = 'verified'
  ORDER BY updated_at DESC
  LIMIT 1;
$function$;
$q$;
  v_fn regprocedure;
  v_def text;
  v_new text;
  v_hits integer;
  v_patched integer := 0;
BEGIN
  -- ── Preflight: every anchor, before the first DDL ────────────────────────
  FOREACH v_fn IN ARRAY v_targets LOOP
    v_def := pg_get_functiondef(v_fn);
    v_hits := (length(v_def) - length(replace(v_def, '_member_region_id(', ''))) / length('_member_region_id(');
    IF v_hits = 0 THEN
      RAISE EXCEPTION '1019 aborted: % does not call the discovery helper - the target list is stale', v_fn;
    END IF;
    IF v_hits > 1 THEN
      RAISE EXCEPTION '1019 aborted: % calls the discovery helper % times - refusing to guess which one is the authority check', v_fn, v_hits;
    END IF;
  END LOOP;
  IF to_regprocedure('public.set_my_region(uuid,text)') IS NOT NULL THEN
    RAISE NOTICE '1019: set_my_region already exists, replacing';
  END IF;

  -- ── 1. The write path ────────────────────────────────────────────────────
  EXECUTE 'REVOKE INSERT, UPDATE, DELETE ON public.user_region_preferences FROM authenticated';
  EXECUTE v_rpc;
  EXECUTE 'REVOKE ALL ON FUNCTION public.set_my_region(uuid, text) FROM PUBLIC, anon';
  EXECUTE 'GRANT EXECUTE ON FUNCTION public.set_my_region(uuid, text) TO authenticated';

  -- ── 2. Two helpers, two questions ────────────────────────────────────────
  EXECUTE v_authority;
  EXECUTE 'REVOKE ALL ON FUNCTION public._member_verified_region_id(uuid) FROM PUBLIC, anon';
  EXECUTE 'GRANT EXECUTE ON FUNCTION public._member_verified_region_id(uuid) TO authenticated, service_role';
  EXECUTE $c$COMMENT ON FUNCTION public._member_verified_region_id(uuid) IS '1019 AUTHORITY: the region that decides what may be done to this member''s money. Reads only source = verified, which after 1019 only an admin path can write. Use this for money exits. A NULL answer routes the decision to platform-level admin; it never falls through to a regional admin.'$c$;
  EXECUTE $c$COMMENT ON FUNCTION public._member_region_id(uuid) IS '1019 DISCOVERY: where this member is, for showing, listing and filtering. Reads the latest row whatever its source, including the member''s own choice. Never use this to decide authority over money - use _member_verified_region_id.'$c$;

  -- ── 3. Repoint the money exits at the authority helper ───────────────────
  FOREACH v_fn IN ARRAY v_targets LOOP
    v_def := pg_get_functiondef(v_fn);
    v_new := replace(v_def, '_member_region_id(', '_member_verified_region_id(');
    EXECUTE v_new;
    v_patched := v_patched + 1;
  END LOOP;
  IF v_patched <> 6 THEN
    RAISE EXCEPTION '1019: patched % money exits, expected 6', v_patched;
  END IF;

  -- ── 4. Postcheck ─────────────────────────────────────────────────────────
  IF has_table_privilege('authenticated', 'public.user_region_preferences', 'INSERT')
     OR has_table_privilege('authenticated', 'public.user_region_preferences', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.user_region_preferences', 'DELETE') THEN
    RAISE EXCEPTION '1019: authenticated still holds a direct write on user_region_preferences';
  END IF;
  IF NOT has_table_privilege('authenticated', 'public.user_region_preferences', 'SELECT') THEN
    RAISE EXCEPTION '1019: authenticated lost SELECT on user_region_preferences';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.set_my_region(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '1019: authenticated cannot execute set_my_region';
  END IF;
  IF has_function_privilege('anon', 'public.set_my_region(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '1019: anon can execute set_my_region';
  END IF;
  FOREACH v_fn IN ARRAY v_targets LOOP
    v_def := pg_get_functiondef(v_fn);
    IF position('_member_verified_region_id(' in v_def) = 0 THEN
      RAISE EXCEPTION '1019: % does not call the authority helper after the patch', v_fn;
    END IF;
    IF position('_member_region_id(' in v_def) > 0 THEN
      RAISE EXCEPTION '1019: % still calls the discovery helper', v_fn;
    END IF;
  END LOOP;
  IF position('source = ''verified''' in pg_get_functiondef('public._member_verified_region_id(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1019: the authority helper does not filter on source = verified';
  END IF;
END
$migration$;
