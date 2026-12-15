-- Staging rollback-only. Requires migration 483.
begin;
do $test$
begin
  assert public.is_cashier_type('advertising'), 'advertising is a goods (cashier) type';
  -- 1387: the written CHECK is a registry FK now; advertising must be a
  -- registered cashier type and merchants.type must reference the registry.
  assert exists (select 1 from public.shop_types where key='advertising' and surface='cashier'), 'registry lists advertising as a cashier type';
  assert exists (select 1 from pg_constraint where conname='merchants_type_fkey' and conrelid='public.merchants'::regclass and contype='f'), 'merchants.type references the registry';
  assert (select prosrc from pg_proc where proname='submit_work_request') like '%''advertising''%', 'work request accepts advertising stores';
  assert not public.is_cashier_type('bogus'), 'unknown still fails closed';
end
$test$;
rollback;
