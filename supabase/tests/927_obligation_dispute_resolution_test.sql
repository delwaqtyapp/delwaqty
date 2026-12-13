-- 927: a disputed obligation has a decision door and a queue.
-- Proves: a captain's dispute stamps disputed_at; only a country admin can
-- decide it or read the queue; a refusal puts the debt back on the ladder at the
-- reminder rung (escalated_at and both reminder stamps cleared, due_at at least
-- 24 hours out) rather than suspending him, and the captain is told; a waiver
-- goes through admin_waive_obligation and leaves both audit rows; a decided
-- dispute cannot be decided twice; and the queue lists an open dispute with its
-- age and drops it once decided. Fixtures rolled back.
BEGIN;

DO $$
DECLARE
  adm uuid := gen_random_uuid();
  u1  uuid := gen_random_uuid();
  d1  uuid := gen_random_uuid();
  ob  uuid := gen_random_uuid();
  ob2 uuid := gen_random_uuid();
  v jsonb; v_caught boolean; n integer; v_row record;
  v_status text; v_due timestamptz; v_esc timestamptz; v_disp timestamptz;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (adm, 'adm@example.invalid'), (u1, 'u1@example.invalid');
  INSERT INTO public.users(id,email,role) VALUES (adm,'adm@example.invalid','admin'), (u1,'u1@example.invalid','customer');
  INSERT INTO public.drivers(id,user_id,full_name,phone) VALUES (d1,u1,'927 captain','+201000000927');
  INSERT INTO public.driver_obligations(id,driver_id,amount,owed_to,due_at,status)
    VALUES (ob,  d1, 250, 'platform', now() - interval '3 days', 'open'),
           (ob2, d1, 90,  'platform', now() - interval '3 days', 'open');

  -- ── 1. the captain disputes, and the dispute is dated ────────────────────
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  v := public.dispute_obligation(ob, 'the shop kept the cash, not me');
  ASSERT (v->>'ok')::boolean, '927: the captain must be able to dispute, got '||v::text;
  SELECT status, disputed_at INTO v_status, v_disp FROM public.driver_obligations WHERE id = ob;
  ASSERT v_status = 'disputed', '927: the obligation must be disputed, got '||v_status;
  ASSERT v_disp IS NOT NULL, '927: the dispute must be dated';

  -- ── 2. the queue shows it, with an age, and only to an admin ────────────
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  v_caught := false;
  BEGIN
    PERFORM * FROM public.admin_disputed_obligations();
  EXCEPTION WHEN OTHERS THEN v_caught := true;
  END;
  ASSERT v_caught, '927: a captain must not read the disputed queue';

  PERFORM set_config('request.jwt.claim.sub', adm::text, true);
  SELECT count(*) INTO n FROM public.admin_disputed_obligations();
  ASSERT n = 1, '927: the queue must list the one open dispute, found '||n;
  SELECT * INTO v_row FROM public.admin_disputed_obligations() LIMIT 1;
  ASSERT v_row.obligation_id = ob, '927: the queue must name the obligation';
  ASSERT v_row.amount = 250, '927: the queue must carry the amount, got '||v_row.amount;
  ASSERT v_row.dispute_reason = 'the shop kept the cash, not me', '927: the queue must carry the reason';
  ASSERT v_row.hours_disputed >= 0, '927: the queue must carry an age';
  ASSERT v_row.captain_name = '927 captain', '927: the queue must name the captain';

  -- ── 3. a non-admin cannot decide it ─────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  v := public.admin_resolve_obligation_dispute(ob, true, 'let me off');
  ASSERT (v->>'code') = 'FORBIDDEN', '927: a captain must not decide his own dispute, got '||v::text;

  -- ── 4. the decision needs a decision and a reason ───────────────────────
  PERFORM set_config('request.jwt.claim.sub', adm::text, true);
  v := public.admin_resolve_obligation_dispute(ob, NULL, 'no decision');
  ASSERT (v->>'code') = 'DECISION_REQUIRED', '927: a missing decision must be refused, got '||v::text;
  v := public.admin_resolve_obligation_dispute(ob, true, '  ');
  ASSERT (v->>'code') = 'REASON_REQUIRED', '927: a blank reason must be refused, got '||v::text;

  -- ── 5. the debt stands: back on the ladder, not straight to suspension ──
  -- The row is put in the state a sweep would have left it in (escalated, both
  -- reminders sent, due in the past) so clearing them is observable.
  UPDATE public.driver_obligations
     SET escalated_at = now() - interval '1 day',
         reminded_due_soon_at = now() - interval '3 days',
         reminded_overdue_at = now() - interval '2 days'
   WHERE id = ob;
  v := public.admin_resolve_obligation_dispute(ob, true, 'the merchant confirmed the handover');
  ASSERT (v->>'ok')::boolean AND (v->>'status') = 'open', '927: the refusal must reopen the debt, got '||v::text;
  SELECT status, due_at, escalated_at, disputed_at INTO v_status, v_due, v_esc, v_disp
    FROM public.driver_obligations WHERE id = ob;
  ASSERT v_status = 'open', '927: the debt must be open again, got '||v_status;
  ASSERT v_esc IS NULL, '927: escalated_at must be cleared so the debt earns its complaint again';
  ASSERT (SELECT reminded_due_soon_at IS NULL AND reminded_overdue_at IS NULL
            FROM public.driver_obligations WHERE id = ob),
    '927: both reminder stamps must be cleared so the ladder restarts';
  ASSERT v_due >= now() + interval '23 hours', '927: due_at must be at least 24 hours out, got '||v_due;
  ASSERT v_disp IS NOT NULL, '927: disputed_at must survive the decision as the record';
  ASSERT EXISTS (SELECT 1 FROM public.admin_actions
                  WHERE action = 'OBLIGATION_DISPUTE_RESOLVED' AND resource_id = ob::text
                    AND after->>'outcome' = 'debt_stands'),
    '927: the refusal must be audited as a resolution';
  ASSERT EXISTS (SELECT 1 FROM public.notifications
                  WHERE user_id = u1 AND type = 'settlement' AND data->>'obligation_id' = ob::text),
    '927: the captain must be told the dispute was refused';

  -- ── 6. a decided dispute cannot be decided again ────────────────────────
  v := public.admin_resolve_obligation_dispute(ob, true, 'again');
  ASSERT (v->>'code') = 'INVALID_STATE', '927: a decided dispute must be final, got '||v::text;

  -- ── 7. the waiver goes through the one waive path ───────────────────────
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  v := public.dispute_obligation(ob2, 'i was on holiday, the shop never asked');
  ASSERT (v->>'ok')::boolean, '927: the second obligation must be disputable, got '||v::text;
  PERFORM set_config('request.jwt.claim.sub', adm::text, true);
  v := public.admin_resolve_obligation_dispute(ob2, false, 'no evidence the cash was collected');
  ASSERT (v->>'ok')::boolean AND (v->>'status') = 'waived', '927: the waiver branch must waive, got '||v::text;
  SELECT status INTO v_status FROM public.driver_obligations WHERE id = ob2;
  ASSERT v_status = 'waived', '927: the obligation must be waived, got '||v_status;
  ASSERT EXISTS (SELECT 1 FROM public.admin_actions
                  WHERE action = 'OBLIGATION_WAIVED' AND resource_id = ob2::text),
    '927: the waiver must leave admin_waive_obligation''s own audit row';
  ASSERT EXISTS (SELECT 1 FROM public.admin_actions
                  WHERE action = 'OBLIGATION_DISPUTE_RESOLVED' AND resource_id = ob2::text
                    AND after->>'outcome' = 'waived'),
    '927: the waiver must also be recorded as a dispute resolution';

  -- ── 8. the queue is empty once nothing is disputed ──────────────────────
  SELECT count(*) INTO n FROM public.admin_disputed_obligations();
  ASSERT n = 0, '927: the queue must be empty, found '||n;

  RAISE NOTICE '927 test: all assertions passed';
END $$;

ROLLBACK;
