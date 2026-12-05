-- 853: platform switches + the insurance wallets, completed.
--
-- Owner order 2026-12-05 20:42 (voice): the insurance system in the merchant
-- wallet and the captain wallet is built completely, as if it were running, and
-- stands behind ONE switch on an admin page. Press it and the wallets
-- disappear, press again and they work again.
--
-- Builds on 749 and changes none of it: no 749 function is replaced, no 749
-- column is touched. Everything here is a new object or a trigger.
--
-- What 749 already holds (read, not rebuilt):
--   captain: driver_insurance_accounts / _ledger / _reservations / _topups /
--     _withdrawals / _shortfall_events, driver_insurance_topup_request,
--     owner_review_driver_insurance_topup, admin_review_driver_insurance_withdraw,
--     reserve / release / consume.
--   merchant: merchant_insurance_accounts / _ledger / _topups / _withdrawals,
--     merchant_insurance_status, merchant_insurance_topup_request,
--     owner_review_merchant_insurance_topup, admin_review_merchant_insurance_withdraw,
--     admin_settle_customer_refund_from_merchant_insurance.
--   both: request_insurance_settlement, owner_decide_settlement_request,
--     edit_settlement_request_number, insurance_settings (+ the on/off flag
--     _insurance_enabled() that every 749 money path already checks).
--
-- What this adds:
--   1. platform_features: one row per switchable platform feature. Insurance is
--      row 1. A second feature is one INSERT (and, for a money feature that
--      holds balances, one CASE arm in _platform_feature_holdings).
--   2. get_platform_features / platform_feature_enabled / set_platform_feature,
--      with an audit row per flip (platform_feature_log + write_audit).
--   3. The switch and insurance_settings.insurance_enabled are kept equal in
--      both directions by triggers, so owner_set_insurance_enabled (749) and the
--      new switch can never disagree.
--   4. THE SWITCH NEVER STRANDS MONEY. Off stops new top-ups and new coverage
--      (749 already stops reserve, consume and refunds when off). It does not
--      stop a balance holder from getting his own money out: the settlement
--      request path is left open on purpose. Turning off while balances exist
--      is a confirmed warning, not a refusal (see set_platform_feature).
--   5. Read RPCs the apps need: driver_insurance_overview,
--      merchant_insurance_overview, admin_insurance_queue.
--   6. Single-order shortfall acceptance (the batch path already has one):
--      order_insurance_acceptances, order_insurance_cover,
--      merchant_accept_order_shortfall.
--
-- Depends on 749 (insurance_settings, the insurance tables) and on the
-- helpers _is_owner_uid, _is_country_admin_uid, write_audit.

-- ── 1. platform_features ──────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.platform_features (
  key text PRIMARY KEY CHECK (key ~ '^[a-z][a-z0-9_]{1,40}$'),
  enabled boolean NOT NULL DEFAULT false,
  title_ar text NOT NULL,
  summary_ar text NOT NULL,
  on_effect_ar text NOT NULL,
  off_effect_ar text NOT NULL,
  is_money boolean NOT NULL DEFAULT false,
  sort_order integer NOT NULL DEFAULT 100,
  updated_by uuid,
  updated_at timestamptz NOT NULL DEFAULT now()
);
REVOKE ALL ON TABLE public.platform_features FROM PUBLIC, anon, authenticated;
ALTER TABLE public.platform_features ENABLE ROW LEVEL SECURITY;
-- Every signed-in app reads the switch to know what to show. Nothing secret in
-- it. Writes only through set_platform_feature (definer) or the sync trigger.
DROP POLICY IF EXISTS platform_features_read ON public.platform_features;
CREATE POLICY platform_features_read ON public.platform_features
  FOR SELECT TO authenticated USING (true);
GRANT SELECT ON TABLE public.platform_features TO authenticated;

CREATE TABLE IF NOT EXISTS public.platform_feature_log (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  feature_key text NOT NULL,
  enabled boolean NOT NULL,
  actor_id uuid,
  reason text,
  holdings jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS platform_feature_log_key_idx
  ON public.platform_feature_log (feature_key, created_at DESC);
REVOKE ALL ON TABLE public.platform_feature_log FROM PUBLIC, anon, authenticated;
ALTER TABLE public.platform_feature_log ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public._platform_feature_log_append_only()
 RETURNS trigger LANGUAGE plpgsql SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  RAISE EXCEPTION 'platform feature history is append-only';
END;
$function$;
REVOKE ALL ON FUNCTION public._platform_feature_log_append_only() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS pfl_append_only ON public.platform_feature_log;
CREATE TRIGGER pfl_append_only BEFORE UPDATE OR DELETE ON public.platform_feature_log
  FOR EACH ROW EXECUTE FUNCTION public._platform_feature_log_append_only();
DROP TRIGGER IF EXISTS pfl_no_truncate ON public.platform_feature_log;
CREATE TRIGGER pfl_no_truncate BEFORE TRUNCATE ON public.platform_feature_log
  FOR EACH STATEMENT EXECUTE FUNCTION public._platform_feature_log_append_only();

-- Row 1: insurance. Starts from whatever insurance_settings says today, so a
-- database where the owner already turned insurance on keeps it on.
INSERT INTO public.platform_features
  (key, enabled, title_ar, summary_ar, on_effect_ar, off_effect_ar, is_money, sort_order)
VALUES (
  'insurance',
  COALESCE((SELECT insurance_enabled FROM public.insurance_settings WHERE id = 1), false),
  'التأمين',
  'محفظة تأمين للتاجر وللكابتن: فلوس مضمونة بتغطي الطلبات الكاش.',
  'محفظة التأمين ظاهرة عند التاجر والكابتن، والشحن والتغطية وخصم الاسترداد شغالين.',
  'محفظة التأمين تختفي، ومفيش شحن ولا تغطية ولا خصم جديد. اللي رصيده أكبر من صفر يفضل يقدر يطلب تسوية ويسحب فلوسه.',
  true, 10)
ON CONFLICT (key) DO NOTHING;

-- ── 2. reading and flipping ────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.platform_feature_enabled(p_key text)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- an unknown key is off: a missing row must never arm a feature
  SELECT COALESCE((SELECT enabled FROM public.platform_features WHERE key = p_key), false);
$function$;
REVOKE ALL ON FUNCTION public.platform_feature_enabled(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.platform_feature_enabled(text) TO authenticated;

-- What a feature holds that belongs to other people. The switch page reads it
-- to warn before a flip, and the apps read it to keep a wallet reachable for
-- someone who still has money in it. A new money feature adds a CASE arm.
CREATE OR REPLACE FUNCTION public._platform_feature_holdings(p_key text)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_d integer := 0; v_m integer := 0; v_dt numeric := 0; v_mt numeric := 0;
BEGIN
  IF p_key = 'insurance' THEN
    SELECT count(*), COALESCE(sum(balance), 0) INTO v_d, v_dt
      FROM public.driver_insurance_accounts WHERE balance > 0;
    SELECT count(*), COALESCE(sum(balance), 0) INTO v_m, v_mt
      FROM public.merchant_insurance_accounts WHERE balance > 0;
  END IF;
  RETURN jsonb_build_object('captains', v_d, 'captains_total', v_dt,
    'merchants', v_m, 'merchants_total', v_mt,
    'accounts', v_d + v_m, 'total', v_dt + v_mt);
END;
$function$;
REVOKE ALL ON FUNCTION public._platform_feature_holdings(text) FROM PUBLIC, anon, authenticated;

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
    INTO v_rows FROM public.platform_features f;
  RETURN jsonb_build_object('ok', true, 'features', v_rows, 'is_owner', v_owner);
END;
$function$;
REVOKE ALL ON FUNCTION public.get_platform_features() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_platform_features() TO authenticated;

-- Owner only. Turning a feature OFF while it holds balances is a WARNING that
-- must be confirmed (p_confirm_holdings = true), not a refusal: the money stays
-- reachable through the settlement request, so off is safe, and a refusal would
-- make the switch unusable the day the first balance exists. Turning ON never
-- needs the confirmation.
CREATE OR REPLACE FUNCTION public.set_platform_feature(p_key text, p_enabled boolean, p_reason text,
                                                       p_confirm_holdings boolean DEFAULT false)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE f public.platform_features%ROWTYPE; v_h jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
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

-- One audit row per flip, whoever flipped it (the switch page or the 749
-- owner_set_insurance_enabled): the log hangs off the row, not off the RPC.
CREATE OR REPLACE FUNCTION public._trg_platform_feature_audit()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_reason text; v_h jsonb;
BEGIN
  IF NEW.enabled IS NOT DISTINCT FROM OLD.enabled THEN RETURN NEW; END IF;
  v_reason := COALESCE(NULLIF(current_setting('delwaqty.feature_reason', true), ''), 'via owner_set_insurance_enabled');
  v_h := public._platform_feature_holdings(NEW.key);
  INSERT INTO public.platform_feature_log (feature_key, enabled, actor_id, reason, holdings)
  VALUES (NEW.key, NEW.enabled, auth.uid(), v_reason, v_h);
  PERFORM public.write_audit('PLATFORM_FEATURE_TOGGLE', 'platform_features', NEW.key,
    jsonb_build_object('enabled', NEW.enabled, 'reason', v_reason, 'holdings', v_h));
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._trg_platform_feature_audit() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS pf_audit ON public.platform_features;
CREATE TRIGGER pf_audit AFTER UPDATE OF enabled ON public.platform_features
  FOR EACH ROW EXECUTE FUNCTION public._trg_platform_feature_audit();

-- ── 3. the switch and 749's flag stay equal, both directions ───────────────
CREATE OR REPLACE FUNCTION public._trg_feature_to_insurance_settings()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.key = 'insurance' THEN
    UPDATE public.insurance_settings SET insurance_enabled = NEW.enabled,
      updated_by = COALESCE(NEW.updated_by, updated_by), updated_at = now()
     WHERE id = 1 AND insurance_enabled IS DISTINCT FROM NEW.enabled;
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
   WHERE key = 'insurance' AND enabled IS DISTINCT FROM NEW.insurance_enabled;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._trg_insurance_settings_to_feature() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS ins_settings_sync_feature ON public.insurance_settings;
CREATE TRIGGER ins_settings_sync_feature AFTER UPDATE OF insurance_enabled ON public.insurance_settings
  FOR EACH ROW EXECUTE FUNCTION public._trg_insurance_settings_to_feature();

-- ── 4. off = no NEW money in ───────────────────────────────────────────────
-- Only the two top-up tables. Both are insurance-only by name. Withdrawals and
-- request_insurance_settlement are NOT gated: a balance holder can always get
-- his own money out (owner ruling). settlement_requests gets no trigger either:
-- its shape is generic and a trigger would close the table, not the feature.
CREATE OR REPLACE FUNCTION public._trg_insurance_topup_needs_feature()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NOT public._insurance_enabled() THEN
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

-- ── 5. what the apps read ──────────────────────────────────────────────────
-- 'visible' is the one rule every app follows: the wallet shows when the switch
-- is on, or when it is off but the holder still has money in it (then the app
-- shows only the balance and the settlement request, nothing that adds money).
CREATE OR REPLACE FUNCTION public.driver_insurance_overview()
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_d uuid; v_en boolean; v_b numeric; v_r numeric; v_a numeric; v_min numeric;
  v_ledger jsonb; v_top jsonb; v_wd jsonb; v_set jsonb; v_short jsonb;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id INTO v_d FROM public.drivers WHERE user_id = auth.uid();
  IF v_d IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DRIVER'); END IF;
  v_en := public._insurance_enabled();
  SELECT o_balance, o_reserved, o_available INTO v_b, v_r, v_a FROM public._driver_insurance_available(v_d);
  SELECT captain_insurance_minimum INTO v_min FROM public.insurance_settings WHERE id = 1;
  SELECT COALESCE(jsonb_agg(x ORDER BY x->>'created_at' DESC), '[]'::jsonb) INTO v_ledger FROM (
    SELECT jsonb_build_object('kind', kind, 'amount', amount, 'balance_after', balance_after,
      'order_id', order_id, 'reason', reason, 'created_at', created_at) AS x
      FROM public.driver_insurance_ledger WHERE driver_id = v_d ORDER BY created_at DESC, id DESC LIMIT 40) s;
  SELECT COALESCE(jsonb_agg(x ORDER BY x->>'created_at' DESC), '[]'::jsonb) INTO v_top FROM (
    SELECT jsonb_build_object('id', id, 'amount', amount, 'status', status, 'reference', reference,
      'review_reason', review_reason, 'created_at', created_at) AS x
      FROM public.driver_insurance_topups WHERE driver_id = v_d ORDER BY created_at DESC LIMIT 20) s;
  SELECT COALESCE(jsonb_agg(x ORDER BY x->>'created_at' DESC), '[]'::jsonb) INTO v_wd FROM (
    SELECT jsonb_build_object('id', id, 'amount', amount, 'status', status, 'paid_at', paid_at,
      'recharge_grace_ends_at', recharge_grace_ends_at, 'created_at', created_at) AS x
      FROM public.driver_insurance_withdrawals WHERE driver_id = v_d ORDER BY created_at DESC LIMIT 20) s;
  SELECT COALESCE(jsonb_agg(x ORDER BY x->>'created_at' DESC), '[]'::jsonb) INTO v_set FROM (
    SELECT jsonb_build_object('id', id, 'amount', amount, 'status', status, 'requested_at', requested_at,
      'requested_time', requested_time, 'payout_account_number', payout_account_number,
      'edit_deadline', edit_deadline, 'promised_transfer_window', promised_transfer_window,
      'postponement_reason', postponement_reason, 'created_at', created_at) AS x
      FROM public.settlement_requests WHERE requester_id = v_d AND requester_type = 'driver'
     ORDER BY created_at DESC LIMIT 10) s;
  SELECT COALESCE(jsonb_agg(x ORDER BY x->>'created_at' DESC), '[]'::jsonb) INTO v_short FROM (
    SELECT jsonb_build_object('order_id', order_id, 'goods_value', goods_value, 'shortfall', shortfall,
      'created_at', created_at) AS x
      FROM public.driver_insurance_shortfall_events WHERE driver_id = v_d
     ORDER BY created_at DESC LIMIT 10) s;
  RETURN jsonb_build_object('ok', true, 'driver_id', v_d, 'enabled', v_en,
    'visible', v_en OR v_b > 0,
    'balance', v_b, 'reserved', v_r, 'available', v_a, 'minimum', COALESCE(v_min, 500),
    'below_minimum', v_b < COALESCE(v_min, 500),
    'withdrawal_suspended', public._driver_insurance_withdrawal_suspended(v_d),
    'ledger', v_ledger, 'topups', v_top, 'withdrawals', v_wd, 'settlements', v_set,
    'uncovered', v_short);
END;
$function$;
REVOKE ALL ON FUNCTION public.driver_insurance_overview() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.driver_insurance_overview() TO authenticated;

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
  v_en := public._insurance_enabled();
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

-- The admin side: everything waiting for a person, in one read. Country admins
-- and the owner read it; the approving RPCs keep their own permission checks.
CREATE OR REPLACE FUNCTION public.admin_insurance_queue()
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_top jsonb; v_set jsonb; v_wd jsonb; v_short jsonb; v_tot jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  SELECT COALESCE(jsonb_agg(x ORDER BY x->>'created_at'), '[]'::jsonb) INTO v_top FROM (
    SELECT jsonb_build_object('id', t.id, 'party', 'driver', 'name', d.full_name, 'amount', t.amount,
      'reference', t.reference, 'proof_path', t.proof_path, 'created_at', t.created_at) AS x
      FROM public.driver_insurance_topups t JOIN public.drivers d ON d.id = t.driver_id WHERE t.status = 'pending'
    UNION ALL
    SELECT jsonb_build_object('id', t.id, 'party', 'merchant', 'name', m.name, 'amount', t.amount,
      'reference', t.reference, 'proof_path', t.proof_path, 'created_at', t.created_at)
      FROM public.merchant_insurance_topups t JOIN public.merchants m ON m.id = t.merchant_id WHERE t.status = 'pending') s;
  SELECT COALESCE(jsonb_agg(x ORDER BY x->>'created_at'), '[]'::jsonb) INTO v_set FROM (
    SELECT jsonb_build_object('id', r.id, 'party', r.requester_type,
      'name', CASE WHEN r.requester_type = 'driver' THEN (SELECT full_name FROM public.drivers WHERE id = r.requester_id)
                   ELSE (SELECT name FROM public.merchants WHERE id = r.requester_id) END,
      'amount', r.amount, 'requested_at', r.requested_at, 'requested_time', r.requested_time,
      'payout_account_number', r.payout_account_number, 'created_at', r.created_at) AS x
      FROM public.settlement_requests r WHERE r.status = 'pending') s;
  SELECT COALESCE(jsonb_agg(x ORDER BY x->>'created_at'), '[]'::jsonb) INTO v_wd FROM (
    SELECT jsonb_build_object('id', w.id, 'party', 'driver', 'name', d.full_name, 'amount', w.amount,
      'promised', sr.promised_transfer_window, 'payout_account_number', sr.payout_account_number,
      'created_at', w.created_at) AS x
      FROM public.driver_insurance_withdrawals w JOIN public.drivers d ON d.id = w.driver_id
      LEFT JOIN public.settlement_requests sr ON sr.id = w.settlement_request_id WHERE w.status = 'pending'
    UNION ALL
    SELECT jsonb_build_object('id', w.id, 'party', 'merchant', 'name', m.name, 'amount', w.amount,
      'promised', sr.promised_transfer_window, 'payout_account_number', sr.payout_account_number,
      'created_at', w.created_at)
      FROM public.merchant_insurance_withdrawals w JOIN public.merchants m ON m.id = w.merchant_id
      LEFT JOIN public.settlement_requests sr ON sr.id = w.settlement_request_id WHERE w.status = 'pending') s;
  SELECT COALESCE(jsonb_agg(x ORDER BY x->>'day' DESC), '[]'::jsonb) INTO v_short FROM (
    SELECT jsonb_build_object('day', day, 'assignments', sum(assignments), 'uncovered_amount', sum(uncovered_amount)) AS x
      FROM public.driver_insurance_shortfall_daily WHERE day >= now() - interval '14 days' GROUP BY day) s;
  v_tot := public._platform_feature_holdings('insurance');
  RETURN jsonb_build_object('ok', true, 'enabled', public._insurance_enabled(),
    'is_owner', public._is_owner_uid(auth.uid()),
    'topups', v_top, 'settlement_requests', v_set, 'withdrawals', v_wd,
    'uncovered_daily', v_short, 'holdings', v_tot);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_insurance_queue() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_insurance_queue() TO authenticated;

-- ── 6. single-order shortfall acceptance ───────────────────────────────────
-- The batch path has delivery_batches.insurance_warning_accepted. A single
-- order had nothing: the merchant could not accept a captain whose cover is
-- short. The record below is that acceptance. It reserves what the captain CAN
-- cover (capped, via the 749 helper) and writes down that the merchant carries
-- the rest. It does not change the assignment trigger.
CREATE TABLE IF NOT EXISTS public.order_insurance_acceptances (
  order_id uuid PRIMARY KEY,
  merchant_id uuid NOT NULL,
  driver_id uuid NOT NULL,
  goods_value numeric(12,2) NOT NULL CHECK (goods_value >= 0),
  covered numeric(12,2) NOT NULL CHECK (covered >= 0),
  shortfall numeric(12,2) NOT NULL CHECK (shortfall > 0),
  accepted_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
REVOKE ALL ON TABLE public.order_insurance_acceptances FROM PUBLIC, anon, authenticated;
ALTER TABLE public.order_insurance_acceptances ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS order_insurance_acceptances_read ON public.order_insurance_acceptances;
CREATE POLICY order_insurance_acceptances_read ON public.order_insurance_acceptances
  FOR SELECT USING (
    EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = merchant_id AND m.owner_user_id = auth.uid())
    OR EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = driver_id AND d.user_id = auth.uid()));
GRANT SELECT ON TABLE public.order_insurance_acceptances TO authenticated;

-- What cover this order has right now. Merchant of the order, its captain, or
-- an admin may read it.
CREATE OR REPLACE FUNCTION public.order_insurance_cover(p_order_id uuid)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE o public.orders%ROWTYPE; v_goods numeric; v_held numeric; v_avail numeric; v_acc public.order_insurance_acceptances%ROWTYPE;
  v_cover numeric; v_ok boolean;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  v_ok := EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = o.merchant_id AND m.owner_user_id = auth.uid())
       OR EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = o.driver_id AND d.user_id = auth.uid())
       OR public._is_country_admin_uid(auth.uid());
  IF NOT v_ok THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF NOT public._insurance_enabled() OR o.driver_id IS NULL OR lower(COALESCE(o.payment_method, '')) <> 'cash' THEN
    RETURN jsonb_build_object('ok', true, 'applies', false);
  END IF;
  v_goods := public._order_goods_value(p_order_id);
  SELECT COALESCE(amount, 0) INTO v_held FROM public.driver_insurance_reservations
   WHERE order_id = p_order_id AND driver_id = o.driver_id AND status = 'held';
  SELECT o_available INTO v_avail FROM public._driver_insurance_available(o.driver_id);
  SELECT * INTO v_acc FROM public.order_insurance_acceptances WHERE order_id = p_order_id;
  -- Cover = what is already held, or (nothing held yet) what could be held.
  v_cover := CASE WHEN v_held IS NOT NULL THEN v_held ELSE LEAST(v_goods, GREATEST(COALESCE(v_avail, 0), 0)) END;
  RETURN jsonb_build_object('ok', true, 'applies', true, 'goods', v_goods, 'covered', v_cover,
    'shortfall', GREATEST(v_goods - v_cover, 0), 'held', v_held IS NOT NULL,
    'accepted', v_acc.order_id IS NOT NULL, 'accepted_shortfall', v_acc.shortfall);
END;
$function$;
REVOKE ALL ON FUNCTION public.order_insurance_cover(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.order_insurance_cover(uuid) TO authenticated;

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
  IF NOT public._insurance_enabled() THEN RETURN jsonb_build_object('ok', true, 'insurance_disabled', true); END IF;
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
