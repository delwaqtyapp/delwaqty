-- 1046_finalize_driver_earnings_boundary_test.sql — regression guard for migration 1046.
--
-- WHAT THIS CASE IS: a boundary stand-in, not a two-session reproduction. It fires after the
-- loop's SELECT and before its UPDATE, which is the boundary; a row it inserts is visible to
-- the later statement exactly as a concurrently committed row would be under READ COMMITTED.
-- It does not prove that two sessions can interleave there, and a reader who takes it as that
-- will over-trust it. What it guards is the shape: the payout amount and the rows it marks
-- settled come from one statement, so a commission that lands in the window is left 'computed'
-- and payable on the next run rather than marked settled with its money missing.
--
-- Style: a self-checking script, BEGIN ... ROLLBACK with DO blocks that RAISE. pgTAP is not
-- used because there is nothing to count here; the three cases below are invariants, and the
-- file fails the run by aborting with a message that names which one broke. Every fixture
-- rolls back.
--
-- Proven in a reduced harness (local PG 16.2, only the objects the function touches): red on
-- the shipped baseline body with 100.00 paid against 150.00 marked settled, green on the body
-- 1046 installs, and red again after 1046's rollback.

begin;

-- ---------------------------------------------------------------------------
-- fixture: one captain, one computed commission of 100.00
-- ---------------------------------------------------------------------------
create temp table _1046_fx on commit drop as
select '00000000-0000-0000-0000-00000000a046'::uuid as user_id,
       '00000000-0000-0000-0000-00000000b046'::uuid as driver_id;

insert into auth.users (id, email)
select user_id, '1046-captain@example.test' from _1046_fx
on conflict (id) do nothing;

-- the handle_new_user trigger owns this row when it exists; the upsert makes the
-- fixture work in a database without that trigger too, and asserts the row is there.
insert into public.users (id, full_name)
select user_id, '1046 captain' from _1046_fx
on conflict (id) do update set full_name = excluded.full_name;

insert into public.drivers (id, user_id, full_name, is_active, is_verified, verification_status)
select driver_id, user_id, '1046 captain', true, true, 'verified' from _1046_fx
on conflict (id) do nothing;

delete from public.platform_commissions
 where reference_id in ('00000000-0000-0000-0000-00000000c046'::uuid,
                        '00000000-0000-0000-0000-00000000c146'::uuid,
                        '00000000-0000-0000-0000-00000000c246'::uuid);

insert into public.platform_commissions
  (member_id, reference_type, reference_id, gross_amount, commission_rate,
   commission_amount, net_amount, currency, status, created_at)
select user_id, 'order', '00000000-0000-0000-0000-00000000c046'::uuid,
       500, 20, 100, 100, 'EGP', 'computed', now() - interval '2 days'
  from _1046_fx;

-- ---------------------------------------------------------------------------
-- case 1: a commission committed between the amount statement and the mark
-- statement must not be marked settled by a payout that does not carry it.
-- ---------------------------------------------------------------------------
do $case1$
declare
  v_payout numeric;
  v_rows   int;
  v_money  numeric;
  v_late   text;
begin
  create or replace function public._1046_land_late_commission() returns trigger
  language plpgsql as $f$
  begin
    insert into public.platform_commissions
      (member_id, reference_type, reference_id, gross_amount, commission_rate,
       commission_amount, net_amount, currency, status, created_at)
    values (new.member_id, 'order', '00000000-0000-0000-0000-00000000c146'::uuid,
            250, 20, 50, 50, 'EGP', 'computed', now() - interval '1 hour')
    on conflict (reference_type, reference_id) do nothing;
    return null;
  end;
  $f$;

  drop trigger if exists _1046_land_late_commission on public.platform_settlements;
  create trigger _1046_land_late_commission
    after insert on public.platform_settlements
    for each row execute function public._1046_land_late_commission();

  perform public.finalize_driver_earnings(now());

  drop trigger if exists _1046_land_late_commission on public.platform_settlements;

  select s.amount, count(pc.id), coalesce(sum(pc.net_amount), 0)
    into v_payout, v_rows, v_money
    from public.platform_settlements s
    left join public.platform_commissions pc on pc.settlement_id = s.id
   where s.member_id = (select user_id from _1046_fx)
   group by s.id, s.amount;

  select status into v_late from public.platform_commissions
   where reference_id = '00000000-0000-0000-0000-00000000c146'::uuid;

  if v_money <> v_payout then
    raise exception 'CASE 1 (boundary): the payout carries %, but the rows it marked settled carry % (% rows). A commission landed between the two statements and was marked settled without its money.',
      v_payout, v_money, v_rows;
  end if;

  if v_late <> 'computed' then
    raise exception 'CASE 1 (boundary): the late commission is %, not computed; a row that landed in the window must stay payable.', v_late;
  end if;
end;
$case1$;

-- ---------------------------------------------------------------------------
-- case 2: with nothing landing in the window, the ordinary payout is unchanged:
-- one payout, one row, the money behind it equal to the payout.
-- ---------------------------------------------------------------------------
do $case2$
declare
  v_payout numeric;
  v_rows   int;
  v_money  numeric;
begin
  select s.amount, count(pc.id), coalesce(sum(pc.net_amount), 0)
    into v_payout, v_rows, v_money
    from public.platform_settlements s
    left join public.platform_commissions pc on pc.settlement_id = s.id
   where s.member_id = (select user_id from _1046_fx)
   group by s.id, s.amount
   order by s.amount
   limit 1;

  if v_payout <> 100.00 or v_rows <> 1 or v_money <> 100.00 then
    raise exception 'CASE 2 (ordinary): expected one 100.00 payout for one commission, got payout % over % rows carrying %.', v_payout, v_rows, v_money;
  end if;
end;
$case2$;

-- ---------------------------------------------------------------------------
-- case 3: a mixed-currency period produces one payout per currency, not one
-- payout carrying min(currency)'s label.
-- ---------------------------------------------------------------------------
do $case3$
declare
  v_usd_amt numeric; v_usd_cur text; v_usd_sid uuid;
  v_egp_amt numeric; v_egp_cur text; v_egp_sid uuid;
begin
  insert into public.platform_commissions
    (member_id, reference_type, reference_id, gross_amount, commission_rate,
     commission_amount, net_amount, currency, status, created_at)
  select user_id, 'order', '00000000-0000-0000-0000-00000000c246'::uuid,
         250, 20, 50, 50, 'USD', 'computed', now() - interval '2 days'
    from _1046_fx;

  perform public.finalize_driver_earnings(now());

  -- the USD commission and the EGP commission case 1 left payable must each sit in
  -- their own payout, in their own currency: not one payout of 100.00 labelled EGP.
  select s.amount, s.currency, s.id
    into v_usd_amt, v_usd_cur, v_usd_sid
    from public.platform_commissions pc
    join public.platform_settlements s on s.id = pc.settlement_id
   where pc.reference_id = '00000000-0000-0000-0000-00000000c246'::uuid;

  select s.amount, s.currency, s.id
    into v_egp_amt, v_egp_cur, v_egp_sid
    from public.platform_commissions pc
    join public.platform_settlements s on s.id = pc.settlement_id
   where pc.reference_id = '00000000-0000-0000-0000-00000000c146'::uuid;

  if v_usd_amt is null or v_usd_cur <> 'USD' or v_usd_amt <> 50.00 then
    raise exception 'CASE 3 (currency): the USD commission was settled as % %, expected 50.00 USD.', v_usd_amt, v_usd_cur;
  end if;

  if v_egp_amt is null or v_egp_cur <> 'EGP' or v_egp_amt <> 50.00 then
    raise exception 'CASE 3 (currency): the EGP commission was settled as % %, expected 50.00 EGP.', v_egp_amt, v_egp_cur;
  end if;

  if v_usd_sid = v_egp_sid then
    raise exception 'CASE 3 (currency): both commissions were paid by one payout (%), so one currency is carrying the other currency''s amount.', v_usd_sid;
  end if;
end;
$case3$;

-- ---------------------------------------------------------------------------
-- case 4: the guard itself fires. SETTLEMENT_MARK_MISMATCH is unreachable while
-- the advisory lock holds, so this forces the state it exists to catch: one of
-- the commissions the payout was written for is settled by someone else between
-- the loop's SELECT and its UPDATE. A stand-in for a concurrent settle, in the
-- same sense as case 1, and the run must abort rather than pay a total it cannot
-- account for.
-- ---------------------------------------------------------------------------
do $case4$
declare v_ids uuid[]; v_err text;
begin
  delete from public.platform_commissions;
  delete from public.platform_settlements;
  insert into public.platform_commissions
    (member_id, reference_type, reference_id, gross_amount, commission_rate,
     commission_amount, net_amount, currency, status, created_at)
  select user_id, 'order', '00000000-0000-0000-0000-00000000c046'::uuid,
         500, 20, 100, 100, 'EGP', 'computed', now() - interval '2 days'
    from _1046_fx
  union all
  select user_id, 'order', '00000000-0000-0000-0000-00000000c146'::uuid,
         250, 20, 50, 50, 'EGP', 'computed', now() - interval '2 days'
    from _1046_fx;

  create or replace function public._1046_steal_one() returns trigger
  language plpgsql as $f$
  begin
    update public.platform_commissions
       set status = 'settled', settlement_id = new.id, fulfilled_at = now()
     where reference_id = '00000000-0000-0000-0000-00000000c146'::uuid and status = 'computed';
    return null;
  end;
  $f$;
  drop trigger if exists _1046_steal_one on public.platform_settlements;
  create trigger _1046_steal_one after insert on public.platform_settlements
    for each row execute function public._1046_steal_one();

  begin
    perform public.finalize_driver_earnings(now());
    raise exception 'CASE 4 (guard): the run completed even though one of the commissions it was written for had been settled by someone else.';
  exception
    when others then
      v_err := sqlerrm;
      if v_err not like 'SETTLEMENT_MARK_MISMATCH%' then
        raise exception 'CASE 4 (guard): the run aborted, but not with SETTLEMENT_MARK_MISMATCH: %', v_err;
      end if;
      if v_err not like '%2 commissions but 1%' then
        raise exception 'CASE 4 (guard): the refusal must name the expected and the marked count, got: %', v_err;
      end if;
  end;

  drop trigger if exists _1046_steal_one on public.platform_settlements;
  drop function if exists public._1046_steal_one();

  if (select count(*) from public.platform_settlements) <> 0 then
    raise exception 'CASE 4 (guard): the refused run left % payout row(s) behind; it must roll back.', (select count(*) from public.platform_settlements);
  end if;
end;
$case4$;

rollback;
