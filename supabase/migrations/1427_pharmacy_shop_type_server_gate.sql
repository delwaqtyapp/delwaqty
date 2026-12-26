-- 1427: a shop cannot make itself a pharmacy on the server.
--
-- WHAT WAS OPEN. #2221 removes 'pharmacy' from the types the cashier
-- till offers, but the server still accepted it from any caller:
-- cashier_create_shop (1387 body) validates the requested type only
-- against the registry (known key, surface='cashier', is_active), and
-- 'pharmacy' is a cashier type, so a modified client - or any
-- authenticated caller of the RPC - created a shop already typed
-- 'pharmacy' with no license proof submitted, let alone approved.
-- The conversion door was the same shape: admin_decide_shop_type_request
-- (1387 body) flips merchants.type to any live cashier type on a
-- MERCHANT_EDIT approval, 'pharmacy' included, and its create-a-type
-- arm could declare a pharmacy_license-gated type and flip the shop
-- into it in the same call. Neither door is the pharmacy license
-- decision.
--
-- THE SANCTIONED PATH, unchanged. A shop is created under a plain
-- type, the owner submits license proof (submit_pharmacy_license),
-- and decide_pharmacy_license - the owner, or an active admin holding
-- an explicit PHARMACY_LICENSE_APPROVE grant - approves it; approval
-- is what sets merchants.type = 'pharmacy' (1355). Medicine sales to
-- customer apps stay closed until company registration either way;
-- this file opens nothing, it only closes the side doors around
-- that decision.
--
-- WHAT THIS FILE DOES, three layers, fail closed:
--   1. cashier_create_shop refuses a 'pharmacy' key, and any type
--      whose registry row declares gate_kind='pharmacy_license',
--      with {ok:false, reason:'PHARMACY_LICENSE_REQUIRED'} and
--      creates nothing. The refusal sits after the existing-shop
--      replay, beside SHOP_TYPE_INACTIVE (1387's order): an owner
--      who already has a shop and retries still gets that shop back
--      with its real type in the bundle; only a genuinely new
--      pharmacy-typed shop is refused.
--   2. admin_decide_shop_type_request refuses to approve a flip into
--      'pharmacy' / a pharmacy_license-gated type, and refuses to
--      create such a type with a shop flipped into it; the request
--      stays pending. Registry management itself is untouched:
--      admin_upsert_shop_type can still declare a gated type, it
--      just cannot put a shop in one.
--   3. A BEFORE INSERT OR UPDATE OF type trigger on merchants is the
--      backstop for every other door (update_my_storefront's admin
--      arm, any present or future RPC that writes merchants.type):
--      a caller with an auth.uid() cannot insert a pharmacy-typed
--      shop, nor convert an existing shop into a gated type, unless
--      an approved, unexpired license proof is already on record for
--      that merchant - which is exactly the state
--      decide_pharmacy_license leaves in the same transaction before
--      it flips the type, so the sanctioned path passes. The check
--      reads the license row directly, not
--      _pharmacy_license_approved: that predicate also demands
--      merchants.status='active' and a matching document fingerprint,
--      which are the medicine gate's conditions, and a pending shop
--      whose proof was just approved must still be flippable by the
--      decision that approved it. Server writes with no auth.uid()
--      (migrations, jobs, service role) pass, the 1383
--      guard_delivery_pricing shape; anon cannot write merchants at
--      all. Rows already typed 'pharmacy' are untouched: the trigger
--      fires only on a change into a gated type, and revoking a
--      license still closes the medicine gate exactly as 1355 left it.
--
-- Bodies are spliced, not re-emitted (the 1397 pattern): each splice
-- is pinned on the stripped prosrc of the 1387 body it rewrites,
-- re-derived from that file's text, and the inverse replace must
-- return the pre-image byte for byte. A body that is neither the
-- pre-image nor the post-image is refused by name.
--
-- Test: supabase/tests/1427_pharmacy_shop_type_server_gate_test.sql
-- (failing-first: on the pre-1427 bodies the creation call succeeds
-- and stores a pharmacy-typed shop). The 1381 alignment test's
-- section B now creates the 28 non-gated cashier types; its partition
-- assertion (29 cashier types, pharmacy among them) is unchanged,
-- because is_cashier_type still classifies pharmacy - a licensed
-- pharmacy's staff gates depend on it.
-- Rollback: supabase/rollback/1427_pharmacy_shop_type_server_gate_rollback.sql
-- No top-level BEGIN/COMMIT: the applier wraps the batch.

DO $pre$
BEGIN
  IF to_regclass('public.merchants') IS NULL
     OR to_regclass('public.shop_types') IS NULL
     OR to_regclass('public.merchant_pharmacy_licenses') IS NULL THEN
    RAISE EXCEPTION '1427 aborted: a table this migration needs is missing';
  END IF;
  IF to_regprocedure('public.cashier_create_shop(text,text)') IS NULL
     OR to_regprocedure('public.admin_decide_shop_type_request(uuid,boolean,text,text,text,text,text,text,integer,text[],text,text[],text,boolean)') IS NULL
     OR to_regprocedure('public.decide_pharmacy_license(uuid,boolean,text,date,timestamptz,text,text)') IS NULL THEN
    RAISE EXCEPTION '1427 aborted: a function this migration patches or names is missing';
  END IF;
END
$pre$;

-- ─── 1. the creation door ────────────────────────────────────────────
DO $apply_cashier_create_shop$
DECLARE
  v_src text;
  v_def text;
  v_new text;
BEGIN
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.cashier_create_shop(text,text)'::regprocedure;
  IF length(v_src) = 5854 AND md5(v_src) = '97879cb1af35b60bfa927372d8deb716' THEN
    RAISE NOTICE '1427: cashier_create_shop already refuses the pharmacy type';
  ELSIF length(v_src) = 5134 AND md5(v_src) = '15f39302489f99df56c300072affae4d' THEN
    v_def := pg_get_functiondef('public.cashier_create_shop(text,text)'::regprocedure);
    IF (length(v_def) - length(replace(v_def, $o1$  IF NOT v_st.is_active THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'SHOP_TYPE_INACTIVE');
  END IF;$o1$, ''))) <> length($o1$  IF NOT v_st.is_active THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'SHOP_TYPE_INACTIVE');
  END IF;$o1$) THEN
      RAISE EXCEPTION '1427: the splice anchor in cashier_create_shop does not appear exactly once - body drifted, read it before patching';
    END IF;
    v_new := v_def;
    v_new := replace(v_new,
      $o1$  IF NOT v_st.is_active THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'SHOP_TYPE_INACTIVE');
  END IF;$o1$,
      $n1$  -- 1427: a pharmacy is not self-assignable. The type is recorded only
  -- by decide_pharmacy_license approving submitted license proof (1355);
  -- creating the shop already typed 'pharmacy' (or any
  -- pharmacy_license-gated type) would walk around that decision, so
  -- the creation door refuses it by name and creates nothing. The shop
  -- is created under a plain type, submits proof, and approval flips
  -- the type. This sits after the replay above, beside the inactive
  -- refusal: an owner who already has a shop still gets that shop back.
  IF v_st.key = 'pharmacy' OR v_st.gate_kind = 'pharmacy_license' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'PHARMACY_LICENSE_REQUIRED');
  END IF;
  IF NOT v_st.is_active THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'SHOP_TYPE_INACTIVE');
  END IF;$n1$);
    EXECUTE v_new;
    SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
     WHERE p.oid = 'public.cashier_create_shop(text,text)'::regprocedure;
    IF length(v_src) <> 5854 OR md5(v_src) <> '97879cb1af35b60bfa927372d8deb716' THEN
      RAISE EXCEPTION '1427: cashier_create_shop did not take the pharmacy refusal (found % / %)', length(v_src), md5(v_src);
    END IF;
    IF md5(replace(v_src,
      $n1$  -- 1427: a pharmacy is not self-assignable. The type is recorded only
  -- by decide_pharmacy_license approving submitted license proof (1355);
  -- creating the shop already typed 'pharmacy' (or any
  -- pharmacy_license-gated type) would walk around that decision, so
  -- the creation door refuses it by name and creates nothing. The shop
  -- is created under a plain type, submits proof, and approval flips
  -- the type. This sits after the replay above, beside the inactive
  -- refusal: an owner who already has a shop still gets that shop back.
  IF v_st.key = 'pharmacy' OR v_st.gate_kind = 'pharmacy_license' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'PHARMACY_LICENSE_REQUIRED');
  END IF;
  IF NOT v_st.is_active THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'SHOP_TYPE_INACTIVE');
  END IF;$n1$,
      $o1$  IF NOT v_st.is_active THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'SHOP_TYPE_INACTIVE');
  END IF;$o1$)) <> '15f39302489f99df56c300072affae4d' THEN
      RAISE EXCEPTION '1427: the splice into cashier_create_shop changed more than the refusal - the inverse replace does not return the pre-image';
    END IF;
  ELSE
    RAISE EXCEPTION '1427: cashier_create_shop is neither the pinned pre-image (5134/15f39302489f99df56c300072affae4d) nor the post-image; found % / %. Read the body before patching it', length(v_src), md5(v_src);
  END IF;
END
$apply_cashier_create_shop$;

-- ─── 2. the conversion door ──────────────────────────────────────────
DO $apply_admin_decide_shop_type_request$
DECLARE
  v_src text;
  v_def text;
  v_new text;
BEGIN
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.admin_decide_shop_type_request(uuid,boolean,text,text,text,text,text,text,integer,text[],text,text[],text,boolean)'::regprocedure;
  IF length(v_src) = 7236 AND md5(v_src) = '36adfc90f60f41922533679bb9eca84b' THEN
    RAISE NOTICE '1427: admin_decide_shop_type_request already refuses the pharmacy type';
  ELSIF length(v_src) = 6175 AND md5(v_src) = 'dd39d5a127182b9009857896530ced6a' THEN
    v_def := pg_get_functiondef('public.admin_decide_shop_type_request(uuid,boolean,text,text,text,text,text,text,integer,text[],text,text[],text,boolean)'::regprocedure);
    IF (length(v_def) - length(replace(v_def, $o2$      IF NOT v_st.is_active THEN
        RAISE EXCEPTION 'Shop type is inactive: %', v_new_type;
      END IF;$o2$, ''))) <> length($o2$      IF NOT v_st.is_active THEN
        RAISE EXCEPTION 'Shop type is inactive: %', v_new_type;
      END IF;$o2$) THEN
      RAISE EXCEPTION '1427: the splice anchor in admin_decide_shop_type_request does not appear exactly once - body drifted, read it before patching';
    END IF;
    IF (length(v_def) - length(replace(v_def, $o3$      IF COALESCE(p_gate_kind, 'none') NOT IN ('none', 'pharmacy_license') THEN
        RAISE EXCEPTION 'Invalid gate kind: %', p_gate_kind;
      END IF;$o3$, ''))) <> length($o3$      IF COALESCE(p_gate_kind, 'none') NOT IN ('none', 'pharmacy_license') THEN
        RAISE EXCEPTION 'Invalid gate kind: %', p_gate_kind;
      END IF;$o3$) THEN
      RAISE EXCEPTION '1427: the splice anchor in admin_decide_shop_type_request does not appear exactly once - body drifted, read it before patching';
    END IF;
    v_new := v_def;
    v_new := replace(v_new,
      $o2$      IF NOT v_st.is_active THEN
        RAISE EXCEPTION 'Shop type is inactive: %', v_new_type;
      END IF;$o2$,
      $n2$      IF NOT v_st.is_active THEN
        RAISE EXCEPTION 'Shop type is inactive: %', v_new_type;
      END IF;
      -- 1427: approving a type request is not the pharmacy license
      -- decision. A shop becomes 'pharmacy' (or any
      -- pharmacy_license-gated type) only when decide_pharmacy_license
      -- approves submitted license proof (1355); this door refuses the
      -- flip and the request stays pending.
      IF v_st.key = 'pharmacy' OR v_st.gate_kind = 'pharmacy_license' THEN
        RAISE EXCEPTION 'PHARMACY_LICENSE_REQUIRED: % is decided by decide_pharmacy_license on submitted license proof, not by a shop-type request', v_new_type;
      END IF;$n2$);
    v_new := replace(v_new,
      $o3$      IF COALESCE(p_gate_kind, 'none') NOT IN ('none', 'pharmacy_license') THEN
        RAISE EXCEPTION 'Invalid gate kind: %', p_gate_kind;
      END IF;$o3$,
      $n3$      IF COALESCE(p_gate_kind, 'none') NOT IN ('none', 'pharmacy_license') THEN
        RAISE EXCEPTION 'Invalid gate kind: %', p_gate_kind;
      END IF;
      -- 1427: creating a pharmacy_license-gated type here would flip
      -- this shop into it in the same call, around the license
      -- decision. Registry management (admin_upsert_shop_type) can
      -- still declare such a type; no shop is flipped into it here.
      IF COALESCE(p_gate_kind, 'none') = 'pharmacy_license' THEN
        RAISE EXCEPTION 'PHARMACY_LICENSE_REQUIRED: a pharmacy_license-gated type is not approved into existence with a shop already flipped into it';
      END IF;$n3$);
    EXECUTE v_new;
    SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
     WHERE p.oid = 'public.admin_decide_shop_type_request(uuid,boolean,text,text,text,text,text,text,integer,text[],text,text[],text,boolean)'::regprocedure;
    IF length(v_src) <> 7236 OR md5(v_src) <> '36adfc90f60f41922533679bb9eca84b' THEN
      RAISE EXCEPTION '1427: admin_decide_shop_type_request did not take the pharmacy refusal (found % / %)', length(v_src), md5(v_src);
    END IF;
    IF md5(replace(replace(v_src,
      $n3$      IF COALESCE(p_gate_kind, 'none') NOT IN ('none', 'pharmacy_license') THEN
        RAISE EXCEPTION 'Invalid gate kind: %', p_gate_kind;
      END IF;
      -- 1427: creating a pharmacy_license-gated type here would flip
      -- this shop into it in the same call, around the license
      -- decision. Registry management (admin_upsert_shop_type) can
      -- still declare such a type; no shop is flipped into it here.
      IF COALESCE(p_gate_kind, 'none') = 'pharmacy_license' THEN
        RAISE EXCEPTION 'PHARMACY_LICENSE_REQUIRED: a pharmacy_license-gated type is not approved into existence with a shop already flipped into it';
      END IF;$n3$,
      $o3$      IF COALESCE(p_gate_kind, 'none') NOT IN ('none', 'pharmacy_license') THEN
        RAISE EXCEPTION 'Invalid gate kind: %', p_gate_kind;
      END IF;$o3$),
      $n2$      IF NOT v_st.is_active THEN
        RAISE EXCEPTION 'Shop type is inactive: %', v_new_type;
      END IF;
      -- 1427: approving a type request is not the pharmacy license
      -- decision. A shop becomes 'pharmacy' (or any
      -- pharmacy_license-gated type) only when decide_pharmacy_license
      -- approves submitted license proof (1355); this door refuses the
      -- flip and the request stays pending.
      IF v_st.key = 'pharmacy' OR v_st.gate_kind = 'pharmacy_license' THEN
        RAISE EXCEPTION 'PHARMACY_LICENSE_REQUIRED: % is decided by decide_pharmacy_license on submitted license proof, not by a shop-type request', v_new_type;
      END IF;$n2$,
      $o2$      IF NOT v_st.is_active THEN
        RAISE EXCEPTION 'Shop type is inactive: %', v_new_type;
      END IF;$o2$)) <> 'dd39d5a127182b9009857896530ced6a' THEN
      RAISE EXCEPTION '1427: the splice into admin_decide_shop_type_request changed more than the refusal - the inverse replace does not return the pre-image';
    END IF;
  ELSE
    RAISE EXCEPTION '1427: admin_decide_shop_type_request is neither the pinned pre-image (6175/dd39d5a127182b9009857896530ced6a) nor the post-image; found % / %. Read the body before patching it', length(v_src), md5(v_src);
  END IF;
END
$apply_admin_decide_shop_type_request$;

-- ─── 3. the backstop: no authenticated write puts a shop in a gated type
CREATE OR REPLACE FUNCTION public.guard_merchants_pharmacy_type()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- Server writes (migrations, jobs, service role) carry no
  -- auth.uid() and pass, the 1383 shape. Every client door - an RPC
  -- runs with its caller's uid even when SECURITY DEFINER - is read.
  IF auth.uid() IS NULL THEN
    RETURN NEW;
  END IF;
  IF NEW.type IS NULL THEN
    RETURN NEW;
  END IF;
  -- Only a change INTO a gated type is this guard's business. A row
  -- already typed 'pharmacy' keeps every other write, and a resend of
  -- the same type converts nothing.
  IF TG_OP = 'UPDATE' AND OLD.type IS NOT DISTINCT FROM NEW.type THEN
    RETURN NEW;
  END IF;
  IF NEW.type <> 'pharmacy'
     AND NOT EXISTS (SELECT 1 FROM public.shop_types st
                      WHERE st.key = NEW.type
                        AND st.gate_kind = 'pharmacy_license') THEN
    RETURN NEW;
  END IF;
  -- The one state that may flip a shop into a gated type: approved,
  -- unexpired license proof already on record for this merchant.
  -- decide_pharmacy_license writes exactly that state in the same
  -- transaction before it flips the type.
  IF EXISTS (SELECT 1 FROM public.merchant_pharmacy_licenses l
              WHERE l.merchant_id = NEW.id
                AND l.status = 'approved'
                AND (l.expires_at IS NULL OR l.expires_at >= CURRENT_DATE)) THEN
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'PHARMACY_LICENSE_REQUIRED: a shop becomes a pharmacy only through decide_pharmacy_license approving submitted license proof'
    USING ERRCODE = '42501';
END;
$function$;
REVOKE ALL ON FUNCTION public.guard_merchants_pharmacy_type() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_guard_merchants_pharmacy_type ON public.merchants;
CREATE TRIGGER trg_guard_merchants_pharmacy_type
  BEFORE INSERT OR UPDATE OF type ON public.merchants
  FOR EACH ROW EXECUTE FUNCTION public.guard_merchants_pharmacy_type();

-- ─── 4. postcheck ────────────────────────────────────────────────────
DO $post$
BEGIN
  ASSERT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgname = 'trg_guard_merchants_pharmacy_type'
                    AND tgrelid = 'public.merchants'::regclass
                    AND NOT tgisinternal),
    '1427 post: the merchants pharmacy-type guard trigger is missing';
  ASSERT NOT has_function_privilege('anon', 'public.guard_merchants_pharmacy_type()', 'EXECUTE'),
    '1427 post: anon must not execute the guard function';
  ASSERT NOT has_function_privilege('authenticated', 'public.guard_merchants_pharmacy_type()', 'EXECUTE'),
    '1427 post: authenticated must not execute the guard function';
  ASSERT (SELECT gate_kind FROM public.shop_types WHERE key = 'pharmacy') = 'pharmacy_license',
    '1427 post: the pharmacy registry row lost its gate declaration';
  ASSERT public.is_cashier_type('pharmacy'),
    '1427 post: pharmacy must stay a cashier type for the licensed shop staff gates';
END $post$;
