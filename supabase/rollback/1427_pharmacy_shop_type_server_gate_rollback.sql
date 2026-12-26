-- Rollback of 1427: drop the merchants guard, restore the two 1387
-- bodies byte for byte. This reopens the side doors 1427 closed -
-- cashier_create_shop and admin_decide_shop_type_request accept the
-- pharmacy type again - so it is an emergency path, not a state to
-- sit in. No top-level BEGIN/COMMIT: the runner wraps the batch.
DROP TRIGGER IF EXISTS trg_guard_merchants_pharmacy_type ON public.merchants;
DROP FUNCTION IF EXISTS public.guard_merchants_pharmacy_type();
DO $rb_cashier_create_shop$
DECLARE
  v_src text;
  v_def text;
  v_new text;
BEGIN
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.cashier_create_shop(text,text)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1427 rollback: cashier_create_shop is missing';
  END IF;
  IF length(v_src) = 5134 AND md5(v_src) = '15f39302489f99df56c300072affae4d' THEN
    RAISE NOTICE '1427 rollback: cashier_create_shop is already at its pre-1427 body';
  ELSIF length(v_src) = 5854 AND md5(v_src) = '97879cb1af35b60bfa927372d8deb716' THEN
    v_def := pg_get_functiondef('public.cashier_create_shop(text,text)'::regprocedure);
    v_new := v_def;
    v_new := replace(v_new,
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
  END IF;$o1$);
    EXECUTE v_new;
    SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
     WHERE p.oid = 'public.cashier_create_shop(text,text)'::regprocedure;
    IF length(v_src) <> 5134 OR md5(v_src) <> '15f39302489f99df56c300072affae4d' THEN
      RAISE EXCEPTION '1427 rollback: cashier_create_shop did not return to its pre-image (found % / %)', length(v_src), md5(v_src);
    END IF;
  ELSE
    RAISE EXCEPTION '1427 rollback: cashier_create_shop is neither the 1427 post-image nor the pre-image; found % / %. Read the body before rolling back', length(v_src), md5(v_src);
  END IF;
END
$rb_cashier_create_shop$;
DO $rb_admin_decide_shop_type_request$
DECLARE
  v_src text;
  v_def text;
  v_new text;
BEGIN
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.admin_decide_shop_type_request(uuid,boolean,text,text,text,text,text,text,integer,text[],text,text[],text,boolean)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1427 rollback: admin_decide_shop_type_request is missing';
  END IF;
  IF length(v_src) = 6175 AND md5(v_src) = 'dd39d5a127182b9009857896530ced6a' THEN
    RAISE NOTICE '1427 rollback: admin_decide_shop_type_request is already at its pre-1427 body';
  ELSIF length(v_src) = 7236 AND md5(v_src) = '36adfc90f60f41922533679bb9eca84b' THEN
    v_def := pg_get_functiondef('public.admin_decide_shop_type_request(uuid,boolean,text,text,text,text,text,text,integer,text[],text,text[],text,boolean)'::regprocedure);
    v_new := v_def;
    v_new := replace(v_new,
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
      END IF;$o2$);
    v_new := replace(v_new,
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
      END IF;$o3$);
    EXECUTE v_new;
    SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
     WHERE p.oid = 'public.admin_decide_shop_type_request(uuid,boolean,text,text,text,text,text,text,integer,text[],text,text[],text,boolean)'::regprocedure;
    IF length(v_src) <> 6175 OR md5(v_src) <> 'dd39d5a127182b9009857896530ced6a' THEN
      RAISE EXCEPTION '1427 rollback: admin_decide_shop_type_request did not return to its pre-image (found % / %)', length(v_src), md5(v_src);
    END IF;
  ELSE
    RAISE EXCEPTION '1427 rollback: admin_decide_shop_type_request is neither the 1427 post-image nor the pre-image; found % / %. Read the body before rolling back', length(v_src), md5(v_src);
  END IF;
END
$rb_admin_decide_shop_type_request$;

DO $record$
BEGIN
  IF to_regclass('supabase_migrations.rollback_records') IS NOT NULL THEN
    INSERT INTO supabase_migrations.rollback_records (version, reason)
    VALUES ('1427', 'rollback of 1427: see the file header for what this undoes')
    ON CONFLICT (version) DO UPDATE
      SET rolled_back_at = now(), reason = excluded.reason, operator = current_user;
  END IF;
END
$record$;
