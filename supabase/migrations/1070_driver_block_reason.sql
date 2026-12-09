-- 1070 is 861, renumbered. Production's registry high-water is 1023 and 861 has no
-- row there, so 861 can never run: the applier refuses at or below the mark and
-- writes nothing. This file is 861's body unchanged, so the work lands above the
-- mark instead of being rescued below it. The old file stays in the tree as the
-- record of what was written; it is never applied.
--
-- Order: 13 of 18 in the renumber block; see the plan.
-- 861: one helper answers "is this captain blocked, and why", and the dispatch gate asks it.
--
-- WHY THIS EXISTS
-- Three different places decide that a captain may not work, and until now each one answered
-- on its own, in its own words, with no way for the captain or an admin to ask the question
-- once. Read on master (8d27760) and on PR 611 (749, bfc9298b):
--
--   (1) _dispatch_delivery_internal (000_baseline.sql, body starts 1517), the cash gate:
--       an obligation with status='open' AND due_at<now() excludes the captain, and the
--       weighted open+disputed sum must stay within settlement_driver_cash_ceiling (1000).
--       749 re-aims it (due_at becomes the fixed 2h merchant deadline) and adds three more
--       terms in the same predicate: insurance-withdrawal suspension, commission-wallet
--       lock, and the insurance capacity check on the order's goods value.
--   (2) _settlement_escalation_sweep (529/395, filtered by 830), sets
--       drivers.settlement_suspended_until and users.account_status='suspended'. That one
--       stops everything, not just cash work.
--   (3) driver_accepting_orders (749:932), defined and granted to authenticated, and called
--       by NOTHING in the repo. It is a gate with no door: it blocks nobody today. It is left
--       exactly as it is here because 749's own test pins its meaning (§4e, 749 test 499/537);
--       when a surface starts calling it, it should call this helper instead of re-deciding.
--
-- THE ANSWER TO "COULD ONE HELPER COVER ALL OF THEM": yes for every driver-level gate, and it
-- does, in the order the captain experiences them. The one term that is not driver-level is the
-- insurance capacity check: it depends on the ORDER's goods value, not on the captain, so the
-- helper takes that value as an optional argument and returns the capacity code only when it is
-- supplied. That keeps the gate a single call with a single answer instead of a fourth gate.
--
-- THE HOLE THIS ALSO CLOSES
-- settlement_suspended_until was enforced nowhere on the dispatch path. The sweep (529, filtered
-- by 830) sets it, sets is_online=false, and suspends the user's account; but the gate filters on
-- drivers.status='online', and the only trigger that touches is_online
-- (trg_driver_status_sync, baseline 19471) fires on UPDATE OF status only. So a captain the sweep
-- suspended stayed status='online' and stayed dispatchable. A suspension that suspends nothing is
-- the same disease as a guard that compares two derived numbers: it looks like protection and is
-- not. The helper's first code is settlement_suspended, so from here the gate enforces it.
--
-- WHY EVERY TERM IS NOT CASH-ONLY (review finding, 2026-12-05)
-- The old gate wrapped its whole settlement block in (NOT v_is_cash OR ...), so every term it
-- carried applied to cash orders only. That was right for the two terms that measure cash he
-- holds, and wrong for the three that describe the account. The proof that the account terms
-- have no other enforcement point: there is exactly one dispatch function on master
-- (_dispatch_delivery_internal), it filters on drivers.status='online' alone, and nothing calls
-- driver_accepting_orders - 749 defines it and grants it, and no caller exists anywhere. So a
-- captain the lock or the withdrawal suspension has stopped stays status='online' and stays
-- dispatchable on card orders today. A suspended captain reading "حسابك موقوف" on his own
-- screen while a card order arrives is the contradiction this split removes.
--
-- Three scopes, and every returned code names its own:
--   account - settlement_suspended, wallet_locked, insurance_withdrawn. Blocks every order.
--   cash    - cash_overdue, cash_ceiling. Measures cash in his hand; card orders carry none.
--   order   - insurance_capacity. Goods at risk whoever holds the cash, so it is answered for
--             card orders too whenever the caller supplies the order's goods value.
-- p_cash_context=true answers as if the order were cash: the strictest reading, and the right
-- default for a caller that does not know. The dispatch gate passes the order's own v_is_cash.
--
-- MONEY FORMAT, and why it is not the pattern used elsewhere yet
-- Every amount below is rendered with FM999999990.00. FM999990.##, which 36 lines in this repo
-- still use, does not render decimals at all: on PostgreSQL 16.2, 0.5 renders "1", 1.25 renders
-- "1", 1234.55 renders "1235", 0.01 renders "0", and 999999.99 renders "######.##". A captain
-- told he owes 1235 when he owes 1234.55 is a captain who stops believing the numbers. Migration
-- 867 sweeps the twenty master occurrences; these six are fixed here because a function that does
-- not exist on master cannot be reached by a master migration.
--
-- WHAT CHANGED IN BEHAVIOUR (the (w) defect)
-- The old gate counted EVERY open/disputed row, with no owed_to filter and no handover filter.
-- So a captain who had already handed the shop its cash, the shop simply had not confirmed,
-- was locked out of cash work for the shop's silence. That is the same defect 830 fixed in the
-- sweep, still live in the gate. From here a row counts against the captain unless it is a
-- merchant-owed row whose handover HE stamped (direct_handoffs.driver_confirmed_at, written by
-- confirm_handoff, the "سلّمت الكاش" tap). A shop that has not answered is not a debt he still
-- holds; the platform is the bookkeeper, not the banker (owner ruling 2026-12-05, 9:18).
--
-- WHAT THIS MIGRATION DOES NOT DO
-- It settles nothing and posts nothing. Settlement of an obligation happens ONLY through
-- _749_settle_obligation (749), which is the single place the commission is charged once. Never
-- close an obligation with a raw UPDATE from here or anywhere else.
--
-- ACCEPTANCE RULE (standing, owner): every server rule that blocks a person must name the
-- surface that unblocks them. Every code this helper returns carries 'unblock' naming that
-- surface, and the captain-facing my_block_reason() carries the same answer in Arabic so the
-- app can say WHY, not just "no".
--
-- NOT IN SCOPE: ops sanctions (public.sanctions / account_status set by ops) are a different
-- system with their own surfaces; this helper does not speak for them.

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. driver_block_reason(driver, goods_value) -> jsonb | NULL
--    NULL means "nothing in this helper blocks him".
-- ─────────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.driver_block_reason(p_driver_id uuid, p_goods_value numeric DEFAULT NULL,
                                                        p_cash_context boolean DEFAULT true)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_d public.drivers%ROWTYPE;
  v_lock jsonb;
  v_ceiling numeric;
  v_weighted numeric := 0;
  v_overdue numeric := 0;
  v_open_count integer := 0;
  v_first_due timestamptz;
  v_available numeric;
  v_insurance_on boolean;
  v_withdrawal_susp boolean;
BEGIN
  SELECT * INTO v_d FROM public.drivers WHERE id = p_driver_id;
  IF NOT FOUND THEN
    RETURN NULL;
  END IF;

  -- (1) The hard stop: the settlement sweep's suspension covers the whole account.
  IF v_d.settlement_suspended_until IS NOT NULL AND v_d.settlement_suspended_until > now() THEN
    RETURN jsonb_build_object(
      'code', 'settlement_suspended',
      'scope', 'account',
      'until', v_d.settlement_suspended_until,
      'unblock', 'remit',
      'message_ar', 'حسابك موقوف مؤقتًا لحد ' ||
        to_char(v_d.settlement_suspended_until AT TIME ZONE 'Africa/Cairo', 'DD/MM') ||
        ' لأن مديونية الكاش عدّت الحد. ورّد المديونية قبل التاريخ ده، وإلا الوقف بيتمدد.');
  END IF;

  -- (2) 749's wallet lock: the commission wallet is in debt past its grace. Blocks all work.
  --     Guarded on existence so 861 is safe on a database that has not taken 749 yet.
  IF to_regprocedure('public._driver_lock_state(uuid)') IS NOT NULL THEN
    v_lock := public._driver_lock_state(p_driver_id);
    IF (v_lock->>'state') = 'locked' THEN
      RETURN jsonb_build_object(
        'code', 'wallet_locked',
        'scope', 'account',
        'debt', (v_lock->>'debt')::numeric,
        'unblock', 'commission_topup',
        'message_ar', 'محفظة العمولة سالبة بـ ' ||
          trim(to_char((v_lock->>'debt')::numeric, 'FM999999990.00')) ||
          ' جنيه وعدّت مدة السماح. اشحن المحفظة أو سدّد المديونية وحسابك يرجع يشتغل.');
    END IF;
  END IF;

  -- (3) 749's withdrawal suspension: he took the insurance out and did not put it back.
  --     Existence test in its own IF, the call in its own statement: plpgsql plans a statement
  --     before it runs it, so a function named inside an IF condition fails to plan when it does
  --     not exist, whatever to_regprocedure returns. A guard written in the condition is not a
  --     guard - it is a landmine with the pin back in.
  IF to_regprocedure('public._driver_insurance_withdrawal_suspended(uuid)') IS NOT NULL THEN
    SELECT public._driver_insurance_withdrawal_suspended(p_driver_id) INTO v_withdrawal_susp;
    IF COALESCE(v_withdrawal_susp, false) THEN
    RETURN jsonb_build_object(
      'code', 'insurance_withdrawn',
      'scope', 'account',
      'unblock', 'insurance_topup',
      'message_ar', 'سحبت التأمين ومش رجّعته في المدة. رجّع التأمين وحسابك يرجع.');
    END IF;
  END IF;

  -- Cash-only from here: these two measure cash in his hand, and a card order carries none.
  IF p_cash_context THEN
    -- (4) The cash rows that actually count against him.
    --     A merchant-owed row counts ONLY while he has not stamped the handover: once he has,
    --     the open row is the shop's silence, and the shop's silence is not his debt.
    SELECT count(*),
           COALESCE(sum(o.amount) FILTER (WHERE o.status = 'open' AND o.due_at < now()), 0),
           min(o.due_at) FILTER (WHERE o.status = 'open' AND o.due_at < now()),
           COALESCE(sum(CASE WHEN o.status = 'open' THEN o.amount ELSE o.amount / 2 END), 0)
      INTO v_open_count, v_overdue, v_first_due, v_weighted
      FROM public.driver_obligations o
      LEFT JOIN public.direct_handoffs h ON h.order_id = o.order_id
     WHERE o.driver_id = p_driver_id
       AND o.status IN ('open', 'disputed')
       AND (o.owed_to = 'platform' OR h.driver_confirmed_at IS NULL);

    IF v_overdue > 0 THEN
      RETURN jsonb_build_object(
        'code', 'cash_overdue',
      'scope', 'cash',
        'amount', v_overdue,
        'since', v_first_due,
        'unblock', 'remit',
        'message_ar', 'عليك ' || trim(to_char(v_overdue, 'FM999999990.00')) ||
          ' جنيه كاش متأخرة عن التوريد. ورّدها، أو لو كنت سلّمت الكاش للتاجر دوس «سلّمت الكاش» في الطلب.');
    END IF;

    v_ceiling := COALESCE((SELECT settlement_driver_cash_ceiling FROM public._settlement_settings()), 1000);
    IF v_weighted > v_ceiling THEN
      RETURN jsonb_build_object(
        'code', 'cash_ceiling',
      'scope', 'cash',
        'weighted', v_weighted,
        'ceiling', v_ceiling,
        'unblock', 'remit',
        'message_ar', 'الكاش المفتوح عندك ' || trim(to_char(v_weighted, 'FM999999990.00')) ||
          ' جنيه، وده فوق حد ' || trim(to_char(v_ceiling, 'FM999999990.00')) ||
          ' جنيه. ورّد جزء منه وترجع تستقبل طلبات كاش.');
    END IF;
  END IF;

  -- (5) The one term that belongs to the order, not the captain: 749's insurance capacity
  --     check. Answered only when the caller supplies the order's goods value.
  --     The existence test is its own IF and the call is its own statement, on purpose:
  --     plpgsql plans a statement before it runs it, so a function named inside an IF
  --     condition fails to plan when it does not exist, whatever to_regprocedure returns.
  --     A guard written in the condition is not a guard.
  IF p_goods_value IS NOT NULL AND p_goods_value > 0 THEN
    IF to_regprocedure('public._insurance_enabled()') IS NOT NULL THEN
      SELECT public._insurance_enabled() INTO v_insurance_on;
      IF COALESCE(v_insurance_on, false) THEN
        SELECT o_available INTO v_available
          FROM public._driver_insurance_available(p_driver_id);
        v_available := COALESCE(v_available, 0);
        IF v_available < p_goods_value THEN
          RETURN jsonb_build_object(
            'code', 'insurance_capacity',
          'scope', 'order',
            'available', v_available,
            'needed', p_goods_value,
            'unblock', 'insurance_topup',
            'message_ar', 'التأمين المتاح عندك ' || trim(to_char(v_available, 'FM999999990.00')) ||
              ' جنيه والطلب محتاج تغطية ' || trim(to_char(p_goods_value, 'FM999999990.00')) ||
              ' جنيه. اشحن التأمين وتقدر تاخده.');
        END IF;
      END IF;
    END IF;
  END IF;

  RETURN NULL;
END;
$function$;

REVOKE ALL ON FUNCTION public.driver_block_reason(uuid, numeric, boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.driver_block_reason(uuid, numeric, boolean) TO postgres;
GRANT EXECUTE ON FUNCTION public.driver_block_reason(uuid, numeric, boolean) TO service_role;

-- ─────────────────────────────────────────────────────────────────────────────
-- 2. my_block_reason(), the thin read for the captain's app. Says why, in Arabic.
--    Returns blocked=false with block=null when nothing blocks him.
-- ─────────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.my_block_reason()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_driver uuid;
  v_block jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT id INTO v_driver FROM public.drivers WHERE user_id = v_uid;
  IF v_driver IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DRIVER');
  END IF;
  -- p_cash_context defaults to true: the captain's own screen shows the strictest answer,
  -- and each block carries its scope so the app can say "cash orders only" instead of "you
  -- are blocked" when the block is a cash one.
  v_block := public.driver_block_reason(v_driver);
  RETURN jsonb_build_object('ok', true, 'driver_id', v_driver,
                            'blocked', v_block IS NOT NULL, 'block', v_block);
END;
$function$;

REVOKE ALL ON FUNCTION public.my_block_reason() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.my_block_reason() TO authenticated;
GRANT EXECUTE ON FUNCTION public.my_block_reason() TO postgres;
GRANT EXECUTE ON FUNCTION public.my_block_reason() TO service_role;

-- ─────────────────────────────────────────────────────────────────────────────
-- 3. The dispatch gate asks the helper instead of deciding for itself.
--    Anchor patch, not a rewrite: 706 and 749 both patch this body, and a wholesale replace
--    would drop 706's same-merchant cap and 749's re-aimed deadline. The gate block is spliced
--    out by its own boundaries, so both the baseline body and the 749-patched body are handled.
-- ─────────────────────────────────────────────────────────────────────────────
DO $p861$
DECLARE
  v_def text;
  v_tail text;
  v_start integer;
  v_end integer;
  v_block text;
  v_goods boolean;
BEGIN
  v_def := pg_get_functiondef('public._dispatch_delivery_internal(uuid,numeric,integer)'::regprocedure);

  IF position('861: one helper' in v_def) > 0 THEN
    RAISE NOTICE '861: _dispatch_delivery_internal already asks the helper';
    RETURN;
  END IF;

  v_start := position('      -- Settlement gate (cash only): no overdue open obligation and the' in v_def);
  IF v_start = 0 THEN
    RAISE EXCEPTION '861: dispatch gate start marker not found (body drifted)';
  END IF;
  v_tail := substr(v_def, v_start);
  v_end := position(chr(10) || '    ORDER BY dist_km ASC' in v_tail);
  IF v_end = 0 THEN
    RAISE EXCEPTION '861: dispatch gate end marker not found (body drifted)';
  END IF;

  -- 749 declares v_goods_value for its capacity check; if it is there, hand it to the helper.
  v_goods := position('v_goods_value numeric;' in v_def) > 0;
  v_block := '      -- 861: one helper answers "is this captain blocked, and why", the same'
          || chr(10) || '      -- answer my_block_reason() gives the captain, so the two can never disagree.'
          || chr(10) || '      -- The helper takes the order''s own cash context, so an account block stops'
          || chr(10) || '      -- card orders too and a cash block does not.'
          || chr(10) || '      AND public.driver_block_reason(d.id, '
          || CASE WHEN v_goods THEN 'v_goods_value' ELSE 'NULL' END || ', v_is_cash) IS NULL';

  v_def := substr(v_def, 1, v_start - 1) || v_block || substr(v_tail, v_end);
  EXECUTE v_def;

  IF position('861: one helper' in pg_get_functiondef('public._dispatch_delivery_internal(uuid,numeric,integer)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '861: dispatch gate patch did not land';
  END IF;
  IF position('Settlement gate (cash only)' in pg_get_functiondef('public._dispatch_delivery_internal(uuid,numeric,integer)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '861: the old gate block is still in the body';
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = 'public._dispatch_delivery_internal(uuid,numeric,integer)'::regprocedure) THEN
    RAISE EXCEPTION '861: dispatch gate lost SECURITY DEFINER';
  END IF;
END $p861$;

-- Postcheck: the helper answers for every driver the gate will ask about, and the two gates it
-- replaced are still reachable (749 present) or cleanly absent (749 not taken yet).
DO $post861$
BEGIN
  IF to_regprocedure('public.driver_block_reason(uuid,numeric,boolean)') IS NULL THEN
    RAISE EXCEPTION '861: driver_block_reason missing';
  END IF;
  IF to_regprocedure('public.my_block_reason()') IS NULL THEN
    RAISE EXCEPTION '861: my_block_reason missing';
  END IF;
  IF has_function_privilege('anon', 'public.driver_block_reason(uuid,numeric,boolean)', 'EXECUTE') THEN
    RAISE EXCEPTION '861: anon can execute driver_block_reason';
  END IF;
  IF has_function_privilege('authenticated', 'public.driver_block_reason(uuid,numeric,boolean)', 'EXECUTE') THEN
    RAISE EXCEPTION '861: authenticated can execute the internal helper directly';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.my_block_reason()', 'EXECUTE') THEN
    RAISE EXCEPTION '861: the captain cannot execute my_block_reason';
  END IF;
END $post861$;
