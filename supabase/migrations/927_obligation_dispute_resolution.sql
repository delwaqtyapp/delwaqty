-- 927: a disputed obligation has a way back into the ladder, and a queue that
-- makes an undecided dispute visible instead of silently frozen.
--
-- Why this file exists. dispute_obligation (000_baseline:8167) moves an
-- obligation from 'open' to 'disputed' and nothing in the product moves it back.
-- The reminder ladder (879:88) and the escalation step (830:112-118) both filter
-- status = 'open', and _749_settle_obligation (749:1943) settles only a row that
-- is still 'open', so a disputed obligation is frozen: no reminder, no complaint,
-- no settlement, no suspension, forever. The only exit today is
-- admin_waive_obligation (361:4766), which cancels the debt outright. There is no
-- decision that says "the debt stands", so a captain who disputes is never told
-- the answer and never gets the reminder ladder back.
--
-- The other half of this is 914. 914 requires an ops complaint before the
-- suspension branch fires (escalated_at IS NOT NULL), which is right on its own
-- and which would make the freeze worse without this file: a disputed debt would
-- stop counting toward suspension and never re-enter. The two ship together.
-- 914's filter without this file makes disputing immunity from suspension; this
-- file without 914 leaves a captain suspendable for a debt created that morning.
--
-- What this adds: a decision door (admin_resolve_obligation_dispute), the
-- timestamp the queue needs (disputed_at, stamped by dispute_obligation itself),
-- and the queue (admin_disputed_obligations) so an undecided dispute is visible
-- to the admin instead of sitting frozen where nobody looks.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

-- ─── when it was disputed ─────────────────────────────────────────────────
-- The queue has to say how long a captain has been waiting, and the row did not
-- carry a timestamp for the dispute: updated_at is the last write of any kind.
-- A real column, stamped where the dispute happens, rather than an inference.
ALTER TABLE public.driver_obligations
  ADD COLUMN IF NOT EXISTS disputed_at timestamptz;

COMMENT ON COLUMN public.driver_obligations.disputed_at IS
  'When the captain disputed this obligation. Stamped by dispute_obligation; kept after a decision as the record of what was contested and for how long.';

-- Existing disputed rows: updated_at is the only evidence available, and for a
-- row that is still 'disputed' the dispute is the last write it received. Said
-- plainly because it is an approximation, not a measurement.
UPDATE public.driver_obligations
   SET disputed_at = updated_at
 WHERE status = 'disputed' AND disputed_at IS NULL;

-- One hearing per debt. A decision is stamped where it is made, and
-- dispute_obligation refuses a debt that already carries the stamp: without
-- this, an adverse decision returns the debt to 'open', the captain disputes
-- again, and the door becomes a loop in which each round buys another pause.
-- A captain with a genuinely new fact has no route through this function; the
-- honest answer to that is a support decision, not a second hearing.
ALTER TABLE public.driver_obligations
  ADD COLUMN IF NOT EXISTS dispute_decided_at timestamptz;

COMMENT ON COLUMN public.driver_obligations.dispute_decided_at IS
  'When an admin decided the dispute on this obligation, either way. Stamped by admin_resolve_obligation_dispute; dispute_obligation refuses a row that carries it, so a debt is heard once.';

-- ─── the dispute stamps itself ────────────────────────────────────────────
-- dispute_obligation is re-emitted to write disputed_at. Everything else in the
-- body is 000_baseline:8167 unchanged; no later migration re-emits it (checked
-- against master before writing).
DO $check_do_prestate$
DECLARE
  v_src text;
BEGIN
  IF to_regprocedure('public.dispute_obligation(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '927 precondition: public.dispute_obligation(uuid,text) does not exist. Re-read the baseline before applying this file.';
  END IF;
  v_src := pg_get_functiondef('public.dispute_obligation(uuid,text)'::regprocedure);
  IF position('SET status = ''disputed'', dispute_reason = p_reason, updated_at = now()' IN v_src) = 0 THEN
    RAISE EXCEPTION '927 precondition: the live dispute_obligation does not carry the body this file replaces. It was changed after the baseline; re-read the current body and 927 before re-running, because this replacement would silently revert that change.';
  END IF;
  IF position('disputed_at' IN v_src) > 0 THEN
    RAISE EXCEPTION '927 precondition: dispute_obligation already stamps disputed_at. 927 has already been applied, or another change made the same fix; re-read both before re-running.';
  END IF;
END $check_do_prestate$;

CREATE OR REPLACE FUNCTION public.dispute_obligation(p_obligation_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_ob public.driver_obligations%ROWTYPE;
BEGIN
  SELECT * INTO v_ob FROM public.driver_obligations WHERE id = p_obligation_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.drivers d WHERE d.id = v_ob.driver_id AND d.user_id = auth.uid()
  ) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF v_ob.status <> 'open' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  -- 927: the debt has already had its hearing. Reopening it after a decision
  -- would turn the door into a loop, so the second attempt is refused by name.
  IF v_ob.dispute_decided_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_DECIDED',
                              'decided_at', v_ob.dispute_decided_at);
  END IF;
  UPDATE public.driver_obligations
     SET status = 'disputed', dispute_reason = p_reason, updated_at = now(),
         disputed_at = now()
   WHERE id = p_obligation_id;
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- ─── precondition: 914's suspension gate is installed ─────────────────────
-- This file is the door; 914 is the gate behind it. A decision here clears
-- escalated_at and moves due_at at least 24 hours out, and those two writes buy
-- the captain nothing unless the suspension branch honours them. 830's branch
-- counts every open platform debt above the threshold and checks neither field,
-- so on a database without 914 an upheld-then-refused dispute suspends the
-- captain on the next sweep, on the same run that told him he had time.
--
-- That is an ordering constraint between two migrations, and the class of thing
-- that halts a deploy pass halfway. Refused here rather than documented, for the
-- same reason 920 refuses without 855's column: a release that installs the door
-- without the gate is worse than one that installs neither.
DO $check_914$
DECLARE
  v_src text;
BEGIN
  IF to_regprocedure('public._settlement_escalation_sweep()') IS NULL THEN
    RAISE EXCEPTION '927 precondition: public._settlement_escalation_sweep() does not exist, so the ladder 927 depends on is not installed. Apply 830 first.';
  END IF;
  v_src := pg_get_functiondef('public._settlement_escalation_sweep()'::regprocedure);
  IF position('AND o.escalated_at IS NOT NULL' IN v_src) = 0
     OR position('AND o.status <> ''disputed''' IN v_src) = 0 THEN
    RAISE EXCEPTION '927 precondition: the settlement sweep does not carry 914''s suspension gate (escalated_at IS NOT NULL AND status <> ''disputed''). Without it, a decision here clears the escalation and moves the due date out while the sweep suspends the captain anyway: the grace this file promises would not exist. Apply 914 before 927.';
  END IF;
END $check_914$;

-- ─── the decision ─────────────────────────────────────────────────────────
-- Two outcomes, and each one is somebody else's existing code where it can be.
-- "The debt stands" is new. "The debt is cancelled" is admin_waive_obligation,
-- called rather than copied: two waives is how one of them drifts from the
-- ledger the other writes.
--
-- WHAT THIS FILE DEPENDS ON, AND DOES NOT ITSELF PROVIDE. As of the baseline,
-- admin_waive_obligation (000_baseline:4766) is a bare status flip: is_admin(),
-- then UPDATE status = 'waived'. No region scoping, no financial approval, no
-- ledger posting, no audit row, no notification. The money chain is giving it
-- that contract in its own change, and this file keeps calling it unchanged so
-- there is one waive and not two. Until that change is in the same release,
-- do not merge this file and believe a pool receivable is being written off
-- properly: through this path it would be cancelled by a status flip, exactly
-- as admin_waive_obligation cancels any other obligation today. The waiver of a
-- pool debt is only as good as the function this file delegates to.
--
-- The refusal is deliberately not instant. escalated_at and both reminder stamps
-- are cleared and due_at moves at least 24 hours out, so a refused dispute costs
-- the captain time and not a suspension: he walks reminder, complaint,
-- suspension on the normal rungs. Clearing escalated_at is also what keeps 914's
-- filter honest in this direction - the debt has to earn its complaint again.
CREATE OR REPLACE FUNCTION public.admin_resolve_obligation_dispute(
    p_obligation_id uuid, p_debt_stands boolean, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid  uuid := auth.uid();
  v_ob   public.driver_obligations%ROWTYPE;
  v_res  jsonb;
  v_user uuid;
  v_due  timestamptz;
BEGIN
  IF v_uid IS NULL OR NOT public._is_country_admin_uid(v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_debt_stands IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DECISION_REQUIRED');
  END IF;
  IF char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED');
  END IF;
  SELECT * INTO v_ob FROM public.driver_obligations WHERE id = p_obligation_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_ob.status <> 'disputed' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE', 'status', v_ob.status);
  END IF;

  IF NOT p_debt_stands THEN
    -- One waive, one audit action, one place to change if waiver ever changes.
    v_res := public.admin_waive_obligation(p_obligation_id, p_reason);
    IF NOT COALESCE((v_res->>'ok')::boolean, false) THEN
      RETURN v_res;
    END IF;
    UPDATE public.driver_obligations SET dispute_decided_at = now() WHERE id = p_obligation_id;
    PERFORM public.log_admin_action('OBLIGATION_DISPUTE_RESOLVED', 'driver_obligation',
      p_obligation_id::text,
      jsonb_build_object('status', 'disputed', 'disputed_at', v_ob.disputed_at,
                         'dispute_reason', v_ob.dispute_reason),
      jsonb_build_object('status', 'waived', 'outcome', 'waived',
                         'amount', v_ob.amount, 'currency', v_ob.currency),
      p_reason, 'GLOBAL');
    RETURN jsonb_build_object('ok', true, 'status', 'waived');
  END IF;

  UPDATE public.driver_obligations
     SET status = 'open',
         escalated_at = NULL,
         reminded_due_soon_at = NULL,
         reminded_overdue_at = NULL,
         due_at = GREATEST(due_at, now() + interval '24 hours'),
         dispute_decided_at = now(),
         updated_at = now()
   WHERE id = p_obligation_id
  RETURNING due_at INTO v_due;

  PERFORM public.log_admin_action('OBLIGATION_DISPUTE_RESOLVED', 'driver_obligation',
    p_obligation_id::text,
    jsonb_build_object('status', 'disputed', 'disputed_at', v_ob.disputed_at,
                       'dispute_reason', v_ob.dispute_reason),
    jsonb_build_object('status', 'open', 'outcome', 'debt_stands',
                       'amount', v_ob.amount, 'currency', v_ob.currency,
                       'due_at', v_due, 'escalated_at', NULL),
    p_reason, 'GLOBAL');

  -- A decision the captain never hears is the same dead letter the dispute was.
  SELECT d.user_id INTO v_user FROM public.drivers d WHERE d.id = v_ob.driver_id;
  IF v_user IS NOT NULL THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    VALUES (v_user,
            'تم رفض الاعتراض على مديونيتك',
            -- The old template printed a literal hash and rounded the fraction
            -- away, so 12.50 arrived as a hash and 13. The scale now comes from
            -- the amount itself, never below the currency's two decimals, so
            -- every fractional digit a debt carries is printed and no format
            -- character ever is.
            'مديونية ' || trim(to_char(v_ob.amount,
                 'FM999999999.' || repeat('0', GREATEST(2, scale(v_ob.amount))))) || ' ' || v_ob.currency ||
              ' لسه مستحقة عليك، وميعاد التوريد بقى ' || to_char(v_due, 'YYYY-MM-DD HH24:MI') || '.',
            'settlement',
            jsonb_build_object('obligation_id', p_obligation_id, 'due_at', v_due,
                               'amount', v_ob.amount),
            'high', true);
  END IF;

  RETURN jsonb_build_object('ok', true, 'status', 'open', 'due_at', v_due);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_resolve_obligation_dispute(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_resolve_obligation_dispute(uuid, boolean, text) TO authenticated;

-- ─── the queue ────────────────────────────────────────────────────────────
-- What stops the freeze being silent. Oldest dispute first, because the oldest
-- one is the captain who has been waiting longest, and hours_disputed is the
-- number that says whether anything is happening. Country admins only, the same
-- predicate as the door.
CREATE OR REPLACE FUNCTION public.admin_disputed_obligations()
 RETURNS TABLE (
   obligation_id uuid,
   driver_id uuid,
   captain_name text,
   captain_phone text,
   amount numeric,
   currency text,
   owed_to text,
   kind text,
   dispute_reason text,
   disputed_at timestamptz,
   hours_disputed numeric,
   due_at timestamptz,
   order_id uuid
 )
 LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR NOT public._is_country_admin_uid(v_uid) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  RETURN QUERY
  SELECT o.id, o.driver_id, d.full_name, d.phone, o.amount, o.currency, o.owed_to, o.kind,
         o.dispute_reason, o.disputed_at,
         round(extract(epoch FROM (now() - COALESCE(o.disputed_at, o.updated_at))) / 3600.0, 1),
         o.due_at, o.order_id
    FROM public.driver_obligations o
    JOIN public.drivers d ON d.id = o.driver_id
   WHERE o.status = 'disputed'
   ORDER BY COALESCE(o.disputed_at, o.updated_at) ASC;
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_disputed_obligations() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_disputed_obligations() TO authenticated;

-- ─── postcheck ────────────────────────────────────────────────────────────
DO $check_927$
DECLARE
  v_src text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'driver_obligations'
                    AND column_name = 'disputed_at') THEN
    RAISE EXCEPTION '927 postcheck: driver_obligations.disputed_at is missing';
  END IF;
  IF to_regprocedure('public.admin_resolve_obligation_dispute(uuid,boolean,text)') IS NULL
     OR to_regprocedure('public.admin_disputed_obligations()') IS NULL THEN
    RAISE EXCEPTION '927 postcheck: a function is missing';
  END IF;
  IF has_function_privilege('anon', 'public.admin_resolve_obligation_dispute(uuid,boolean,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.admin_disputed_obligations()', 'EXECUTE') THEN
    RAISE EXCEPTION '927 postcheck: anon can execute an admin door';
  END IF;
  v_src := pg_get_functiondef('public.dispute_obligation(uuid,text)'::regprocedure);
  IF position('disputed_at = now()' IN v_src) = 0 THEN
    RAISE EXCEPTION '927 postcheck: dispute_obligation does not stamp disputed_at, so the queue would report a dispute it cannot date';
  END IF;
  v_src := pg_get_functiondef('public.admin_resolve_obligation_dispute(uuid,boolean,text)'::regprocedure);
  IF position('escalated_at = NULL' IN v_src) = 0 THEN
    RAISE EXCEPTION '927 postcheck: the refusal path does not clear escalated_at, so a refused dispute could suspend a captain on the next sweep';
  END IF;
  IF position('admin_waive_obligation' IN v_src) = 0 THEN
    RAISE EXCEPTION '927 postcheck: the waiver branch does not go through admin_waive_obligation';
  END IF;
  IF position('dispute_decided_at = now()' IN v_src) = 0 THEN
    RAISE EXCEPTION '927 postcheck: the resolver does not stamp dispute_decided_at, so a decided debt could be disputed again';
  END IF;
  IF position('FM999990.##' IN v_src) > 0 THEN
    RAISE EXCEPTION '927 postcheck: the captain notice still carries the old format template, which prints a literal hash and rounds the debt away';
  END IF;
  v_src := pg_get_functiondef('public.dispute_obligation(uuid,text)'::regprocedure);
  IF position('ALREADY_DECIDED' IN v_src) = 0 THEN
    RAISE EXCEPTION '927 postcheck: dispute_obligation does not refuse a debt that has already been decided, so the door is a loop';
  END IF;
END $check_927$;
