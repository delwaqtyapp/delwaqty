-- Staging rollback-only. Requires migrations 486 and 487.
begin;
do $test$
begin
  assert exists (select 1 from information_schema.columns where table_name='order_payments' and column_name='account_id'), 'account_id column';
  assert exists (select 1 from pg_proc where proname='customer_submit_order_payment' and pronargs=8), 'new submit signature';
  assert not exists (select 1 from pg_proc where proname='customer_submit_order_payment' and pronargs=7), 'old submit signature dropped';
  assert not has_function_privilege('anon','public.customer_submit_order_payment(uuid,text,numeric,text,text,text,text,uuid)','execute'), 'anon blocked';
  assert not has_function_privilege('authenticated','public.reconcile_pending_pushes()','execute'), 'reconcile internal only';
end $test$;
rollback;
