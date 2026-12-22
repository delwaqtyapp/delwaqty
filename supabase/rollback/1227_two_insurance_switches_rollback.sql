-- Rollback for migration 1227: the two insurance switches, back to one.
--
-- What this restores: 853's seven function bodies and their triggers, byte for
-- byte, so the platform is exactly where 853 left it: one 'insurance' key, one
-- insurance_settings.insurance_enabled, both sides moving together.
-- What it removes: the merchant predicate, the two feature keys, and the
-- merchant_insurance_enabled column.
--
-- What it deliberately leaves: the money. The merchant switch is a setting, not a
-- balance; dropping the column turns merchant insurance back into "whatever the
-- captain switch says", which is the behaviour 853 shipped. No ledger row, no
-- account and no top-up is touched, and nobody's balance changes because a switch
-- was uninstalled.
--
-- The cost, said plainly: a merchant switch the owner had turned OFF goes back to
-- following the captain switch, which may be ON. That is what removing the split
-- means, and it is the reason this rollback is only for uninstalling the feature,
-- not for turning merchant insurance off. Turning it off is the switch.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

-- ─── 853's bodies and triggers, restored ──────────────────────────────────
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

CREATE OR REPLACE FUNCTION public.set_platform_feature(p_key text, p_enabled boolean, p_reason text,
                                                       p_confirm_holdings boolean DEFAULT false)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE f public.platform_features%ROWTYPE; v_h jsonb;
BEGIN
  -- 916 renamed this refusal. Restoring 853's bare FORBIDDEN here would undo 916
  -- for every admin, which is the same wholesale-replacement defect in reverse.
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'PLATFORM_FEATURE_OWNER_ONLY' USING ERRCODE = '42501';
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

-- ─── the triggers, back to 853's definitions ──────────────────────────────
-- The function bodies above are 853's, but a trigger keeps the column list it
-- was created with, so the settings trigger still names the merchant column.
-- Dropping and recreating each trigger is what actually restores 853 here, and
-- it is also what makes the column droppable.
DROP TRIGGER IF EXISTS pf_sync_insurance ON public.platform_features;
CREATE TRIGGER pf_sync_insurance AFTER UPDATE OF enabled ON public.platform_features
  FOR EACH ROW EXECUTE FUNCTION public._trg_feature_to_insurance_settings();
DROP TRIGGER IF EXISTS ins_settings_sync_feature ON public.insurance_settings;
CREATE TRIGGER ins_settings_sync_feature AFTER UPDATE OF insurance_enabled ON public.insurance_settings
  FOR EACH ROW EXECUTE FUNCTION public._trg_insurance_settings_to_feature();
DROP TRIGGER IF EXISTS dit_needs_feature ON public.driver_insurance_topups;
CREATE TRIGGER dit_needs_feature BEFORE INSERT ON public.driver_insurance_topups
  FOR EACH ROW EXECUTE FUNCTION public._trg_insurance_topup_needs_feature();
DROP TRIGGER IF EXISTS mit_needs_feature ON public.merchant_insurance_topups;
CREATE TRIGGER mit_needs_feature BEFORE INSERT ON public.merchant_insurance_topups
  FOR EACH ROW EXECUTE FUNCTION public._trg_insurance_topup_needs_feature();

-- ─── 853's reader, restored ───────────────────────────────────────────────
-- 1227 excluded the derived 'insurance' row from this function. The rollback puts
-- the row back, because with the split removed it is the only insurance row there
-- is and the owner page has to see it.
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

-- ─── 749's merchant refund, restored ──────────────────────────────────────
-- 1227 re-emitted this function to read the merchant switch. The rollback puts
-- 749's body back exactly as 749 wrote it, one switch read and all: with the
-- second switch gone there is nothing for the merchant predicate to read, and a
-- rollback that left 1227's version behind would reference a function it drops.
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
  IF NOT public._insurance_enabled() THEN RETURN jsonb_build_object('ok', true, 'insurance_disabled', true); END IF;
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

-- ─── the split, removed ───────────────────────────────────────────────────
DROP FUNCTION IF EXISTS public._merchant_insurance_enabled();
DELETE FROM public.platform_features WHERE key IN ('insurance_captain', 'insurance_merchant');
ALTER TABLE public.insurance_settings DROP COLUMN IF EXISTS merchant_insurance_enabled;
