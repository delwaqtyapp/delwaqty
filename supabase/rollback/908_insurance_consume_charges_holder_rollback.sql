-- Rollback of 908: restore _driver_insurance_consume to the body 907 leaves,
-- put back the two callers' debit-notice recipient, and drop the payer rule.
--
-- That body looks the hold up by (order, caller's captain) again, so a guarantee
-- payout after a reassign charges the captain whose cover was already released
-- and leaves the current captain's hold held. Read this before running it: the
-- rollback re-opens that leak. It restores a body that does not carry the ledger
-- conflict target 907 removed, so it is valid whether or not 907 is still
-- applied.
--
-- Restore, then assert the restore: the postcheck refuses if the body that is
-- left behind still resolves the hold by order, or if a caller still names the
-- payer rule, because either would mean the rollback half-applied. The helper is
-- dropped last, after both callers stop naming it.

CREATE OR REPLACE FUNCTION public._driver_insurance_consume(p_driver uuid, p_order uuid, p_amount numeric)
 RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r public.driver_insurance_reservations%ROWTYPE; a public.driver_insurance_accounts%ROWTYPE;
        v_take numeric; v_free numeric; v_want numeric; v_uid uuid;
        v_holder uuid;   -- 907(e)
BEGIN
  -- 749 (round 26, LESSON-040): the insurance toggle is a kill-switch —
  -- when OFF, no guarantee payout may move frozen insurance money. Guard
  -- here (defense in depth) covers every consume call site, present and
  -- future; the entry RPCs reject explicitly as well (§4v).
  IF NOT public._insurance_enabled() THEN RETURN 0; END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN 0; END IF;
  INSERT INTO public.driver_insurance_accounts (driver_id) VALUES (p_driver) ON CONFLICT (driver_id) DO NOTHING;
  -- 907(e): the hold's captain first, then both accounts in one order by driver id.
  -- The settlement that calls this also releases the hold (749:2299), and after a
  -- reassign the holder is a different captain, so the transaction holds one
  -- account and asks for the other. Two settlements on two reassigned orders, in
  -- opposite roles, took the pair in opposite order and one died with 40P01 in
  -- driver_insurance_accounts. Ordered by driver id, they queue instead.
  SELECT driver_id INTO v_holder FROM public.driver_insurance_reservations WHERE order_id = p_order;
  IF v_holder IS NOT NULL AND v_holder <> p_driver THEN
    INSERT INTO public.driver_insurance_accounts (driver_id) VALUES (v_holder) ON CONFLICT (driver_id) DO NOTHING;
    IF v_holder < p_driver THEN
      PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = v_holder FOR UPDATE;
      PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = p_driver FOR UPDATE;
    ELSE
      PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = p_driver FOR UPDATE;
      PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = v_holder FOR UPDATE;
    END IF;
  ELSE
    PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = p_driver FOR UPDATE;
  END IF;
  SELECT * INTO a FROM public.driver_insurance_accounts WHERE driver_id = p_driver;
  -- The reservation for THIS order is read before the take is computed: the
  -- money it holds is this order's own and may be spent on this order.
  SELECT * INTO r FROM public.driver_insurance_reservations WHERE order_id = p_order AND driver_id = p_driver FOR UPDATE;
  -- FREE COVER, and the reason this guard exists: the balance is not all
  -- spendable. Everything reserved for OTHER open orders is promised to those
  -- orders, and driver_insurance_accounts enforces CHECK (reserved <= balance).
  -- The old body took LEAST(p_amount, a.balance) and updated balance alone in
  -- the no-reservation branch, so a captain holding cover for other orders got
  -- a 23514 out of a live money RPC - a 500 on his screen - and, in the held
  -- branch, could still push reserved above balance. Taking at most the free
  -- cover makes both branches safe by arithmetic, not by luck:
  --   held:  new balance B-t, new reserved R-r, and t <= B-(R-r) so R-r <= B-t
  --   else:  new balance B-t, new reserved R,   and t <= B-R     so R   <= B-t
  v_free := a.balance - GREATEST(a.reserved - CASE WHEN FOUND AND r.status = 'held' THEN r.amount ELSE 0 END, 0);
  v_want := round(p_amount, 2);
  v_take := LEAST(v_want, GREATEST(v_free, 0));
  -- Nothing free is a real state, not an error: the captain's cover is fully
  -- committed to other orders. He is told, in his own language, what was not
  -- covered and who carries it, and the callers' excess arithmetic follows the
  -- returned 0. A refusal he can read, never a constraint violation.
  IF v_take <= 0 THEN
    SELECT d.user_id INTO v_uid FROM public.drivers d WHERE d.id = p_driver;
    IF v_uid IS NOT NULL THEN
      -- Idempotent per order through the table's own once-only mechanism: the
      -- deterministic idempotency_key below plus ON CONFLICT DO NOTHING, so the
      -- DATABASE enforces it and a replayed consume writes one notice whatever
      -- the isolation level. It is a transactional row, so it rolls back with
      -- the money it describes and cannot announce a charge that failed.
      INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push, idempotency_key)
      VALUES (v_uid, 'تأمينك مش مغطي المبلغ',
              'تأمينك محجوز لطلبات تانية، فمقدرش يغطي ' || trim(to_char(v_want, 'FM999990.##')) ||
              ' جنيه على الطلب ' || left(p_order::text, 8) || '. المبلغ ده على التاجر.',
              'insurance_uncovered', jsonb_build_object('order_id', p_order, 'requested', v_want, 'covered', 0),
              'high', true, 'insurance-uncovered-' || p_order::text)
      ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
    END IF;
    RETURN 0;
  END IF;
  IF FOUND AND r.status = 'held' THEN
    UPDATE public.driver_insurance_reservations SET status = 'consumed', consumed_at = now() WHERE order_id = p_order;
    -- LESSON-032: the reservation is DONE at consume time (every consume
    -- call site settles the obligation right after), so free the FULL
    -- reservation. Freeing only v_take strands the remainder forever,
    -- because _driver_insurance_release refuses non-'held' rows.
    UPDATE public.driver_insurance_accounts
       SET balance = balance - v_take, reserved = GREATEST(reserved - r.amount, 0), updated_at = now()
     WHERE driver_id = p_driver;
  ELSE
    UPDATE public.driver_insurance_accounts SET balance = balance - v_take, updated_at = now() WHERE driver_id = p_driver;
  END IF;
  INSERT INTO public.driver_insurance_ledger (driver_id, kind, order_id, amount, balance_after, reserved_after, reason)
  VALUES (p_driver, 'guarantee_payout', p_order, -v_take, a.balance - v_take,
          GREATEST(a.reserved - CASE WHEN FOUND AND r.status = 'held' THEN r.amount ELSE 0 END, 0),
          'guarantee payout to merchant');
  -- Partial cover is as visible to him as none: he is told the part his cover
  -- did not reach, because the merchant will raise it with him.
  IF v_take < v_want THEN
    SELECT d.user_id INTO v_uid FROM public.drivers d WHERE d.id = p_driver;
    IF v_uid IS NOT NULL THEN
      -- Same key as the zero-cover notice: one row per order, enforced by the
      -- unique index, silent on a replay.
      INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push, idempotency_key)
      VALUES (v_uid, 'تأمينك غطى جزء من المبلغ',
              'تأمينك غطى ' || trim(to_char(v_take, 'FM999990.##')) || ' من ' ||
              trim(to_char(v_want, 'FM999990.##')) || ' جنيه على الطلب ' || left(p_order::text, 8) ||
              '. الباقي على التاجر.',
              'insurance_uncovered', jsonb_build_object('order_id', p_order, 'requested', v_want, 'covered', v_take),
              'high', true, 'insurance-uncovered-' || p_order::text)
      ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
    END IF;
  END IF;
  RETURN v_take;
END;
$function$;

REVOKE ALL ON FUNCTION public._driver_insurance_consume(uuid, uuid, numeric) FROM PUBLIC, anon, authenticated;

-- ── the two callers' debit notice goes back to the obligation's captain ────
DO $do$
DECLARE
  v_msr text := CASE WHEN to_regprocedure('public.merchant_stop_remittance(uuid,numeric,text,text,uuid)') IS NOT NULL
                     THEN 'public.merchant_stop_remittance(uuid,numeric,text,text,uuid)'
                     ELSE 'public.merchant_stop_remittance(uuid,numeric,text,text)' END;
  v_def text;
  v_new text := '  SELECT user_id INTO v_d_user FROM public.drivers
   WHERE id = COALESCE((SELECT l.driver_id FROM public.driver_insurance_ledger l
                         WHERE l.order_id = ob.order_id AND l.kind = ''guarantee_payout''
                         ORDER BY l.id DESC LIMIT 1), ob.driver_id);';
  v_old text := '  SELECT user_id INTO v_d_user FROM public.drivers WHERE id = ob.driver_id;';
  v_n int;
BEGIN
  v_def := pg_get_functiondef(v_msr::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, v_new, ''))) / length(v_new);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '908 rollback: the payer block in merchant_stop_remittance appears % times, expected exactly once. Nothing has been changed by this attempt', v_n;
  END IF;
  EXECUTE replace(v_def, v_new, v_old);

  v_def := pg_get_functiondef('public.admin_settle_from_insurance(uuid,text)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, v_new, ''))) / length(v_new);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '908 rollback: the payer block in admin_settle_from_insurance appears % times, expected exactly once. Nothing has been changed by this attempt', v_n;
  END IF;
  EXECUTE replace(v_def, v_new, v_old);
END $do$;

-- ── and the debit notices go back to being unconditional ──────────────────
DO $do$
DECLARE
  v_msr text := CASE WHEN to_regprocedure('public.merchant_stop_remittance(uuid,numeric,text,text,uuid)') IS NOT NULL
                     THEN 'public.merchant_stop_remittance(uuid,numeric,text,text,uuid)'
                     ELSE 'public.merchant_stop_remittance(uuid,numeric,text,text)' END;
  v_fn text;
  v_def text; v_pos int; v_rest text; v_end int; v_out text; v_shift int;
BEGIN
  FOREACH v_fn IN ARRAY ARRAY[v_msr,
                              'public.admin_settle_from_insurance(uuid,text)'] LOOP
    v_def := pg_get_functiondef(v_fn::regprocedure);
    v_pos := position('SELECT v_d_user,' in v_def);
    IF v_pos = 0 THEN
      RAISE EXCEPTION '908 rollback: the debit notice in % no longer starts with SELECT v_d_user, ...', v_fn;
    END IF;
    v_rest := substr(v_def, v_pos);
    v_end := position(', true WHERE v_consumed > 0;' in v_rest);
    IF v_end = 0 THEN
      RAISE EXCEPTION '908 rollback: the guarded debit notice in % was not found', v_fn;
    END IF;
    v_shift := length('VALUES (v_d_user,') - length('SELECT v_d_user,');
    v_out := overlay(v_def placing 'VALUES (v_d_user,' from v_pos for length('SELECT v_d_user,'));
    v_out := overlay(v_out placing ', true);'
                      from v_pos + v_end - 1 + v_shift for length(', true WHERE v_consumed > 0;'));
    EXECUTE v_out;
  END LOOP;
END $do$;

-- Put the settlement's authorization back where it was, and drop the helper,
-- before the payer rule goes: the helper names the rule, and the rule cannot be
-- dropped while a function still calls it.
DO $do$
DECLARE
  v_def text;
  v_old text := 'public._749_obligation_payer_region(p_obligation_id)';
  v_new text := 'public._749_obligation_region(p_obligation_id)';
  v_n int;
BEGIN
  v_def := pg_get_functiondef('public.admin_settle_from_insurance(uuid,text)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
  IF v_n <> 2 THEN
    RAISE EXCEPTION '908 rollback: the payer-region check appears % times in admin_settle_from_insurance, expected 2. Nothing has been changed by this attempt', v_n;
  END IF;
  EXECUTE replace(v_def, v_old, v_new);
END $do$;
DROP FUNCTION IF EXISTS public._749_obligation_payer_region(uuid);

-- last: nothing names the rule any more
DROP FUNCTION IF EXISTS public._driver_insurance_payer(uuid);

DO $do$
DECLARE
  v_msr text := CASE WHEN to_regprocedure('public.merchant_stop_remittance(uuid,numeric,text,text,uuid)') IS NOT NULL
                     THEN 'public.merchant_stop_remittance(uuid,numeric,text,text,uuid)'
                     ELSE 'public.merchant_stop_remittance(uuid,numeric,text,text)' END;
  v_src text;
BEGIN
  v_src := pg_get_functiondef('public._driver_insurance_consume(uuid,uuid,numeric)'::regprocedure);
  IF position('v_holder, ''guarantee_payout''' in v_src) > 0 THEN
    RAISE EXCEPTION '908 rollback postcheck: the body still charges the hold''s captain, so the 908 body was not replaced';
  END IF;
  IF position('order_id = p_order AND driver_id = p_driver' in v_src) = 0 THEN
    RAISE EXCEPTION '908 rollback postcheck: the restored body does not look the hold up by (order, captain), so it is not the 907 body';
  END IF;
  -- and it is the body 907 leaves now, not the one before 907(e): both accounts
  -- taken in one order by driver id
  IF position('v_holder < p_driver' in v_src) = 0 THEN
    RAISE EXCEPTION '908 rollback postcheck: the restored body does not take both accounts in one order, so it is not the 907 body';
  END IF;
  IF position('_driver_insurance_payer' in v_src) > 0 THEN
    RAISE EXCEPTION '908 rollback postcheck: the restored body still names the payer rule';
  END IF;
  IF to_regprocedure('public._driver_insurance_payer(uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '908 rollback postcheck: the payer rule is still installed';
  END IF;
  IF to_regprocedure('public._749_obligation_payer_region(uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '908 rollback postcheck: the payer-region helper is still installed';
  END IF;
  IF position('public._749_obligation_region(p_obligation_id)' in pg_get_functiondef('public.admin_settle_from_insurance(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '908 rollback postcheck: admin_settle_from_insurance does not authorize on the obligation''s region again';
  END IF;
  IF position('l.kind = ''guarantee_payout''' in pg_get_functiondef(v_msr::regprocedure)) > 0
     OR position('l.kind = ''guarantee_payout''' in pg_get_functiondef('public.admin_settle_from_insurance(uuid,text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '908 rollback postcheck: a caller still reads the payout row for its notice, so the debit notice was not put back';
  END IF;
  IF position('WHERE v_consumed > 0' in pg_get_functiondef(v_msr::regprocedure)) > 0
     OR position('WHERE v_consumed > 0' in pg_get_functiondef('public.admin_settle_from_insurance(uuid,text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '908 rollback postcheck: a caller still guards its debit notice, so the notice was not put back';
  END IF;
END $do$;
