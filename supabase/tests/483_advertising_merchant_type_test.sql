-- Staging rollback-only. Requires migration 483.
begin;
do $test$
begin
  assert public.is_cashier_type('advertising'), 'advertising is a goods (cashier) type';
  assert (select pg_get_constraintdef(oid) from pg_constraint where conname='merchants_type_check') like '%advertising%', 'type check lists advertising';
  assert (select prosrc from pg_proc where proname='submit_work_request') like '%''advertising''%', 'work request accepts advertising stores';
  assert not public.is_cashier_type('bogus'), 'unknown still fails closed';
end
$test$;
rollback;
