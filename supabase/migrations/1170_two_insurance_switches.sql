-- 1170: two insurance switches, one for captains and one for merchants.
--
-- Owner ruling 2026-12-06: "التامين لكل من الدليفرى والتاجر بيتفعلو بضغطة زر" - the
-- insurance for the captain and for the merchant is turned on by a button, each
-- of them. Not a per-captain and not a per-merchant flag: nothing in the product
-- checks a per-entity flag today, and a flag nothing checks is worse than no
-- flag, because it reads as control and enforces nothing.
--
-- 853 shipped one key, 'insurance', and one insurance_settings.insurance_enabled.
-- That one flag is what 749's _insurance_enabled() reads at every captain-side
-- gate (reserve, consume, top-up), so it stays exactly what it is today: the
-- captain switch. This file adds the merchant switch beside it, and both are
-- flipped by the owner through set_platform_feature, which is already owner-only
-- (users.role = 'owner', not a country admin and not a delegated level).
--
-- Each flip path writes its own trail, and they are not the same table.
-- set_platform_feature writes platform_feature_log itself. 749's
-- owner_set_insurance_enabled does not: it writes activity_logs (action
-- INSURANCE_TOGGLE) and its UPDATE of insurance_settings reaches
-- platform_features through the settings -> feature trigger below, so the keys
-- follow but nothing lands in platform_feature_log. The test asserts both
-- trails separately, because a test that reads only one of them would report a
-- path as recorded when it is not.
--
-- The split changes nothing on the day it is applied: both keys start at the
-- value the single switch had, so a platform where insurance is on keeps it on
-- for both sides, and the owner then moves them apart.
--
-- THE INHERIT IS PROVABLE, AND HERE IS THE PROOF. The copy below is one
-- statement, `SET merchant_insurance_enabled = insurance_enabled`, and it is
-- proved by measurement, not by inspection: on a database left in 853's state
-- with insurance_enabled = true, applying this file leaves
-- insurance_enabled = t, merchant_insurance_enabled = t, and both keys enabled =
-- t. What the test file can assert is weaker and it says so in its own header:
-- on a fresh CI database the single switch is false, so it can only assert that
-- the merchant column and the keys agree with whatever the source held. A test
-- alone cannot tell a copy from a hardcoded false; the measurement above is what
-- rules that out, and it has to be re-run by hand if this statement is edited.
--
-- The legacy 'insurance' row stays in the table, and follows the captain switch,
-- because 853's sync is written around it and the apps read it. It cannot be
-- flipped directly any more (set_platform_feature says DERIVED_KEY), and
-- get_platform_features no longer returns it: the switch page renders every row
-- it is given, so a derived row there is a button that cannot work. The row
-- remains in the table; only the reader skips it.
--
--
-- WHAT THIS REPLACES, AND WHAT WAS FOLDED IN. This file re-emits seven 853
-- functions whole: the two sync triggers, _platform_feature_holdings,
-- set_platform_feature, _trg_insurance_topup_needs_feature,
-- merchant_insurance_overview and merchant_accept_order_shortfall. On master each
-- of them exists only in 853. The one pending patch to any of them is 916, which
-- renames the owner-only refusal in set_platform_feature, and it is folded in
-- here: the body below carries PLATFORM_FEATURE_OWNER_ONLY with SQLSTATE 42501,
-- and the test asserts that code on both new keys. The money-chain PRs (#812,
-- #811, #827) touch 907, 908, 909 and 913 and none of them edits these functions.
--
-- This header exists because a whole-body replacement silently reverts every
-- patch another migration made to the same function, and nothing goes red: both
-- changes are individually correct. 877 re-emitting _driver_insurance_release
-- would have reverted 907. Check this list again before editing a function here.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

-- ─── the second flag ──────────────────────────────────────────────────────
ALTER TABLE public.insurance_settings
  ADD COLUMN IF NOT EXISTS merchant_insurance_enabled boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN public.insurance_settings.merchant_insurance_enabled IS
  'Merchant insurance switch. Independent of insurance_enabled, which stays the captain switch.';

-- Inherit, do not default. A platform with the one switch on had merchant cover
-- working; splitting the switch must not quietly turn a live money feature off
-- for every shop.
--
-- This is a ONE-TIME COPY, not a tracker. It runs once, here, at apply time.
-- After this statement the merchant column never re-reads insurance_enabled:
-- the two move independently from the first flip, and nothing keeps them equal.
-- If you are reading this because you expected the merchant side to follow the
-- captain side, it does not, by design - that is the whole point of the split.
UPDATE public.insurance_settings
   SET merchant_insurance_enabled = insurance_enabled
 WHERE id = 1 AND merchant_insurance_enabled IS DISTINCT FROM insurance_enabled;

-- ─── the two keys the owner flips ─────────────────────────────────────────
-- Same shape as 853's 'insurance' row. sort_order keeps them together on the
-- switch page, captain first.
INSERT INTO public.platform_features
  (key, enabled, title_ar, summary_ar, on_effect_ar, off_effect_ar, is_money, sort_order)
VALUES (
  'insurance_captain',
  COALESCE((SELECT insurance_enabled FROM public.insurance_settings WHERE id = 1), false),
  'تأمين الكابتن',
  'محفظة تأمين الكابتن: بتغطي الطلبات الكاش وبتتحمل الخصم لو الطلب مرجعش.',
  'محفظة تأمين الكابتن ظاهرة، والتغطية والحجز والخصم شغالين للكابتن.',
  'مفيش تغطية ولا حجز ولا خصم جديد لتأمين الكابتن. اللي رصيده أكبر من صفر يفضل يقدر يطلب تسوية ويسحب فلوسه.',
  true, 11),
(
  'insurance_merchant',
  COALESCE((SELECT merchant_insurance_enabled FROM public.insurance_settings WHERE id = 1), false),
  'تأمين التاجر',
  'محفظة تأمين التاجر: بتغطي فرق الطلب اللي تأمين الكابتن مش مغطيه.',
  'محفظة تأمين التاجر ظاهرة، والشحن والاستخدام شغالين للتاجر.',
  'مفيش شحن جديد لتأمين التاجر. اللي رصيده أكبر من صفر يفضل يقدر يطلب تسوية ويسحب فلوسه.',
  true, 12)
ON CONFLICT (key) DO NOTHING;

-- ─── the two-way sync, now per key ────────────────────────────────────────
-- Replaces 853's pair. The captain key drives insurance_enabled (the flag 749
-- reads); the merchant key drives merchant_insurance_enabled; the legacy
-- 'insurance' row is written from the captain flag and never read back into it.
CREATE OR REPLACE FUNCTION public._trg_feature_to_insurance_settings()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.key = 'insurance_captain' THEN
    UPDATE public.insurance_settings SET insurance_enabled = NEW.enabled,
      updated_by = COALESCE(NEW.updated_by, updated_by), updated_at = now()
     WHERE id = 1 AND insurance_enabled IS DISTINCT FROM NEW.enabled;
  ELSIF NEW.key = 'insurance_merchant' THEN
    UPDATE public.insurance_settings SET merchant_insurance_enabled = NEW.enabled,
      updated_by = COALESCE(NEW.updated_by, updated_by), updated_at = now()
     WHERE id = 1 AND merchant_insurance_enabled IS DISTINCT FROM NEW.enabled;
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._trg_feature_to_insurance_settings() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS pf_sync_insurance ON public.platform_features;
CREATE TRIGGER pf_sync_insurance AFTER UPDATE OF enabled ON public.platform_features
  FOR EACH ROW EXECUTE FUNCTION public._trg_feature_to_insurance_settings();

CREATE OR REPLACE FUNCTION public._trg_insurance_settings_to_feature()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  UPDATE public.platform_features SET enabled = NEW.insurance_enabled,
    updated_by = COALESCE(NEW.updated_by, updated_by), updated_at = now()
   WHERE key IN ('insurance_captain', 'insurance')
     AND enabled IS DISTINCT FROM NEW.insurance_enabled;
  UPDATE public.platform_features SET enabled = NEW.merchant_insurance_enabled,
    updated_by = COALESCE(NEW.updated_by, updated_by), updated_at = now()
   WHERE key = 'insurance_merchant'
     AND enabled IS DISTINCT FROM NEW.merchant_insurance_enabled;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._trg_insurance_settings_to_feature() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS ins_settings_sync_feature ON public.insurance_settings;
CREATE TRIGGER ins_settings_sync_feature
  AFTER UPDATE OF insurance_enabled, merchant_insurance_enabled ON public.insurance_settings
  FOR EACH ROW EXECUTE FUNCTION public._trg_insurance_settings_to_feature();

-- ─── the predicate the merchant side reads ────────────────────────────────
-- 749's _insurance_enabled() cannot be edited (it is 749's) and must keep meaning
-- the captain switch, so the merchant side gets its own.
CREATE OR REPLACE FUNCTION public._merchant_insurance_enabled()
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT COALESCE(merchant_insurance_enabled, false) FROM public.insurance_settings WHERE id = 1;
$function$;
REVOKE ALL ON FUNCTION public._merchant_insurance_enabled() FROM PUBLIC, anon, authenticated;

-- ─── holdings per key, so the confirmation prompt is about the right money ─
CREATE OR REPLACE FUNCTION public._platform_feature_holdings(p_key text)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_d integer := 0; v_m integer := 0; v_dt numeric := 0; v_mt numeric := 0;
BEGIN
  IF p_key IN ('insurance', 'insurance_captain') THEN
    SELECT count(*), COALESCE(sum(balance), 0) INTO v_d, v_dt
      FROM public.driver_insurance_accounts WHERE balance > 0;
  END IF;
  IF p_key IN ('insurance', 'insurance_merchant') THEN
    SELECT count(*), COALESCE(sum(balance), 0) INTO v_m, v_mt
      FROM public.merchant_insurance_accounts WHERE balance > 0;
  END IF;
  RETURN jsonb_build_object('captains', v_d, 'captains_total', v_dt,
    'merchants', v_m, 'merchants_total', v_mt,
    'accounts', v_d + v_m, 'total', v_dt + v_mt);
END;
$function$;
REVOKE ALL ON FUNCTION public._platform_feature_holdings(text) FROM PUBLIC, anon, authenticated;

-- ─── flipping, with the derived key refused ───────────────────────────────
-- 853's RPC with two changes: the legacy row is refused, because flipping it
-- would move the captain switch through a name that no longer owns it and a
-- reader would have two ways to say the same thing; and the refusal carries
-- 916's named code. 916 patches the guard by string replacement and its
-- postcheck requires PLATFORM_FEATURE_OWNER_ONLY with no FORBIDDEN left in the
-- body, so a wholesale replacement here that kept 853's line would silently undo
-- 916 for every admin. 1170 applies after 916 and carries its line; the test
-- asserts an admin gets the named code from the two new keys.
CREATE OR REPLACE FUNCTION public.set_platform_feature(p_key text, p_enabled boolean, p_reason text,
                                                       p_confirm_holdings boolean DEFAULT false)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE f public.platform_features%ROWTYPE; v_h jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'PLATFORM_FEATURE_OWNER_ONLY' USING ERRCODE = '42501';
  END IF;
  IF p_key = 'insurance' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DERIVED_KEY',
      'keys', jsonb_build_array('insurance_captain', 'insurance_merchant'));
  END IF;
  IF p_enabled IS NULL OR char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED');
  END IF;
  SELECT * INTO f FROM public.platform_features WHERE key = p_key FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  v_h := public._platform_feature_holdings(p_key);
  IF f.enabled = p_enabled THEN
    RETURN jsonb_build_object('ok', true, 'unchanged', true, 'enabled', f.enabled, 'holdings', v_h);
  END IF;
  IF NOT p_enabled AND (v_h->>'accounts')::integer > 0 AND NOT COALESCE(p_confirm_holdings, false) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CONFIRM_HOLDINGS', 'holdings', v_h);
  END IF;
  PERFORM set_config('delwaqty.feature_reason', left(btrim(p_reason), 300), true);
  UPDATE public.platform_features SET enabled = p_enabled, updated_by = auth.uid(), updated_at = now()
   WHERE key = p_key;
  RETURN jsonb_build_object('ok', true, 'enabled', p_enabled, 'holdings', v_h);
END;
$function$;
REVOKE ALL ON FUNCTION public.set_platform_feature(text, boolean, text, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_platform_feature(text, boolean, text, boolean) TO authenticated;

-- ─── off means no new money in, per side ──────────────────────────────────
-- 853 gated both top-up tables on the one flag. Each table now checks its own
-- side. Withdrawals and settlement requests stay ungated on purpose (owner
-- ruling): a balance holder can always get his own money out.
CREATE OR REPLACE FUNCTION public._trg_insurance_topup_needs_feature()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_on boolean;
BEGIN
  v_on := CASE WHEN TG_TABLE_NAME = 'merchant_insurance_topups'
               THEN public._merchant_insurance_enabled()
               ELSE public._insurance_enabled() END;
  IF NOT v_on THEN
    RAISE EXCEPTION 'INSURANCE_DISABLED' USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._trg_insurance_topup_needs_feature() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS dit_needs_feature ON public.driver_insurance_topups;
CREATE TRIGGER dit_needs_feature BEFORE INSERT ON public.driver_insurance_topups
  FOR EACH ROW EXECUTE FUNCTION public._trg_insurance_topup_needs_feature();
DROP TRIGGER IF EXISTS mit_needs_feature ON public.merchant_insurance_topups;
CREATE TRIGGER mit_needs_feature BEFORE INSERT ON public.merchant_insurance_topups
  FOR EACH ROW EXECUTE FUNCTION public._trg_insurance_topup_needs_feature();

-- ─── the merchant side reads the merchant switch ──────────────────────────
-- 853's bodies with one line changed each: the flag the merchant sees and the
-- flag the shortfall acceptance checks are now his own switch, not the captain's.
CREATE OR REPLACE FUNCTION public.merchant_insurance_overview(p_merchant_id uuid DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_m uuid; v_en boolean; v_b numeric; v_min numeric; v_grace integer;
  v_ledger jsonb; v_top jsonb; v_wd jsonb; v_set jsonb;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  -- Own shop only. The owner may read any shop (support), nobody else may.
  IF p_merchant_id IS NULL THEN
    SELECT id INTO v_m FROM public.merchants WHERE owner_user_id = auth.uid() ORDER BY created_at LIMIT 1;
  ELSE
    SELECT id INTO v_m FROM public.merchants
     WHERE id = p_merchant_id AND (owner_user_id = auth.uid() OR public._is_owner_uid(auth.uid()));
  END IF;
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_MERCHANT'); END IF;
  v_en := public._merchant_insurance_enabled();
  SELECT COALESCE(balance, 0) INTO v_b FROM public.merchant_insurance_accounts WHERE merchant_id = v_m;
  v_b := COALESCE(v_b, 0);
  SELECT merchant_insurance_minimum INTO v_min FROM public.insurance_settings WHERE id = 1;
  v_grace := public._resolve_grace_hours('merchant', v_m, public._merchant_region(v_m));
  SELECT COALESCE(jsonb_agg(x ORDER BY x->>'created_at' DESC), '[]'::jsonb) INTO v_ledger FROM (
    SELECT jsonb_build_object('kind', kind, 'amount', amount, 'balance_after', balance_after,
      'order_id', order_id, 'reason', reason, 'created_at', created_at) AS x
      FROM public.merchant_insurance_ledger WHERE merchant_id = v_m ORDER BY created_at DESC, id DESC LIMIT 40) s;
  SELECT COALESCE(jsonb_agg(x ORDER BY x->>'created_at' DESC), '[]'::jsonb) INTO v_top FROM (
    SELECT jsonb_build_object('id', id, 'amount', amount, 'status', status, 'reference', reference,
      'review_reason', review_reason, 'created_at', created_at) AS x
      FROM public.merchant_insurance_topups WHERE merchant_id = v_m ORDER BY created_at DESC LIMIT 20) s;
  SELECT COALESCE(jsonb_agg(x ORDER BY x->>'created_at' DESC), '[]'::jsonb) INTO v_wd FROM (
    SELECT jsonb_build_object('id', id, 'amount', amount, 'status', status, 'paid_at', paid_at,
      'recharge_grace_ends_at', recharge_grace_ends_at, 'created_at', created_at) AS x
      FROM public.merchant_insurance_withdrawals WHERE merchant_id = v_m ORDER BY created_at DESC LIMIT 20) s;
  SELECT COALESCE(jsonb_agg(x ORDER BY x->>'created_at' DESC), '[]'::jsonb) INTO v_set FROM (
    SELECT jsonb_build_object('id', id, 'amount', amount, 'status', status, 'requested_at', requested_at,
      'requested_time', requested_time, 'payout_account_number', payout_account_number,
      'edit_deadline', edit_deadline, 'promised_transfer_window', promised_transfer_window,
      'postponement_reason', postponement_reason, 'created_at', created_at) AS x
      FROM public.settlement_requests WHERE requester_id = v_m AND requester_type = 'merchant'
     ORDER BY created_at DESC LIMIT 10) s;
  RETURN jsonb_build_object('ok', true, 'merchant_id', v_m, 'enabled', v_en,
    'visible', v_en OR v_b > 0,
    'balance', v_b, 'minimum', COALESCE(v_min, 200),
    'suggested', public._merchant_insurance_suggestion(v_m),
    'below_minimum', v_b < COALESCE(v_min, 200), 'nudge_hours', v_grace,
    'withdrawal_suspended', public._merchant_insurance_withdrawal_suspended(v_m),
    'ledger', v_ledger, 'topups', v_top, 'withdrawals', v_wd, 'settlements', v_set);
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_insurance_overview(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_insurance_overview(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.merchant_accept_order_shortfall(p_order_id uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE o public.orders%ROWTYPE; v_m uuid; v_m_user uuid; v_goods numeric; v_held numeric; v_cov numeric; v_short numeric;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id, owner_user_id INTO v_m, v_m_user FROM public.merchants WHERE owner_user_id = auth.uid() ORDER BY created_at LIMIT 1;
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_MERCHANT'); END IF;
  -- Off: nothing to accept, same shape as the 749 batch acceptance when off.
  IF NOT public._merchant_insurance_enabled() THEN RETURN jsonb_build_object('ok', true, 'insurance_disabled', true); END IF;
  -- The hold this acceptance creates is taken from the CAPTAIN's cover, so the
  -- captain's switch decides it, not the merchant's. With merchant on and captain
  -- off, accepting here would reserve money the owner switched off and reduce
  -- what the captain can withdraw. Refuse, and say which switch stopped it.
  IF NOT public._insurance_enabled() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CAPTAIN_INSURANCE_OFF');
  END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.merchant_id IS DISTINCT FROM v_m THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF o.driver_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NO_CAPTAIN'); END IF;
  IF o.batch_id IS NOT NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'USE_BATCH_ACCEPTANCE'); END IF;
  IF lower(COALESCE(o.payment_method, '')) <> 'cash' THEN RETURN jsonb_build_object('ok', true, 'non_cash', true); END IF;
  IF o.status IN ('delivered', 'cancelled', 'refunded') THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  IF EXISTS (SELECT 1 FROM public.order_insurance_acceptances WHERE order_id = p_order_id) THEN
    RETURN jsonb_build_object('ok', true, 'already', true);
  END IF;
  v_goods := public._order_goods_value(p_order_id);
  SELECT amount INTO v_held FROM public.driver_insurance_reservations
   WHERE order_id = p_order_id AND driver_id = o.driver_id AND status = 'held';
  IF v_held IS NOT NULL THEN v_cov := v_held;
  ELSE v_cov := public._driver_insurance_reserve_capped(o.driver_id, p_order_id, v_goods); END IF;
  v_short := GREATEST(v_goods - COALESCE(v_cov, 0), 0);
  IF v_short <= 0 THEN RETURN jsonb_build_object('ok', true, 'fully_covered', true, 'covered', v_cov); END IF;
  INSERT INTO public.order_insurance_acceptances (order_id, merchant_id, driver_id, goods_value, covered, shortfall, accepted_by)
  VALUES (p_order_id, v_m, o.driver_id, v_goods, COALESCE(v_cov, 0), v_short, auth.uid());
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT d.user_id, 'التأمين مش مغطي الطلب كله',
         'تأمينك بيغطي ' || COALESCE(v_cov, 0)::text || ' من ' || v_goods::text || ' جنيه، والتاجر وافق على الفرق ' || v_short::text || ' جنيه.',
         'insurance_warning', jsonb_build_object('order_id', p_order_id, 'shortfall', v_short), 'high', true
    FROM public.drivers d WHERE d.id = o.driver_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  VALUES (v_m_user, 'وافقت على كابتن تأمينه مش مغطي الطلب',
          'النقص ' || v_short::text || ' جنيه عليك لو الكابتن ورّد أقل.',
          'insurance_warning', jsonb_build_object('order_id', p_order_id, 'shortfall', v_short), 'high', true);
  RETURN jsonb_build_object('ok', true, 'goods', v_goods, 'covered', COALESCE(v_cov, 0), 'shortfall', v_short);
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_accept_order_shortfall(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_accept_order_shortfall(uuid) TO authenticated;

-- ─── the merchant refund reads the merchant switch ────────────────────────
-- 749's admin_settle_customer_refund_from_merchant_insurance takes the money out
-- of the MERCHANT's insurance balance, and on master it reads the one switch.
-- After this file there are two, so it has to read the merchant one: an owner who
-- turns merchant cover off must stop merchant refunds, and an owner who turns
-- captain cover off must not stop them.
--
-- This is a CROSS-FILE BODY REPLACEMENT: the original lives in 749, and 749 is
-- unmerged, so its own file is where a fix belongs. It is here instead because
-- 1170 is the file that creates the second switch, and a function that reads a
-- switch this file introduces has to change in this file or nowhere. The guard
-- below is what makes that acceptable. A copy that fails loudly when it is out
-- of step is the best available shape when the original is in another file:
-- if 749's body changes under this, the migration refuses to apply and names the
-- fragment that moved, instead of silently re-emitting a stale body over a fix
-- somebody else made.
--
-- Grants: 749 leaves this function at the default PUBLIC execute and does not
-- revoke it. CREATE OR REPLACE preserves the existing grants, and this file adds
-- or removes none. Whatever 749 decided about who may call it, that decision
-- stands.
DO $drift$
DECLARE
  v_src  text;
  v_args text;
  v_need text[] := ARRAY[
    'IF NOT public._insurance_enabled() THEN RETURN jsonb_build_object(''ok'', true, ''insurance_disabled'', true); END IF;',
    'WHERE order_id = p_order_id AND kind = ''refund_payout'' ORDER BY created_at DESC LIMIT 1;',
    '''code'', ''AMOUNT_EXCEEDS_ORDER_TOTAL''',
    '''code'', ''ORDER_NOT_PAID''',
    '''code'', ''INSUFFICIENT_INSURANCE''',
    '''insurance_refund'''
  ];
  f text;
BEGIN
  IF to_regprocedure('public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)') IS NULL THEN
    RAISE EXCEPTION 'DRIFT: 749''s admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text) does not exist. 1170 replaces it and cannot be applied without it.';
  END IF;
  v_args := pg_get_function_identity_arguments('public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)'::regprocedure);
  IF v_args <> 'p_order_id uuid, p_amount numeric, p_reason text' THEN
    RAISE EXCEPTION 'DRIFT: the signature moved to (%). 1170 replaces this function by name and argument types; re-read 749 before re-running.', v_args;
  END IF;
  v_src := pg_get_functiondef('public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)'::regprocedure);
  -- Direction one: every fragment this replacement keeps is still there.
  FOREACH f IN ARRAY v_need LOOP
    IF position(f IN v_src) = 0 THEN
      RAISE EXCEPTION 'DRIFT: 749''s admin_settle_customer_refund_from_merchant_insurance no longer contains [%]. Somebody changed the body 1170 replaces; fold their change in before re-running.', f;
    END IF;
  END LOOP;
  -- Direction two: the switch read this replacement changes is the old one, so
  -- the body is the version 1170 was written against and not already patched.
  IF position('_merchant_insurance_enabled' IN v_src) > 0 THEN
    RAISE EXCEPTION 'DRIFT: 749''s admin_settle_customer_refund_from_merchant_insurance already reads _merchant_insurance_enabled. 1170 has already been applied, or 749 changed; re-read both before re-running.';
  END IF;
END
$drift$;

-- 749's body, one line changed: the switch it reads. Nothing else in it moves.
CREATE OR REPLACE FUNCTION public.admin_settle_customer_refund_from_merchant_insurance(p_order_id uuid, p_amount numeric, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE o public.orders%ROWTYPE; a public.merchant_insurance_accounts%ROWTYPE; v_prev numeric;
BEGIN
  -- 557/601 rule: a money decision needs the financial-settlement approve
  -- permission, inside the admin's own region. The owner passes both checks:
  -- _is_country_admin_uid includes him and has_permission returns true for him.
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  -- 749 review fix (security): region-scoped grant, from the merchant account
  -- the money leaves.
  IF public._749_order_merchant_region(p_order_id) IS NULL THEN
    RAISE EXCEPTION 'REGION_UNRESOLVED: the order''s merchant region cannot be resolved and there is no root region to fall back to';
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', public._749_order_merchant_region(p_order_id)) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF NOT public._merchant_insurance_enabled() THEN RETURN jsonb_build_object('ok', true, 'insurance_disabled', true); END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT'); END IF;
  IF char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.merchant_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  -- F2 FIX (trio security review, #611): idempotency guard — a second call
  -- for the same order must NOT deduct again. The ledger insert below is
  -- swallowed by ON CONFLICT DO NOTHING, so without this guard the balance
  -- drops twice with no second ledger row. 'refund_payout' is written only
  -- by this RPC, so its presence means this order was already refunded.
  SELECT amount INTO v_prev FROM public.merchant_insurance_ledger
   WHERE order_id = p_order_id AND kind = 'refund_payout' ORDER BY created_at DESC LIMIT 1;
  IF v_prev IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'already', true, 'refunded', -v_prev);
  END IF;
  -- 749 review fix (security): the refund is capped at the ORDER TOTAL. It was
  -- bounded only by the merchant's insurance balance, so an admin could refund
  -- far more than the customer ever paid. orders.total_amount is the order's
  -- own total (subtotal + delivery_fee + tax - discount, NOT NULL).
  IF round(p_amount, 2) > o.total_amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'AMOUNT_EXCEEDS_ORDER_TOTAL',
      'amount', round(p_amount, 2), 'order_total', o.total_amount);
  END IF;
  -- 749 review fix (second pass): only a PAID order can be refunded. Debiting
  -- the merchant's insurance for a refund that never happened is a quiet loss
  -- with no row the merchant can see, so this refuses outright rather than
  -- debiting and merely skipping the status flip.
  IF o.payment_status IS DISTINCT FROM 'paid' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ORDER_NOT_PAID', 'payment_status', o.payment_status);
  END IF;
  SELECT * INTO a FROM public.merchant_insurance_accounts WHERE merchant_id = o.merchant_id FOR UPDATE;
  IF COALESCE(a.balance, 0) < round(p_amount, 2) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_INSURANCE',
      'balance', COALESCE(a.balance, 0), 'shortfall', round(p_amount, 2) - COALESCE(a.balance, 0));
  END IF;
  UPDATE public.merchant_insurance_accounts SET balance = balance - round(p_amount, 2), updated_at = now()
   WHERE merchant_id = o.merchant_id;
  INSERT INTO public.merchant_insurance_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
  VALUES (o.merchant_id, 'refund_payout', p_order_id, -round(p_amount, 2), a.balance - round(p_amount, 2),
          'customer refund — ' || public._749_clean_text(p_reason), auth.uid())
  ON CONFLICT (order_id, kind) WHERE order_id IS NOT NULL DO NOTHING;
  -- The status flip stays conditional as belt and braces (749 review fix): only
  -- an order that is PAID and not already refunded becomes 'refunded'. The
  -- ORDER_NOT_PAID guard above is what actually stops an unpaid refund; this
  -- clause keeps the write itself from ever claiming one.
  UPDATE public.orders SET payment_status = 'refunded' WHERE id = p_order_id AND payment_status = 'paid';
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT m.owner_user_id, 'تم خصم استرداد من فلوس التأمين',
         'اتخصم ' || round(p_amount, 2)::text || ' جنيه من فلوس تأمين المحل — استرداد عميل.',
         'insurance_refund', jsonb_build_object('order_id', p_order_id, 'amount', p_amount), 'normal', true
    FROM public.merchants m WHERE m.id = o.merchant_id;
  RETURN jsonb_build_object('ok', true, 'refunded', round(p_amount, 2));
END;
$function$;
-- ─── the derived row stops being readable ─────────────────────────────────
-- The legacy 'insurance' row is a mirror of the captain switch: it cannot be
-- flipped (set_platform_feature refuses it) and it must not be rendered either,
-- or a page shows a control for a switch that does not exist. It is excluded
-- here rather than hidden in the UI, so there is no row to drift and no page to
-- teach. Do not add it back as a convenience: a switch nobody can see cannot be
-- flipped by somebody who does not know what it does.
CREATE OR REPLACE FUNCTION public.get_platform_features()
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_owner boolean; v_rows jsonb;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  v_owner := public._is_owner_uid(auth.uid());
  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'key', f.key, 'enabled', f.enabled, 'title', f.title_ar, 'summary', f.summary_ar,
      'on_effect', f.on_effect_ar, 'off_effect', f.off_effect_ar,
      'is_money', f.is_money, 'updated_at', f.updated_at,
      'holdings', CASE WHEN v_owner THEN public._platform_feature_holdings(f.key) ELSE NULL END,
      'last_change', CASE WHEN v_owner THEN (
        SELECT jsonb_build_object('actor', COALESCE(u.full_name, u.email), 'at', l.created_at, 'reason', l.reason)
          FROM public.platform_feature_log l LEFT JOIN public.users u ON u.id = l.actor_id
         WHERE l.feature_key = f.key ORDER BY l.created_at DESC, l.id DESC LIMIT 1) ELSE NULL END)
    ORDER BY f.sort_order, f.key), '[]'::jsonb)
    INTO v_rows FROM public.platform_features f WHERE f.key <> 'insurance';
  RETURN jsonb_build_object('ok', true, 'features', v_rows, 'is_owner', v_owner);
END;
$function$;
REVOKE ALL ON FUNCTION public.get_platform_features() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_platform_features() TO authenticated;
