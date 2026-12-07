-- 1048_withdrawal_caps.sql
--
-- Captain cash withdrawal caps: 5,000 per request and 10,000 per Cairo day, with
-- approval of a captain's withdrawal reserved to the owner. The owner's decision of
-- 2026-12-07, in his words: 5,000 per request, 10,000 per day, the refusal carries
-- the limit, and the approval is the owner's alone.
--
-- What exists today. request_withdrawal (231_driver_stats_cairo_timezone.sql:224)
-- checks only that the amount is positive and within the ledger sum, then debits at
-- request time; there is no ceiling of any kind. admin_review_withdrawal
-- (887_admin_review_withdrawal_region.sql:57) approves with
-- has_permission('FINANCIAL_SETTLEMENT_APPROVE', region), which lets the owner
-- through and also lets any admin holding an explicit grant through.
--
-- Enforced at BOTH ends, the way 1023 enforces the merchant cap:
--   * request_withdrawal refuses the request, so a captain never creates one that
--     cannot be approved.
--   * admin_review_withdrawal refuses the approval, so a request created before this
--     migration, or by any path that bypasses the request RPC, is still capped.
--
-- The day is Cairo's, not the server's: _withdrawal_day_start() is today's midnight
-- in Africa/Cairo as a timestamptz, the same expression as 1023_admin_payout_caps.sql
-- (the merchant cap) and 231_driver_stats_cairo_timezone.sql:37-45. That makes this
-- the third use of one expression rather than a second implementation of the
-- boundary; there is deliberately no shared helper, because a helper both caps depend
-- on would let a change to a money boundary land without either cap's test changing.
-- The sum counts every request that is neither rejected nor cancelled: a pending
-- request that did not count would let two requests each sit under the cap and both
-- be approved, which is the exact thing the cap exists to stop.
--
-- The numbers live in functions, not in a table, on purpose: a money cap that can be
-- changed by an UPDATE is a cap with no history, and changing it should be a
-- migration with a date on it.
--
-- Owner only, in one direction. FINANCIAL_SETTLEMENT_APPROVE keeps every meaning it
-- has on every other money move; this path adds _is_owner_uid() under the existing
-- _is_country_admin_uid() gate, the same shape as 1022's gate on the merchant payout
-- path. Nothing is removed from the permission catalogue.
--
-- OWED, named rather than fixed here: request_withdrawal takes p_amount double
-- precision, so money is compared and stored through floating point. This file
-- compares in numeric so the cap arithmetic is exact, but the parameter type stays
-- as it is: changing it is a signature change that breaks every caller and has to
-- move with the app in the same release, which is a different piece of work from a
-- cap. A caps migration that also changes a money type is a diff nobody can review.
--
-- Drift guard. The bodies this file replaces are the two named above, measured in the
-- tree on master 398b9f3c, 2026-12-07: request_withdrawal md5 4ad53e91e3850150571c7165b85d5cc7 length
-- 1193, admin_review_withdrawal md5 4f055e867be9e03b0bbf524332c2ee74 length 5109.
-- A body that does not match aborts this file by name before anything is replaced. It
-- depends on nothing outside the baseline: no other migration is required first.
--
-- Approved by main 10:58:27 and 10:59:03 EET 2026-12-07, including the two distinct
-- approval-side refusal codes and withdrawal_limits() being readable by the captain.

-- ─── the numbers, in one place ────────────────────────────────────────────
create or replace function public._withdrawal_request_limit()
returns numeric language sql immutable set search_path to 'public', 'pg_temp' as $$
  select 5000::numeric
$$;
create or replace function public._withdrawal_daily_limit()
returns numeric language sql immutable set search_path to 'public', 'pg_temp' as $$
  select 10000::numeric
$$;

-- ─── today, in Cairo ──────────────────────────────────────────────────────
-- date_trunc on a timestamp without zone, then back to timestamptz, is the only form
-- that gives Cairo's midnight rather than the server's: the server runs in UTC and a
-- bare date_trunc('day', now()) would cut the day at 02:00 or 03:00 Cairo time
-- depending on DST. Identical to 1023_admin_payout_caps.sql and 231:37-45.
create or replace function public._withdrawal_day_start()
returns timestamptz language sql stable set search_path to 'public', 'pg_temp' as $$
  select date_trunc('day', now() at time zone 'Africa/Cairo') at time zone 'Africa/Cairo'
$$;

-- Every request that is neither rejected nor cancelled, from Cairo midnight to now.
create or replace function public._withdrawal_daily_used(p_driver_id uuid)
returns numeric language sql stable security definer set search_path to 'public', 'pg_temp' as $$
  select coalesce(sum(r.amount), 0)::numeric
    from public.withdrawal_requests r
   where r.driver_id = p_driver_id
     and r.created_at >= public._withdrawal_day_start()
     and r.status not in ('rejected', 'cancelled')
$$;

revoke all on function public._withdrawal_request_limit() from public, anon, authenticated;
revoke all on function public._withdrawal_daily_limit() from public, anon, authenticated;
revoke all on function public._withdrawal_day_start() from public, anon, authenticated;
revoke all on function public._withdrawal_daily_used(uuid) from public, anon, authenticated;
grant execute on function public._withdrawal_request_limit() to postgres, service_role;
grant execute on function public._withdrawal_daily_limit() to postgres, service_role;
grant execute on function public._withdrawal_day_start() to postgres, service_role;
grant execute on function public._withdrawal_daily_used(uuid) to postgres, service_role;

-- ─── what a captain may see before he taps ────────────────────────────────
-- The cap binds him, so he is the one who needs to see it: the two limits and what he
-- has already used today, so the app can say what is left instead of a refusal the
-- app could have predicted. It returns the caller's own numbers only - there is no
-- driver argument, so it cannot be asked about anyone else.
create or replace function public.withdrawal_limits()
returns jsonb language plpgsql stable security definer set search_path to 'public', 'pg_temp' as $function$
DECLARE
  v_driver uuid;
  v_used   numeric;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;

  SELECT id INTO v_driver FROM public.drivers WHERE user_id = auth.uid();
  IF v_driver IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_DRIVER');
  END IF;

  v_used := public._withdrawal_daily_used(v_driver);
  RETURN jsonb_build_object(
    'ok', true,
    'per_request', public._withdrawal_request_limit(),
    'per_day', public._withdrawal_daily_limit(),
    'used_today', v_used,
    'remaining_today', greatest(public._withdrawal_daily_limit() - v_used, 0),
    'day_start', public._withdrawal_day_start());
END;
$function$;
revoke all on function public.withdrawal_limits() from public, anon;
grant execute on function public.withdrawal_limits() to authenticated, postgres, service_role;

-- ─── pre-image guard ──────────────────────────────────────────────────────
do $verify$
declare
  v_rw_md5 text;  v_rw_len int;
  v_ar_md5 text;  v_ar_len int;
begin
  select md5(p.prosrc), length(p.prosrc) into v_rw_md5, v_rw_len
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname = 'request_withdrawal'
     and pg_get_function_identity_arguments(p.oid) = 'p_driver_id uuid, p_amount double precision, p_method text';
  select md5(p.prosrc), length(p.prosrc) into v_ar_md5, v_ar_len
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname = 'admin_review_withdrawal'
     and pg_get_function_identity_arguments(p.oid) = 'p_request_id uuid, p_approve boolean, p_reason text';

  if v_rw_md5 is null or v_ar_md5 is null then
    raise exception '1048 aborted: request_withdrawal or admin_review_withdrawal is absent, so this file has nothing to cap.';
  end if;
  if v_rw_md5 <> '4ad53e91e3850150571c7165b85d5cc7' or v_rw_len <> 1193 then
    raise exception '1048 aborted: request_withdrawal is md5 %, length %, not the body this file was written against (4ad53e91e3850150571c7165b85d5cc7, 1193). Read the current body before capping it.', v_rw_md5, v_rw_len;
  end if;
  if v_ar_md5 <> '4f055e867be9e03b0bbf524332c2ee74' or v_ar_len <> 5109 then
    raise exception '1048 aborted: admin_review_withdrawal is md5 %, length %, not the body this file was written against (4f055e867be9e03b0bbf524332c2ee74, 5109). Read the current body before capping it.', v_ar_md5, v_ar_len;
  end if;
end;
$verify$;

-- ─── request_withdrawal: the request end of the cap ───────────────────────
create or replace function public.request_withdrawal(p_driver_id uuid, p_amount double precision, p_method text default 'bank'::text)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public', 'pg_temp'
as $function$
DECLARE
  v_owner   uuid;
  v_balance numeric;
  v_used    numeric;   -- 1048: today's committed total, Cairo day
  v_id      uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('success', false, 'reason', 'unauthenticated');
  END IF;

  SELECT user_id INTO v_owner FROM public.drivers WHERE id = p_driver_id FOR UPDATE;
  IF v_owner IS NULL THEN
    RETURN jsonb_build_object('success', false, 'reason', 'driver_not_found');
  END IF;
  IF v_owner IS DISTINCT FROM auth.uid() THEN
    RETURN jsonb_build_object('success', false, 'reason', 'forbidden');
  END IF;

  SELECT COALESCE(SUM(amount), 0) INTO v_balance FROM public.driver_earnings WHERE driver_id = p_driver_id;
  IF p_amount IS NULL OR p_amount <= 0 OR p_amount::numeric > v_balance THEN
    RETURN jsonb_build_object('success', false, 'reason', 'insufficient_balance');
  END IF;

  -- 1048: the caps. Compared in numeric because p_amount is double precision; the
  -- storage type is named as owed in this migration's header. Each refusal carries
  -- the limit it hit, so the app renders the number the RPC enforced.
  IF p_amount::numeric > public._withdrawal_request_limit() THEN
    RETURN jsonb_build_object('success', false, 'reason', 'LIMIT_PER_REQUEST',
                              'limit', public._withdrawal_request_limit(),
                              'amount', p_amount::numeric);
  END IF;

  v_used := public._withdrawal_daily_used(p_driver_id);
  IF v_used + p_amount::numeric > public._withdrawal_daily_limit() THEN
    RETURN jsonb_build_object('success', false, 'reason', 'LIMIT_PER_DAY',
                              'limit', public._withdrawal_daily_limit(),
                              'used', v_used,
                              'remaining', GREATEST(public._withdrawal_daily_limit() - v_used, 0),
                              'amount', p_amount::numeric);
  END IF;

  INSERT INTO public.withdrawal_requests (driver_id, amount, status, method)
  VALUES (p_driver_id, p_amount, 'pending', p_method)
  RETURNING id INTO v_id;

  INSERT INTO public.driver_earnings (driver_id, type, amount, description)
  VALUES (p_driver_id, 'withdrawal', -p_amount, 'Withdrawal request');

  UPDATE public.drivers SET earnings_balance = v_balance - p_amount WHERE id = p_driver_id;

  RETURN jsonb_build_object('success', true, 'withdrawal_id', v_id);
END;
$function$;

-- ─── admin_review_withdrawal: the approval end, and owner only ────────────
CREATE OR REPLACE FUNCTION public.admin_review_withdrawal(p_request_id uuid, p_approve boolean, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_req public.withdrawal_requests%ROWTYPE;
  v_driver_id uuid;
  v_driver public.drivers%ROWTYPE;
  v_used   numeric;   -- 1048: today's committed total, Cairo day
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- 1048 owner-only: the owner's decision of 2026-12-07. Approving or rejecting a
  -- captain's withdrawal is his alone. FINANCIAL_SETTLEMENT_APPROVE keeps every
  -- meaning it has on every other money move; this path is narrower on purpose, so
  -- the permission model stays coherent instead of being redefined here. Same
  -- shape as 1022's gate on the merchant payout path.
  IF NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- 601 (H1): approving or rejecting a withdrawal moves driver money, so it
  -- needs the financial-settlement approve permission (has_permission lets
  -- the owner through; any other admin needs an explicit grant), exactly
  -- like admin_review_payout (557).
  -- 805: the region of the captain whose money moves. A NULL region on the
  -- account falls back to the root region (country scope), so a root-scoped
  -- grant satisfies it and a governorate-scoped grant does not. Refuse only
  -- when even the root cannot be resolved; never pass NULL to has_permission,
  -- because 648 treats a NULL region as "any grant row counts".
  IF public._withdrawal_request_region(p_request_id) IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REGION_UNRESOLVED');
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', public._withdrawal_request_region(p_request_id)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_approve IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_DECISION');
  END IF;
  -- A rejection without a reason leaves the driver (and the audit row)
  -- with no explanation for why their held money was returned.
  IF NOT p_approve AND (p_reason IS NULL OR btrim(p_reason) = '') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_REQUIRED');
  END IF;

  -- Lock order (423): drivers row FIRST, request row second, so a review
  -- and a concurrent new request serialize instead of deadlocking.
  SELECT r.driver_id INTO v_driver_id
    FROM public.withdrawal_requests r WHERE r.id = p_request_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  SELECT * INTO v_driver FROM public.drivers WHERE id = v_driver_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;

  SELECT * INTO v_req FROM public.withdrawal_requests
   WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND OR v_req.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  IF v_req.driver_id IS DISTINCT FROM v_driver_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DRIVER_RETARGETED');
  END IF;
  -- 601 (H1): the driver must never review their own withdrawal, even when
  -- they also hold the settlement-approve permission.
  IF v_driver.user_id = auth.uid() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SELF_REVIEW_NOT_ALLOWED');
  END IF;

  -- 1048: the approval end of the cap, so a request created before this migration,
  -- or by any path that bypasses request_withdrawal, is still capped. It runs after
  -- the INVALID_STATE and idempotent-retry branch above, so a retry of an
  -- already-decided request is never refused by its own row.
  --
  -- Two different refusals, because they are two different situations and an admin
  -- who sees one as the other waits a day and gets the same answer:
  --   LIMIT_PER_REQUEST_NOW - this request is above the per-request cap, which means
  --     it predates the cap (or bypassed the RPC). Waiting does not fix it.
  --   LIMIT_PER_DAY - the day is full under the rules now in force.
  IF p_approve THEN
    IF v_req.amount > public._withdrawal_request_limit() THEN
      RETURN jsonb_build_object('ok', false, 'code', 'LIMIT_PER_REQUEST_NOW',
                                'limit', public._withdrawal_request_limit(),
                                'request_amount', v_req.amount);
    END IF;
    v_used := public._withdrawal_daily_used(v_req.driver_id);
    IF v_used > public._withdrawal_daily_limit() THEN
      RETURN jsonb_build_object('ok', false, 'code', 'LIMIT_PER_DAY',
                                'limit', public._withdrawal_daily_limit(),
                                'used', v_used,
                                'request_amount', v_req.amount);
    END IF;
    UPDATE public.withdrawal_requests
       SET status = 'approved', processed_at = now(),
           reviewed_by = auth.uid(), rejection_reason = NULL
     WHERE id = p_request_id;
    PERFORM public.log_admin_action(
      'WITHDRAWAL_APPROVED', 'withdrawal_request', p_request_id::text, NULL,
      jsonb_build_object('amount', v_req.amount, 'driver_id', v_req.driver_id),
      p_reason, 'GLOBAL');
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (v_driver.user_id, 'Withdrawal approved',
      'Your withdrawal request was approved.', 'withdrawal',
      jsonb_build_object('withdrawal_request_id', p_request_id, 'amount', v_req.amount, 'status', 'approved'), true);
  ELSE
    -- 601 (H1): the request-time hold is reversed here. request_withdrawal
    -- (423) deducted the amount up front (negative driver_earnings row +
    -- drivers.earnings_balance); until this migration a rejection left the
    -- money deducted with no coded path to return it. The compensating
    -- row restores the ledger, and the cached balance is recomputed from
    -- the ledger (the same SUM definition 423 uses for its balance check).
    INSERT INTO public.driver_earnings (driver_id, type, amount, description)
    VALUES (v_req.driver_id, 'withdrawal', v_req.amount,
            'Withdrawal request rejected: hold released (' || p_request_id::text || ')');
    UPDATE public.drivers
       SET earnings_balance = public._driver_withdrawable_balance(v_req.driver_id)
     WHERE id = v_req.driver_id;
    UPDATE public.withdrawal_requests
       SET status = 'rejected', processed_at = now(),
           reviewed_by = auth.uid(), rejection_reason = btrim(p_reason)
     WHERE id = p_request_id;
    PERFORM public.log_admin_action(
      'WITHDRAWAL_REJECTED', 'withdrawal_request', p_request_id::text, NULL,
      jsonb_build_object('amount', v_req.amount, 'driver_id', v_req.driver_id),
      p_reason, 'GLOBAL');
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (v_driver.user_id, 'Withdrawal rejected',
      btrim(p_reason), 'withdrawal',
      jsonb_build_object('withdrawal_request_id', p_request_id, 'amount', v_req.amount, 'status', 'rejected'), true);
  END IF;
  RETURN jsonb_build_object('ok', true);
END;
$function$
;

-- ─── post-image pins ──────────────────────────────────────────────────────
do $pins$
declare
  v_rw_md5 text;  v_rw_len int;
  v_ar_md5 text;  v_ar_len int;
begin
  select md5(p.prosrc), length(p.prosrc) into v_rw_md5, v_rw_len
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname = 'request_withdrawal'
     and pg_get_function_identity_arguments(p.oid) = 'p_driver_id uuid, p_amount double precision, p_method text';
  select md5(p.prosrc), length(p.prosrc) into v_ar_md5, v_ar_len
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname = 'admin_review_withdrawal'
     and pg_get_function_identity_arguments(p.oid) = 'p_request_id uuid, p_approve boolean, p_reason text';

  if v_rw_md5 <> '37773423e923c775127ba5b2f9db8bac' or v_rw_len <> 2358 then
    raise exception '1048 post-pin failed: request_withdrawal is md5 %, length %, not what this file wrote (37773423e923c775127ba5b2f9db8bac, 2358).', v_rw_md5, v_rw_len;
  end if;
  if v_ar_md5 <> '87d68b9cdc74ed4ef1e04aaed5ed3f18' or v_ar_len <> 7055 then
    raise exception '1048 post-pin failed: admin_review_withdrawal is md5 %, length %, not what this file wrote (87d68b9cdc74ed4ef1e04aaed5ed3f18, 7055).', v_ar_md5, v_ar_len;
  end if;
end;
$pins$;
