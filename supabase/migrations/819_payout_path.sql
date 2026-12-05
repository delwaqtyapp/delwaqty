-- 819: a captain can actually be paid, and the record says what happened to the money.
--
-- THE SIX THINGS THIS FIXES (each was read out of the live bodies, not inferred)
--   1. Settle by id. The payout total and the settle UPDATE were separate statements seeing
--      different snapshots, so a commission row committing between them was settled without being
--      counted: the captain is paid short, and the record says he was paid. The run now collects
--      array_agg(pc.id) per driver and per currency, sums exactly those ids, and settles exactly
--      those ids. If the settled count ever differs from the summed count the run raises instead of
--      recording a payout that does not match its rows.
--   2. Driver payouts are born approved. approve_settlement_request is owner-only and refuses when
--      admin_id = auth.uid(), which in a single-owner platform is every driver payout the owner
--      generates: the settlement could never leave 'pending' while the captain's screen showed a
--      payout that already existed. Creating it 'approved' skips the guard and skips the regional
--      collection settlement entirely, because a driver payout settles no regional collection.
--      The handover path is untouched: submit -> pending -> approve -> regional_collections, as is.
--   3. The trusted system path works. admin_id is NOT NULL with an FK to users, so a service_role or
--      cron call (auth.uid() NULL) aborted on a not-null violation and the documented path was dead.
--      A system sentinel users row now stands in for the system actor. It is proved in the test to
--      hold no permission and to be unable to authenticate, and a delete guard keeps the existing
--      ON DELETE CASCADE from turning "delete that user" into "delete every payout record".
--   4. Currency. min(currency) over a mixed sum is a wrong number stated confidently. Payouts are
--      grouped per currency and paid only in EGP; a group in any other currency is left unpaid and
--      reported to the owners in the run's jsonb and in a notification, so the first SAR row is
--      found by the owner rather than by a captain.
--   5. The transfer is recorded. platform_settlements stopped at 'approved', so the audit of a
--      payout ended before the money moved. 'paid' joins the status check, with paid_at, paid_by and
--      transfer_reference, written by mark_settlement_paid.
--   6. The captain is told. Nothing notified him that a payout was created or sent; only the admin
--      was ever mentioned anywhere in this path. Both events now notify the member, once each.
--
-- RELATIONSHIP TO 817: this replaces finalize_driver_earnings wholesale, and the new body carries
-- 817's cash-fee exclusion verbatim (an order_driver row whose order is cash is not a payable). If
-- 817 is applied first this is a no-op on that point; if it is applied after 819 its payout anchor
-- will not match and 817 will abort at its own count check, loudly, which is the right failure.
-- 817's other anchor (settling the cash row at delivery) is a different function and is untouched.
--
-- RELATIONSHIP TO 818: a driver payout is now born approved, and 818 is what lets a reject cancel an
-- approved driver payout and put the commissions back. This migration refuses to apply without 818.
--
-- NOT APPLIED TO PROD without the keeper. Rollback: supabase/rollback/819_payout_path_rollback.sql
-- restores the pre-819 finalize body, drops mark_settlement_paid and the sentinel, and narrows the
-- status check back to four values. A 'paid' row written before a rollback makes that narrowing
-- fail, deliberately: do not roll back after a transfer without saying what happens to that row.
--
-- Preconditions pin what is being replaced, not an md5 (prod and CI carry different pre-images).
DO $a0$
DECLARE
  v_fin text;
  v_rej text;
BEGIN
  SELECT prosrc INTO v_rej FROM pg_proc
   WHERE oid = 'public.reject_settlement_request(uuid,text)'::regprocedure;
  IF v_rej IS NULL OR position('SETTLEMENT_REJECTED' in v_rej) = 0 THEN
    RAISE EXCEPTION '819 A0: 818 is not applied (reject_settlement_request does not restore commissions)';
  END IF;
  SELECT prosrc INTO v_fin FROM pg_proc
   WHERE oid = 'public.finalize_driver_earnings(timestamptz)'::regprocedure;
  IF v_fin IS NULL THEN
    RAISE EXCEPTION '819 A0: finalize_driver_earnings(timestamptz) is missing';
  END IF;
  IF position('819:' in v_fin) > 0 THEN
    RAISE EXCEPTION '819 A0: finalize_driver_earnings already carries the 819 body';
  END IF;
  IF position('driver-settlement' in v_fin) = 0 OR position('pg_advisory_xact_lock' in v_fin) = 0 THEN
    RAISE EXCEPTION '819 A0: finalize_driver_earnings is not the reviewed body';
  END IF;
END $a0$;

-- ─── 5. the transfer has a state and a place to record it ──────────────────
ALTER TABLE public.platform_settlements DROP CONSTRAINT IF EXISTS platform_settlements_status_check;
ALTER TABLE public.platform_settlements ADD CONSTRAINT platform_settlements_status_check
  CHECK (status = ANY (ARRAY['pending'::text, 'under_review'::text, 'approved'::text,
                             'rejected'::text, 'paid'::text]));
ALTER TABLE public.platform_settlements ADD COLUMN IF NOT EXISTS transfer_reference text;
ALTER TABLE public.platform_settlements ADD COLUMN IF NOT EXISTS paid_at timestamptz;
ALTER TABLE public.platform_settlements ADD COLUMN IF NOT EXISTS paid_by uuid;
DO $a1$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conname = 'platform_settlements_paid_by_fkey'
       AND conrelid = 'public.platform_settlements'::regclass) THEN
    ALTER TABLE public.platform_settlements
      ADD CONSTRAINT platform_settlements_paid_by_fkey
      FOREIGN KEY (paid_by) REFERENCES public.users(id) ON DELETE SET NULL;
  END IF;
END $a1$;

-- ─── 3. the system actor ───────────────────────────────────────────────────
-- A real users row, so admin_id's NOT NULL and its FK are satisfied honestly instead of by
-- pretending a person ran the payout. It has no auth.users row, which is what makes it unable to
-- authenticate: the app has no credential for it and no way to mint one.
CREATE OR REPLACE FUNCTION public._payout_system_uid()
 RETURNS uuid
 LANGUAGE sql
 IMMUTABLE
AS $function$
  SELECT '00000000-0000-4000-8000-000000000819'::uuid;
$function$;
REVOKE ALL ON FUNCTION public._payout_system_uid() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._payout_system_uid() TO postgres, service_role;

INSERT INTO public.users (id, email, full_name, role, user_type, account_status, is_onboarded, language)
SELECT public._payout_system_uid(), 'payout-system@delwaqty.invalid',
       'System (driver payouts)', 'customer', 'customer', 'deactivated', false, 'ar'
WHERE NOT EXISTS (SELECT 1 FROM public.users WHERE id = public._payout_system_uid());

CREATE OR REPLACE FUNCTION public._protect_payout_system_user()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF OLD.id = public._payout_system_uid() THEN
    RAISE EXCEPTION '819: the payout system actor cannot be deleted; platform_settlements rows reference it'
      USING ERRCODE = 'P0001';
  END IF;
  RETURN OLD;
END;
$function$;
REVOKE ALL ON FUNCTION public._protect_payout_system_user() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS users_protect_payout_system ON public.users;
CREATE TRIGGER users_protect_payout_system
  BEFORE DELETE ON public.users
  FOR EACH ROW EXECUTE FUNCTION public._protect_payout_system_user();

-- ─── 1, 2, 4, 6. the payout run ────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.finalize_driver_earnings(p_period_end timestamp with time zone DEFAULT now())
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_admin uuid := COALESCE(auth.uid(), public._payout_system_uid());
  v_rec record;
  v_settlement_id uuid;
  v_ids uuid[];
  v_expected integer;
  v_settled integer;
  v_drivers int := 0;
  v_commissions int := 0;
  v_blocked jsonb := '[]'::jsonb;
BEGIN
  -- A NULL uid is the trusted system path (service_role / pg_cron). anon is blocked outright by the
  -- REVOKE ... FROM anon grant on this function. An authenticated (non-null uid) caller must hold
  -- owner or SETTLE.
  IF v_uid IS NOT NULL
     AND NOT (public._is_owner_uid(v_uid) OR public.has_permission('SETTLE', NULL)) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'FORBIDDEN');
  END IF;

  IF p_period_end IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_PERIOD');
  END IF;

  -- Serialize: a second overlapping run (Owner UI + cron, or two SETTLE admins) blocks until the
  -- first commits, then finds nothing left to finalize.
  PERFORM pg_advisory_xact_lock(hashtext('delwaqty_finalize_driver_earnings'));

  -- 819: one group per driver AND currency, and the ids are captured with the total so the settle
  -- below cannot touch a row this aggregate did not sum.
  FOR v_rec IN
    SELECT pc.member_id AS driver_uid,
           d.id        AS driver_id,
           pc.currency AS currency,
           SUM(pc.net_amount)::numeric AS payout_total,
           array_agg(pc.id ORDER BY pc.id) AS commission_ids
      FROM public.platform_commissions pc
      JOIN public.drivers d ON d.user_id = pc.member_id
     WHERE pc.status IN ('computed')
       AND pc.settlement_id IS NULL
       AND pc.created_at < p_period_end
       -- 817: a cash order's delivery fee is already in the captain's hand, so
       -- its 'order_driver' row is a record, not a payable. This is the backstop
       -- that holds even if the settle at delivery never fired.
       AND NOT (pc.reference_type = 'order_driver' AND EXISTS (
             SELECT 1 FROM public.orders o
              WHERE o.id = pc.reference_id
                AND lower(COALESCE(o.payment_method, '')) = 'cash'))
     GROUP BY pc.member_id, d.id, pc.currency
     ORDER BY pc.member_id, pc.currency
  LOOP
    IF v_rec.payout_total IS NULL OR v_rec.payout_total <= 0 THEN
      CONTINUE;
    END IF;

    -- 819: never sum across currencies, and never pay one the platform does not use.
    IF lower(COALESCE(v_rec.currency, '')) <> 'egp' THEN
      v_blocked := v_blocked || jsonb_build_object(
        'member_id', v_rec.driver_uid,
        'currency', v_rec.currency,
        'amount', v_rec.payout_total,
        'commissions', COALESCE(array_length(v_rec.commission_ids, 1), 0));
      CONTINUE;
    END IF;

    v_ids := v_rec.commission_ids;
    v_expected := COALESCE(array_length(v_ids, 1), 0);

    -- 819: born approved. A driver payout settles no regional collection, and the self-approval
    -- guard exists to stop a person approving his own handover, not to block the system's payout.
    INSERT INTO public.platform_settlements
      (admin_id, member_id, payout_type, amount, currency, payment_method,
       reference, status, message)
    VALUES
      (v_admin, v_rec.driver_uid, 'driver', v_rec.payout_total, 'EGP', 'bank_transfer',
       'driver-settlement', 'approved',
       'Driver earnings payout (period ends ' || p_period_end::text || ') - auto-approved by the payout run')
    RETURNING id INTO v_settlement_id;

    UPDATE public.platform_commissions
       SET status = 'settled',
           settlement_id = v_settlement_id,
           fulfilled_at = now(),
           updated_at = now()
     WHERE id = ANY(v_ids)
       AND status = 'computed'
       AND settlement_id IS NULL;
    GET DIAGNOSTICS v_settled = ROW_COUNT;

    IF v_settled <> v_expected THEN
      RAISE EXCEPTION '819: settled % rows but summed % for member %; refusing to record a payout that does not match its rows',
        v_settled, v_expected, v_rec.driver_uid USING ERRCODE = 'P0001';
    END IF;

    INSERT INTO public.notifications (user_id, title, body, type, data, idempotency_key)
    VALUES (
      v_rec.driver_uid,
      'Payout approved',
      'A payout of ' || to_char(v_rec.payout_total, 'FM999999999999990.00') || ' EGP covering ' ||
        v_settled || ' commission row(s) was approved and is being transferred to your account.',
      'settlement_approved',
      jsonb_build_object('settlement_id', v_settlement_id, 'amount', v_rec.payout_total,
        'currency', 'EGP', 'commissions', v_settled, 'deep_link', '/earnings'),
      'settlement_approved:' || v_settlement_id::text)
    ON CONFLICT DO NOTHING;

    v_drivers := v_drivers + 1;
    v_commissions := v_commissions + v_settled;
  END LOOP;

  -- 819: an unpaid group is reported to the people who can fix it, not left silent.
  IF jsonb_array_length(v_blocked) > 0 THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, idempotency_key)
    SELECT u.id,
      'Payout blocked: unexpected currency',
      'A driver payout was not created because its commission rows are in a currency other than EGP. ' ||
      'Nothing was paid. Fix the rows, then run the payout again.',
      'payout_currency_blocked',
      jsonb_build_object('blocked', v_blocked, 'deep_link', '/admin/finance'),
      'payout_currency_blocked:' || to_char(now(), 'YYYYMMDDHH24')
      FROM public.users u
     WHERE u.role = 'owner'
    ON CONFLICT DO NOTHING;
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'reason', CASE WHEN v_drivers = 0 AND jsonb_array_length(v_blocked) = 0 THEN 'NO_PENDING' ELSE 'OK' END,
    'period_end', p_period_end,
    'drivers', v_drivers,
    'commissions', v_commissions,
    'blocked', v_blocked,
    'admin_id', v_admin);
END;
$function$;

-- ─── 5, 6. record the transfer, and tell the captain ───────────────────────
CREATE OR REPLACE FUNCTION public.mark_settlement_paid(p_settlement_id uuid, p_transfer_reference text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  s public.platform_settlements;
  v_ref text := NULLIF(btrim(COALESCE(p_transfer_reference, '')), '');
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  SELECT * INTO s FROM public.platform_settlements
   WHERE id = p_settlement_id FOR UPDATE;
  IF s IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF s.status <> 'approved' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_PROCESSED', 'status', s.status);
  END IF;
  IF v_ref IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REFERENCE');
  END IF;

  UPDATE public.platform_settlements
     SET status = 'paid', paid_at = now(), paid_by = auth.uid(), transfer_reference = v_ref
   WHERE id = s.id;

  IF s.member_id IS NOT NULL THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, idempotency_key)
    VALUES (
      s.member_id,
      'Payout sent',
      'Your payout of ' || to_char(s.amount, 'FM999999999999990.00') || ' ' || s.currency ||
        ' was transferred. Transfer reference: ' || v_ref || '.',
      'settlement_paid',
      jsonb_build_object('settlement_id', s.id, 'amount', s.amount, 'currency', s.currency,
        'transfer_reference', v_ref, 'deep_link', '/earnings'),
      'settlement_paid:' || s.id::text)
    ON CONFLICT DO NOTHING;
  END IF;

  PERFORM public.write_audit('SETTLEMENT_PAID', 'platform_settlements', s.id::text,
    jsonb_build_object('amount', s.amount, 'currency', s.currency, 'payout_type', s.payout_type,
      'member_id', s.member_id, 'transfer_reference', v_ref));

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'settlement_id', s.id,
    'amount', s.amount, 'currency', s.currency, 'transfer_reference', v_ref);
END;
$function$;
REVOKE ALL ON FUNCTION public.mark_settlement_paid(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_settlement_paid(uuid,text) TO authenticated, postgres, service_role;

-- ─── postchecks ────────────────────────────────────────────────────────────
DO $a2$
DECLARE
  v_fin text;
  v_mp text;
BEGIN
  SELECT prosrc INTO v_fin FROM pg_proc
   WHERE oid = 'public.finalize_driver_earnings(timestamptz)'::regprocedure;
  IF position('array_agg(pc.id' in v_fin) = 0
     OR position('819: settled % rows but summed %' in v_fin) = 0
     OR position('''approved''' in v_fin) = 0
     OR position('settlement_approved:' in v_fin) = 0
     OR position('_payout_system_uid' in v_fin) = 0
     OR position('lower(COALESCE(v_rec.currency' in v_fin) = 0 THEN
    RAISE EXCEPTION '819 A2: the installed finalize_driver_earnings is missing part of the fix';
  END IF;
  SELECT prosrc INTO v_mp FROM pg_proc
   WHERE oid = 'public.mark_settlement_paid(uuid,text)'::regprocedure;
  IF v_mp IS NULL OR position('SETTLEMENT_PAID' in v_mp) = 0 THEN
    RAISE EXCEPTION '819 A2: mark_settlement_paid was not installed';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.users WHERE id = public._payout_system_uid()) THEN
    RAISE EXCEPTION '819 A2: the payout system actor row is missing';
  END IF;
  IF EXISTS (SELECT 1 FROM auth.users WHERE id = public._payout_system_uid()) THEN
    RAISE EXCEPTION '819 A2: the payout system actor has an auth row, which would make it a login';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conname = 'platform_settlements_status_check'
       AND conrelid = 'public.platform_settlements'::regclass
       AND position('paid' in pg_get_constraintdef(oid)) > 0) THEN
    RAISE EXCEPTION '819 A2: the settlement status check does not allow paid';
  END IF;
END $a2$;

-- =====================================================================================
-- A3. The system sentinel is not a person: no admin surface may list, count, or notify it.
--
-- The sentinel exists so a trusted server path can name an actor. Each surface below reads
-- public.users with no owner filter, so each would have shown it: admin_list_users would have
-- listed it as a member, admin_dashboard_metrics / get_admin_analytics / platform_kpi_summary
-- would have counted it as a member, member_ops_list and list_members would have listed it, and
-- admin_broadcast_notification would have pushed a notification to an address that does not exist.
--
-- One predicate everywhere: public._payout_system_uid(). The day the id changes, or a second
-- system row arrives, one edit covers all seven surfaces.
--
-- Counts are excluded by scoping the relation rather than ANDing a predicate onto an existing
-- condition, so an existing `WHERE a OR b` cannot swallow it through precedence. Each anchor must
-- match exactly the number of times counted here, or this migration aborts before writing.
-- The subquery aliases differ per anchor (u, mbr) so that every patched text is unique and the
-- rollback can reverse each one without ambiguity.
-- =====================================================================================
DO $a3$
DECLARE
  r record;
  v_def text;
  v_hits int;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('public.admin_list_users', 'AND public._admin_member_scope(u.id)', 'AND u.id <> public._payout_system_uid() AND public._admin_member_scope(u.id)', 2),
    ('public.admin_dashboard_metrics', 'count(*) FROM public.users u WHERE ', 'count(*) FROM (SELECT * FROM public.users WHERE id <> public._payout_system_uid()) u WHERE ', 3),
    ('public.admin_dashboard_metrics', 'count(*) FROM public.users WHERE ', 'count(*) FROM (SELECT * FROM public.users WHERE id <> public._payout_system_uid()) mbr WHERE ', 2),
    ('public.admin_dashboard_metrics', 'count(*) FROM public.users)', 'count(*) FROM (SELECT * FROM public.users WHERE id <> public._payout_system_uid()) mbr)', 1),
    ('public.get_admin_analytics', 'COUNT(*) FROM public.users WHERE ', 'COUNT(*) FROM (SELECT * FROM public.users WHERE id <> public._payout_system_uid()) u WHERE ', 1),
    ('public.get_admin_analytics', 'COUNT(*) FROM public.users)', 'COUNT(*) FROM (SELECT * FROM public.users WHERE id <> public._payout_system_uid()) u)', 1),
    ('public.platform_kpi_summary', 'count(*) FROM users u WHERE ', 'count(*) FROM (SELECT * FROM users WHERE id <> public._payout_system_uid()) u WHERE ', 13),
    ('public.admin_broadcast_notification', $q$  FROM public.users u
  WHERE (p_target_user_id IS NULL OR u.id = p_target_user_id)$q$, $q$  FROM public.users u
  WHERE u.id <> public._payout_system_uid()
    AND (p_target_user_id IS NULL OR u.id = p_target_user_id)$q$, 1),
    ('public.list_members', '   WHERE (p_search IS NULL', $q$   WHERE u.id <> public._payout_system_uid()
     AND (p_search IS NULL$q$, 1),
    ('public.member_ops_list', '   WHERE (p_search IS NULL', $q$   WHERE u.id <> public._payout_system_uid()
     AND (p_search IS NULL$q$, 1)
  ) AS t(fn, old_txt, new_txt, want)
  LOOP
    v_def := pg_get_functiondef(r.fn::regprocedure);
    IF position(r.new_txt in v_def) > 0 THEN
      CONTINUE;  -- this anchor is already patched
    END IF;
    v_hits := (length(v_def) - length(replace(v_def, r.old_txt, ''))) / length(r.old_txt);
    IF v_hits <> r.want THEN
      RAISE EXCEPTION '819 A3: % anchor matched % times, expected %', r.fn, v_hits, r.want;
    END IF;
    EXECUTE replace(v_def, r.old_txt, r.new_txt);
  END LOOP;
END $a3$;

-- Postcheck: no old anchor survives, and every new one is present exactly as many times as the
-- anchor it replaced. Aborts loudly rather than leaving a surface half-patched.
DO $a4$
DECLARE
  r record;
  v_def text;
  v_left int;
  v_new int;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('public.admin_list_users', 'AND public._admin_member_scope(u.id)', 'AND u.id <> public._payout_system_uid() AND public._admin_member_scope(u.id)', 2),
    ('public.admin_dashboard_metrics', 'count(*) FROM public.users u WHERE ', 'count(*) FROM (SELECT * FROM public.users WHERE id <> public._payout_system_uid()) u WHERE ', 3),
    ('public.admin_dashboard_metrics', 'count(*) FROM public.users WHERE ', 'count(*) FROM (SELECT * FROM public.users WHERE id <> public._payout_system_uid()) mbr WHERE ', 2),
    ('public.admin_dashboard_metrics', 'count(*) FROM public.users)', 'count(*) FROM (SELECT * FROM public.users WHERE id <> public._payout_system_uid()) mbr)', 1),
    ('public.get_admin_analytics', 'COUNT(*) FROM public.users WHERE ', 'COUNT(*) FROM (SELECT * FROM public.users WHERE id <> public._payout_system_uid()) u WHERE ', 1),
    ('public.get_admin_analytics', 'COUNT(*) FROM public.users)', 'COUNT(*) FROM (SELECT * FROM public.users WHERE id <> public._payout_system_uid()) u)', 1),
    ('public.platform_kpi_summary', 'count(*) FROM users u WHERE ', 'count(*) FROM (SELECT * FROM users WHERE id <> public._payout_system_uid()) u WHERE ', 13),
    ('public.admin_broadcast_notification', $q$  FROM public.users u
  WHERE (p_target_user_id IS NULL OR u.id = p_target_user_id)$q$, $q$  FROM public.users u
  WHERE u.id <> public._payout_system_uid()
    AND (p_target_user_id IS NULL OR u.id = p_target_user_id)$q$, 1),
    ('public.list_members', '   WHERE (p_search IS NULL', $q$   WHERE u.id <> public._payout_system_uid()
     AND (p_search IS NULL$q$, 1),
    ('public.member_ops_list', '   WHERE (p_search IS NULL', $q$   WHERE u.id <> public._payout_system_uid()
     AND (p_search IS NULL$q$, 1)
  ) AS t(fn, old_txt, new_txt, want)
  LOOP
    v_def := pg_get_functiondef(r.fn::regprocedure);
    v_left := (length(v_def) - length(replace(v_def, r.old_txt, ''))) / length(r.old_txt);
    v_new  := (length(v_def) - length(replace(v_def, r.new_txt, ''))) / length(r.new_txt);
    IF v_left <> 0 OR v_new <> r.want THEN
      RAISE EXCEPTION '819 A4: % has % unpatched anchors and % patched (expected % patched, 0 left)', r.fn, v_left, v_new, r.want;
    END IF;
  END LOOP;
END $a4$;
