-- 1046_finalize_driver_earnings_boundary.sql
--
-- Replaces public.finalize_driver_earnings so that the amount a driver is paid
-- and the set of commissions marked settled come from ONE statement, and so
-- that a mixed-currency period produces one payout per currency per member
-- instead of one payout per member carrying min(currency).
--
-- The defect this closes. The shipped body computes the payout total in the
-- loop's SELECT (SUM(pc.net_amount) over rows that are 'computed', unlinked and
-- created before p_period_end) and then re-runs that same predicate in a second
-- statement, the UPDATE that marks rows settled. Under READ COMMITTED those are
-- two statements with two snapshots, so a commission committed in the window
-- between them is marked settled by a payout that does not carry its money: the
-- row says settled, the driver is never paid for it, and nothing in the ledger
-- records the difference.
--
-- Measured on PG 16.2 against the shipped body installed verbatim from
-- supabase/migrations/000_baseline.sql:9129: one driver, one computed
-- commission of 100.00, one commission of 50.00 committed in the window.
-- Result: payout 100.00, two rows marked settled, 150.00 behind them. The 50.00
-- row is 'settled' with a settlement_id and appears in no payout. On the body
-- this file installs, the same case pays 100.00, marks one row, and leaves the
-- 50.00 commission 'computed' and payable on the next run.
--
-- The ordinary case is unchanged: with nothing committed in the window, the
-- shipped body and this one produce identical output (100.00, one row marked,
-- 100.00 behind it). This file changes no existing payout.
--
-- A mixed-currency period now produces one payout per currency rather than one
-- payout per member: with 100.00 EGP and 50.00 USD computed for one driver, the
-- shipped body pays a single 150.00 labelled EGP, and this one pays 100.00 EGP
-- and 50.00 USD. A bank transfer carrying one currency's amount under another's
-- label is reconciled by a person, months later.
--
-- The refusal. SETTLEMENT_MARK_MISMATCH aborts the whole run when the number of
-- rows the UPDATE marked is not the number of commissions the payout was
-- written for, and its message names both counts so a reader can tell one row
-- from all of them. The advisory lock this function takes is what makes that
-- state unreachable today; the assertion is what speaks if anyone removes the
-- lock. The lock makes the refusal informative, not load-bearing for the money:
-- the amount and the settled set are the same statement either way.
--
-- Drift guard. The body this file replaces is the shipped one, baseline
-- 000_baseline.sql:9129; no migration after 000 replaces it (grepped across
-- supabase/migrations on master 398b9f3c, 2026-12-07). Its prosrc was measured
-- in the harness at md5 86e71a325a1bb7623a40501e0a3e74f6, length 2822, by two
-- independent methods that agree: a pg_proc read after installing the baseline
-- slice, and an offline md5 of that slice. A body that does not match aborts
-- this file by name before anything is replaced.
--
-- Approved by main 10:56:32 EET 2026-12-07: number 1046, the refusal shape, and
-- the currency grouping.

do $verify$
declare
  v_md5  text;
  v_len  int;
  v_def  boolean;
  v_cfg  text;
  v_acl  text;
begin
  select md5(p.prosrc), length(p.prosrc), p.prosecdef,
         coalesce(array_to_string(p.proconfig, ','), ''),
         coalesce(array_to_string(p.proacl, ' '), '')
    into v_md5, v_len, v_def, v_cfg, v_acl
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public'
     and p.proname = 'finalize_driver_earnings'
     and pg_get_function_identity_arguments(p.oid) = 'p_period_end timestamp with time zone';

  if v_md5 is null then
    raise exception '1046 aborted: public.finalize_driver_earnings(p_period_end timestamptz) is absent, so this file has nothing to replace.';
  end if;

  if v_md5 <> '86e71a325a1bb7623a40501e0a3e74f6' or v_len <> 2822 then
    raise exception '1046 aborted: the body of public.finalize_driver_earnings is not the one this file was written against (md5 %, length %; expected 86e71a325a1bb7623a40501e0a3e74f6, 2822). Read the current body before replacing it.', v_md5, v_len;
  end if;

  if not v_def then
    raise exception '1046 aborted: public.finalize_driver_earnings is not SECURITY DEFINER, and this file replaces it as one.';
  end if;

  if v_cfg <> 'search_path=public, pg_temp' then
    raise exception '1046 aborted: public.finalize_driver_earnings has search_path %, not the pinned public, pg_temp.', v_cfg;
  end if;

  if v_acl not like '%authenticated=X%'
     or v_acl not like '%service_role=X%'
     or position(' =X' in ' ' || v_acl) > 0 then
    raise exception '1046 aborted: the EXECUTE grants on public.finalize_driver_earnings are not the shipped ones (authenticated and service_role hold it, PUBLIC does not). Found: %', v_acl;
  end if;
end;
$verify$;

create or replace function public.finalize_driver_earnings(p_period_end timestamp with time zone default now())
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public', 'pg_temp'
as $function$
DECLARE
  v_uid       uuid := auth.uid();
  v_settlement_id uuid;
  v_drivers   int := 0;
  v_commissions int := 0;
  v_marked    int;
  v_expected  int;
  v_rec       record;
BEGIN
  -- A NULL uid is the trusted system path (service_role / pg_cron). anon is
  -- blocked outright by the REVOKE ... FROM anon grant on this function. An
  -- authenticated (non-null uid) caller must hold owner or SETTLE.
  IF v_uid IS NOT NULL
     AND NOT (public._is_owner_uid(v_uid) OR public.has_permission('SETTLE', NULL)) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'FORBIDDEN');
  END IF;

  IF p_period_end IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_PERIOD');
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext('delwaqty_finalize_driver_earnings'));

  -- 1046: the amount and the set of rows it pays for are taken from ONE
  -- statement, and the rows are settled by primary key. The ids in
  -- commission_ids are exactly the rows whose net_amount is in payout_total.
  -- currency is grouped rather than min()'d, so a payout never carries one
  -- currency's amount under another currency's label.
  FOR v_rec IN
    SELECT pc.member_id AS driver_uid,
           d.id        AS driver_id,
           d.user_id,
           SUM(pc.net_amount)::numeric AS payout_total,
           pc.currency AS currency,
           array_agg(pc.id ORDER BY pc.id) AS commission_ids
      FROM public.platform_commissions pc
      JOIN public.drivers d ON d.user_id = pc.member_id
     WHERE pc.status IN ('computed')
       AND pc.settlement_id IS NULL
       AND pc.created_at < p_period_end
     GROUP BY pc.member_id, d.id, d.user_id, pc.currency
     ORDER BY pc.member_id, pc.currency
  LOOP
    IF v_rec.payout_total <= 0 THEN
      CONTINUE;
    END IF;

    v_expected := cardinality(v_rec.commission_ids);

    INSERT INTO public.platform_settlements
      (admin_id, member_id, payout_type, amount, currency, payment_method,
       reference, status, message)
    VALUES
      (v_uid, v_rec.driver_uid, 'driver', v_rec.payout_total,
       COALESCE(v_rec.currency, 'EGP'), 'bank_transfer',
       'driver-settlement', 'pending',
       'Driver earnings payout (period ends ' || p_period_end::text || ')')
    RETURNING id INTO v_settlement_id;

    UPDATE public.platform_commissions
       SET status = 'settled',
           settlement_id = v_settlement_id,
           fulfilled_at = now(),
           updated_at = now()
     WHERE id = ANY (v_rec.commission_ids)
       AND status IN ('computed')
       AND settlement_id IS NULL;
    GET DIAGNOSTICS v_marked = ROW_COUNT;

    -- The payout above is already written for the full sum of the ids taken in
    -- the loop's statement. If a row could not be marked, that payout carries
    -- money for a commission that is not settled, so refuse the whole run
    -- rather than pay a total nobody can account for.
    IF v_marked <> v_expected THEN
      RAISE EXCEPTION 'SETTLEMENT_MARK_MISMATCH driver % currency %: the payout was written for % commissions but % were marked settled',
        v_rec.driver_uid, COALESCE(v_rec.currency, 'EGP'), v_expected, v_marked
        USING ERRCODE = 'P0001';
    END IF;

    v_drivers := v_drivers + 1;
    v_commissions := v_commissions + v_marked;
  END LOOP;

  RETURN jsonb_build_object(
    'ok', true,
    'reason', CASE WHEN v_drivers = 0 THEN 'NO_PENDING' ELSE 'OK' END,
    'period_end', p_period_end,
    'drivers', v_drivers,
    'commissions', v_commissions
  );
END;
$function$;

do $pins$
declare
  v_md5 text;
  v_len int;
  v_def boolean;
  v_cfg text;
  v_acl text;
begin
  select md5(p.prosrc), length(p.prosrc), p.prosecdef,
         coalesce(array_to_string(p.proconfig, ','), ''),
         coalesce(array_to_string(p.proacl, ' '), '')
    into v_md5, v_len, v_def, v_cfg, v_acl
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public'
     and p.proname = 'finalize_driver_earnings'
     and pg_get_function_identity_arguments(p.oid) = 'p_period_end timestamp with time zone';

  if v_md5 <> 'c99f90ed2b13f8b17dbe6b88558bdc8b' or v_len <> 3507 then
    raise exception '1046 post-pin failed: the installed body is md5 %, length %, not the one this file wrote (c99f90ed2b13f8b17dbe6b88558bdc8b, 3507).', v_md5, v_len;
  end if;

  if not v_def or v_cfg <> 'search_path=public, pg_temp' then
    raise exception '1046 post-pin failed: SECURITY DEFINER is % and search_path is %, and the replacement must restate both.', v_def, v_cfg;
  end if;

  if v_acl not like '%authenticated=X%'
     or v_acl not like '%service_role=X%'
     or position(' =X' in ' ' || v_acl) > 0 then
    raise exception '1046 post-pin failed: the EXECUTE grants changed across the replacement. Found: %', v_acl;
  end if;
end;
$pins$;
