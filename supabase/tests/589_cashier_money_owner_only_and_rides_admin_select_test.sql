begin;
do $$
declare n text; r regprocedure; d text;
begin
  foreach n in array array['pos_create_sale','cashier_sync_push','cashier_sync_pull','cashier_daily_close','cashier_shortage_list','cashier_set_reorder_level','cashier_apply_moh_prices','pos_insurance_statement'] loop
    select p.oid::regprocedure into r from pg_proc p where p.pronamespace='public'::regnamespace and p.proname=n;
    d := pg_get_functiondef(r);
    assert position('public.is_merchant_owner(' in d) = 0, n||' still uses is_merchant_owner';
    assert position('public._is_merchant_owner_only(' in d) > 0, n||' lacks owner-only check';
    assert (select prosecdef from pg_proc where oid=r), n||' lost SECURITY DEFINER';
    assert exists (select 1 from pg_proc where oid=r and exists (select 1 from unnest(proconfig) c where c like 'search_path=%')), n||' lost search_path';
    assert has_function_privilege('authenticated', r, 'execute'), n||' lost authenticated execute';
  end loop;
  assert exists (select 1 from pg_policies where tablename='rides' and policyname='rides_select_scoped_admin' and cmd='SELECT'), 'rides admin policy missing';
end $$;
-- behaviour: an in-scope admin must be refused by pos_create_sale / cashier_sync_push on a shop they do not own.
-- Staging fixture needed (owner, region admin with covering region, merchant): expect 'NOT_YOUR_STORE' / 42501 for the admin and success for the owner.
rollback;
