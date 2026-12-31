-- Rollback for 1387_shop_types_registry: the written CHECK and the
-- pre-1387 function bodies come back, the registry leaves.
--
-- What this refuses, loudly, before touching anything:
--   * A database whose 1387 bodies drifted from the pins below - the
--     registry was revised somewhere and that revision needs its own
--     rollback.
--   * Merchants typed with a key outside the 46 inherited values.
--     Rolling back would have to convert them to something the old
--     CHECK accepts, and a silent conversion to 'general' is exactly
--     the defect 1381/1387 removed. The refusal names the merchants;
--     an admin flips them to an inherited type first, or the registry
--     stays.
--   * Presets beyond 446's 'cafe', or products carrying a
--     preset_source other than 'cafe': the restored 446 bodies cannot
--     see them, so dropping the presets table would strand their
--     provenance. Remove those presets first.
--
-- What survives, stated plainly:
--   * shop_type_requests (1381's table) and its history. Requests
--     approved into a created type keep their approved_type text as
--     the audit record; the merchant flip itself is what the refusal
--     above makes an admin undo first.
--   * catalog_categories rows the registry synced. A category for a
--     created type is deactivated here so customers stop seeing a
--     browse chip for a type that no longer exists; the row stays as
--     history.
--   * log_admin_action rows (SHOP_TYPE_*) remain the audit trail.
--   * Shops created under registry types that are also inherited
--     types keep their type - the CHECK accepts the same 46.
--
-- The client must roll back with this file if it already reads
-- shop_types_list (phase B): against the restored server the list
-- RPC is gone. A pre-phase-B client (the 29-type list) works against
-- the restored 1381 gate unchanged.
--
-- No top-level BEGIN/COMMIT (the applier wraps the batch).

DO $rollback$
DECLARE
  v_src text;
  v_bad text;
BEGIN
  IF to_regclass('public.shop_types') IS NULL THEN
    RAISE EXCEPTION 'shop_types_registry rollback: shop_types is absent; nothing to roll back from';
  END IF;

  -- R17(e): this pin is re-measured on the chain build and named in the ledger row. It recognises ONE known
  -- successor and refuses everything else. 1444 replaces this two-argument body with a delegating wrapper that
  -- passes NULL::uuid, so after 1444 lands the 1387 body is gone by design and not by drift. Refusing it made
  -- every later migration unrollbackable, which is the opposite of what this guard is for; accepting any body
  -- would make the guard decorative. So: 1387's body -> restore it; 1444's wrapper -> 1387 is undone and the
  -- two-argument door becomes 1381's body, and 1444's wrapper is NOT put back, because a rollback undoes its
  -- own migration and reinstating its successor was never 1387's to do (the warning at the end of this file
  -- records that state as a partial revert); anything else -> refuse, because that is genuine drift.
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public.cashier_create_shop(text, text)'::regprocedure;
  IF md5(v_src) = '727cca2a0f772d9dc3d008e04402dcb5' AND length(v_src) = 5135 THEN
    PERFORM set_config('rollback1387.cashier_body', 'own', false);
    RAISE NOTICE 'shop_types_registry rollback: cashier_create_shop is the 1387 body; it will be restored to 1381';
  ELSIF md5(v_src) = '8bb0b09c7ecc4b362a5df3420794709e' AND length(v_src) = 355 THEN
    -- The known successor. Nothing of 1444's is captured or restored: the restore below writes 1381's body
    -- over this door and leaves 1444's three-argument function alone, so the net effect is that 1387 is undone
    -- and the ownership fix is gone at this door only.
    PERFORM set_config('rollback1387.cashier_body', 'successor_1444', false);
    RAISE NOTICE 'shop_types_registry rollback: cashier_create_shop carries the 1444 delegating wrapper (known successor, not drift); 1387 is undone and the two-argument door becomes 1381''s body - see the PARTIAL REVERT warning at the end of this file';
  ELSE
    RAISE EXCEPTION 'shop_types_registry rollback: cashier_create_shop body is neither the 1387 body nor the 1444 successor wrapper (md5 %, length %) - genuine drift, refusing', md5(v_src), length(v_src);
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public.admin_decide_shop_type_request(uuid, boolean, text, text, text, text, text, text, integer, text[], text, text[], text, boolean)'::regprocedure;
  ASSERT md5(v_src) = 'de4927096288f3f8896a69cbd6c1f6dd' AND length(v_src) = 6176,
    'shop_types_registry rollback: admin_decide_shop_type_request body drifted';
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public.merchant_apply_preset(text, uuid)'::regprocedure;
  ASSERT md5(v_src) = '7d301aaa555dee020a3ef236e3b788eb' AND length(v_src) = 4273,
    'shop_types_registry rollback: merchant_apply_preset body drifted';
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public.merchant_remove_preset(text, uuid)'::regprocedure;
  ASSERT md5(v_src) = 'bdbcaab5c2d2de22e47826cc8eac5c6e' AND length(v_src) = 3513,
    'shop_types_registry rollback: merchant_remove_preset body drifted';
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public.is_cashier_type(text)'::regprocedure;
  ASSERT md5(v_src) = '12a392f6e435cd1cb4ea60527382c21e' AND length(v_src) = 114,
    'shop_types_registry rollback: is_cashier_type body drifted';
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public._valid_permission(text)'::regprocedure;
  ASSERT md5(v_src) = 'cd30e6b43888503ed89f816347510401' AND length(v_src) = 1244,
    'shop_types_registry rollback: _valid_permission body drifted';
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public.admin_upsert_shop_type(text, text, text, text, text, text, integer, boolean, boolean, text, text[], text, text[])'::regprocedure;
  ASSERT md5(v_src) = '251ccd8fd15cae82bb369c284c4af0eb' AND length(v_src) = 4888,
    'shop_types_registry rollback: admin_upsert_shop_type body drifted';
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public._sync_shop_type_category(text)'::regprocedure;
  ASSERT md5(v_src) = '2fc8d7c131271f4478eeeef39cd5254b' AND length(v_src) = 2136,
    'shop_types_registry rollback: _sync_shop_type_category body drifted';

  SELECT string_agg(m.id::text || ' (' || m.type || ')', ', ' ORDER BY m.created_at) INTO v_bad
    FROM (SELECT id, type, created_at FROM public.merchants
           WHERE type NOT IN (
             'food','restaurant','grocery','supermarket','pharmacy','electronics',
             'fashion','flowers','bakery','general','fruits','meat','seafood',
             'sweets','clothing','shoes','mobile','furniture','home','cafe',
             'petShop','fitness','gas','carwash','perfumes','spices','dairy',
             'accessories','butcher','vegetables','service','home_services',
             'plumbing','electrical','cleaning','handyman','carpentry',
             'ac_maintenance','painting','pest_control','appliance_repair',
             'doctor','clinic','other','juice_shop','advertising')
           ORDER BY created_at LIMIT 20) m;
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'shop_types_registry rollback refused: merchants carry post-registry types the 1207 CHECK cannot hold: %. Flip them to an inherited type first; nothing was converted.', v_bad;
  END IF;

  SELECT string_agg(DISTINCT preset_key, ', ') INTO v_bad
    FROM public.shop_type_presets WHERE preset_key <> 'cafe';
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'shop_types_registry rollback refused: presets beyond 446''s cafe exist: %. Remove them first.', v_bad;
  END IF;
  SELECT string_agg(DISTINCT preset_source, ', ') INTO v_bad
    FROM public.products WHERE preset_source IS NOT NULL AND preset_source <> 'cafe';
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'shop_types_registry rollback refused: products carry post-registry preset provenance: %. Remove those presets first.', v_bad;
  END IF;
END $rollback$;

-- Customer chips for created types go dark; inherited types keep
-- whatever category state they had.
UPDATE public.catalog_categories
   SET is_active = false
 WHERE merchant_type IN (SELECT key FROM public.shop_types WHERE created_via = 'admin_request');

-- ─── restore the partition and the CHECK ─────────────────────────────
ALTER TABLE public.merchants DROP CONSTRAINT merchants_type_fkey;
ALTER TABLE public.merchants ADD CONSTRAINT merchants_type_check
  CHECK ((type = ANY (ARRAY['food'::text, 'restaurant'::text, 'grocery'::text, 'supermarket'::text, 'pharmacy'::text, 'electronics'::text, 'fashion'::text, 'flowers'::text, 'bakery'::text, 'general'::text, 'fruits'::text, 'meat'::text, 'seafood'::text, 'sweets'::text, 'clothing'::text, 'shoes'::text, 'mobile'::text, 'furniture'::text, 'home'::text, 'cafe'::text, 'petShop'::text, 'fitness'::text, 'gas'::text, 'carwash'::text, 'perfumes'::text, 'spices'::text, 'dairy'::text, 'accessories'::text, 'butcher'::text, 'vegetables'::text, 'service'::text, 'home_services'::text, 'plumbing'::text, 'electrical'::text, 'cleaning'::text, 'handyman'::text, 'carpentry'::text, 'ac_maintenance'::text, 'painting'::text, 'pest_control'::text, 'appliance_repair'::text, 'doctor'::text, 'clinic'::text, 'other'::text, 'juice_shop'::text, 'advertising'::text])));

CREATE OR REPLACE FUNCTION public.is_cashier_type(p_type text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT coalesce(p_type = ANY (ARRAY[
    'food','restaurant','cafe','juice_shop','bakery','sweets','grocery',
    'supermarket','pharmacy','fruits','vegetables','butcher','meat','seafood','dairy',
    'spices','general','electronics','mobile','fashion','clothing','shoes',
    'accessories','perfumes','flowers','petShop','furniture','home',
    'advertising'
  ]), false);
$function$;

CREATE OR REPLACE FUNCTION public.is_simple_service_type(p_type text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SECURITY INVOKER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT coalesce(p_type = ANY (ARRAY[
    'service','home_services','plumbing','electrical','cleaning','handyman',
    'carpentry','ac_maintenance','painting','pest_control',
    'appliance_repair','doctor','clinic','other','gas','carwash','fitness'
  ]), false);
$function$;

REVOKE EXECUTE ON FUNCTION public.is_cashier_type(text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.is_simple_service_type(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.is_cashier_type(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_simple_service_type(text) TO authenticated;

-- ─── restore the 1381 creation gate and decision ─────────────────────
CREATE OR REPLACE FUNCTION public.cashier_create_shop(p_name text, p_type text DEFAULT 'general'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_name text;
  v_type text;
  v_shop uuid;
  v_email text;
  v_phone text;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.users u WHERE u.id = v_uid AND u.account_status = 'active') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'ACCOUNT_NOT_ACTIVE');
  END IF;

  v_name := btrim(COALESCE(p_name, ''));
  IF length(v_name) < 2 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NAME_REQUIRED');
  END IF;
  v_name := left(v_name, 80);

  -- The whitelist is is_cashier_type itself, the predicate the 445 staff
  -- gates call: a type the server stores is a type staff can sell under,
  -- by construction. Anything else is refused by name. The 796 fallback
  -- to 'general' is gone: it stored mis-typed shops silently, and a
  -- client typo ('petshop' for 'petShop') must surface, not store.
  v_type := btrim(COALESCE(p_type, ''));
  IF NOT public.is_cashier_type(v_type) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'TYPE_NOT_CASHIER');
  END IF;

  -- One cashier shop per account. The lock makes two concurrent taps (or a
  -- retry after a lost answer) return the same row instead of two shops.
  PERFORM pg_catalog.pg_advisory_xact_lock(hashtext('cashier_shop:' || v_uid::text)::bigint);
  -- _cashier_grant() serializes on the per-user license key, not on this one, so
  -- a payment and a creation for the same account could each read before the
  -- other committed: the grant's merchant loop would see no shop, this insert's
  -- license trigger would see no active user license, and both would commit with
  -- the shop unlicensed and LICENSE_REQUIRED forever after. Take that key too,
  -- always after the shop key, so the two paths run in one order. The grant never
  -- takes the shop key, so this order cannot deadlock.
  PERFORM pg_catalog.pg_advisory_xact_lock(hashtext('cashier_user_lic:' || v_uid::text)::bigint);
  SELECT m.id INTO v_shop
    FROM public.merchants m
   WHERE m.owner_user_id = v_uid
   ORDER BY m.created_at
   LIMIT 1;
  IF FOUND THEN
    RETURN jsonb_build_object('ok', true, 'shop_id', v_shop, 'created', false);
  END IF;

  SELECT u.email, u.phone INTO v_email, v_phone FROM public.users u WHERE u.id = v_uid;

  INSERT INTO public.merchants (owner_user_id, name, type, status, is_open, email, phone)
  VALUES (v_uid, v_name, v_type, 'pending', false, v_email, v_phone)
  RETURNING id INTO v_shop;

  -- Same label cashier_register_account() writes, so the account is a cashier
  -- account whichever call comes first.
  INSERT INTO public.cashier_accounts (user_id) VALUES (v_uid) ON CONFLICT DO NOTHING;

  RETURN jsonb_build_object('ok', true, 'shop_id', v_shop, 'created', true);
END;
$function$;

REVOKE ALL ON FUNCTION public.cashier_create_shop(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_create_shop(text, text) TO authenticated;

-- If the 1444 wrapper was there before this rollback ran, the 2-argument door is now 1381's body, which is what
-- this rollback restores. It is NOT put back, and that is the more correct design rather than a concession: a
-- rollback undoes its OWN migration, and putting 1444's wrapper back would restore something that was never
-- 1387's to restore. 1387's own test asserts the restored 1381 gate at T6, which is right. The applier never produces this order - 1444 is
-- rolled back before 1387 - so this is the test's order only, and it is recorded rather than silent.
DO $successor$
BEGIN
  IF current_setting('rollback1387.cashier_body', true) = 'successor_1444' THEN
    RAISE NOTICE 'shop_types_registry rollback: found 1444''s delegating wrapper on the two-argument door; this rollback restores 1381''s body there, which is the correct action - 1444''s wrapper was never 1387''s to restore';
  END IF;
  -- Keyed on the STATE this rollback leaves, not on the body it found. 1444's three-argument implementation
  -- still installed means the ownership fix is half in place whichever body the two-argument door carries now.
  -- A body-keyed warning misses the hand sequence 1387 rollback then 1381 rollback, where the second step
  -- removes the fix at the door the shipped cashier calls and prints nothing at all.
  IF to_regprocedure('public.cashier_create_shop(text, text, uuid)') IS NOT NULL THEN
    RAISE WARNING 'shop_types_registry rollback: PARTIAL REVERT - 1444''s three-argument cashier_create_shop(p_name, p_type, p_owner_user_id) is still installed and still refuses a platform owner who names no merchant, while the two-argument door now runs 1381''s body, so the 1444 ownership fix is GONE at the door the shipped cashier calls. The applier never produces this - it rolls 1444 back first - but a hand run does, so read this line before you stop.';
  END IF;
END $successor$;

DROP FUNCTION public.admin_decide_shop_type_request(uuid, boolean, text, text, text, text, text, text, integer, text[], text, text[], text, boolean);
CREATE OR REPLACE FUNCTION public.admin_decide_shop_type_request(p_request_id uuid, p_approve boolean, p_type text DEFAULT NULL, p_note text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_req public.shop_type_requests%ROWTYPE;
  v_old_type text;
  v_new_type text;
  v_note text := NULLIF(btrim(p_note), '');
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authenticated' USING ERRCODE = '28000';
  END IF;
  IF NOT public.admin_has_permission('MERCHANT_EDIT') THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_approve IS NULL THEN
    RAISE EXCEPTION 'Decision required';
  END IF;

  SELECT * INTO v_req FROM public.shop_type_requests WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Type request not found';
  END IF;
  -- The same region scope 1035 applies to a merchant edit: deciding a
  -- type request edits the merchant, so it takes the merchant-edit scope.
  IF NOT (public._admin_write_scope(public._merchant_region_id(v_req.merchant_id))
          AND public.admin_has_row_permission('MERCHANT_EDIT', public._merchant_region_id(v_req.merchant_id))) THEN
    RAISE EXCEPTION 'Outside authorized region';
  END IF;
  IF v_req.status <> 'pending' THEN
    RAISE EXCEPTION 'Request already decided';
  END IF;

  SELECT m.type INTO v_old_type FROM public.merchants m WHERE m.id = v_req.merchant_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Merchant not found';
  END IF;

  IF p_approve THEN
    -- Approval lands only on a real cashier type. An unknown slug and a
    -- simple-service type are refused by the same predicate, and the
    -- request stays pending: a genuinely new type value arrives through
    -- a numbered migration (CHECK + partition together), then the admin
    -- approves into it here.
    IF NOT public.is_cashier_type(p_type) THEN
      RAISE EXCEPTION 'Not a cashier type: %', COALESCE(p_type, '(null)');
    END IF;
    UPDATE public.merchants
       SET type = p_type,
           updated_at = now()
     WHERE id = v_req.merchant_id;
    UPDATE public.shop_type_requests
       SET status = 'approved',
           approved_type = p_type,
           review_note = v_note,
           reviewed_by = auth.uid(),
           reviewed_at = now(),
           updated_at = now()
     WHERE id = v_req.id;
    v_new_type := p_type;
    PERFORM public.log_admin_action(
      'SHOP_TYPE_REQUEST_APPROVED', 'merchants', v_req.merchant_id::text,
      jsonb_build_object('type', v_old_type),
      jsonb_build_object('type', v_new_type, 'requested_name', v_req.requested_name),
      v_note, NULL);
    RETURN jsonb_build_object('request_id', v_req.id, 'status', 'approved',
                              'merchant_id', v_req.merchant_id, 'type', v_new_type);
  END IF;

  UPDATE public.shop_type_requests
     SET status = 'rejected',
         review_note = v_note,
         reviewed_by = auth.uid(),
         reviewed_at = now(),
         updated_at = now()
   WHERE id = v_req.id;
  PERFORM public.log_admin_action(
    'SHOP_TYPE_REQUEST_REJECTED', 'merchants', v_req.merchant_id::text,
    jsonb_build_object('type', v_old_type),
    jsonb_build_object('type', v_old_type, 'requested_name', v_req.requested_name),
    v_note, NULL);
  RETURN jsonb_build_object('request_id', v_req.id, 'status', 'rejected',
                            'merchant_id', v_req.merchant_id, 'type', v_old_type);
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_decide_shop_type_request(uuid, boolean, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_decide_shop_type_request(uuid, boolean, text, text) TO authenticated, service_role;

-- ─── restore the 446 preset functions ────────────────────────────────
CREATE OR REPLACE FUNCTION public.merchant_apply_preset(p_preset text, p_merchant_id uuid DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_m public.merchants%ROWTYPE;
  v_catalog jsonb;
  v_prod record;
  v_grp record;
  v_mod record;
  v_pid uuid;
  v_gid uuid;
  v_inserted int := 0;
  v_existing int := 0;
BEGIN
  -- Flag-gated (security NB-5): platform kill switch, default off. Note
  -- _resolve_owned_merchant also passes for IN-SCOPE ADMINS
  -- (is_merchant_owner semantics), so "owner-only" here is
  -- owner-or-scoped-admin -- accepted: the admin app is the control room.
  IF NOT public.feature_enabled('merchant_presets') THEN
    RAISE EXCEPTION 'presets are not enabled';
  END IF;
  v_m := public._resolve_owned_merchant(p_merchant_id);
  IF p_preset IS DISTINCT FROM 'cafe' THEN
    RAISE EXCEPTION 'unknown preset';
  END IF;
  IF v_m.type NOT IN ('cafe','juice_shop') THEN
    RAISE EXCEPTION 'preset does not match this shop type';
  END IF;
  v_catalog := '[
    {"key":"espresso","name":"Espresso","name_ar":"إسبريسو","price":25},
    {"key":"latte","name":"Latte","name_ar":"لاتيه","price":35},
    {"key":"cappuccino","name":"Cappuccino","name_ar":"كابتشينو","price":35},
    {"key":"orange_juice","name":"Fresh Orange Juice","name_ar":"عصير برتقال طازج","price":30},
    {"key":"mango_juice","name":"Mango Juice","name_ar":"عصير مانجو","price":35},
    {"key":"mint_lemonade","name":"Mint Lemonade","name_ar":"ليمون بالنعناع","price":28}
  ]'::jsonb;
  FOR v_prod IN SELECT value FROM jsonb_array_elements(v_catalog) LOOP
    INSERT INTO public.products
      (merchant_id, name, name_ar, price, stock_quantity, is_available, preset_source, preset_key)
    VALUES
      (v_m.id, v_prod.value ->> 'name', v_prod.value ->> 'name_ar',
       (v_prod.value ->> 'price')::numeric, NULL, true, 'cafe', v_prod.value ->> 'key')
    ON CONFLICT (merchant_id, preset_source, preset_key) WHERE preset_source IS NOT NULL
    DO NOTHING
    RETURNING id INTO v_pid;
    IF v_pid IS NULL THEN
      SELECT p2.id INTO v_pid FROM public.products p2
       WHERE p2.merchant_id = v_m.id AND p2.preset_source = 'cafe'
         AND p2.preset_key = v_prod.value ->> 'key';
      v_existing := v_existing + 1;
    ELSE
      v_inserted := v_inserted + 1;
    END IF;
    -- every drink: required size group (base price = small), optional extras
    FOR v_grp IN SELECT value FROM jsonb_array_elements('[
      {"key":"size","name":"Size","name_ar":"الحجم","min":1,"max":1,"mods":[
        {"key":"small","name":"Small","name_ar":"صغير","delta":0},
        {"key":"medium","name":"Medium","name_ar":"وسط","delta":10},
        {"key":"large","name":"Large","name_ar":"كبير","delta":15}]},
      {"key":"extras","name":"Extras","name_ar":"إضافات","min":0,"max":3,"mods":[
        {"key":"shot","name":"Extra shot","name_ar":"شوت إضافي","delta":8},
        {"key":"cream","name":"Whipped cream","name_ar":"كريمة مخفوقة","delta":10},
        {"key":"caramel","name":"Caramel","name_ar":"كراميل","delta":6}]}
    ]'::jsonb) LOOP
      INSERT INTO public.product_modifier_groups
        (product_id, name, name_ar, is_required, max_selections, preset_source, preset_key)
      VALUES
        (v_pid, v_grp.value ->> 'name', v_grp.value ->> 'name_ar',
         ((v_grp.value ->> 'min')::int > 0), (v_grp.value ->> 'max')::int,
         'cafe', v_grp.value ->> 'key')
      ON CONFLICT (product_id, preset_source, preset_key) WHERE preset_source IS NOT NULL
      DO NOTHING
      RETURNING id INTO v_gid;
      IF v_gid IS NULL THEN
        SELECT g2.id INTO v_gid FROM public.product_modifier_groups g2
         WHERE g2.product_id = v_pid AND g2.preset_source = 'cafe'
           AND g2.preset_key = v_grp.value ->> 'key';
      END IF;
      FOR v_mod IN SELECT value FROM jsonb_array_elements(v_grp.value -> 'mods') LOOP
        INSERT INTO public.product_modifier_options
          (group_id, name, name_ar, price_adjustment, preset_source, preset_key)
        VALUES
          (v_gid, v_mod.value ->> 'name', v_mod.value ->> 'name_ar',
           (v_mod.value ->> 'delta')::numeric, 'cafe', v_mod.value ->> 'key')
        ON CONFLICT (group_id, preset_source, preset_key) WHERE preset_source IS NOT NULL
        DO NOTHING;
      END LOOP;
    END LOOP;
  END LOOP;
  INSERT INTO public.merchant_staff_events (staff_id, merchant_id, kind, detail, actor_id)
  VALUES (NULL, v_m.id, 'preset_applied',
          jsonb_build_object('preset', 'cafe', 'products_inserted', v_inserted,
                             'products_existing', v_existing),
          auth.uid());
  RETURN jsonb_build_object('ok', true, 'preset', 'cafe',
                            'products_inserted', v_inserted,
                            'products_existing', v_existing);
END;
$function$;

REVOKE ALL ON FUNCTION public.merchant_apply_preset(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_apply_preset(text, uuid) TO authenticated;
CREATE OR REPLACE FUNCTION public.merchant_remove_preset(p_preset text, p_merchant_id uuid DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_m public.merchants%ROWTYPE;
  v_pid uuid;
  v_deleted int := 0;
  v_soft int := 0;
  v_detached int := 0;
  v_has_children boolean;
  v_referenced boolean;
BEGIN
  IF NOT public.feature_enabled('merchant_presets') THEN
    RAISE EXCEPTION 'presets are not enabled';
  END IF;
  v_m := public._resolve_owned_merchant(p_merchant_id);
  IF p_preset IS DISTINCT FROM 'cafe' THEN
    RAISE EXCEPTION 'unknown preset';
  END IF;
  -- 1) preset marker options go (only preset_source rows)
  DELETE FROM public.product_modifier_options o
   WHERE o.preset_source = p_preset
     AND o.group_id IN (SELECT g.id FROM public.product_modifier_groups g
                         JOIN public.products pr ON pr.id = g.product_id
                        WHERE pr.merchant_id = v_m.id AND pr.preset_source = p_preset);
  -- 2) preset groups with NO owner-added options left are deleted; a
  -- preset group the owner extended keeps the owner's options and is
  -- detached (markers cleared) instead.
  DELETE FROM public.product_modifier_groups g
   WHERE g.preset_source = p_preset
     AND g.product_id IN (SELECT pr.id FROM public.products pr
                           WHERE pr.merchant_id = v_m.id AND pr.preset_source = p_preset)
     AND NOT EXISTS (SELECT 1 FROM public.product_modifier_options o
                      WHERE o.group_id = g.id);
  UPDATE public.product_modifier_groups g
     SET preset_source = NULL, preset_key = NULL
   WHERE g.preset_source = p_preset
     AND g.product_id IN (SELECT pr.id FROM public.products pr
                           WHERE pr.merchant_id = v_m.id AND pr.preset_source = p_preset);
  -- 3) products: owner-customized -> detach; FK-referenced -> soft-remove;
  -- otherwise hard delete.
  FOR v_pid IN SELECT pr.id FROM public.products pr
                WHERE pr.merchant_id = v_m.id AND pr.preset_source = p_preset LOOP
    v_has_children := EXISTS (SELECT 1 FROM public.product_modifier_groups g
                               WHERE g.product_id = v_pid);
    v_referenced := EXISTS (SELECT 1 FROM public.order_items oi WHERE oi.product_id = v_pid)
                 OR EXISTS (SELECT 1 FROM public.reviews r WHERE r.product_id = v_pid)
                 OR EXISTS (SELECT 1 FROM public.pos_stock_moves sm WHERE sm.product_id = v_pid)
                 OR EXISTS (SELECT 1 FROM public.pos_price_history ph WHERE ph.product_id = v_pid);
    IF v_has_children THEN
      UPDATE public.products SET preset_source = NULL, preset_key = NULL WHERE id = v_pid;
      v_detached := v_detached + 1;
    ELSIF v_referenced THEN
      UPDATE public.products SET preset_source = NULL, preset_key = NULL,
                                 is_available = false
       WHERE id = v_pid;
      v_soft := v_soft + 1;
    ELSE
      DELETE FROM public.products WHERE id = v_pid;
      v_deleted := v_deleted + 1;
    END IF;
  END LOOP;
  INSERT INTO public.merchant_staff_events (staff_id, merchant_id, kind, detail, actor_id)
  VALUES (NULL, v_m.id, 'preset_removed',
          jsonb_build_object('preset', p_preset, 'deleted', v_deleted,
                             'soft_removed', v_soft, 'detached', v_detached),
          auth.uid());
  RETURN jsonb_build_object('ok', true, 'preset', p_preset, 'deleted', v_deleted,
                            'soft_removed', v_soft, 'detached', v_detached);
END;
$function$;

REVOKE ALL ON FUNCTION public.merchant_remove_preset(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_remove_preset(text, uuid) TO authenticated;

-- ─── restore the 1366 permission vocabulary ──────────────────────────
CREATE OR REPLACE FUNCTION public._valid_permission(p_permission text)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 1366: the 50-code list 1355 installed, re-emitted whole.
  SELECT p_permission IN (
    'ADMIN_CREATE', 'ADMIN_ASSIGN', 'ADMIN_ROLE_ASSIGN', 'ADMIN_REGION_ASSIGN',
    'ADMIN_SUPERVISOR_ASSIGN', 'ADMIN_SUSPEND',
    'MEMBER_VIEW', 'MEMBER_VIEW_LOCATION', 'MEMBER_VIEW_CHAT_HISTORY',
    'MEMBER_VIEW_COMPLAINTS', 'MEMBER_VIEW_TIMELINE', 'MEMBER_VIEW_DOCUMENTS',
    'MEMBER_MODERATE', 'MEMBER_WARN', 'MEMBER_RESTRICT', 'MEMBER_SUSPEND',
    'MEMBER_BAN', 'MEMBER_DELETE',
    'EMERGENCY_VIEW', 'EMERGENCY_AUDIO',
    'OFFER_CREATE', 'OFFER_REVIEW', 'OFFER_APPROVE', 'OFFER_PUBLISH',
    'PLATFORM_REVENUE',
    'FINANCIAL_VIEW', 'FINANCIAL_SETTLEMENT_APPROVE', 'FINANCIAL_TOPUP_APPROVE', 'FINANCIAL_WALLET_MANAGE', 'FINANCIAL_COLLECT',
    'ORDER_VIEW', 'ORDER_MANAGE', 'ORDER_DISPATCH', 'ORDER_CANCEL',
    'MERCHANT_VIEW', 'MERCHANT_APPROVE', 'MERCHANT_SUSPEND', 'MERCHANT_EDIT',
    'DRIVER_VIEW', 'DRIVER_APPROVE', 'DRIVER_VERIFY', 'DRIVER_SUSPEND',
    'ESCALATION_VIEW', 'ESCALATION_RESOLVE',
    'SETTINGS_VIEW', 'SETTINGS_EDIT',
    'AUDIT_LOG_VIEW', 'ANALYTICS_VIEW',
    'VERIFICATION_GRANT', 'PHARMACY_LICENSE_APPROVE' /* 1366 */
  );
$function$;

-- ─── drop the registry ───────────────────────────────────────────────
DROP FUNCTION public.admin_upsert_shop_type_preset(text, text, jsonb, boolean);
DROP FUNCTION public.admin_upsert_shop_type(text, text, text, text, text, text, integer, boolean, boolean, text, text[], text, text[]);
DROP FUNCTION public.admin_list_shop_types();
DROP FUNCTION public.shop_types_list(text);
DROP FUNCTION public._sync_shop_type_category(text);
DROP TABLE public.shop_type_presets;
DROP TABLE public.shop_types;

DO $post$
DECLARE
  v_src text;
  v_def text;
BEGIN
  SELECT pg_get_constraintdef(oid) INTO v_def FROM pg_constraint
   WHERE conname = 'merchants_type_check' AND conrelid = 'public.merchants'::regclass;
  ASSERT v_def = 'CHECK ((type = ANY (ARRAY[''food''::text, ''restaurant''::text, ''grocery''::text, ''supermarket''::text, ''pharmacy''::text, ''electronics''::text, ''fashion''::text, ''flowers''::text, ''bakery''::text, ''general''::text, ''fruits''::text, ''meat''::text, ''seafood''::text, ''sweets''::text, ''clothing''::text, ''shoes''::text, ''mobile''::text, ''furniture''::text, ''home''::text, ''cafe''::text, ''petShop''::text, ''fitness''::text, ''gas''::text, ''carwash''::text, ''perfumes''::text, ''spices''::text, ''dairy''::text, ''accessories''::text, ''butcher''::text, ''vegetables''::text, ''service''::text, ''home_services''::text, ''plumbing''::text, ''electrical''::text, ''cleaning''::text, ''handyman''::text, ''carpentry''::text, ''ac_maintenance''::text, ''painting''::text, ''pest_control''::text, ''appliance_repair''::text, ''doctor''::text, ''clinic''::text, ''other''::text, ''juice_shop''::text, ''advertising''::text])))',
    'shop_types_registry rollback: restored CHECK is not the 1207 post-image';
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public.cashier_create_shop(text, text)'::regprocedure;
  -- Either 1381's body (the rollback's own restore) or the 1444 successor wrapper (when a later migration owns
  -- the body). Any third body is drift and fails here as it always did.
  ASSERT (md5(v_src) = '98e08ceaa4d48c3b686351beda95acc4' AND length(v_src) = 2778)
      OR (md5(v_src) = '8bb0b09c7ecc4b362a5df3420794709e' AND length(v_src) = 355),
    'shop_types_registry rollback: cashier_create_shop is neither the 1381 body nor the 1444 successor wrapper';
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public.admin_decide_shop_type_request(uuid, boolean, text, text)'::regprocedure;
  ASSERT md5(v_src) = '3ea086ba44c8aa8fd4334f72bc29776b' AND length(v_src) = 3211,
    'shop_types_registry rollback: decide is not the 1381 body';
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public.merchant_apply_preset(text, uuid)'::regprocedure;
  ASSERT md5(v_src) = 'f9a642abd5ff6592503fdcbc7ea30857' AND length(v_src) = 4628,
    'shop_types_registry rollback: merchant_apply_preset is not the 446 body';
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public.merchant_remove_preset(text, uuid)'::regprocedure;
  ASSERT md5(v_src) = '3b379dc1fdb7d04b707311947d56402a' AND length(v_src) = 3333,
    'shop_types_registry rollback: merchant_remove_preset is not the 446 body';
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public.is_cashier_type(text)'::regprocedure;
  ASSERT md5(v_src) = '87bf45152b4624621729ad8163d3641f' AND length(v_src) = 377,
    'shop_types_registry rollback: is_cashier_type is not the 1207 body';
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public.is_simple_service_type(text)'::regprocedure;
  ASSERT md5(v_src) = '4a6a2508321d151d4499743207c2fb81' AND length(v_src) = 266,
    'shop_types_registry rollback: is_simple_service_type is not the 445 body';
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public._valid_permission(text)'::regprocedure;
  ASSERT md5(v_src) = '6de15e4551652f368c5cf18f79f1d9b9' AND length(v_src) = 1152,
    'shop_types_registry rollback: _valid_permission is not the 1366 body';
  ASSERT to_regclass('public.shop_types') IS NULL, 'shop_types_registry rollback: shop_types still exists';
  ASSERT to_regclass('public.shop_type_presets') IS NULL, 'shop_types_registry rollback: shop_type_presets still exists';
  ASSERT to_regclass('public.shop_type_requests') IS NOT NULL,
    'shop_types_registry rollback: 1381 shop_type_requests must survive';
  ASSERT public.is_cashier_type('petShop'), 'shop_types_registry rollback: petShop must classify';
  ASSERT NOT public.is_cashier_type('petshop'), 'shop_types_registry rollback: petshop must not classify';
END $post$;

-- The migration registry row stays on purpose, so the tree has to say somewhere that the fix is gone:
-- supabase_migrations.rollback_records is that place, as every rollback after 1038 records. Guarded by
-- to_regclass() because a database that predates 1038 has no table and this rollback must still run there
-- (984 and 892 carry the same guard for the same reason), and an upsert because this file is written to
-- survive a second run - a bare INSERT would be the one statement in it that cannot.
DO $record$
BEGIN
  IF to_regclass('supabase_migrations.rollback_records') IS NOT NULL THEN
    INSERT INTO supabase_migrations.rollback_records (version, reason)
    VALUES ('1387', 'rolled back 1387: the shop_types registry, its FK and its presets are gone. If 1444 was applied, the two-argument cashier_create_shop is 1381''s body again (the 1444 ownership fix is gone at that door) while 1444''s three-argument function remains')
    ON CONFLICT (version) DO UPDATE
      SET rolled_back_at = now(), reason = excluded.reason, operator = current_user;
  ELSE
    RAISE NOTICE 'shop_types_registry rollback: rollback record NOT written - supabase_migrations.rollback_records is absent on this database (it predates 1038), so nothing outside this output says the fix is gone';
  END IF;
END
$record$;
