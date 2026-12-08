-- 1023: merchant payout caps, 5000 per request and 10000 per Cairo day.
--
-- The day boundary assertions are the point of the fixture: an approval one minute
-- before Cairo midnight must not count today, and one a second after it must. A cap
-- that cuts the day at the server's midnight would pass every other assertion here
-- and still let a merchant spend 10000 in the two hours between 22:00 and 00:00 Cairo
-- and another 10000 immediately after.
--
-- The day is the APPROVAL day, so the approved fixtures carry reviewed_at - the
-- timestamp admin_review_payout writes - and not only created_at. A request created
-- yesterday and approved today is the case that proves the rule: it must not consume
-- the day it was created, and it must count in full on the day it is approved.
begin;
do $$
declare
  u_owner uuid := gen_random_uuid();
  u_m     uuid := gen_random_uuid();
  m1      uuid := gen_random_uuid();
  m2      uuid := gen_random_uuid();
  v_r     jsonb;
  v_id    uuid;
  v_used  numeric;
  v_start timestamptz;
  v_n     integer;
  v_region uuid := gen_random_uuid();
  v_root   uuid;
  v_reg    uuid;
  v_lvl    text;
begin
  insert into auth.users(id,email) select g, g::text||'@x.i' from unnest(array[u_owner,u_m]) g;
  insert into public.users(id,email,role)
    select g, g::text||'@x.i', case when g = u_owner then 'owner' else 'merchant' end
      from unnest(array[u_owner,u_m]) g
    on conflict (id) do update set role = excluded.role;
  insert into public.merchants(id,owner_user_id,name,type) values
    (m1,u_m,'1023-a','grocery'),
    (m2,u_m,'1023-b','grocery');
  insert into public.merchant_ledger(merchant_id,entry_type,amount,description) values
    (m1,'credit',1000000,'1023 fixture'),
    (m2,'credit',1000000,'1023 fixture');
  -- The merchant's region, so the approval has an authority to record. Without
  -- one, 971's approved-region check needs authority_level 'platform' and the
  -- assertion below would pass on the platform branch instead of the region one.
  -- The city needs a parent. The seeded Egypt row is the platform's only root
  -- region, and a second parentless region would be a second root - which #1071
  -- refuses. A fixture that only breaks once a later migration lands is a red
  -- waiting for whoever merges that migration to be blamed for it.
  select id into v_root from public.regions
   where type = 'country' and parent_region_id is null
   order by created_at limit 1;
  if v_root is null then
    raise exception '1023 fixture: no root region to parent the city under';
  end if;
  insert into public.regions(id,code,type,name_ar,name_en,parent_region_id)
    values (v_region,'1023r','city','1023 region','1023 region',v_root);
  insert into public.user_region_preferences(user_id,region_id,source)
    values (u_m,v_region,'verified');

  -- the boundary is Cairo's midnight, not the server's
  v_start := public._payout_day_start();
  assert to_char(v_start at time zone 'Africa/Cairo','HH24:MI:SS') = '00:00:00',
    '1023: the day does not start at Cairo midnight: '||(v_start at time zone 'Africa/Cairo')::text;
  assert v_start <= now() and v_start > now() - interval '1 day',
    '1023: the day start is not today: '||v_start::text;

  -- The caps have to be in the body that is installed after every migration, not only
  -- in the one 1023 wrote: 1055 replaces this door, and a re-emission that leaves the
  -- caps out is a reversion no other assertion here catches until a carried-over
  -- request is approved on a day already at the limit. That happened; this is the
  -- assertion that would have said so first.
  assert position('_payout_daily_used(' in pg_get_functiondef('public.admin_review_payout(uuid,boolean,text)'::regprocedure)) > 0
     and position('OVER_DAILY_LIMIT' in pg_get_functiondef('public.admin_review_payout(uuid,boolean,text)'::regprocedure)) > 0
     and position('OVER_REQUEST_LIMIT' in pg_get_functiondef('public.admin_review_payout(uuid,boolean,text)'::regprocedure)) > 0,
    '1023: admin_review_payout does not carry the caps; a later migration re-emitted the door without them';

  -- one minute before Cairo midnight is yesterday; one second after is today
  -- 971's approved-region check needs an authority on any approved row, so the
  -- fixture says where the authority sat rather than leaving it NULL.
  -- The day is built one row at a time, because 1055's one-live rule
  -- (merchant_payout_requests_one_live_uidx, 1055:306, WHERE status IN
  -- ('pending','approved')) means a merchant never holds two live requests. The two
  -- approved rows this fixture used to write for m2 - one before Cairo midnight and
  -- one a second after it - were legal before 1055 and impossible after it, so they
  -- are sequenced here instead: approve, settle, then the next. Every arm of
  -- _payout_daily_used (1055) is still exercised - paid counts on paid_at, pending on
  -- created_at, approved on reviewed_at - and both `used = 100` assertions below are
  -- unchanged in what they claim.
  -- approved before Cairo midnight: created and approved yesterday, so it is not
  -- today's usage under the approval arm
  insert into public.merchant_payout_requests(merchant_id,amount,requested_by,status,created_at,reviewed_at,region_authority_id)
    values (m2,4000,u_m,'approved', v_start - interval '1 minute', v_start - interval '1 minute', v_region);
  -- settled in the same minute: yesterday's money in yesterday's day under the paid arm too
  -- A paid row written from here on must carry the complete split 1055 requires
  -- (merchant_payout_requests_paid_split_complete_check, 1055:270): both parts present,
  -- non-negative, and adding up to the amount. This fixture pays out of earnings only,
  -- which is what the debit does for a payout with no cash part.
  update public.merchant_payout_requests
     set status = 'paid', paid_at = v_start - interval '1 minute', reference = '1023-P1',
         paid_earnings_part = 4000, paid_cash_part = 0
   where merchant_id = m2 and status = 'approved'
   returning id into v_id;
  -- The debit is part of the state, not decoration. 1055's own rollback refusal exists
  -- for the population "paid, with no debit" - money that moved and nothing records
  -- which ledger it left from - so a paid row written without one is a state production
  -- cannot hold. This writes the row admin_mark_payout_paid writes (1055:1133-1138):
  -- same currency, same amount, stamped with the request id.
  insert into public.merchant_ledger(merchant_id,entry_type,amount,currency,description,created_by,payout_request_id)
    select r.merchant_id,'debit',r.amount,r.currency,'Payout request '||r.id::text,u_owner,r.id
      from public.merchant_payout_requests r where r.id = v_id;
  -- approved a second after it: today's usage
  insert into public.merchant_payout_requests(merchant_id,amount,requested_by,status,created_at,reviewed_at,region_authority_id)
    values (m2,100,u_m,'approved', v_start + interval '1 second', v_start + interval '1 second', v_region);
  -- settled inside today: the amount moves from the approval arm to the paid arm and
  -- the day keeps counting it, which is the transition 1055 installs
  update public.merchant_payout_requests
     set status = 'paid', paid_at = v_start + interval '1 second', reference = '1023-P2',
         paid_earnings_part = 100, paid_cash_part = 0
   where merchant_id = m2 and status = 'approved'
   returning id into v_id;
  insert into public.merchant_ledger(merchant_id,entry_type,amount,currency,description,created_by,payout_request_id)
    select r.merchant_id,'debit',r.amount,r.currency,'Payout request '||r.id::text,u_owner,r.id
      from public.merchant_payout_requests r where r.id = v_id;
  -- created yesterday and still pending: not today's usage until it is approved, and
  -- it is now the only live row m2 holds
  insert into public.merchant_payout_requests(merchant_id,amount,requested_by,status,created_at)
    values (m2,7000,u_m,'pending', v_start - interval '1 day');
  v_used := public._payout_daily_used(m2);
  assert v_used = 100, '1023: the Cairo day boundary is wrong, used='||v_used::text;
  -- a rejected request does not consume the day
  insert into public.merchant_payout_requests(merchant_id,amount,requested_by,status,created_at)
    values (m2,9000,u_m,'rejected', v_start + interval '2 seconds');
  v_used := public._payout_daily_used(m2);
  assert v_used = 100, '1023: a rejected request consumed the day, used='||v_used::text;

  -- an approved row with no reviewed_at is the state the constraint forbids, because the
  -- approval day is read from it and such a row would count against no day
  perform set_config('role','postgres',true);
  begin
    insert into public.merchant_payout_requests(merchant_id,amount,requested_by,status,created_at)
      values (m2,1,u_m,'approved', v_start + interval '4 seconds');
    assert false, '1023: an approved row with a NULL reviewed_at was accepted';
  exception when check_violation then
    null;
  end;
  perform set_config('role','authenticated',true);
  perform set_config('request.jwt.claim.sub',u_m::text,true);

  -- the limits themselves are not the merchant's to read
  perform set_config('role','authenticated',true);
  perform set_config('request.jwt.claim.sub',u_m::text,true);
  v_r := public.admin_payout_limits();
  assert v_r->>'code' = 'FORBIDDEN', '1023: a merchant read the admin limits: '||v_r::text;

  -- over the per-request cap, refused with the number
  v_r := public.merchant_request_payout(5001, m1);
  assert v_r->>'code' = 'OVER_REQUEST_LIMIT', '1023: over-request accepted: '||v_r::text;
  assert (v_r->>'limit')::numeric = 5000, '1023: the refusal does not carry the limit: '||v_r::text;
  v_r := public.merchant_request_payout(5000, m1);
  assert (v_r->>'ok')::boolean, '1023: 5000 refused: '||v_r::text;
  v_id := (v_r->>'id')::uuid;

  -- approve it as the owner, then fill the day
  perform set_config('request.jwt.claim.sub',u_owner::text,true);
  v_r := public.admin_payout_limits();
  assert (v_r->>'per_request')::numeric = 5000 and (v_r->>'per_day')::numeric = 10000,
    '1023: the owner could not read the limits: '||v_r::text;
  v_r := public.admin_review_payout(v_id,true);
  assert (v_r->>'ok')::boolean, '1023: the owner could not approve 5000: '||v_r::text;
  -- The approval has to record who had authority as well as where. This is the
  -- assertion that catches a re-emitted body dropping 971's two assignments:
  -- with them gone the UPDATE violates 971's approved-region check, so the
  -- approval above raises instead of returning, and if the check were ever
  -- relaxed the row would carry no authority at all.
  select region_authority_id, authority_level into v_reg, v_lvl
    from public.merchant_payout_requests where id = v_id;
  assert v_reg = v_region,
    '1023: the approval did not record the region authority: '||coalesce(v_reg::text,'NULL');
  assert v_lvl = 'region',
    '1023: the approval recorded authority_level '||coalesce(v_lvl,'NULL');

  -- 1055 moves the debit to the mark-paid and widens the one-live index to cover
  -- approved rows, so the first 5000 has to be paid before a second request can
  -- exist at all. Paying it is also what proves the day's sum still counts it: with
  -- the paid arm in _payout_daily_used the 5000 stays in today's total, and that is
  -- the only way this cap can be reached through the merchant door at all.
  perform set_config('request.jwt.claim.sub',u_owner::text,true);
  v_r := public.admin_mark_payout_paid(v_id, '1023 first', '1023-TRX-1');
  assert (v_r->>'ok')::boolean, '1023: the owner could not mark the first 5000 paid: '||v_r::text;

  perform set_config('request.jwt.claim.sub',u_m::text,true);
  v_r := public.merchant_request_payout(5000, m1);
  assert (v_r->>'ok')::boolean, '1023: a second 5000 refused although the day allows 10000: '||v_r::text;
  v_id := (v_r->>'id')::uuid;
  perform set_config('request.jwt.claim.sub',u_owner::text,true);
  v_r := public.admin_review_payout(v_id,true);
  assert (v_r->>'ok')::boolean, '1023: the owner could not approve the second 5000: '||v_r::text;
  v_r := public.admin_mark_payout_paid(v_id, '1023 second', '1023-TRX-2');
  assert (v_r->>'ok')::boolean, '1023: the owner could not mark the second 5000 paid: '||v_r::text;

  -- 10000 spent, so one more unit is over the day
  perform set_config('request.jwt.claim.sub',u_m::text,true);
  v_r := public.merchant_request_payout(1, m1);
  assert v_r->>'code' = 'OVER_DAILY_LIMIT', '1023: over-day accepted: '||v_r::text;
  assert (v_r->>'limit')::numeric = 10000, '1023: the daily refusal does not carry the limit: '||v_r::text;
  assert (v_r->>'remaining')::numeric = 0, '1023: the daily refusal does not carry the remainder: '||v_r::text;

  -- A request created yesterday and approved today counts in full today, so with the
  -- day already at 10000 it cannot be approved - this is the case the created_at-only
  -- sum let through, because the request entered no comparison on either day.
  -- The fixture row is written as postgres: INSERT on this table is granted to
  -- postgres and service_role only (000_baseline.sql:21775-21776), so a fixture
  -- inserted after this block switched to authenticated is denied before the
  -- assertion it exists for ever runs.
  -- The day sum is read as postgres for the same reason: 1023 revokes
  -- _payout_daily_used from authenticated on purpose, because the sum is the
  -- panel's arithmetic and not a caller's. The role goes back before the approval,
  -- which has to run as the caller it is testing.
  perform set_config('role','postgres',true);
  insert into public.merchant_payout_requests(merchant_id,amount,requested_by,status,created_at)
    values (m1,1,u_m,'pending', v_start - interval '1 day') returning id into v_id;
  v_used := public._payout_daily_used(m1);
  assert v_used = 10000,
    '1023: a pending request created yesterday consumed today before it was approved, used='||v_used::text;
  perform set_config('role','authenticated',true);
  perform set_config('request.jwt.claim.sub',u_owner::text,true);
  v_r := public.admin_review_payout(v_id,true);
  assert v_r->>'code' = 'OVER_DAILY_LIMIT',
    '1023: a request created yesterday was approved on a day already at the limit: '||v_r::text;
  select count(*) into v_n from public.merchant_payout_requests where id = v_id and status = 'pending';
  assert v_n = 1, '1023: a refused approval changed the carried-over request';

  -- A request that already exists over the per-request cap cannot be approved
  -- either, and it is m2's carried-over 7000 rather than a fresh row: the schema
  -- allows one pending row per merchant (417:91, a partial unique index on
  -- merchant_id where status = 'pending'), so the second pending fixture this
  -- assertion used to write could never have coexisted with the first - the two
  -- were written months apart and this file had never reached both in one run.
  -- The 7000 row is the same case, an existing request above the cap, and a harder
  -- one: it was created yesterday, so it also shows the cap is read from the amount
  -- and not from the day the request was made.
  select count(*) into v_n from public.merchant_payout_requests
   where merchant_id = m2 and status = 'pending';
  assert v_n = 1, '1023: m2 has '||v_n::text||' pending row(s); the schema allows exactly one';
  select id into v_id from public.merchant_payout_requests
   where merchant_id = m2 and status = 'pending';
  v_r := public.admin_review_payout(v_id,true);
  assert v_r->>'code' = 'OVER_REQUEST_LIMIT', '1023: review approved over the per-request cap: '||v_r::text;
  select count(*) into v_n from public.merchant_payout_requests where id = v_id and status = 'pending';
  assert v_n = 1, '1023: a refused approval changed the request';
end $$;
rollback;
