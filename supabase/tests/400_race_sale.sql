-- Loser session of the deterministic two-session race (#96): started while
-- the winner (400_race_sale_winner.sql) still holds its transaction open, so it
-- must return the idempotent replay of the winner's committed sale.
--
-- The elapsed time is printed because the assertions alone do not prove the two
-- sessions overlapped: the same sale id and the same stock decrement come out of
-- two serial checkouts, so a loser that started after the winner committed would
-- satisfy them without testing anything. A loser that waited is a loser that
-- arrived while the winner was still open, and the runner requires the wait.
begin;
select set_config('request.jwt.claim.sub','40000000-0000-0000-0000-0000000000a1',true);
-- What this session can see under the raced key at the instant it starts, in its
-- own Read Committed snapshot: zero means the winner has not committed yet, which is
-- the overlap the race needs; one means it has, and the two calls were serial.
--
-- Printed BEFORE the call, in its own statement. It used to be printed after it, in
-- the same transaction - and the call this race exists to catch fails with 23505,
-- which aborts the transaction and took the evidence down with it. The verdict then
-- read "overlap unproven" on a run that had proved it, which is a second failure
-- invented by the reporting order and sitting on top of the real one.
select 'RACE_SEEN_BEFORE=' || count(*) from public.pos_sales
 where idempotency_key='zz-400-race-key'
   and merchant_id=(select id from merchants
                     where owner_user_id='40000000-0000-0000-0000-0000000000a1');
create temp table race_t0 on commit drop as select clock_timestamp() as t;
select public.pos_create_sale(
  (select id from merchants where owner_user_id='40000000-0000-0000-0000-0000000000a1'),
  jsonb_build_array(jsonb_build_object(
    'product_id',(select p.id from products p join merchants m on m.id=p.merchant_id
      where m.owner_user_id='40000000-0000-0000-0000-0000000000a1'
        and p.name='zz-test-400-race-prod'),
    'qty',2)),
  0,'cash',null,null,'zz-400-race-key') as result;
select 'RACE_ELAPSED_MS=' || round(extract(epoch from clock_timestamp() - t) * 1000)::bigint
  from race_t0;
commit;
