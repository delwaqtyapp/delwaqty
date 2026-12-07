-- 1048_withdrawal_caps_test.sql — regression guard for migration 1048.
--
-- Self-checking script, BEGIN ... ROLLBACK with DO blocks that RAISE: the five cases are
-- invariants, and the file fails the run by aborting with a message naming which one broke.
-- Red on the shipped bodies (231's request_withdrawal, 887's admin_review_withdrawal), green
-- on the bodies 1048 installs, red again after 1048's rollback.
--
-- The Cairo boundary is tested from both sides: a request one second before Cairo midnight
-- must not count against today, one second after it must.

begin;

create temp table _1048_fx on commit drop as
select '00000000-0000-0000-0000-0000000a0048'::uuid as owner_uid,
       '00000000-0000-0000-0000-0000000b0048'::uuid as admin_uid,
       '00000000-0000-0000-0000-0000000c0048'::uuid as cap_uid,
       '00000000-0000-0000-0000-0000000d0048'::uuid as driver_id;

select set_config('test.owner_uid', (select owner_uid::text from _1048_fx), true);
select set_config('test.admin_uid', (select admin_uid::text from _1048_fx), true);

insert into auth.users (id, email)
select owner_uid, '1048-owner@example.test' from _1048_fx
union all select admin_uid, '1048-admin@example.test' from _1048_fx
union all select cap_uid, '1048-captain@example.test' from _1048_fx
on conflict (id) do nothing;

-- public.users.email is NOT NULL in the baseline, so it has to be supplied here; auth.users
-- already carries the address for each of these ids, and this is the profile row beside it.
insert into public.users (id, email, full_name)
select owner_uid, '1048-owner@example.test', '1048 owner' from _1048_fx
union all select admin_uid, '1048-admin@example.test', '1048 admin' from _1048_fx
union all select cap_uid, '1048-captain@example.test', '1048 captain' from _1048_fx
on conflict (id) do update set email = excluded.email, full_name = excluded.full_name;

insert into public.drivers (id, user_id, full_name, earnings_balance)
select driver_id, cap_uid, '1048 captain', 0 from _1048_fx
on conflict (id) do nothing;

insert into public.financial_permissions (user_id, permission, granted_by)
select admin_uid, 'FINANCIAL_SETTLEMENT_APPROVE', owner_uid from _1048_fx;

insert into public.driver_earnings (driver_id, type, amount, description)
select driver_id, 'delivery', 20000, '1048 fixture earnings' from _1048_fx;

do $c1$
declare v_r jsonb;
begin
  perform set_config('request.jwt.claim.sub', (select cap_uid::text from _1048_fx), true);
  v_r := public.request_withdrawal((select driver_id from _1048_fx), 6000, 'bank');
  if (v_r->>'success')::boolean then
    raise exception 'CASE 1 (per request): a 6000 request was accepted; the cap is 5000.';
  end if;
  if v_r->>'reason' <> 'LIMIT_PER_REQUEST' then
    raise exception 'CASE 1 (per request): expected LIMIT_PER_REQUEST, got %.', v_r;
  end if;
  if (v_r->>'limit')::numeric <> 5000 then
    raise exception 'CASE 1 (per request): the refusal carries limit %, not the 5000 it enforced.', v_r->>'limit';
  end if;
end;
$c1$;

do $c2$
declare v_r jsonb;
begin
  delete from public.withdrawal_requests;
  perform set_config('request.jwt.claim.sub', (select cap_uid::text from _1048_fx), true);
  v_r := public.request_withdrawal((select driver_id from _1048_fx), 5000, 'bank');
  if not (v_r->>'success')::boolean then
    raise exception 'CASE 2 (daily): the first 5000 request was refused: %', v_r;
  end if;
  v_r := public.request_withdrawal((select driver_id from _1048_fx), 5000, 'bank');
  if not (v_r->>'success')::boolean then
    raise exception 'CASE 2 (daily): the second 5000 request was refused at 5000 used: %', v_r;
  end if;
  v_r := public.request_withdrawal((select driver_id from _1048_fx), 1000, 'bank');
  if (v_r->>'success')::boolean or v_r->>'reason' <> 'LIMIT_PER_DAY' then
    raise exception 'CASE 2 (daily): a third request took the day to 11000 and was answered %.', v_r;
  end if;
  if (v_r->>'used')::numeric <> 10000 then
    raise exception 'CASE 2 (daily): the refusal reports used %, not 10000.', v_r->>'used';
  end if;
end;
$c2$;

do $c3$
declare v_r jsonb; v_start timestamptz := public._withdrawal_day_start();
begin
  -- top the ledger up first: case 2 left debits behind, and this case is about the day
  -- boundary, so the balance must not be the thing that refuses.
  insert into public.driver_earnings (driver_id, type, amount, description)
  select driver_id, 'delivery', 50000, '1048 case 3 top-up' from _1048_fx;
  perform set_config('request.jwt.claim.sub', (select cap_uid::text from _1048_fx), true);
  delete from public.withdrawal_requests;
  insert into public.withdrawal_requests (driver_id, amount, status, method, created_at)
  select driver_id, 5000, 'approved', 'bank', v_start - interval '1 second' from _1048_fx;
  v_r := public.request_withdrawal((select driver_id from _1048_fx), 5000, 'bank');
  if not (v_r->>'success')::boolean then
    raise exception 'CASE 3 (Cairo day): a request one second before Cairo midnight was counted against today: %', v_r;
  end if;

  delete from public.withdrawal_requests;
  insert into public.withdrawal_requests (driver_id, amount, status, method, created_at)
  select driver_id, 9000, 'approved', 'bank', v_start + interval '1 second' from _1048_fx;
  v_r := public.request_withdrawal((select driver_id from _1048_fx), 5000, 'bank');
  if (v_r->>'success')::boolean or v_r->>'reason' <> 'LIMIT_PER_DAY' then
    raise exception 'CASE 3 (Cairo day): a request one second after Cairo midnight was not counted: %', v_r;
  end if;
end;
$c3$;

do $c4$
declare v_id uuid; v_r jsonb;
begin
  delete from public.withdrawal_requests;
  perform set_config('request.jwt.claim.sub', (select owner_uid::text from _1048_fx), true);

  insert into public.withdrawal_requests (driver_id, amount, status, method)
  select driver_id, 6000, 'pending', 'bank' from _1048_fx returning id into v_id;
  v_r := public.admin_review_withdrawal(v_id, true, '1048 pre-cap request');
  if (v_r->>'ok')::boolean then
    raise exception 'CASE 4 (approval): a 6000 request was approved; the cap is 5000.';
  end if;
  if v_r->>'code' <> 'LIMIT_PER_REQUEST_NOW' then
    raise exception 'CASE 4 (approval): expected LIMIT_PER_REQUEST_NOW for a request above the per-request cap, got %.', v_r;
  end if;
  if (v_r->>'request_amount')::numeric <> 6000 or (v_r->>'limit')::numeric <> 5000 then
    raise exception 'CASE 4 (approval): the refusal must carry the request amount and the limit, got %.', v_r;
  end if;

  delete from public.withdrawal_requests;
  insert into public.withdrawal_requests (driver_id, amount, status, method)
  select driver_id, 5000, 'pending', 'bank' from _1048_fx
  union all select driver_id, 5000, 'pending', 'bank' from _1048_fx
  union all select driver_id, 5000, 'pending', 'bank' from _1048_fx;
  select id into v_id from public.withdrawal_requests order by created_at, id limit 1;
  v_r := public.admin_review_withdrawal(v_id, true, '1048 day full');
  if (v_r->>'ok')::boolean or v_r->>'code' <> 'LIMIT_PER_DAY' then
    raise exception 'CASE 4 (approval): expected LIMIT_PER_DAY when the day is at 15000, got %.', v_r;
  end if;
end;
$c4$;

do $c5$
declare v_id uuid; v_r jsonb; v_perm boolean;
begin
  delete from public.withdrawal_requests;
  insert into public.withdrawal_requests (driver_id, amount, status, method)
  select driver_id, 5000, 'pending', 'bank' from _1048_fx returning id into v_id;

  perform set_config('request.jwt.claim.sub', (select admin_uid::text from _1048_fx), true);
  select public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', null) into v_perm;
  if not v_perm then
    raise exception 'CASE 5 (owner only): the fixture admin does not hold FINANCIAL_SETTLEMENT_APPROVE, so this case proves nothing.';
  end if;
  v_r := public.admin_review_withdrawal(v_id, true, '1048 admin attempt');
  if (v_r->>'ok')::boolean or v_r->>'code' <> 'FORBIDDEN' then
    raise exception 'CASE 5 (owner only): an admin holding FINANCIAL_SETTLEMENT_APPROVE approved a captain withdrawal: %', v_r;
  end if;

  perform set_config('request.jwt.claim.sub', (select owner_uid::text from _1048_fx), true);
  v_r := public.admin_review_withdrawal(v_id, true, '1048 owner approves');
  if not (v_r->>'ok')::boolean then
    raise exception 'CASE 5 (owner only): the owner was refused on a 5000 request: %', v_r;
  end if;
end;
$c5$;

-- ─── case 6: the captain can see the cap before he taps ────────────────────
do $c6$
declare v_r jsonb; v_used numeric;
begin
  delete from public.withdrawal_requests;
  perform set_config('request.jwt.claim.sub', (select cap_uid::text from _1048_fx), true);

  v_r := public.withdrawal_limits();
  if not (v_r->>'ok')::boolean then
    raise exception 'CASE 6 (limits): the captain was refused his own limits: %', v_r;
  end if;
  if (v_r->>'per_request')::numeric <> 5000 or (v_r->>'per_day')::numeric <> 10000 then
    raise exception 'CASE 6 (limits): the numbers do not match what the RPC enforces: %', v_r;
  end if;
  if (v_r->>'used_today')::numeric <> 0 or (v_r->>'remaining_today')::numeric <> 10000 then
    raise exception 'CASE 6 (limits): an empty day should read used 0, remaining 10000, got %', v_r;
  end if;

  insert into public.withdrawal_requests (driver_id, amount, status, method)
  select driver_id, 4000, 'pending', 'bank' from _1048_fx;

  v_r := public.withdrawal_limits();
  v_used := (v_r->>'used_today')::numeric;
  if v_used <> 4000 or (v_r->>'remaining_today')::numeric <> 6000 then
    raise exception 'CASE 6 (limits): after one 4000 request the app must read used 4000 and remaining 6000, got %', v_r;
  end if;

  perform set_config('request.jwt.claim.sub', (select admin_uid::text from _1048_fx), true);
  v_r := public.withdrawal_limits();
  if (v_r->>'ok')::boolean or v_r->>'code' <> 'NO_DRIVER' then
    raise exception 'CASE 6 (limits): a caller who is not a captain got %.', v_r;
  end if;
end;
$c6$;

-- ─── case 7: the four-argument form is the signature the chain carries ──────
-- 423 creates request_withdrawal(uuid, double precision, text, text) and 749 patches its
-- balance read in place, so the keyed form is the one every caller in the chain resolves to.
-- A cap that only exists on the three-argument shape is not a cap: the client passes a key.
do $c7$
declare v_r jsonb; v_first uuid;
begin
  delete from public.withdrawal_requests;
  perform set_config('request.jwt.claim.sub', (select cap_uid::text from _1048_fx), true);

  v_r := public.request_withdrawal((select driver_id from _1048_fx), 6000, 'bank', '1048-key-cap');
  if coalesce((v_r->>'success')::boolean, false) or v_r->>'reason' <> 'LIMIT_PER_REQUEST' then
    raise exception 'CASE 7 (four-argument): a keyed 6000 request must hit the per-request cap, got %', v_r;
  end if;

  v_r := public.request_withdrawal((select driver_id from _1048_fx), 5000, 'bank', '1048-key-a');
  if not coalesce((v_r->>'success')::boolean, false) then
    raise exception 'CASE 7 (four-argument): a keyed 5000 request must be accepted, got %', v_r;
  end if;
  v_first := (v_r->>'withdrawal_id')::uuid;

  v_r := public.request_withdrawal((select driver_id from _1048_fx), 5000, 'bank', '1048-key-a');
  if coalesce((v_r->>'duplicate')::boolean, false) is not true
     or (v_r->>'withdrawal_id')::uuid <> v_first then
    raise exception 'CASE 7 (four-argument): the same key and amount must replay the original request, got %', v_r;
  end if;

  v_r := public.request_withdrawal((select driver_id from _1048_fx), 4000, 'bank', '1048-key-a');
  if v_r->>'reason' <> 'idempotency_conflict' then
    raise exception 'CASE 7 (four-argument): the same key with a different amount must conflict, got %', v_r;
  end if;
end;
$c7$;

rollback;
