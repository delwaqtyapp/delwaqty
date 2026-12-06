-- 901 rollback: restore the readers 901 merged, and leave the money path working.
--
-- ORDER IS THE POINT. Every body 901 rewrote is put back FIRST, and only then is
-- anything dropped. The previous version of this file dropped both resolver
-- functions at the top, then a few statements later found that its backfill
-- anchor no longer matched the body 901 installs, and raised. These files run
-- without an enclosing transaction, so those drops had already committed: the
-- database was left with both resolvers gone, the backfill still calling one of
-- them, and every goods settlement failing on a missing function. An undo that
-- cannot undo is worse than no undo, because it is the thing everyone reaches
-- for after a bad deploy. With this order a stale anchor costs a refusal and
-- changes nothing.
--
-- WHAT IS RESTORED. 749's commission_rates-only resolver (3 arguments), 590's
-- get_commission_rate (commission_rules only) and 590's my_commission_rate; the
-- POS call sites; the two delivery-time writers; the backfill's rate question;
-- and the two money-path writers 901 pointed at _require_commission_rate. After
-- this the screen and settlement read different tables again, which is the state
-- 901 exists to end - it is a rollback, not a fix.
--
-- WHAT IS NOT. 901 writes no rows, so there is no data to put back: this is a
-- schema and function rollback. The backfill's own writes, when an admin has run
-- it, are not reversed here.
--
-- RUN 902'S ROLLBACK FIRST when 902 is installed. 902 rewrote the posting body
-- to return the level it resolved at, and this file will not guess at a body it
-- does not recognise: restoring the wrong line is how a rollback quietly changes
-- the money path.

-- ── Refuse before touching anything if 902 is still on top ────────────────

DO $rollback$
DECLARE
  pre_v_post text;
  money_v_def text;
  money_v_n int;
  money_v_a_rd constant text := $q$  v_dr := public._require_commission_rate('driver', p_driver, public._driver_region(p_driver));$q$;
  money_v_r_rd constant text := $q$  v_dr := public._resolve_commission_rate('driver', p_driver, public._driver_region(p_driver));$q$;
  money_v_a_rm constant text := $q$  v_mr := public._require_commission_rate('merchant', p_merchant, public._merchant_region(p_merchant));$q$;
  money_v_r_rm constant text := $q$  v_mr := public._resolve_commission_rate('merchant', p_merchant, public._merchant_region(p_merchant));$q$;
  money_v_a_dp constant text := $q$  v_m_rate := public._require_commission_rate('merchant', o.merchant_id, public._merchant_region(o.merchant_id));$q$;
  money_v_r_dp constant text := $q$  v_m_rate := public._resolve_commission_rate('merchant', o.merchant_id, public._merchant_region(o.merchant_id));$q$;
  money_v_a_dp616 constant text := $q$  v_m_rate := public._require_commission_rate('merchant', NULL, NULL, v_merchant_owner, 'direct_payment');$q$;
  money_v_r_dp616 constant text := $q$  v_m_rate := public.get_commission_rate('merchant', 'direct_payment', v_merchant_owner);$q$;
  settle_shop_v_def text;
  settle_shop_v_n int;
  settle_shop_v_a_os constant text := $q$      v_rate := public._resolve_commission_rate('merchant', o.merchant_id, public._merchant_region(o.merchant_id));$q$;
  settle_shop_v_r_os constant text := $q$      v_rate := public.get_commission_rate('merchant', v_merchant_type, v_merchant_uid);$q$;
  settle_shop_v_a_de constant text := $q$        v_rate := public._resolve_commission_rate('merchant', v_order.merchant_id, public._merchant_region(v_order.merchant_id));$q$;
  settle_shop_v_r_de constant text := $q$        v_rate := public.get_commission_rate('merchant', v_merchant_type, v_merchant_uid);$q$;
  pos_v_sig text;
  pos_v_def text;
  pos_v_n int;
  pos_v_patched constant text := $q$v_rate := public._resolve_commission_rate('merchant', v_merchant.id, NULL);$q$;
  pos_v_orig constant text := $q$v_rate := public.get_commission_rate('merchant', v_merchant.type, v_merchant.owner_user_id);$q$;
  backfill_v_def text;
  backfill_v_a_decl constant text := $q$  v_res jsonb;   -- 901: the resolution, with the level that says whether a rule exists$q$;
  backfill_v_a_rate constant text := $q$    -- 901: the backfill acts only on a rule recorded for this merchant. A
    -- platform-wide rate is an answer about the platform, not about this shop,
    -- so a sale from before that decision existed stays missing instead of
    -- being charged after the fact.
    v_res := public._commission_rate_resolution('merchant', v_merchant.id, NULL, v_merchant.owner_user_id, v_merchant.type);
    v_rate := (v_res->>'rate')::numeric;
    IF v_rate IS NULL OR (v_res->>'level') NOT IN
         ('account_rule', 'individual_rate', 'service_category', 'governorate') THEN$q$;
  backfill_v_r_rate constant text := $q$    v_rate := public.get_commission_rate('merchant', v_merchant.type, v_merchant.owner_user_id);
    IF v_rate IS NULL THEN$q$;
  check_v_bad text[] := ARRAY[]::text[];
  check_v_post text;
  check_v_direct text;
  check_v_settle text;
  check_v_earn text;
BEGIN
  -- == pre ============================================================
  <<pre>>
  BEGIN
      pre_v_post := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
      IF position('merchant_level' in pre_v_post) > 0 THEN
        RAISE EXCEPTION '901 rollback: 902 is still installed (the posting body returns merchant_level). Run supabase/rollback/902_resolution_level_rollback.sql first. Nothing has been changed by this attempt.';
      END IF;
      IF position('resolution_level = v_mres' in
           pg_get_functiondef('public._direct_commission_post(uuid)'::regprocedure)) > 0 THEN
        RAISE EXCEPTION '901 rollback: 902 is still installed (the direct-payment post records a level). Run supabase/rollback/902_resolution_level_rollback.sql first. Nothing has been changed by this attempt.';
      END IF;
  END;
  -- ── The money path: the two writers that must refuse go back to the reader ─
  -- 901 pointed these at _require_commission_rate so a missing rate stops the
  -- post. That helper is dropped further down, so the calls have to come back to
  -- the plain resolver, which raises 749's own missing-rate error for a merchant
  -- with no commission_rates row.
  -- == money ==========================================================
  <<money>>
  BEGIN
      money_v_def := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
      IF position(money_v_a_rd in money_v_def) = 0 AND position(money_v_a_rm in money_v_def) = 0 THEN
        RAISE NOTICE '901 rollback: the posting body already reads the plain resolver';
      ELSE
        IF position(money_v_a_rd in money_v_def) > 0 THEN
          money_v_n := (length(money_v_def) - length(replace(money_v_def, money_v_a_rd, ''))) / length(money_v_a_rd);
          IF money_v_n <> 1 THEN
            RAISE EXCEPTION '901 rollback: the captain rate line appears % times in the posting body, expected 1', money_v_n;
          END IF;
          money_v_def := replace(money_v_def, money_v_a_rd, money_v_r_rd);
        END IF;
        IF position(money_v_a_rm in money_v_def) > 0 THEN
          money_v_n := (length(money_v_def) - length(replace(money_v_def, money_v_a_rm, ''))) / length(money_v_a_rm);
          IF money_v_n <> 1 THEN
            RAISE EXCEPTION '901 rollback: the merchant rate line appears % times in the posting body, expected 1', money_v_n;
          END IF;
          money_v_def := replace(money_v_def, money_v_a_rm, money_v_r_rm);
        END IF;
        EXECUTE money_v_def;
      END IF;

      money_v_def := pg_get_functiondef('public._direct_commission_post(uuid)'::regprocedure);
      IF position(money_v_a_dp in money_v_def) = 0 AND position(money_v_a_dp616 in money_v_def) = 0 THEN
        RAISE NOTICE '901 rollback: the direct post already reads the plain resolver';
      ELSE
        IF position(money_v_a_dp in money_v_def) > 0 THEN
          money_v_n := (length(money_v_def) - length(replace(money_v_def, money_v_a_dp, ''))) / length(money_v_a_dp);
          IF money_v_n <> 1 THEN
            RAISE EXCEPTION '901 rollback: the direct post rate line appears % times, expected 1', money_v_n;
          END IF;
          money_v_def := replace(money_v_def, money_v_a_dp, money_v_r_dp);
        ELSE
          money_v_n := (length(money_v_def) - length(replace(money_v_def, money_v_a_dp616, ''))) / length(money_v_a_dp616);
          IF money_v_n <> 1 THEN
            RAISE EXCEPTION '901 rollback: the direct post rate line appears % times, expected 1', money_v_n;
          END IF;
          money_v_def := replace(money_v_def, money_v_a_dp616, money_v_r_dp616);
        END IF;
        EXECUTE money_v_def;
      END IF;
  END;
  -- ── The two delivery-time writers go back to the owner-id call ────────────
  -- 901 passed the merchant row so a two-shop owner's sale keeps its shop rate.
  -- get_commission_rate takes a user id and nothing else, so the rollback puts
  -- the owner-id call back; that is the reader 590 installed.
  -- == settle_shop ====================================================
  <<settle_shop>>
  BEGIN
      settle_shop_v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
      IF position(settle_shop_v_a_os in settle_shop_v_def) = 0 AND position(settle_shop_v_r_os in settle_shop_v_def) > 0 THEN
        RAISE NOTICE '901 rollback: the order settlement already passes the owner id';
      ELSIF position(settle_shop_v_a_os in settle_shop_v_def) = 0 THEN
        -- Neither the call 901 installs nor the call 590 installed is in the body.
        -- Skipping here would announce success and leave the settlement on whichever
        -- reader the reformatted body happens to use, which after the resolver swap
        -- may be the commission_rates-only one: a merchant with a 0% account rule
        -- would be charged the platform rate. Refuse and name the writer.
        RAISE EXCEPTION '901 rollback: _record_order_settlement carries neither the 901 shop-row call nor the 590 owner-id call, so this rollback cannot prove which reader it uses. Refusing to leave the settlement on an unknown reader.';
      ELSE
        settle_shop_v_n := (length(settle_shop_v_def) - length(replace(settle_shop_v_def, settle_shop_v_a_os, ''))) / length(settle_shop_v_a_os);
        IF settle_shop_v_n <> 1 THEN
          RAISE EXCEPTION '901 rollback: the order settlement merchant line appears % times, expected 1', settle_shop_v_n;
        END IF;
        EXECUTE replace(settle_shop_v_def, settle_shop_v_a_os, settle_shop_v_r_os);
      END IF;

      settle_shop_v_def := pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure);
      IF position(settle_shop_v_a_de in settle_shop_v_def) = 0 AND position(settle_shop_v_r_de in settle_shop_v_def) > 0 THEN
        RAISE NOTICE '901 rollback: the delivery earnings already pass the owner id';
      ELSIF position(settle_shop_v_a_de in settle_shop_v_def) = 0 THEN
        RAISE EXCEPTION '901 rollback: _record_delivery_earnings carries neither the 901 shop-row call nor the 590 owner-id call, so this rollback cannot prove which reader it uses. Refusing to leave the delivery earnings on an unknown reader.';
      ELSE
        settle_shop_v_n := (length(settle_shop_v_def) - length(replace(settle_shop_v_def, settle_shop_v_a_de, ''))) / length(settle_shop_v_a_de);
        IF settle_shop_v_n <> 1 THEN
          RAISE EXCEPTION '901 rollback: the delivery earnings merchant line appears % times, expected 1', settle_shop_v_n;
        END IF;
        EXECUTE replace(settle_shop_v_def, settle_shop_v_a_de, settle_shop_v_r_de);
      END IF;
  END;
  -- ── The POS call sites: put the owner-id call back ─────────────────────────
  -- 901 patched pos_create_sale and cashier_sync_push to pass the merchant row
  -- instead of its owner's user id, because the resolver can no longer pick a
  -- shop for an owner with more than one. Rolling the readers back without
  -- rolling these back leaves the till on the three-argument, commission_rates-
  -- only resolver: an explicit 0% account rule in commission_rules stops applying
  -- at the till while every other path still honours it. Both bodies go back, and
  -- the postcheck below proves it.
  -- == pos ============================================================
  <<pos>>
  BEGIN
      FOREACH pos_v_sig IN ARRAY ARRAY['pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text)',
                                   'cashier_sync_push(uuid,jsonb,uuid,text)'] LOOP
        pos_v_def := pg_get_functiondef(('public.'||pos_v_sig)::regprocedure);
        IF position(pos_v_orig in pos_v_def) > 0 THEN
          RAISE NOTICE '901 rollback: % already calls get_commission_rate', pos_v_sig;
          CONTINUE;
        END IF;
        pos_v_n := (length(pos_v_def) - length(replace(pos_v_def, pos_v_patched, ''))) / length(pos_v_patched);
        IF pos_v_n <> 1 THEN
          RAISE EXCEPTION '901 rollback: % has % uses of the 901 commission call, expected exactly 1 (body drifted)', pos_v_sig, pos_v_n;
        END IF;
        EXECUTE replace(pos_v_def, pos_v_patched, pos_v_orig);
        IF position(pos_v_orig in pg_get_functiondef(('public.'||pos_v_sig)::regprocedure)) = 0 THEN
          RAISE EXCEPTION '901 rollback: % still does not call get_commission_rate after the rewrite', pos_v_sig;
        END IF;
      END LOOP;
  END;
  -- ── The backfill 901 taught to ask for a level ────────────────────────────
  -- 901 patched admin_backfill_missing_commissions to ask the resolution for the
  -- level instead of asking the till's reader for a rate. Dropping the resolver
  -- without putting that body back leaves an authorised backfill calling a
  -- function that no longer exists, so the first person to use the rollback for
  -- its purpose finds the backfill broken. A rollback that leaves a live function
  -- pointing at a dropped one is worse than no rollback, because it is the thing
  -- everyone trusts after a bad deploy.
  --
  -- The body goes back to the 607 shape: ask get_commission_rate, treat NULL as
  -- still missing. 607's classification order is untouched.
  -- == backfill =======================================================
  <<backfill>>
  BEGIN
      IF to_regprocedure('public.admin_backfill_missing_commissions(uuid[])') IS NULL THEN
        RAISE NOTICE '901 rollback: no backfill on this environment';
        EXIT backfill;
      END IF;
      backfill_v_def := pg_get_functiondef('public.admin_backfill_missing_commissions(uuid[])'::regprocedure);
      IF position('_commission_rate_resolution' in backfill_v_def) = 0 THEN
        RAISE NOTICE '901 rollback: the backfill already asks the till reader';
        EXIT backfill;
      END IF;
      IF (length(backfill_v_def) - length(replace(backfill_v_def, backfill_v_a_rate, ''))) / length(backfill_v_a_rate) <> 1 THEN
        RAISE EXCEPTION '901 rollback: backfill rate anchor not found exactly once (body drifted). Nothing has been changed by this attempt; sync the anchor in this file with the body 901 installs before running it again.';
      END IF;
      IF (length(backfill_v_def) - length(replace(backfill_v_def, backfill_v_a_decl, ''))) / length(backfill_v_a_decl) <> 1 THEN
        RAISE EXCEPTION '901 rollback: backfill DECLARE anchor not found exactly once (body drifted). Nothing has been changed by this attempt.';
      END IF;
      EXECUTE replace(replace(backfill_v_def, backfill_v_a_rate, backfill_v_r_rate), backfill_v_a_decl, '');
      IF position('_commission_rate_resolution' in
           pg_get_functiondef('public.admin_backfill_missing_commissions(uuid[])'::regprocedure)) > 0 THEN
        RAISE EXCEPTION '901 rollback: the backfill still calls the dropped resolver';
      END IF;
  END;
  -- ── Only now: drop what 901 created and put the old readers back ──────────
  -- == ddl ============================================================
  EXECUTE $ddl$DROP FUNCTION IF EXISTS public._require_commission_rate(text, uuid, uuid, uuid, text);$ddl$;
  -- == ddl ============================================================
  EXECUTE $ddl$DROP FUNCTION IF EXISTS public._resolve_commission_rate(text, uuid, uuid, uuid, text);$ddl$;
  -- == ddl ============================================================
  EXECUTE $ddl$DROP FUNCTION IF EXISTS public._commission_rate_resolution(text, uuid, uuid, uuid, text);$ddl$;
  -- == ddl ============================================================
  EXECUTE $ddl$CREATE OR REPLACE FUNCTION public._resolve_commission_rate(p_entity_type text, p_entity_id uuid, p_governorate_id uuid)
 RETURNS numeric LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_rate numeric;
BEGIN
  IF p_entity_id IS NOT NULL THEN
    SELECT rate_pct INTO v_rate FROM public.commission_rates
     WHERE scope = 'individual' AND entity_type = p_entity_type AND entity_id = p_entity_id;
    IF v_rate IS NOT NULL THEN RETURN v_rate; END IF;
  END IF;
  -- Verification finding 4: users.region_id may be any hierarchy level
  -- (governorate/markaz/city/district/area), so the governorate override
  -- lookup normalises it to the governorate ancestor first.
  IF p_governorate_id IS NOT NULL THEN
    SELECT rate_pct INTO v_rate FROM public.commission_rates
     WHERE scope = 'governorate' AND entity_type = p_entity_type
       AND entity_id = public._region_governorate_id(p_governorate_id);
    IF v_rate IS NOT NULL THEN RETURN v_rate; END IF;
  END IF;
  SELECT rate_pct INTO v_rate FROM public.commission_rates
   WHERE scope = 'platform' AND entity_type = p_entity_type AND entity_id IS NULL;
  IF v_rate IS NULL THEN
    RAISE EXCEPTION '749: no platform commission rate for % (seed missing)', p_entity_type;
  END IF;
  RETURN v_rate;
END;
$function$;$ddl$;
  -- 749 revoked this from clients; a recreated function gets PUBLIC EXECUTE by
  -- default, so the revoke has to be repeated or the rollback hands anon and
  -- authenticated a SECURITY DEFINER reader that takes any id and returns that
  -- account's, governorate's or platform's percentage.
  -- == ddl ============================================================
  EXECUTE $ddl$REVOKE ALL ON FUNCTION public._resolve_commission_rate(text, uuid, uuid) FROM PUBLIC, anon, authenticated;$ddl$;
  -- == ddl ============================================================
  EXECUTE $ddl$CREATE OR REPLACE FUNCTION public.get_commission_rate(p_account_type text, p_service_category text DEFAULT NULL::text, p_user_id uuid DEFAULT NULL::uuid)
 RETURNS numeric
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_rate numeric;
BEGIN
  -- 3. specific account override (highest specificity)
  IF p_user_id IS NOT NULL THEN
    SELECT c.rate INTO v_rate
      FROM public.commission_rules c
     WHERE c.entity_type = 'account'
       AND c.entity_key = p_user_id::text
       AND c.is_active
       AND c.effective_from <= CURRENT_DATE
       AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE)
     ORDER BY c.effective_from DESC, c.created_at DESC
     LIMIT 1;
    IF v_rate IS NOT NULL THEN
      RETURN v_rate;
    END IF;
  END IF;

  -- 2. service_category (590: not for merchants; one merchant rate wins, account override still first)
  IF p_service_category IS NOT NULL AND COALESCE(p_account_type, '') <> 'merchant' THEN
    SELECT c.rate INTO v_rate
      FROM public.commission_rules c
     WHERE c.entity_type = 'service_category'
       AND c.entity_key = p_service_category
       AND c.is_active
       AND c.effective_from <= CURRENT_DATE
       AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE)
     ORDER BY c.effective_from DESC, c.created_at DESC
     LIMIT 1;
    IF v_rate IS NOT NULL THEN
      RETURN v_rate;
    END IF;
  END IF;

  -- 1. account_type default
  SELECT c.rate INTO v_rate
    FROM public.commission_rules c
   WHERE c.entity_type = 'account_type'
     AND c.entity_key = COALESCE(p_account_type, 'customer')
     AND c.is_active
     AND c.effective_from <= CURRENT_DATE
     AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE)
   ORDER BY c.effective_from DESC, c.created_at DESC
   LIMIT 1;
  RETURN v_rate;
END;
$function$;$ddl$;
  -- == ddl ============================================================
  EXECUTE $ddl$CREATE OR REPLACE FUNCTION public.my_commission_rate(p_account_type text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_cat text;
  v_ok boolean := false;
  v_rate numeric;
  v_custom boolean;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated' USING ERRCODE = '28000';
  END IF;
  IF p_account_type = 'merchant' THEN
    SELECT m.type INTO v_cat FROM public.merchants m
     WHERE m.owner_user_id = v_uid ORDER BY m.created_at LIMIT 1;
    v_ok := FOUND;
  ELSIF p_account_type = 'driver' THEN
    v_ok := EXISTS (SELECT 1 FROM public.drivers d WHERE d.user_id = v_uid);
  ELSE
    RAISE EXCEPTION 'Invalid account type';
  END IF;
  IF NOT v_ok THEN
    RETURN jsonb_build_object('account_type', p_account_type, 'rate', NULL, 'is_custom', false);
  END IF;
  v_rate := public.get_commission_rate(p_account_type, v_cat, v_uid);
  v_custom := EXISTS (
    SELECT 1 FROM public.commission_rules c
     WHERE c.entity_type = 'account' AND c.entity_key = v_uid::text AND c.is_active
       AND c.effective_from <= CURRENT_DATE AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE));
  RETURN jsonb_build_object('account_type', p_account_type, 'rate', COALESCE(v_rate, 0), 'is_custom', v_custom);
END;
$function$;$ddl$;
  -- ── Postcheck: the readers are back and nothing points at the dropped ones ─
  -- == check ==========================================================
  <<check>>
  BEGIN
      IF position('commission_rules' in pg_get_functiondef('public._resolve_commission_rate(text,uuid,uuid)'::regprocedure)) > 0 THEN
        check_v_bad := array_append(check_v_bad, 'the resolver still reads commission_rules');
      END IF;
      IF position('_resolve_commission_rate' in pg_get_functiondef('public.get_commission_rate(text,text,uuid)'::regprocedure)) > 0 THEN
        check_v_bad := array_append(check_v_bad, 'get_commission_rate still delegates');
      END IF;
      IF to_regprocedure('public._commission_rate_resolution(text,uuid,uuid,uuid,text)') IS NOT NULL THEN
        check_v_bad := array_append(check_v_bad, 'the resolution function still exists');
      END IF;
      IF to_regprocedure('public._require_commission_rate(text,uuid,uuid,uuid,text)') IS NOT NULL THEN
        check_v_bad := array_append(check_v_bad, 'the refusing entry point still exists');
      END IF;
      -- effective privileges, not just the definition: 749 revoked this from clients
      IF has_function_privilege('anon', 'public._resolve_commission_rate(text,uuid,uuid)', 'EXECUTE')
         OR has_function_privilege('authenticated', 'public._resolve_commission_rate(text,uuid,uuid)', 'EXECUTE') THEN
        check_v_bad := array_append(check_v_bad, 'the rolled-back resolver is executable by anon or authenticated');
      END IF;
      -- both POS bodies read commission_rules again
      IF position('public.get_commission_rate(''merchant'', v_merchant.type, v_merchant.owner_user_id)' in
           pg_get_functiondef('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text)'::regprocedure)) = 0 THEN
        check_v_bad := array_append(check_v_bad, 'pos_create_sale still bypasses commission_rules after rollback');
      END IF;
      IF position('public.get_commission_rate(''merchant'', v_merchant.type, v_merchant.owner_user_id)' in
           pg_get_functiondef('public.cashier_sync_push(uuid,jsonb,uuid,text)'::regprocedure)) = 0 THEN
        check_v_bad := array_append(check_v_bad, 'cashier_sync_push still bypasses commission_rules after rollback');
      END IF;
      -- the money path no longer names a function this rollback dropped
      check_v_post := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
      check_v_direct := pg_get_functiondef('public._direct_commission_post(uuid)'::regprocedure);
      check_v_settle := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
      check_v_earn := pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure);
      IF position('_require_commission_rate' in check_v_post) > 0 OR position('_commission_rate_resolution' in check_v_post) > 0 THEN
        check_v_bad := array_append(check_v_bad, 'the remittance poster still calls a function this rollback dropped');
      END IF;
      IF position('_require_commission_rate' in check_v_direct) > 0 OR position('_commission_rate_resolution' in check_v_direct) > 0 THEN
        check_v_bad := array_append(check_v_bad, 'the direct post still calls a function this rollback dropped');
      END IF;
      IF position('_commission_rate_resolution' in check_v_settle) > 0 OR position('_commission_rate_resolution' in check_v_earn) > 0 THEN
        check_v_bad := array_append(check_v_bad, 'a delivery-time writer still calls a function this rollback dropped');
      END IF;
      -- each delivery writer reads commission_rules again, proved on the body
      IF position('public.get_commission_rate(''merchant'', v_merchant_type, v_merchant_uid)' in check_v_settle) = 0 THEN
        check_v_bad := array_append(check_v_bad, '_record_order_settlement does not read the owner-id commission rate after the rollback');
      END IF;
      IF position('public.get_commission_rate(''merchant'', v_merchant_type, v_merchant_uid)' in check_v_earn) = 0 THEN
        check_v_bad := array_append(check_v_bad, '_record_delivery_earnings does not read the owner-id commission rate after the rollback');
      END IF;
      -- the backfill asks a reader that still exists, when the backfill exists
      IF to_regprocedure('public.admin_backfill_missing_commissions(uuid[])') IS NOT NULL THEN
        IF position('_commission_rate_resolution' in
             pg_get_functiondef('public.admin_backfill_missing_commissions(uuid[])'::regprocedure)) > 0 THEN
          check_v_bad := array_append(check_v_bad, 'the backfill still calls the dropped resolver');
        END IF;
        IF position('public.get_commission_rate(' in
             pg_get_functiondef('public.admin_backfill_missing_commissions(uuid[])'::regprocedure)) = 0 THEN
          check_v_bad := array_append(check_v_bad, 'the backfill does not ask get_commission_rate after the rollback');
        END IF;
      END IF;
      IF array_length(check_v_bad, 1) > 0 THEN
        RAISE EXCEPTION '901 rollback postcheck: %', array_to_string(check_v_bad, '; ');
      END IF;
  END;
END $rollback$;
