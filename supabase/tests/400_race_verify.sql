-- Verify half of the two-session race test (#96). Asserts only.
--
-- This file used to delete the fixtures too, after its assertions - and that made
-- it useless as cleanup: a failed assertion aborted the block before the first
-- delete, the EXIT trap ran the same file and failed the same way, and the
-- fixed-ID fixture user stayed behind to block the next run's setup. Cleanup now
-- lives in the race script (400_pos_sale_race.sh), where it cannot fail on a
-- verdict, and this file is only allowed to have an opinion.
do $$
declare v_m uuid; v_sale uuid; v_stock int; v_sales int; v_comm int;
begin
  select id into v_m from merchants where owner_user_id='40000000-0000-0000-0000-0000000000a1';
  select count(*) into v_sales from pos_sales
   where merchant_id=v_m and idempotency_key='zz-400-race-key';
  select id into v_sale from pos_sales
   where merchant_id=v_m and idempotency_key='zz-400-race-key'
   order by created_at limit 1;
  assert v_sales = 1, 'exactly one sale for the raced key, got ' || v_sales;
  select stock_quantity into v_stock from products
   where merchant_id=v_m and name='zz-test-400-race-prod';
  assert v_stock = 48, 'stock decremented exactly once (50-2), got ' || v_stock;
  select count(*) into v_comm from platform_commissions
   where reference_type='pos_sale' and reference_id=v_sale;
  assert v_comm <= 1, 'commission posted at most once, got ' || v_comm;
end $$;
select 'PASS400RACE: one sale, stock -2 once, commission at most once' result;
