-- Rollback for 1256: restore captain_confirm_remittance_qr, _record_order_settlement and
-- _driver_insurance_payer to the bodies 749/896, 595 and 908 left behind, then put the strict
-- order/kind unique index back. The index cannot come back while a carried shortfall exists: a
-- settled row and an open row for the same order would violate it, and that is the point of the
-- change, so the rollback names the offending orders instead of failing on a bare unique violation.

DO $r1256_a$
DECLARE
  v_def text;
  v_a1 constant text := $q$          -- 1256: the strict unique index used to be the guard that stopped a second call on
          -- an already-settled order from creating a fresh debt. The index now carries
          -- status = 'open' so a settled row and a carried shortfall can coexist, so the guard
          -- moves here: no goods obligation for this order at any status, no insert. The rest
          -- of the function runs exactly as before - this skips the insert, not the function.
          -- The tuple stays 749's: owed_to is the literal 'merchant' and the clock is the
          -- collection stamp, not the settings-driven due window.
          INSERT INTO public.driver_obligations
            (driver_id, ride_id, order_id, merchant_id, kind, amount, currency,
             owed_to, due_at)
          SELECT o.driver_id, NULL::uuid, p_order_id, o.merchant_id, 'goods',
             v_goods, v_currency,
             'merchant',
             COALESCE(o.cash_collected_at, now()) + interval '2 hours'
           WHERE NOT EXISTS (SELECT 1 FROM public.driver_obligations g
                              WHERE g.order_id = p_order_id AND g.kind = 'goods'
                                AND g.ride_id IS NULL)
          ON CONFLICT (order_id, kind) WHERE ride_id IS NULL AND order_id IS NOT NULL AND status = 'open' DO NOTHING;$q$;
  v_b1 constant text := $q$          INSERT INTO public.driver_obligations
            (driver_id, ride_id, order_id, merchant_id, kind, amount, currency,
             owed_to, due_at)
          VALUES
            (o.driver_id, NULL, p_order_id, o.merchant_id, 'goods',
             v_goods, v_currency,
             'merchant',
             COALESCE(o.cash_collected_at, now()) + interval '2 hours')
          ON CONFLICT (order_id, kind) WHERE ride_id IS NULL AND order_id IS NOT NULL DO NOTHING;$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION 'r1256_a: anchor 1 (_record_order_settlement goods insert) does not appear exactly once in the live public._record_order_settlement(uuid), so this file will not guess at a body it does not recognise';
  END IF;
  EXECUTE replace(v_def, v_a1, v_b1);
END
$r1256_a$;

DO $r1256_b$
DECLARE
  v_def text;
  v_a1 constant text := $q$    -- 1256: the open row first. A settled row keeps the captain who collected the cash; the
    -- remaining debt is on the open row, so that is the captain this order's insurance belongs
    -- to. With one row per order this was arbitrary but harmless; the carried shortfall gives
    -- the order two, and a LIMIT 1 with no ORDER BY would charge whichever the planner returned.
    (SELECT o.driver_id FROM public.driver_obligations o
      WHERE o.order_id = p_order AND o.kind = 'goods' AND o.driver_id IS NOT NULL
      ORDER BY (o.status = 'open') DESC, o.created_at DESC
      LIMIT 1),$q$;
  v_b1 constant text := $q$    (SELECT o.driver_id FROM public.driver_obligations o
      WHERE o.order_id = p_order AND o.kind = 'goods' AND o.driver_id IS NOT NULL
      LIMIT 1),$q$;
BEGIN
  v_def := pg_get_functiondef('public._driver_insurance_payer(uuid)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION 'r1256_b: anchor 1 (_driver_insurance_payer) does not appear exactly once in the live public._driver_insurance_payer(uuid), so this file will not guess at a body it does not recognise';
  END IF;
  EXECUTE replace(v_def, v_a1, v_b1);
END
$r1256_b$;

DO $r1256_c$
DECLARE
  v_def text;
  v_a1 constant text := $q$  v_comm jsonb; v_mc_total numeric := 0; v_dc_total numeric := 0;
  v_carry_total numeric := 0;   -- 1256: shortfall carried as the captain's open debt$q$;
  v_b1 constant text := $q$  v_comm jsonb; v_mc_total numeric := 0; v_dc_total numeric := 0;$q$;
  v_a2 constant text := $q$      IF v_ins_off THEN
        -- 1256: the switch is a kill-switch, not a write-off. No insurance money moves
        -- (it cannot: _driver_insurance_consume answers 0 while the switch is off), so
        -- there is no excess for anyone to bear, and the shortfall does not leave the
        -- captain's ledger. The row is settled for the cash that arrived; the remainder
        -- is carried as a new open goods obligation for the same order, owed to the same
        -- merchant, with its own 24-hour clock (the original due_at is already past, and
        -- copying it would fire the 72-hour admin escalation the same minute the debt is
        -- born). merchant_stop_remittance (cash mode), merchant_confirm_obligation_paid
        -- and captain_confirm_delivery_code all collect it from here.
        PERFORM public._749_settle_obligation(ob.id, 'stop_remittance', v_cash, v_cash, 0, 0);
        IF ob.order_id IS NOT NULL THEN
          INSERT INTO public.driver_obligations (driver_id, order_id, merchant_id, kind, amount, owed_to, due_at)
          SELECT v_d, ob.order_id, v_m, 'goods', v_short, 'merchant', now() + interval '24 hours'
           WHERE NOT EXISTS (SELECT 1 FROM public.driver_obligations d
                              WHERE d.order_id = ob.order_id AND d.kind = 'goods' AND d.status = 'open')
          ON CONFLICT DO NOTHING;
        END IF;
        v_carry_total := v_carry_total + v_short;
      ELSE
      -- Stop-remittance path (a): the shortfall moves from the captain's
      -- insurance directly to the merchant's wallet, CAPPED at the captain's
      -- available insurance (RESOLVED 01:21 EET — the excess is the
      -- merchant's loss; the platform bears nothing; admin notified of the
      -- dispute, but the merchant is NOT credited the excess).
      v_consumed := public._driver_insurance_consume(v_d, ob.order_id, v_short);
      v_excess := v_short - v_consumed;
      v_consumed_total := v_consumed_total + v_consumed;
      v_short_total := v_short_total + v_short;
      v_excess_total := v_excess_total + v_excess;
      PERFORM public._merchant_cash_credit(v_m, v_consumed, ob.order_id, 'stop_remittance_shortfall',
        'stop remittance shortfall — QR scan', NULL);
      IF v_excess > 0 THEN
        INSERT INTO public.merchant_cash_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
        SELECT v_m, 'merchant_borne_excess', ob.order_id, v_excess,
               COALESCE((SELECT balance FROM public.merchant_cash_balances WHERE merchant_id = v_m), 0),
               'merchant bore the excess: accepted the under-insured captain for this batch', NULL
         WHERE NOT EXISTS (SELECT 1 FROM public.merchant_cash_ledger
                            WHERE order_id = ob.order_id AND kind = 'merchant_borne_excess');
        INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
        SELECT u.id, 'نقص تأمين — حالة نزاع', CASE WHEN v_ins_off THEN 'الكابتن ورد أقل من المطلوب والتأمين مش مغطي النقص (' || v_excess::text || ' جنيه). النقص ده على التاجر — ميزة التأمين مغلقة حالياً والتاجر مش مغطى بالتأمين.' ELSE 'الكابتن ورد أقل من المطلوب والتأمين مش مغطي النقص (' || v_excess::text || ' جنيه). النقص ده على التاجر — هو وافق على الكابتن بعد التنبيهين.' END,
               'insurance_shortfall_dispute', jsonb_build_object('driver_id', v_d, 'merchant_id', v_m, 'order_id', ob.order_id, 'excess', v_excess), 'high', true
          FROM public.users u WHERE u.role = 'owner';
      END IF;
      PERFORM public._749_settle_obligation(ob.id, 'stop_remittance', v_cash, v_cash, v_short, 0);
      END IF;$q$;
  v_b2 constant text := $q$      -- Stop-remittance path (a): the shortfall moves from the captain's
      -- insurance directly to the merchant's wallet, CAPPED at the captain's
      -- available insurance (RESOLVED 01:21 EET — the excess is the
      -- merchant's loss; the platform bears nothing; admin notified of the
      -- dispute, but the merchant is NOT credited the excess).
      v_consumed := public._driver_insurance_consume(v_d, ob.order_id, v_short);
      v_excess := v_short - v_consumed;
      v_consumed_total := v_consumed_total + v_consumed;
      v_short_total := v_short_total + v_short;
      v_excess_total := v_excess_total + v_excess;
      PERFORM public._merchant_cash_credit(v_m, v_consumed, ob.order_id, 'stop_remittance_shortfall',
        'stop remittance shortfall — QR scan', NULL);
      IF v_excess > 0 THEN
        INSERT INTO public.merchant_cash_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
        SELECT v_m, 'merchant_borne_excess', ob.order_id, v_excess,
               COALESCE((SELECT balance FROM public.merchant_cash_balances WHERE merchant_id = v_m), 0),
               'merchant bore the excess: accepted the under-insured captain for this batch', NULL
         WHERE NOT EXISTS (SELECT 1 FROM public.merchant_cash_ledger
                            WHERE order_id = ob.order_id AND kind = 'merchant_borne_excess');
        INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
        SELECT u.id, 'نقص تأمين — حالة نزاع', CASE WHEN v_ins_off THEN 'الكابتن ورد أقل من المطلوب والتأمين مش مغطي النقص (' || v_excess::text || ' جنيه). النقص ده على التاجر — ميزة التأمين مغلقة حالياً والتاجر مش مغطى بالتأمين.' ELSE 'الكابتن ورد أقل من المطلوب والتأمين مش مغطي النقص (' || v_excess::text || ' جنيه). النقص ده على التاجر — هو وافق على الكابتن بعد التنبيهين.' END,
               'insurance_shortfall_dispute', jsonb_build_object('driver_id', v_d, 'merchant_id', v_m, 'order_id', ob.order_id, 'excess', v_excess), 'high', true
          FROM public.users u WHERE u.role = 'owner';
      END IF;
      PERFORM public._749_settle_obligation(ob.id, 'stop_remittance', v_cash, v_cash, v_short, 0);$q$;
  v_a3 constant text := $q$'الكابتن ورد أقل من المطلوب والتأمين مش مغطي النقص (' || v_excess::text || ' جنيه). النقص ده على التاجر — هو وافق على الكابتن بعد التنبيهين.',$q$;
  v_b3 constant text := $q$CASE WHEN v_ins_off THEN 'الكابتن ورد أقل من المطلوب والتأمين مش مغطي النقص (' || v_excess::text || ' جنيه). النقص ده على التاجر — ميزة التأمين مغلقة حالياً والتاجر مش مغطى بالتأمين.' ELSE 'الكابتن ورد أقل من المطلوب والتأمين مش مغطي النقص (' || v_excess::text || ' جنيه). النقص ده على التاجر — هو وافق على الكابتن بعد التنبيهين.' END,$q$;
  v_a4 constant text := $q$          CASE WHEN v_carry_total > 0 THEN ' وفضل على الكابتن ' || v_carry_total::text || ' جنيه لسه على حسابه — الدين لسه مفتوح عليه.' ELSE '' END ||
          CASE WHEN v_excess_total > 0 THEN ' النقص اللي فوق تأمين الكابتن (' || v_excess_total::text || ' جنيه) عليك — انت وافقت على الكابتن بعد التنبيهين.' ELSE '' END,$q$;
  v_b4 constant text := $q$          CASE WHEN v_excess_total > 0 THEN CASE WHEN v_ins_off THEN ' النقص (' || v_excess_total::text || ' جنيه) عليك — ميزة التأمين مغلقة حالياً والتاجر مش مغطى بالتأمين.' ELSE ' النقص اللي فوق تأمين الكابتن (' || v_excess_total::text || ' جنيه) عليك — انت وافقت على الكابتن بعد التنبيهين.' END ELSE '' END,$q$;
  v_a5 constant text := $q$  -- 1256: the owner hears the same arithmetic the merchant hears, and nothing about the
  -- switch. The debt is not written off and not transferred; it is open on the captain.
  IF v_carry_total > 0 THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    SELECT u.id, 'نقص كاش — الدين لسه على الكابتن',
           'التاجر استلم ' || tok.amount::text || ' جنيه من أصل ' || v_settled::text ||
             ' جنيه. فضل ' || v_carry_total::text || ' جنيه على الكابتن — الدين لسه مفتوح على حسابه.',
           'cash_shortfall_captain_debt',
           jsonb_build_object('driver_id', v_d, 'merchant_id', v_m, 'carried', v_carry_total), 'high', true
      FROM public.users u WHERE u.role = 'owner';
  END IF;
  SELECT owner_user_id INTO v_m_user FROM public.merchants WHERE id = v_m;$q$;
  v_b5 constant text := $q$  SELECT owner_user_id INTO v_m_user FROM public.merchants WHERE id = v_m;$q$;
BEGIN
  v_def := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION 'r1256_c: anchor 1 (declare) does not appear exactly once in the live public.captain_confirm_remittance_qr(text), so this file will not guess at a body it does not recognise';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 THEN
    RAISE EXCEPTION 'r1256_c: anchor 2 (shortfall branch) does not appear exactly once in the live public.captain_confirm_remittance_qr(text), so this file will not guess at a body it does not recognise';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a3, ''))) / length(v_a3) <> 1 THEN
    RAISE EXCEPTION 'r1256_c: anchor 3 (owner notice) does not appear exactly once in the live public.captain_confirm_remittance_qr(text), so this file will not guess at a body it does not recognise';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a4, ''))) / length(v_a4) <> 1 THEN
    RAISE EXCEPTION 'r1256_c: anchor 4 (receipt notice) does not appear exactly once in the live public.captain_confirm_remittance_qr(text), so this file will not guess at a body it does not recognise';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a5, ''))) / length(v_a5) <> 1 THEN
    RAISE EXCEPTION 'r1256_c: anchor 5 (owner carry notice) does not appear exactly once in the live public.captain_confirm_remittance_qr(text), so this file will not guess at a body it does not recognise';
  END IF;
  EXECUTE replace(replace(replace(replace(replace(v_def, v_a1, v_b1), v_a2, v_b2), v_a3, v_b3), v_a4, v_b4), v_a5, v_b5);
END
$r1256_c$;

DO $r1256_pc$
DECLARE v_bad text; v_def text;
BEGIN
  SELECT string_agg(DISTINCT t.order_id::text, ', ') INTO v_bad FROM (
    SELECT order_id FROM public.driver_obligations
     WHERE ride_id IS NULL AND order_id IS NOT NULL
     GROUP BY order_id, kind
    HAVING count(*) > 1) t;
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '1256 rollback: orders % carry more than one goods obligation (a settled row plus a carried shortfall). Settle or delete the carried rows before restoring the strict index', v_bad;
  END IF;
  DROP INDEX IF EXISTS public.driver_obligations_order_kind_uidx;
  CREATE UNIQUE INDEX driver_obligations_order_kind_uidx
    ON public.driver_obligations USING btree (order_id, kind)
    WHERE ride_id IS NULL AND order_id IS NOT NULL;

  v_def := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  IF position('v_carry_total' IN v_def) > 0 OR position('cash_shortfall_captain_debt' IN v_def) > 0 THEN
    RAISE EXCEPTION '1256 rollback postcheck: the carried-debt shape is still in the QR function';
  END IF;
  IF position('ميزة التأمين مغلقة' IN v_def) = 0 THEN
    RAISE EXCEPTION '1256 rollback postcheck: the closed-state clause was not restored';
  END IF;
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('WHERE NOT EXISTS (SELECT 1 FROM public.driver_obligations g' IN v_def) > 0 THEN
    RAISE EXCEPTION '1256 rollback postcheck: the goods-insert guard is still in _record_order_settlement';
  END IF;
  RAISE NOTICE '1256 rollback: three function bodies and the strict order/kind index restored';
END
$r1256_pc$;
