-- 901: one commission resolver, reading both rate tables at every scope.
--
-- WHY. 881 moves both settlement legs onto _resolve_commission_rate. That is
-- only safe if the resolver charges the same money the app has been promising.
-- It did not: the resolver read commission_rates (platform / governorate /
-- individual, written by owner_set_commission_rate and audited), while the
-- screen and the old settlement reader used commission_rules (account,
-- service_category, account_type, with effective dates, written by
-- set_commission_rate). An account with a rate in commission_rules and nothing
-- in commission_rates would silently move to the platform default.
--
-- WHAT THIS DOES. Two functions, one reader:
--
--   _commission_rate_resolution(...) returns jsonb {rate, level} and is the
--   only place a rate is looked up. level names the scope that answered:
--   account_rule, individual_rate, service_category, governorate,
--   platform_rule, platform_rate, none. A merchant disputing a charge can be
--   answered from the level, not by reading this function. 'none' is a real
--   answer here: nobody set a rate, so there is no number to show and no
--   number to charge.
--
--   _resolve_commission_rate(...) returns the number and delegates to it, so
--   the money and the explanation can never come from different code.
--
-- Order, highest specificity first, commission_rules before commission_rates
-- at every scope the rules table can express:
--
--   1. individual account   rules (entity_type account) then rates (individual)
--   2. service category     rules only; never applied to merchants
--   3. governorate          rates only - see below
--   4. platform value       rules (account_type) then rates (platform)
--   5. nothing anywhere     level 'none', no rate. There is no compiled
--                           fallback: 901 used to answer 3 for a merchant and
--                           7 for a captain here, and those two numbers were a
--                           constant standing in for configuration (owner
--                           ruling, relayed by main 2026-12-06 03:15). This
--                           function is also the reader behind the admin
--                           profile and the commission preview, which ask
--                           about customers and admins, so it must not raise
--                           there: it answers 'none' and the money paths turn
--                           that into a refusal through
--                           _require_commission_rate or their own
--                           COMMISSION_RATE_MISSING (595). A screen shows no
--                           rate; a settlement stops.
--
-- The governorate level reads commission_rates only, and that is deliberate.
-- commission_rules stores a governorate row as (entity_type 'governorate',
-- entity_key = region id, rate) with no column saying which account type it is
-- for, so reading it there would hand a merchant's governorate rate to every
-- captain in that governorate. That needs an account-type column and its own
-- decision.
--
-- The id spaces differ and this is where that is resolved: rules key on the
-- USER (entity_key = user id as text), rates key on the merchant or driver
-- ROW. The resolver takes either and derives the other.
--
-- ONE READER FOR THE APP TOO. get_commission_rate delegates here, so
-- my_commission_rate (the screen) and the settlement path cannot disagree;
-- my_commission_rate also reports an individual rate row as custom, because
-- after this it is a real override.
--
-- NOT HERE: the column that stores `level` beside the charge. There is none in
-- the schema today (checked platform_commissions and the merchant ledger), so
-- 902 adds it and writes it from the settlement path. This migration makes the
-- level available; it does not persist it.

CREATE OR REPLACE FUNCTION public._commission_rate_resolution(
  p_entity_type text,
  p_entity_id uuid,
  p_governorate_id uuid,
  p_user_id uuid DEFAULT NULL,
  p_service_category text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_rate numeric;
  v_user uuid := p_user_id;
  v_cat  text := p_service_category;
  v_row  uuid := p_entity_id;
  v_gov  uuid := p_governorate_id;
  v_shops integer;
BEGIN
  -- ── identity: fill in whichever key space the caller did not supply ──────
  IF p_entity_type = 'merchant' THEN
    IF v_row IS NOT NULL THEN
      SELECT m.owner_user_id, m.type INTO v_user, v_cat
        FROM public.merchants m WHERE m.id = v_row;
    ELSIF v_user IS NOT NULL THEN
      -- 901: an owner with exactly one shop resolves from the user id. With two
      -- or more, picking one would charge a sale at one shop the other shop's
      -- rate (review on #754), so no shop row is derived: the shop-scoped
      -- levels are skipped, the account, platform or default level answers,
      -- and the level says which. Callers that hold the row - the POS paths
      -- patched below, and settlement through 881 - pass it and keep the
      -- shop's own rate.
      SELECT count(*) INTO v_shops FROM public.merchants m WHERE m.owner_user_id = v_user;
      IF v_shops = 1 THEN
        SELECT m.id INTO v_row FROM public.merchants m WHERE m.owner_user_id = v_user;
      ELSE
        v_row := NULL;
        v_cat := p_service_category;
      END IF;
    END IF;
    IF v_gov IS NULL AND v_row IS NOT NULL THEN
      v_gov := public._merchant_region(v_row);
    END IF;
  ELSIF p_entity_type = 'driver' THEN
    IF v_row IS NOT NULL THEN
      SELECT d.user_id INTO v_user FROM public.drivers d WHERE d.id = v_row;
    ELSIF v_user IS NOT NULL THEN
      SELECT d.id INTO v_row FROM public.drivers d
       WHERE d.user_id = v_user ORDER BY d.created_at LIMIT 1;
    END IF;
    IF v_gov IS NULL AND v_row IS NOT NULL THEN
      v_gov := public._driver_region(v_row);
    END IF;
  END IF;

  -- ── 1. individual: the account rule first, then the individual rate ──────
  IF v_user IS NOT NULL THEN
    SELECT c.rate INTO v_rate
      FROM public.commission_rules c
     WHERE c.entity_type = 'account'
       AND c.entity_key = v_user::text
       AND c.is_active
       AND c.effective_from <= CURRENT_DATE
       AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE)
     ORDER BY c.effective_from DESC, c.created_at DESC
     LIMIT 1;
    IF v_rate IS NOT NULL THEN
      RETURN jsonb_build_object('rate', v_rate, 'level', 'account_rule');
    END IF;
  END IF;
  IF v_row IS NOT NULL THEN
    SELECT r.rate_pct INTO v_rate
      FROM public.commission_rates r
     WHERE r.scope = 'individual'
       AND r.entity_type = p_entity_type
       AND r.entity_id = v_row;
    IF v_rate IS NOT NULL THEN
      RETURN jsonb_build_object('rate', v_rate, 'level', 'individual_rate');
    END IF;
  END IF;

  -- ── 2. service category: rules only, and never for merchants ─────────────
  IF v_cat IS NOT NULL AND COALESCE(p_entity_type, '') <> 'merchant' THEN
    SELECT c.rate INTO v_rate
      FROM public.commission_rules c
     WHERE c.entity_type = 'service_category'
       AND c.entity_key = v_cat
       AND c.is_active
       AND c.effective_from <= CURRENT_DATE
       AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE)
     ORDER BY c.effective_from DESC, c.created_at DESC
     LIMIT 1;
    IF v_rate IS NOT NULL THEN
      RETURN jsonb_build_object('rate', v_rate, 'level', 'service_category');
    END IF;
  END IF;

  -- ── 3. governorate: commission_rates only (see the header) ───────────────
  IF v_gov IS NOT NULL THEN
    SELECT r.rate_pct INTO v_rate
      FROM public.commission_rates r
     WHERE r.scope = 'governorate'
       AND r.entity_type = p_entity_type
       AND r.entity_id = COALESCE(public._region_governorate_id(v_gov), v_gov);
    IF v_rate IS NOT NULL THEN
      RETURN jsonb_build_object('rate', v_rate, 'level', 'governorate');
    END IF;
  END IF;

  -- ── 4. platform: both tables ─────────────────────────────────────────────
  SELECT c.rate INTO v_rate
    FROM public.commission_rules c
   WHERE c.entity_type = 'account_type'
     AND c.entity_key = COALESCE(p_entity_type, 'customer')
     AND c.is_active
     AND c.effective_from <= CURRENT_DATE
     AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE)
   ORDER BY c.effective_from DESC, c.created_at DESC
   LIMIT 1;
  IF v_rate IS NOT NULL THEN
    RETURN jsonb_build_object('rate', v_rate, 'level', 'platform_rule');
  END IF;
  SELECT r.rate_pct INTO v_rate
    FROM public.commission_rates r
   WHERE r.scope = 'platform'
     AND r.entity_type = p_entity_type
     AND r.entity_id IS NULL;
  IF v_rate IS NOT NULL THEN
    RETURN jsonb_build_object('rate', v_rate, 'level', 'platform_rate');
  END IF;

  -- ── 5. no stated rate means no rate ────────────────────────────────────
  -- Owner ruling, relayed by main 2026-12-06 03:15: a merchant with no rate
  -- that anyone set must not be charged at a rate nobody set. This function
  -- used to answer 3 for a merchant and 7 for a captain right here. Those two
  -- numbers were a compiled constant standing in for configuration, and the
  -- difference is not academic: a merchant asking why he was charged 3% has no
  -- row to be shown, and the money has already left his wallet by the time he
  -- asks. A rate is chargeable only when someone set it, in commission_rules or
  -- in commission_rates, and both tables are read above.
  --
  -- This reader answers screens too (get_member_ops_profile, the commission
  -- preview, my_commission_rate), which charge nobody and must keep working, so
  -- a miss is reported here as level 'none' rather than raised. The money paths
  -- refuse through _require_commission_rate below, or through their own
  -- COMMISSION_RATE_MISSING guard.
  RETURN jsonb_build_object('rate', NULL, 'level', 'none');
END;
$function$;
REVOKE ALL ON FUNCTION public._commission_rate_resolution(text, uuid, uuid, uuid, text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._resolve_commission_rate(
  p_entity_type text,
  p_entity_id uuid,
  p_governorate_id uuid,
  p_user_id uuid DEFAULT NULL,
  p_service_category text DEFAULT NULL)
 RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- The money. Same lookup as the explanation, by construction. A NULL here is
  -- "nobody set a rate", which the caller decides what to do about: a screen
  -- shows nothing, a till keeps the sale and flags it, a settlement refuses.
  SELECT (public._commission_rate_resolution(p_entity_type, p_entity_id, p_governorate_id, p_user_id, p_service_category) ->> 'rate')::numeric;
$function$;
REVOKE ALL ON FUNCTION public._resolve_commission_rate(text, uuid, uuid, uuid, text) FROM PUBLIC, anon, authenticated;

-- The refusing entry point, for the paths where a missing rate must stop the
-- transaction rather than charge 0 or charge a number nobody set. 749's wording
-- is kept because the settlement's fail-loud contract has carried it since then,
-- and the message now names both tables it consulted: the next source added to
-- the ladder has an obvious place to be reported from, and the next person to
-- read a failure knows what was looked at.
CREATE OR REPLACE FUNCTION public._require_commission_rate(
  p_entity_type text,
  p_entity_id uuid,
  p_governorate_id uuid,
  p_user_id uuid DEFAULT NULL,
  p_service_category text DEFAULT NULL)
 RETURNS numeric LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_res jsonb;
BEGIN
  v_res := public._commission_rate_resolution(p_entity_type, p_entity_id, p_governorate_id, p_user_id, p_service_category);
  IF (v_res ->> 'rate') IS NULL THEN
    RAISE EXCEPTION '749: no platform commission rate for % (seed missing): no active commission_rules row and no commission_rates row answered for it', p_entity_type;
  END IF;
  RETURN (v_res ->> 'rate')::numeric;
END;
$function$;
REVOKE ALL ON FUNCTION public._require_commission_rate(text, uuid, uuid, uuid, text) FROM PUBLIC, anon, authenticated;

-- The 3-argument form from 749 is replaced by this one: same first three
-- arguments, so every existing call resolves here through the defaults.
DROP FUNCTION IF EXISTS public._resolve_commission_rate(text, uuid, uuid);

-- ── the money paths that would otherwise charge nothing ────────────────────
-- Both of these read the ladder and multiply by the rate. Now that the compiled
-- constants are gone, a missing rate reaches them as NULL, and round(x * NULL /
-- 100, 2) is NULL: the debit is skipped, no error is raised, and the settlement
-- reports success. A silent zero is the same failure as a silent 3% with the
-- sign flipped, so the two calls that must refuse go through
-- _require_commission_rate. The QR path is here because it settles a merchant's
-- cash without any other guard, and the direct post because 604-2e proves it.
DO $require$
DECLARE
  v_def text; v_n integer;
  v_rd_a constant text := $q$  v_dr := public._resolve_commission_rate('driver', p_driver, public._driver_region(p_driver));$q$;
  v_rd_b constant text := $q$  v_dr := public._require_commission_rate('driver', p_driver, public._driver_region(p_driver));$q$;
  v_rm_a constant text := $q$  v_mr := public._resolve_commission_rate('merchant', p_merchant, public._merchant_region(p_merchant));$q$;
  v_rm_b constant text := $q$  v_mr := public._require_commission_rate('merchant', p_merchant, public._merchant_region(p_merchant));$q$;
  -- the installed line is the one 749 left behind (P-DIRECT), which replaced
  -- 616's get_commission_rate call with the resolved rate; the 616 form is kept
  -- as a fallback so the patch does not depend on 749 having run first
  v_dp_a constant text := $q$  v_m_rate := public._resolve_commission_rate('merchant', o.merchant_id, public._merchant_region(o.merchant_id));$q$;
  v_dp_b constant text := $q$  v_m_rate := public._require_commission_rate('merchant', o.merchant_id, public._merchant_region(o.merchant_id));$q$;
  v_dp_c constant text := $q$  v_m_rate := public.get_commission_rate('merchant', 'direct_payment', v_merchant_owner);$q$;
  v_dp_d constant text := $q$  v_m_rate := public._require_commission_rate('merchant', NULL, NULL, v_merchant_owner, 'direct_payment');$q$;
BEGIN
  v_def := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
  IF position('public._require_commission_rate' in v_def) > 0 THEN
    RAISE NOTICE '901: the remittance commissions already refuse a missing rate';
  ELSE
    v_n := (length(v_def) - length(replace(v_def, v_rd_a, ''))) / length(v_rd_a);
    IF v_n <> 1 THEN
      RAISE EXCEPTION '901: remittance captain rate anchor found % times, expected 1', v_n;
    END IF;
    v_n := (length(v_def) - length(replace(v_def, v_rm_a, ''))) / length(v_rm_a);
    IF v_n <> 1 THEN
      RAISE EXCEPTION '901: remittance merchant rate anchor found % times, expected 1', v_n;
    END IF;
    EXECUTE replace(replace(v_def, v_rd_a, v_rd_b), v_rm_a, v_rm_b);
  END IF;

  v_def := pg_get_functiondef('public._direct_commission_post(uuid)'::regprocedure);
  IF position('public._require_commission_rate' in v_def) > 0 THEN
    RAISE NOTICE '901: the direct post already refuses a missing rate';
  ELSE
    IF (length(v_def) - length(replace(v_def, v_dp_a, ''))) / length(v_dp_a) = 1 THEN
      EXECUTE replace(v_def, v_dp_a, v_dp_b);
    ELSIF (length(v_def) - length(replace(v_def, v_dp_c, ''))) / length(v_dp_c) = 1 THEN
      EXECUTE replace(v_def, v_dp_c, v_dp_d);
    ELSE
      RAISE EXCEPTION '901: the direct post rate line is neither the resolved form 749 leaves nor the 616 form';
    END IF;
  END IF;
END $require$;

-- ── The two delivery-time writers hold the merchant row too ───────────────
-- The resolver answers a merchant from a user id only when that owner has one
-- shop: with two or more it refuses to pick one, because picking is how a sale
-- at one shop gets charged the other shop's rate. get_commission_rate takes a
-- user id and nothing else, so these two writers - which have the order and the
-- merchant row in hand - were resolving without shop identity. For an owner
-- with two shops that recorded the platform rate at delivery while 749's
-- remittance poster, resolving by merchant row, debits the shop's own rate: one
-- sale, two answers, and the commission row keeps the lower one. They pass the
-- row now, the way the POS callers do, and the fail-loud below each of them is
-- untouched.
DO $settle_shop$
DECLARE
  v_def text;
  v_sig text;
  v_a text;
  v_r text;
  v_n int;
BEGIN
  v_sig := 'public._record_order_settlement(uuid)';
  v_def := pg_get_functiondef(v_sig::regprocedure);
  v_a := $q$      v_rate := public.get_commission_rate('merchant', v_merchant_type, v_merchant_uid);$q$;
  v_r := $q$      v_rate := public._resolve_commission_rate('merchant', o.merchant_id, public._merchant_region(o.merchant_id));$q$;
  IF position(v_r in v_def) = 0 THEN
    v_n := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
    IF v_n <> 1 THEN
      RAISE EXCEPTION '901: the order settlement merchant rate anchor found % times, expected 1', v_n;
    END IF;
    EXECUTE replace(v_def, v_a, v_r);
  END IF;

  v_sig := 'public._record_delivery_earnings(uuid)';
  v_def := pg_get_functiondef(v_sig::regprocedure);
  v_a := $q$        v_rate := public.get_commission_rate('merchant', v_merchant_type, v_merchant_uid);$q$;
  v_r := $q$        v_rate := public._resolve_commission_rate('merchant', v_order.merchant_id, public._merchant_region(v_order.merchant_id));$q$;
  IF position(v_r in v_def) = 0 THEN
    v_n := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
    IF v_n <> 1 THEN
      RAISE EXCEPTION '901: the delivery earnings merchant rate anchor found % times, expected 1', v_n;
    END IF;
    EXECUTE replace(v_def, v_a, v_r);
  END IF;
END $settle_shop$;

-- ── The backfill asks a different question than the till ───────────────────
-- Owner ruling, relayed by main 2026-12-06 00:43: a historical sale that has
-- no commission row stays missing. A platform-wide rate answers "what do I
-- charge for a sale being recorded now", not "what was recorded for this
-- merchant", and a sale made months ago that the platform backfills on its own
-- initiative has no merchant decision behind it. Charging a merchant on such a
-- sale through a backfill he never asked for and cannot see takes his money
-- after the fact, and the first he would know is a lower wallet balance.
--
-- So the two paths ask different questions and look different:
--   * the till asks "what do I charge for this sale now?" and gets whatever
--     the ladder answers, or no rate at all, which its own path then either
--     refuses or keeps-and-flags (596);
--   * the backfill asks "what rule was recorded for THIS merchant?" and gets
--     no rate unless the answer is a merchant-specific decision: an account
--     rule, an individual rate, a service-category rule or a governorate rate.
--     A platform-wide rate is "no decision about this merchant", so a sale from
--     before that decision existed stays missing.
--     That is the conservative direction on purpose: a sale left missing is a
--     question a person can still answer, a sale charged at the platform rate
--     is money already taken.
-- 607's backfill is patched here rather than rewritten: it keeps its
-- classification order (present, void, unattributed, missing, zero) and only
-- the rate question changes. The level is what tells the two apart, which is
-- why the resolution returns it.
DO $backfill_asks$
DECLARE
  v_def text;
  v_a_decl constant text := $q$  v_merchant public.merchants%ROWTYPE;$q$;
  v_r_decl constant text := $q$  v_merchant public.merchants%ROWTYPE;
  v_res jsonb;   -- 901: the resolution, with the level that says whether a rule exists$q$;
  v_a_rate constant text := $q$    v_rate := public.get_commission_rate('merchant', v_merchant.type, v_merchant.owner_user_id);
    IF v_rate IS NULL THEN$q$;
  v_r_rate constant text := $q$    -- 901: the backfill acts only on a rule recorded for this merchant. A
    -- platform-wide rate is an answer about the platform, not about this shop,
    -- so a sale from before that decision existed stays missing instead of
    -- being charged after the fact.
    v_res := public._commission_rate_resolution('merchant', v_merchant.id, NULL, v_merchant.owner_user_id, v_merchant.type);
    v_rate := (v_res->>'rate')::numeric;
    IF v_rate IS NULL OR (v_res->>'level') NOT IN
         ('account_rule', 'individual_rate', 'service_category', 'governorate') THEN$q$;
BEGIN
  IF to_regprocedure('public.admin_backfill_missing_commissions(uuid[])') IS NULL THEN
    RAISE EXCEPTION '901: admin_backfill_missing_commissions is missing';
  END IF;
  v_def := pg_get_functiondef('public.admin_backfill_missing_commissions(uuid[])'::regprocedure);
  IF position('the backfill acts only on a rule recorded for this merchant' in v_def) > 0 THEN
    RAISE NOTICE '901: the backfill already asks for the recorded rule';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a_decl, ''))) / length(v_a_decl) <> 1 THEN
    RAISE EXCEPTION '901: backfill DECLARE anchor not found exactly once';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a_rate, ''))) / length(v_a_rate) <> 1 THEN
    RAISE EXCEPTION '901: backfill rate anchor not found exactly once';
  END IF;
  EXECUTE replace(replace(v_def, v_a_decl, v_r_decl), v_a_rate, v_r_rate);
END $backfill_asks$;

DO $backfill_check$
DECLARE
  v_bad text[] := ARRAY[]::text[];
  v_def text := pg_get_functiondef('public.admin_backfill_missing_commissions(uuid[])'::regprocedure);
BEGIN
  IF position('public._commission_rate_resolution' in v_def) = 0 THEN
    v_bad := array_append(v_bad, 'the backfill does not ask for the resolution');
  END IF;
  IF position($p$(v_res->>'level') NOT IN$p$ in v_def) = 0 THEN
    v_bad := array_append(v_bad, 'the backfill does not restrict itself to a rule recorded for this merchant');
  END IF;
  IF position('public.get_commission_rate(' in v_def) > 0 THEN
    v_bad := array_append(v_bad, 'the backfill still asks the till question');
  END IF;
  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '901 postcheck: %', array_to_string(v_bad, '; ');
  END IF;
END $backfill_check$;

-- ── get_commission_rate becomes a delegation, not a second reader ─────────
CREATE OR REPLACE FUNCTION public.get_commission_rate(p_account_type text, p_service_category text DEFAULT NULL::text, p_user_id uuid DEFAULT NULL::uuid)
 RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 901: one reader. This function exists for its signature and its callers,
  -- not for its logic.
  SELECT public._resolve_commission_rate(p_account_type, NULL, NULL, p_user_id, p_service_category);
$function$;

-- ── my_commission_rate: same reader, and a real individual row counts ─────
CREATE OR REPLACE FUNCTION public.my_commission_rate(p_account_type text)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_cat text;
  v_ok boolean := false;
  v_res jsonb;
  v_custom boolean;
  v_row uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated' USING ERRCODE = '28000';
  END IF;
  IF p_account_type = 'merchant' THEN
    SELECT m.type, m.id INTO v_cat, v_row FROM public.merchants m
     WHERE m.owner_user_id = v_uid ORDER BY m.created_at LIMIT 1;
    v_ok := FOUND;
  ELSIF p_account_type = 'driver' THEN
    SELECT d.id INTO v_row FROM public.drivers d WHERE d.user_id = v_uid ORDER BY d.created_at LIMIT 1;
    v_ok := v_row IS NOT NULL;
  ELSE
    RAISE EXCEPTION 'Invalid account type';
  END IF;
  IF NOT v_ok THEN
    RETURN jsonb_build_object('account_type', p_account_type, 'rate', NULL, 'is_custom', false);
  END IF;
  v_res := public._commission_rate_resolution(p_account_type, v_row, NULL, v_uid, v_cat);
  v_custom := (v_res->>'level') IN ('account_rule', 'individual_rate');
  RETURN jsonb_build_object(
    'account_type', p_account_type,
    -- NULL stays NULL: the screen's own unavailable-rate text is the honest
    -- answer when nobody set a rate, and 0% is a rate (review on #760). An
    -- explicitly configured 0 still arrives as 0 through the same expression.
    'rate', (v_res->>'rate')::numeric,
    'is_custom', v_custom,
    'level', v_res->>'level');
END;
$function$;

-- ── The POS call sites: they hold the merchant row, so pass it ────────────
-- pos_create_sale and cashier_sync_push both had v_merchant in hand and passed
-- only its owner's user id, which the resolver can no longer use to pick a shop
-- when the owner has more than one. They pass the row now, so each shop keeps
-- its own rate instead of falling back to the platform level. A body that no
-- longer carries the line exactly once fails here rather than being
-- half-patched.
DO $pos$
DECLARE
  v_sig text;
  v_def text;
  v_a constant text := $q$v_rate := public.get_commission_rate('merchant', v_merchant.type, v_merchant.owner_user_id);$q$;
  v_r constant text := $q$v_rate := public._resolve_commission_rate('merchant', v_merchant.id, NULL);$q$;
  v_n int;
BEGIN
  FOREACH v_sig IN ARRAY ARRAY['pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text)',
                               'cashier_sync_push(uuid,jsonb,uuid,text)'] LOOP
    v_def := pg_get_functiondef(('public.'||v_sig)::regprocedure);
    IF position('public._resolve_commission_rate(''merchant'', v_merchant.id' in v_def) > 0 THEN
      RAISE NOTICE '901: % already passes the merchant row', v_sig;
      CONTINUE;
    END IF;
    v_n := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
    IF v_n <> 1 THEN
      RAISE EXCEPTION '901: % has % uses of the owner-id commission call, expected exactly 1 (body drifted)', v_sig, v_n;
    END IF;
    EXECUTE replace(v_def, v_a, v_r);
  END LOOP;
END $pos$;

-- ── Postcheck: one reader, both tables, no silent rate ───────────────
DO $check$
DECLARE
  v_bad text[] := ARRAY[]::text[];
  v_res text := pg_get_functiondef('public._commission_rate_resolution(text,uuid,uuid,uuid,text)'::regprocedure);
  v_get text := pg_get_functiondef('public.get_commission_rate(text,text,uuid)'::regprocedure);
  v_num text := pg_get_functiondef('public._resolve_commission_rate(text,uuid,uuid,uuid,text)'::regprocedure);
BEGIN
  IF position('commission_rules' in v_res) = 0 THEN
    v_bad := array_append(v_bad, 'the resolver does not read commission_rules');
  END IF;
  IF position('commission_rates' in v_res) = 0 THEN
    v_bad := array_append(v_bad, 'the resolver does not read commission_rates');
  END IF;
  IF position('_commission_rate_resolution' in v_num) = 0 THEN
    v_bad := array_append(v_bad, 'the numeric resolver does not delegate to the resolution function');
  END IF;
  IF position('_resolve_commission_rate' in v_get) = 0 THEN
    v_bad := array_append(v_bad, 'get_commission_rate does not delegate to the resolver');
  END IF;
  IF position('commission_rules' in pg_get_functiondef('public.my_commission_rate(text)'::regprocedure)) > 0 THEN
    v_bad := array_append(v_bad, 'my_commission_rate still reads commission_rules itself');
  END IF;
  -- a type with no stated rate answers "none" rather than raising, because
  -- this reader also answers screens that charge nobody
  IF public._commission_rate_resolution('nosuchtype', NULL, NULL)->>'rate' IS NOT NULL THEN
    v_bad := array_append(v_bad, 'a type with no stated rate answered a rate');
  END IF;
  IF public._commission_rate_resolution('nosuchtype', NULL, NULL)->>'level' IS DISTINCT FROM 'none' THEN
    v_bad := array_append(v_bad, 'a type with no stated rate did not report level none');
  END IF;
  -- the compiled 3 and 7 are gone: a merchant with no configured row answers no
  -- rate, and the paths that must refuse do so with the message 749 has carried
  -- since the settlement first learned to fail loud
  IF position($q$'rate', 3, 'level', 'default'$q$ in v_res) > 0
     OR position($q$'rate', 7, 'level', 'default'$q$ in v_res) > 0 THEN
    v_bad := array_append(v_bad, 'the resolver still invents a rate when nothing is configured');
  END IF;
  IF to_regprocedure('public._require_commission_rate(text,uuid,uuid,uuid,text)') IS NULL THEN
    v_bad := array_append(v_bad, 'the refusing entry point is missing');
  ELSIF position('749: no platform commission rate for' in
                 pg_get_functiondef('public._require_commission_rate(text,uuid,uuid,uuid,text)'::regprocedure)) = 0 THEN
    v_bad := array_append(v_bad, 'the refusing entry point does not carry the 749 message');
  END IF;
  IF position('public._require_commission_rate' in
              pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure)) = 0 THEN
    v_bad := array_append(v_bad, 'the remittance commissions read the ladder without refusing a missing rate');
  END IF;
  IF position('public._require_commission_rate' in
              pg_get_functiondef('public._direct_commission_post(uuid)'::regprocedure)) = 0 THEN
    v_bad := array_append(v_bad, 'the direct post reads the ladder without refusing a missing rate');
  END IF;
  -- a merchant resolved from a user id must never derive a shop row by
  -- picking one: with two shops the answer has to come from a level above it
  IF position('ORDER BY m.created_at LIMIT 1' in v_res) > 0 THEN
    v_bad := array_append(v_bad, 'the merchant branch still picks a shop by created_at');
  END IF;
  IF position('v_shops' in v_res) = 0 THEN
    v_bad := array_append(v_bad, 'the merchant branch has no single-shop guard');
  END IF;
  -- the two POS callers pass the row, not the owner id
  IF position('get_commission_rate(''merchant'', v_merchant.type, v_merchant.owner_user_id)' in
              pg_get_functiondef('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text)'::regprocedure)) > 0
     OR position('get_commission_rate(''merchant'', v_merchant.type, v_merchant.owner_user_id)' in
                 pg_get_functiondef('public.cashier_sync_push(uuid,jsonb,uuid,text)'::regprocedure)) > 0 THEN
    v_bad := array_append(v_bad, 'a POS caller still passes only the owner id');
  END IF;
  -- and the fail-loud the money path needs is still in the settlement body
  IF position('COMMISSION_RATE_MISSING' in
              pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure)) = 0 THEN
    v_bad := array_append(v_bad, 'the settlement fail-loud for a missing rate is gone');
  END IF;
  -- the two delivery-time writers resolve by the merchant row, not the owner id
  IF position('_resolve_commission_rate(''merchant'', o.merchant_id' in
              pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure)) = 0 THEN
    v_bad := array_append(v_bad, 'the order settlement still resolves the merchant without the shop row');
  END IF;
  IF position('_resolve_commission_rate(''merchant'', v_order.merchant_id' in
              pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure)) = 0 THEN
    v_bad := array_append(v_bad, 'the delivery earnings still resolve the merchant without the shop row');
  END IF;
  -- the screen reports no rate rather than a 0% charge when nobody set one
  IF position($q$'rate', COALESCE((v_res->>'rate')::numeric, 0)$q$ in
              pg_get_functiondef('public.my_commission_rate(text)'::regprocedure)) > 0 THEN
    v_bad := array_append(v_bad, 'the screen turns an unset rate into 0%');
  END IF;
  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '901 postcheck: %', array_to_string(v_bad, '; ');
  END IF;
END $check$;
