-- 879: a captain (or a shop) can no longer read the settlement code on an obligation.
--
-- WHY. admin_create_settlement_code writes a 4-digit code onto driver_obligations.settlement_code.
-- driver_confirm_settlement settles the row when the captain types that code, and 570 locks the
-- row for 10 minutes after 5 wrong tries. That lockout is only worth anything if the captain
-- cannot read the answer. He could: `authenticated` held table-level SELECT on driver_obligations
-- (000_baseline.sql GRANT SELECT ... TO authenticated), and the driver_obligations_read_own policy
-- (449) lets a captain read his own rows and a shop owner read the rows of his own shop.
-- get_my_obligations() also returned the whole row (SETOF driver_obligations). So any signed-in
-- captain or shop owner could select settlement_code on his own rows. The code exists only
-- between an admin issuing it and the settle, so the exposure is that window, not forever.
-- Read from the SQL; not reproduced against prod.
--
-- WHAT.
--  1. Table-level SELECT is revoked from authenticated and anon. SELECT is granted back on an
--     explicit column list: what a captain or shop screen needs, and nothing that proves a
--     handover or drives the lockout (settlement_code, settlement_attempts,
--     settlement_locked_until) or the sweeps' bookkeeping (escalated_at, reminded_*).
--     A column added later is therefore not readable until someone grants it.
--     The row policy is unchanged, so who sees which ROW does not change, only which COLUMNS.
--     Consequence for a client: `select *` on this table now fails with permission denied.
--     No file under lib/ reads this table directly (git grep), and nothing in supabase/ reads
--     it as an invoker (no view, and every function that touches it is SECURITY DEFINER).
--  2. get_my_obligations() returns named columns (the same list) and never the code. It had to
--     be dropped and created: a function cannot change its result type in place. No caller in
--     lib/, supabase/ or tests (git grep).
--  3. get_my_obligations() no longer writes. It used to run _settlement_escalation_sweep() and
--     send the two reminder notifications on every read, so a screen could not refresh safely.
--     The reminder ladder moves verbatim into _obligation_reminder_sweep(), callable by the
--     service role only. It is NOT scheduled here.
--
-- READ THIS BEFORE ASSUMING THE SWEEPS RUN. Splitting the read makes visible what was already
-- true: _settlement_escalation_sweep (ops complaints for overdue cash, automatic suspension,
-- reactivation) had exactly one caller, get_my_obligations, and 530 says it was deliberately
-- left off the scheduler. No app calls get_my_obligations. So on master those three things do
-- not run unless someone calls the sweep by hand, and the 4h-before-due and overdue reminders
-- never went out. This migration does not change that, and does not arm either of them:
-- scheduling an automatic suspension of captains is an owner decision, not a side effect of
-- hiding a column.

-- 1. columns ------------------------------------------------------------------
REVOKE SELECT ON TABLE public.driver_obligations FROM authenticated, anon;
GRANT SELECT (id, driver_id, ride_id, order_id, merchant_id, kind, amount, currency, owed_to,
              status, due_at, settled_at, settled_via, dispute_reason, created_at, updated_at,
              settled_amount, shortfall, actual_amount, cash_topup_amount)
  ON public.driver_obligations TO authenticated;

-- 2 and 3. the read ------------------------------------------------------------
DROP FUNCTION IF EXISTS public.get_my_obligations();
CREATE FUNCTION public.get_my_obligations()
 RETURNS TABLE(id uuid, driver_id uuid, ride_id uuid, order_id uuid, merchant_id uuid,
               kind text, amount numeric, currency text, owed_to text, status text,
               due_at timestamptz, settled_at timestamptz, settled_via text,
               dispute_reason text, created_at timestamptz, updated_at timestamptz,
               settled_amount numeric, shortfall numeric, actual_amount numeric,
               cash_topup_amount numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT o.id, o.driver_id, o.ride_id, o.order_id, o.merchant_id,
         o.kind, o.amount, o.currency, o.owed_to, o.status,
         o.due_at, o.settled_at, o.settled_via,
         o.dispute_reason, o.created_at, o.updated_at,
         o.settled_amount, o.shortfall, o.actual_amount, o.cash_topup_amount
    FROM public.driver_obligations o
    JOIN public.drivers d ON d.id = o.driver_id
   WHERE auth.uid() IS NOT NULL AND d.user_id = auth.uid()
   ORDER BY o.created_at DESC;
$function$;
REVOKE ALL ON FUNCTION public.get_my_obligations() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_obligations() TO authenticated, postgres, service_role;

-- The reminder ladder, verbatim from the old get_my_obligations, for every driver at once.
CREATE FUNCTION public._obligation_reminder_sweep()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  ob RECORD;
  v_count integer := 0;
BEGIN
  -- 4h before due, once.
  FOR ob IN
    SELECT o.*, d.user_id AS driver_uid
      FROM public.driver_obligations o
      JOIN public.drivers d ON d.id = o.driver_id
     WHERE o.status = 'open'
       AND o.due_at - interval '4 hours' < now() AND o.reminded_due_soon_at IS NULL
       AND o.due_at > now() AND d.user_id IS NOT NULL
  LOOP
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (ob.driver_uid, 'تذكير بتسوية كاش',
            'فاضل أقل من ٤ ساعات على استحقاق توريد ' || ob.amount::text || ' ' || ob.currency || '.',
            'settlement', jsonb_build_object('obligation_id', ob.id), true);
    UPDATE public.driver_obligations SET reminded_due_soon_at = now() WHERE id = ob.id;
    v_count := v_count + 1;
  END LOOP;

  -- overdue, once.
  FOR ob IN
    SELECT o.*, d.user_id AS driver_uid
      FROM public.driver_obligations o
      JOIN public.drivers d ON d.id = o.driver_id
     WHERE o.status = 'open'
       AND o.due_at < now() AND o.reminded_overdue_at IS NULL AND d.user_id IS NOT NULL
  LOOP
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push, priority)
    VALUES (ob.driver_uid, 'مديونية متأخرة',
            'عدّى ميعاد توريد ' || ob.amount::text || ' ' || ob.currency ||
              '. سددها عشان تفضل قادر تاخد طلبات كاش.',
            'settlement', jsonb_build_object('obligation_id', ob.id), true, 'high');
    UPDATE public.driver_obligations SET reminded_overdue_at = now() WHERE id = ob.id;
    v_count := v_count + 1;
  END LOOP;
  RETURN v_count;
END;
$function$;
REVOKE ALL ON FUNCTION public._obligation_reminder_sweep() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._obligation_reminder_sweep() TO postgres, service_role;
