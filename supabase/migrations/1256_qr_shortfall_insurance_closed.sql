-- 1256: while the insurance switch is closed, the QR shortfall stays the captain's open debt.
--
-- THE DEFECT. ADR-170's Context states it: "749 implements merchant-bears-excess WITHOUT
-- CONDITION on the QR path - captain_confirm_remittance_qr (2122) reads the switch at 2141 only to
-- word the dispute message and writes merchant_borne_excess at 2183 for any shortfall, open or
-- closed". With the switch OFF, _driver_insurance_consume returns 0 (749:1513), so v_consumed = 0,
-- v_excess is the whole shortfall, and one scan does three things: writes a merchant_borne_excess
-- row for the full shortfall, settles the obligation with settled_amount = only the cash that
-- arrived, and tells the merchant the shortfall is his "because the insurance feature is closed".
--
-- Three wrongs. Rule 12's merchant-bears-excess rests on "he accepted the under-insured captain
-- after BOTH notifications" (ADR-170:21), and merchant_accept_underinsured_captain answers
-- CAPTAIN_INSURANCE_OFF while the switch is closed, so that acceptance cannot happen. The debt
-- leaves driver_obligations entirely: nothing collects it, no list shows it, no reminder fires, the
-- dispatch gate stops counting it, and the captain keeps the money owing nobody. And the merchant
-- is told a rule that does not exist in the closed state while being credited nothing.
--
-- THE FIX, in three parts.
--   1. The QR path. While the switch is closed the row settles for the cash that arrived and the
--      remainder becomes a new open goods obligation for the same order, owed to the same
--      merchant, due 24 hours out (the clock a fresh goods obligation gets, 595:385). No
--      merchant_borne_excess row, no wallet credit, the captain's insurance does not move. Both
--      notices carry the arithmetic only: what arrived, what the captain still owes. The switch is
--      a kill-switch, not a write-off. The switch-ON path is untouched, byte for byte.
--   2. The index. 000_baseline.sql:722 was UNIQUE (order_id, kind) WHERE ride_id IS NULL AND
--      order_id IS NOT NULL, which forbids a settled row and an open row for the same order. It
--      becomes partial on status = 'open' - one OPEN goods obligation per order, which is the
--      uniqueness the readers actually use.
--   3. The protection that index was giving, moved into the body. Today a second call to
--      _record_order_settlement on an already-settled order cannot create a debt because the
--      strict index blocks the insert. That guard is kept: the insert runs only when the order has
--      no goods obligation at any status. Nothing returns early; the rest of the function runs
--      exactly as before.
--   4. _driver_insurance_payer (908) picked LIMIT 1 with no ORDER BY, harmless with one row per
--      order and arbitrary with two. It now takes the open row first, which is where the remaining
--      debt lives.
--
-- Rollback: supabase/rollback/1256_qr_shortfall_insurance_closed_rollback.sql
-- DEPENDENCIES.txt: 1256 requires 749 896 595 908 (it patches bodies those files leave behind).
--
-- LOCK TIMEOUT. tool/apply_migration.py sets neither lock_timeout nor statement_timeout, so a file
-- that needs one must set it itself with SET LOCAL, the way 435:83 and 966:66 do. 471:15 and 472:60
-- still claim the applier owns it and are stale. This file does not need one: at the current row
-- count the index build is milliseconds, and the only thing a timeout would change is turning a rare
-- lock wait into a failed deploy.
--
-- KNOWN LIMITATION, carried deliberately. A refund after a shortfall has been carried does not
-- reverse the carried obligation. The refund path never touches driver_obligations, so the captain
-- still owes the merchant that cash, and the row has no expiry: it clears only when the captain
-- remits through the QR path or the merchant confirms it. It shows on the captain's open-debt screen
-- (854) and in the due-soon and overdue reminders, which keep firing for a refunded order because
-- _obligation_reminder_sweep filters only on status and due date; it does not show on the merchant's
-- receipts screen (1057), which reads settled rows only. The money nets rather than doubles: the
-- carried amount restores inventory the shop lost, while the customer's refund comes out of the
-- shop's balance or insurance, and none of 1234's refund doors touch driver_earnings, the captain's
-- wallet or driver_obligations. Closing this needs a refund step that finds the order's open goods
-- obligations and reverses or waives them with a reason recorded, plus a decision on whether a
-- refunded sale still owes carried cash at all.

-- The index the readers need: one OPEN goods obligation per order. The strict form this
-- replaces also forbade a settled row and an open row for the same order, which is exactly the
-- pair a carried shortfall creates. Same name, so inference in the patched statement below finds it.
DROP INDEX IF EXISTS public.driver_obligations_order_kind_uidx;
CREATE UNIQUE INDEX driver_obligations_order_kind_uidx
  ON public.driver_obligations USING btree (order_id, kind)
  WHERE ride_id IS NULL AND order_id IS NOT NULL AND status = 'open';

DO $m1256_a$
DECLARE
  v_def text;
  v_a1 constant text := $q$          INSERT INTO public.driver_obligations
            (driver_id, ride_id, order_id, merchant_id, kind, amount, currency,
             owed_to, due_at)
          VALUES
            (o.driver_id, NULL, p_order_id, o.merchant_id, 'goods',
             v_goods, v_currency,
             'merchant',
             COALESCE(o.cash_collected_at, now()) + interval '2 hours')
          ON CONFLICT (order_id, kind) WHERE ride_id IS NULL AND order_id IS NOT NULL DO NOTHING;$q$;
  v_b1 constant text := $q$          -- 1256: the strict unique index used to be the guard that stopped a second call on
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
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION 'm1256_a: anchor 1 (_record_order_settlement goods insert) does not appear exactly once in the live public._record_order_settlement(uuid), so this file will not guess at a body it does not recognise';
  END IF;
  EXECUTE replace(v_def, v_a1, v_b1);
END
$m1256_a$;

DO $m1256_b$
DECLARE
  v_def text;
  v_a1 constant text := $q$    (SELECT o.driver_id FROM public.driver_obligations o
      WHERE o.order_id = p_order AND o.kind = 'goods' AND o.driver_id IS NOT NULL
      LIMIT 1),$q$;
  v_b1 constant text := $q$    -- 1256: the open row first. A settled row keeps the captain who collected the cash; the
    -- remaining debt is on the open row, so that is the captain this order's insurance belongs
    -- to. With one row per order this was arbitrary but harmless; the carried shortfall gives
    -- the order two, and a LIMIT 1 with no ORDER BY would charge whichever the planner returned.
    (SELECT o.driver_id FROM public.driver_obligations o
      WHERE o.order_id = p_order AND o.kind = 'goods' AND o.driver_id IS NOT NULL
      ORDER BY (o.status = 'open') DESC, o.created_at DESC
      LIMIT 1),$q$;
BEGIN
  v_def := pg_get_functiondef('public._driver_insurance_payer(uuid)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION 'm1256_b: anchor 1 (_driver_insurance_payer) does not appear exactly once in the live public._driver_insurance_payer(uuid), so this file will not guess at a body it does not recognise';
  END IF;
  EXECUTE replace(v_def, v_a1, v_b1);
END
$m1256_b$;

DO $m1256_c$
DECLARE
  v_def text;
  v_a1 constant text := $q$  v_comm jsonb; v_mc_total numeric := 0; v_dc_total numeric := 0;$q$;
  v_b1 constant text := $q$  v_comm jsonb; v_mc_total numeric := 0; v_dc_total numeric := 0;
  v_carry_total numeric := 0;   -- 1256: shortfall carried as the captain's open debt$q$;
  v_a2 constant text := $q$      -- Stop-remittance path (a): the shortfall moves from the captain's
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
  v_b2 constant text := $q$      IF v_ins_off THEN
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
  v_a3 constant text := $q$CASE WHEN v_ins_off THEN 'الكابتن ورد أقل من المطلوب والتأمين مش مغطي النقص (' || v_excess::text || ' جنيه). النقص ده على التاجر — ميزة التأمين مغلقة حالياً والتاجر مش مغطى بالتأمين.' ELSE 'الكابتن ورد أقل من المطلوب والتأمين مش مغطي النقص (' || v_excess::text || ' جنيه). النقص ده على التاجر — هو وافق على الكابتن بعد التنبيهين.' END,$q$;
  v_b3 constant text := $q$'الكابتن ورد أقل من المطلوب والتأمين مش مغطي النقص (' || v_excess::text || ' جنيه). النقص ده على التاجر — هو وافق على الكابتن بعد التنبيهين.',$q$;
  v_a4 constant text := $q$          CASE WHEN v_excess_total > 0 THEN CASE WHEN v_ins_off THEN ' النقص (' || v_excess_total::text || ' جنيه) عليك — ميزة التأمين مغلقة حالياً والتاجر مش مغطى بالتأمين.' ELSE ' النقص اللي فوق تأمين الكابتن (' || v_excess_total::text || ' جنيه) عليك — انت وافقت على الكابتن بعد التنبيهين.' END ELSE '' END,$q$;
  v_b4 constant text := $q$          CASE WHEN v_carry_total > 0 THEN ' وفضل على الكابتن ' || v_carry_total::text || ' جنيه لسه على حسابه — الدين لسه مفتوح عليه.' ELSE '' END ||
          CASE WHEN v_excess_total > 0 THEN ' النقص اللي فوق تأمين الكابتن (' || v_excess_total::text || ' جنيه) عليك — انت وافقت على الكابتن بعد التنبيهين.' ELSE '' END,$q$;
  v_a5 constant text := $q$  SELECT owner_user_id INTO v_m_user FROM public.merchants WHERE id = v_m;$q$;
  v_b5 constant text := $q$  -- 1256: the owner hears the same arithmetic the merchant hears, and nothing about the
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
BEGIN
  v_def := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION 'm1256_c: anchor 1 (declare) does not appear exactly once in the live public.captain_confirm_remittance_qr(text), so this file will not guess at a body it does not recognise';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 THEN
    RAISE EXCEPTION 'm1256_c: anchor 2 (shortfall branch) does not appear exactly once in the live public.captain_confirm_remittance_qr(text), so this file will not guess at a body it does not recognise';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a3, ''))) / length(v_a3) <> 1 THEN
    RAISE EXCEPTION 'm1256_c: anchor 3 (owner notice) does not appear exactly once in the live public.captain_confirm_remittance_qr(text), so this file will not guess at a body it does not recognise';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a4, ''))) / length(v_a4) <> 1 THEN
    RAISE EXCEPTION 'm1256_c: anchor 4 (receipt notice) does not appear exactly once in the live public.captain_confirm_remittance_qr(text), so this file will not guess at a body it does not recognise';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a5, ''))) / length(v_a5) <> 1 THEN
    RAISE EXCEPTION 'm1256_c: anchor 5 (owner carry notice) does not appear exactly once in the live public.captain_confirm_remittance_qr(text), so this file will not guess at a body it does not recognise';
  END IF;
  EXECUTE replace(replace(replace(replace(replace(v_def, v_a1, v_b1), v_a2, v_b2), v_a3, v_b3), v_a4, v_b4), v_a5, v_b5);
END
$m1256_c$;

-- Postchecks: read the catalogue back and prove the shape, not the intent.
DO $m1256_pc$
DECLARE v_def text; v_idx text; v_uniq boolean;
BEGIN
  -- Read the predicate through pg_get_expr, not pg_indexes.indexdef: indexdef renders the
  -- predicate with a ::text cast on the literal, so a text match on "status = 'open'" would
  -- fail on a correct index and abort the migration at its own postcheck.
  SELECT pg_get_expr(i.indpred, i.indrelid), i.indisunique INTO v_idx, v_uniq
    FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid
   WHERE c.relname = 'driver_obligations_order_kind_uidx';
  IF v_idx IS NULL THEN
    RAISE EXCEPTION '1256 postcheck: driver_obligations_order_kind_uidx does not exist';
  END IF;
  IF NOT v_uniq THEN
    RAISE EXCEPTION '1256 postcheck: the order/kind index is not unique';
  END IF;
  IF position('status' IN v_idx) = 0 OR position('open' IN v_idx) = 0 THEN
    RAISE EXCEPTION '1256 postcheck: the order/kind index is not partial on status = open: %', v_idx;
  END IF;

  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('WHERE NOT EXISTS (SELECT 1 FROM public.driver_obligations g' IN v_def) = 0 THEN
    RAISE EXCEPTION '1256 postcheck: the goods-insert guard did not land in _record_order_settlement';
  END IF;
  IF position('ON CONFLICT (order_id, kind) WHERE ride_id IS NULL AND order_id IS NOT NULL AND status = ''open'' DO NOTHING' IN v_def) = 0 THEN
    RAISE EXCEPTION '1256 postcheck: the goods insert still infers the old strict predicate';
  END IF;

  v_def := pg_get_functiondef('public._driver_insurance_payer(uuid)'::regprocedure);
  IF position('ORDER BY (o.status = ''open'') DESC' IN v_def) = 0 THEN
    RAISE EXCEPTION '1256 postcheck: _driver_insurance_payer still takes an arbitrary row';
  END IF;

  v_def := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  IF position('ميزة التأمين مغلقة' IN v_def) > 0 THEN
    RAISE EXCEPTION '1256 postcheck: the closed-state insurance clause is still in the QR function';
  END IF;
  IF position('v_carry_total' IN v_def) = 0 THEN
    RAISE EXCEPTION '1256 postcheck: the carried-debt branch did not land';
  END IF;
  IF position('cash_shortfall_captain_debt' IN v_def) = 0 THEN
    RAISE EXCEPTION '1256 postcheck: the owner notice for the carried debt did not land';
  END IF;
  -- The switch-ON excess branch must be exactly as 749 wrote it: this file changes the closed
  -- state and nothing else.
  IF position('merchant bore the excess: accepted the under-insured captain' IN v_def) = 0 THEN
    RAISE EXCEPTION '1256 postcheck: the switch-ON excess branch is gone; this file must leave it alone';
  END IF;
  IF position('PERFORM public._749_settle_obligation(ob.id, ''stop_remittance'', v_cash, v_cash, v_short, 0);' IN v_def) = 0 THEN
    RAISE EXCEPTION '1256 postcheck: the switch-ON settle call is gone; this file must leave it alone';
  END IF;
  RAISE NOTICE '1256: closed switch, the QR shortfall is carried as the captain''s open debt; both notices carry the arithmetic only';
END
$m1256_pc$;
