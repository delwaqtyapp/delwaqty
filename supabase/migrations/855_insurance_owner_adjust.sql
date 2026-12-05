-- 855: owner correction of an insurance balance.
--
-- Before: driver_insurance_accounts and merchant_insurance_accounts move only
-- through approved top-ups, approved settlements and withdrawals, the order
-- reserve / release / consume helpers and the refund payout. wallet_adjust and
-- admin_direct_topup act on public.wallets by user id and cannot reach them, so
-- a double-approved top-up or a wrong-captain transfer had no repair but
-- hand-written SQL.
--
-- After: one owner-only function, owner_adjust_insurance_balance. It writes one
-- ledger row of the existing kind 'adjust' (both ledgers already allow it, so no
-- constraint and no 749 table changes), moves the account row in the same
-- transaction, and records an adjustment row plus an audit row that says whether
-- the insurance switch was on at the time. Works with the switch off.
--
-- Lock order: only the single account row, FOR UPDATE, first and alone. No other
-- lock is taken, so this adds no second ordering to 749's helpers.
--
-- Depends on 749 and 853 (platform_feature_enabled). Replaces nothing.

CREATE TABLE IF NOT EXISTS public.platform_settings (
  key text PRIMARY KEY,
  value numeric,                       -- NULL = not set (for the ceiling: no ceiling)
  title_ar text NOT NULL,
  updated_by uuid,
  updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.platform_settings ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS platform_settings_read ON public.platform_settings;
CREATE POLICY platform_settings_read ON public.platform_settings FOR SELECT TO authenticated USING (true);
REVOKE ALL ON public.platform_settings FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.platform_settings TO authenticated;

-- No default and no ceiling until the owner sets one.
INSERT INTO public.platform_settings (key, value, title_ar)
VALUES ('insurance_adjust_ceiling', NULL, 'أقصى مبلغ لتعديل رصيد تأمين في المرة الواحدة (فاضي = من غير حد)')
ON CONFLICT (key) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.insurance_adjustments (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  idem_key text NOT NULL UNIQUE,
  party text NOT NULL CHECK (party IN ('driver', 'merchant')),
  holder_id uuid NOT NULL,
  amount numeric(12,2) NOT NULL CHECK (amount <> 0),
  balance_before numeric(12,2) NOT NULL,
  balance_after numeric(12,2) NOT NULL,
  ledger_id bigint NOT NULL,
  insurance_on boolean NOT NULL,       -- was the switch on when this was posted
  reason text NOT NULL,
  actor_id uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.insurance_adjustments ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.insurance_adjustments FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._trg_insurance_adjustments_append_only()
 RETURNS trigger LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN RAISE EXCEPTION 'insurance_adjustments is append-only'; END;
$function$;
DROP TRIGGER IF EXISTS ia_append_only ON public.insurance_adjustments;
CREATE TRIGGER ia_append_only BEFORE UPDATE OR DELETE ON public.insurance_adjustments
  FOR EACH ROW EXECUTE FUNCTION public._trg_insurance_adjustments_append_only();
REVOKE ALL ON FUNCTION public._trg_insurance_adjustments_append_only() FROM PUBLIC, anon, authenticated;

-- Owner sets a numeric setting. Whitelisted keys only; NULL clears it.
CREATE OR REPLACE FUNCTION public.set_platform_setting(p_key text, p_value numeric, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_old numeric;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED');
  END IF;
  IF p_value IS NOT NULL AND p_value <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_VALUE');
  END IF;
  SELECT value INTO v_old FROM public.platform_settings WHERE key = p_key FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  UPDATE public.platform_settings SET value = p_value, updated_by = auth.uid(), updated_at = now() WHERE key = p_key;
  PERFORM public.write_audit('PLATFORM_SETTING', 'platform_settings', p_key,
    jsonb_build_object('actor', auth.uid(), 'old', v_old, 'new', p_value, 'reason', left(btrim(p_reason), 300)));
  RETURN jsonb_build_object('ok', true, 'key', p_key, 'value', p_value);
END;
$function$;
REVOKE ALL ON FUNCTION public.set_platform_setting(text, numeric, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_platform_setting(text, numeric, text) TO authenticated;

-- What the confirm screen shows: who the holder is, what they hold, what the
-- balance becomes. Owner only. Writes nothing.
CREATE OR REPLACE FUNCTION public.insurance_adjust_preview(p_party text, p_holder_id uuid, p_amount numeric)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_name text; v_bal numeric := 0; v_res numeric := 0; v_ceiling numeric;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_party = 'driver' THEN
    SELECT full_name INTO v_name FROM public.drivers WHERE id = p_holder_id;
    IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'HOLDER_NOT_FOUND'); END IF;
    SELECT balance, reserved INTO v_bal, v_res FROM public.driver_insurance_accounts WHERE driver_id = p_holder_id;
  ELSIF p_party = 'merchant' THEN
    SELECT name INTO v_name FROM public.merchants WHERE id = p_holder_id;
    IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'HOLDER_NOT_FOUND'); END IF;
    SELECT balance INTO v_bal FROM public.merchant_insurance_accounts WHERE merchant_id = p_holder_id;
  ELSE
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_PARTY');
  END IF;
  SELECT value INTO v_ceiling FROM public.platform_settings WHERE key = 'insurance_adjust_ceiling';
  RETURN jsonb_build_object('ok', true, 'name', v_name, 'balance', COALESCE(v_bal, 0),
    'reserved', COALESCE(v_res, 0), 'amount', p_amount,
    'balance_after', COALESCE(v_bal, 0) + COALESCE(p_amount, 0),
    'ceiling', v_ceiling, 'insurance_on', public.platform_feature_enabled('insurance'));
END;
$function$;
REVOKE ALL ON FUNCTION public.insurance_adjust_preview(text, uuid, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.insurance_adjust_preview(text, uuid, numeric) TO authenticated;

CREATE OR REPLACE FUNCTION public.owner_adjust_insurance_balance(
    p_party text, p_holder_id uuid, p_amount numeric, p_reason text, p_idempotency_key text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_amt numeric(12,2);
  v_ceiling numeric;
  v_on boolean := public.platform_feature_enabled('insurance');
  v_prev public.insurance_adjustments%ROWTYPE;
  da public.driver_insurance_accounts%ROWTYPE;
  v_before numeric(12,2); v_after numeric(12,2); v_reserved numeric(12,2) := 0;
  v_ledger bigint;
BEGIN
  IF v_actor IS NULL OR NOT public._is_owner_uid(v_actor) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_party NOT IN ('driver', 'merchant') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_PARTY');
  END IF;
  IF p_holder_id IS NULL OR p_amount IS NULL OR round(p_amount, 2) = 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;
  IF char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED');
  END IF;
  IF char_length(btrim(COALESCE(p_idempotency_key, ''))) < 8 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'KEY_REQUIRED');
  END IF;
  v_amt := round(p_amount, 2);

  -- A retry of the same request returns the first result; a reused key with
  -- different content is refused instead of posting twice.
  SELECT * INTO v_prev FROM public.insurance_adjustments WHERE idem_key = p_idempotency_key;
  IF FOUND THEN
    IF v_prev.party = p_party AND v_prev.holder_id = p_holder_id AND v_prev.amount = v_amt THEN
      RETURN jsonb_build_object('ok', true, 'already', true, 'balance_before', v_prev.balance_before,
        'balance_after', v_prev.balance_after, 'ledger_id', v_prev.ledger_id);
    END IF;
    RETURN jsonb_build_object('ok', false, 'code', 'KEY_REUSED');
  END IF;

  SELECT value INTO v_ceiling FROM public.platform_settings WHERE key = 'insurance_adjust_ceiling';
  IF v_ceiling IS NOT NULL AND abs(v_amt) > v_ceiling THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ABOVE_CEILING', 'ceiling', v_ceiling);
  END IF;

  IF p_party = 'driver' THEN
    IF NOT EXISTS (SELECT 1 FROM public.drivers WHERE id = p_holder_id) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'HOLDER_NOT_FOUND');
    END IF;
    INSERT INTO public.driver_insurance_accounts (driver_id) VALUES (p_holder_id) ON CONFLICT (driver_id) DO NOTHING;
    SELECT * INTO da FROM public.driver_insurance_accounts WHERE driver_id = p_holder_id FOR UPDATE;
    v_before := da.balance; v_reserved := da.reserved; v_after := da.balance + v_amt;
    IF v_after < 0 THEN
      RETURN jsonb_build_object('ok', false, 'code', 'BELOW_ZERO', 'balance', v_before);
    END IF;
    IF v_after < da.reserved THEN
      RETURN jsonb_build_object('ok', false, 'code', 'BELOW_RESERVED', 'balance', v_before, 'reserved', da.reserved);
    END IF;
    UPDATE public.driver_insurance_accounts SET balance = v_after, updated_at = now() WHERE driver_id = p_holder_id;
    INSERT INTO public.driver_insurance_ledger (driver_id, kind, amount, balance_after, reserved_after, reason, actor_id)
    VALUES (p_holder_id, 'adjust', v_amt, v_after, da.reserved, left(btrim(p_reason), 300), v_actor)
    RETURNING id INTO v_ledger;
  ELSE
    IF NOT EXISTS (SELECT 1 FROM public.merchants WHERE id = p_holder_id) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'HOLDER_NOT_FOUND');
    END IF;
    INSERT INTO public.merchant_insurance_accounts (merchant_id) VALUES (p_holder_id) ON CONFLICT (merchant_id) DO NOTHING;
    SELECT balance INTO v_before FROM public.merchant_insurance_accounts WHERE merchant_id = p_holder_id FOR UPDATE;
    v_after := v_before + v_amt;
    IF v_after < 0 THEN
      RETURN jsonb_build_object('ok', false, 'code', 'BELOW_ZERO', 'balance', v_before);
    END IF;
    UPDATE public.merchant_insurance_accounts SET balance = v_after, updated_at = now() WHERE merchant_id = p_holder_id;
    INSERT INTO public.merchant_insurance_ledger (merchant_id, kind, amount, balance_after, reason, actor_id)
    VALUES (p_holder_id, 'adjust', v_amt, v_after, left(btrim(p_reason), 300), v_actor)
    RETURNING id INTO v_ledger;
  END IF;

  INSERT INTO public.insurance_adjustments (idem_key, party, holder_id, amount, balance_before, balance_after,
                                            ledger_id, insurance_on, reason, actor_id)
  VALUES (p_idempotency_key, p_party, p_holder_id, v_amt, v_before, v_after, v_ledger, v_on,
          left(btrim(p_reason), 300), v_actor);

  PERFORM public.write_audit('INSURANCE_ADJUST', p_party || '_insurance_accounts', p_holder_id::text,
    jsonb_build_object('actor', v_actor, 'amount', v_amt, 'balance_before', v_before,
      'balance_after', v_after, 'ledger_id', v_ledger, 'insurance_on', v_on,
      'reason', left(btrim(p_reason), 300)));

  RETURN jsonb_build_object('ok', true, 'balance_before', v_before, 'balance_after', v_after,
    'ledger_id', v_ledger, 'insurance_on', v_on);
END;
$function$;
REVOKE ALL ON FUNCTION public.owner_adjust_insurance_balance(text, uuid, numeric, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.owner_adjust_insurance_balance(text, uuid, numeric, text, text) TO authenticated;
