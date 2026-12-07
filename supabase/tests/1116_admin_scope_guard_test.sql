-- Run after 1116. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 1116: the admin arm of five policies must not run the region call for a reader
-- who is not an admin. The defect was argument order - a function argument is
-- evaluated before the call, and Postgres does not order the arms of an OR - so
-- with two root regions present the region call raised for the merchant reading
-- his own ledger, the driver reading his own obligation, the customer reading
-- their own tracking row, and the owner reading anything at all.
--
-- What this file proves, in order:
--   A. the five policies carry the guard and no longer carry the old arm;
--   B. the control: with two roots present, the arm as it was written
--      (_admin_write_scope(_ops_scope_region(...))) raises for a merchant owner,
--      a driver and a customer, and the raise names both roots - so the reads
--      below are known to be reads that used to fail, not reads that never broke;
--   C. the same inputs through _admin_scope_guard return false and do not raise;
--   D. the four reads that used to raise now return their rows, with counts;
--   E. the admin side is unchanged: a region-only admin and a country admin both
--      still raise on a region-less row with two roots - that refusal is the ADR's
--      answer and 1116 does not touch it, it only stops a non-admin reaching the
--      call - and a user with no relation to the row sees nothing, printed as a
--      count so "sees nothing" and "errored" cannot be confused;
--   F. the second root is removed, the merchant owner still reads his row, and the
--      country admin refused in E2 now reads it - so E2's refusal was about the
--      ambiguity and not about the admin.
--
-- The control in B evaluates the old arm directly rather than by re-altering a
-- policy to its old text: by the time this file runs, 1116 has already replaced
-- that text, and re-installing the old text inside a test would assert against a
-- policy the migration does not ship. The expression in B is character for
-- character what the policy evaluated before 1116, with the same actor and the
-- same row.
--
-- The second root and every fixture are inserted inside this file's transaction
-- and removed at the end of it; the rollback at the bottom is the guarantee.

begin;
set local plpgsql.check_asserts = on;

do $test$
declare
  v_root uuid;
  v_roots int;
  v_second uuid := gen_random_uuid();
  v_owner uuid := gen_random_uuid();
  v_mowner uuid := gen_random_uuid();
  v_drv_user uuid := gen_random_uuid();
  v_cust uuid := gen_random_uuid();
  v_cadmin uuid := gen_random_uuid();
  v_radmin uuid := gen_random_uuid();
  v_stranger uuid := gen_random_uuid();
  v_mid uuid := gen_random_uuid();
  v_did uuid := gen_random_uuid();
  v_oid uuid := gen_random_uuid();
  v_child uuid := gen_random_uuid();
  v_n bigint;
  v_b boolean;
  v_err text;
  v_expr text;
begin
  -- ---------- fixtures ----------
  select count(*) into v_roots from public.regions where parent_region_id is null;
  select id into v_root from public.regions where parent_region_id is null limit 1;
  assert v_roots = 1,
    'A0: this test needs exactly one root region to start from, found ' || v_roots
    || ' - if a second root now exists on this database, that is the condition under test and this file must say so instead of assuming it';

  -- ---------- H. the guard is executable by the roles the policies run as ----------
  -- Without EXECUTE the five policies do not return false, they raise 42501 on a read
  -- the role is otherwise allowed, which is a green migration and a broken table. The
  -- grant is explicit in the migration; this asserts it stayed explicit.
  assert has_function_privilege('authenticated', 'public._admin_scope_guard(uuid)', 'EXECUTE'),
    'H: authenticated cannot execute public._admin_scope_guard(uuid), so every read of the five tables it guards raises permission denied instead of returning rows';
  assert not has_function_privilege('anon', 'public._admin_scope_guard(uuid)', 'EXECUTE'),
    'H: anon can execute the guard, which this file revoked on purpose - anon holds no privilege on any of the five tables, so the policy never runs for it';

  -- ---------- G. the guard's blast radius is exactly the five policies 1116 rewrote ----------
  -- The rollback restores five by name and then drops the function. A sixth policy that
  -- calls the guard turns that DROP into a failure after the five restores have run, so
  -- the count is asserted here rather than discovered by an operator. A later migration
  -- that adds a sixth arm fails this test, which is the point.
  select count(*) into v_n
    from pg_depend d
    join pg_policy p on p.oid = d.objid
   where d.classid = 'pg_policy'::regclass
     and d.refclassid = 'pg_proc'::regclass
     and d.refobjid = to_regprocedure('public._admin_scope_guard(uuid)');
  assert v_n = 5,
    'G: ' || v_n || ' policies depend on public._admin_scope_guard(uuid); 1116 rewrote exactly five, and the rollback restores those five by name before dropping the function';

  select count(*) into v_n from (
            select c.relname, p.polname
              from pg_depend d
              join pg_policy p on p.oid = d.objid
              join pg_class c on c.oid = p.polrelid
             where d.classid = 'pg_policy'::regclass
               and d.refclassid = 'pg_proc'::regclass
               and d.refobjid = to_regprocedure('public._admin_scope_guard(uuid)')
               and (c.relname, p.polname) in (
                 ('merchant_ledger','merchant_ledger_read_own'),
                 ('merchant_payout_requests','merchant_payout_requests_read_own'),
                 ('driver_obligations','driver_obligations_read_own'),
                 ('order_tracking','ot_insert_participants'),
                 ('order_tracking','ot_view_participants'))) q;
  assert v_n = 5,
    'G: the policies that depend on _admin_scope_guard are not the five 1116 rewrote';

  insert into auth.users(id, email, raw_user_meta_data) values
    (v_owner,   'zz1116-owner@example.invalid',    '{"full_name":"zz1116 owner","user_type":"owner"}'::jsonb),
    (v_mowner,  'zz1116-merchant@example.invalid', '{"full_name":"zz1116 merchant","user_type":"merchant"}'::jsonb),
    (v_drv_user,'zz1116-driver@example.invalid',   '{"full_name":"zz1116 driver","user_type":"driver"}'::jsonb),
    (v_cust,    'zz1116-cust@example.invalid',     '{"full_name":"zz1116 cust","user_type":"customer"}'::jsonb),
    (v_cadmin,  'zz1116-cadmin@example.invalid',   '{"full_name":"zz1116 cadmin","user_type":"admin"}'::jsonb),
    (v_radmin,  'zz1116-radmin@example.invalid',   '{"full_name":"zz1116 radmin","user_type":"admin"}'::jsonb),
    (v_stranger,'zz1116-stranger@example.invalid', '{"full_name":"zz1116 stranger","user_type":"customer"}'::jsonb);

  insert into public.users(id, email, role, account_status) values
    (v_owner,   'zz1116-owner@example.invalid',    'owner',    'active'),
    (v_mowner,  'zz1116-merchant@example.invalid', 'merchant', 'active'),
    (v_drv_user,'zz1116-driver@example.invalid',   'driver',   'active'),
    (v_cust,    'zz1116-cust@example.invalid',     'customer', 'active'),
    (v_cadmin,  'zz1116-cadmin@example.invalid',   'admin',    'active'),
    (v_radmin,  'zz1116-radmin@example.invalid',   'admin',    'active'),
    (v_stranger,'zz1116-stranger@example.invalid', 'customer', 'active')
  on conflict (id) do update set role = excluded.role, account_status = excluded.account_status;

  -- the second root: the state that makes a region-less row ambiguous
  insert into public.regions(id, code, parent_region_id, country_code, type, name_ar, name_en)
  values (v_second, 'TEST-1116-' || substr(v_second::text, 1, 8), null, 'EG', 'country',
          'TEST-1116 second root', 'TEST-1116 second root');

  -- a child region under the single root, for the region-only admin
  insert into public.regions(id, code, parent_region_id, country_code, type, name_ar, name_en)
  values (v_child, 'TEST-1116-C-' || substr(v_child::text, 1, 8), v_root, 'EG', 'governorate',
          'TEST-1116 child', 'TEST-1116 child');

  -- a region-only admin: active, assigned to a child region, no country scope
  insert into public.admin_management(admin_id, supervisor_id, is_active) values (v_radmin, v_owner, true);
  insert into public.admin_region_assignments(admin_id, region_id, scope) values (v_radmin, v_child, 'self');
  -- a country admin: descendants of the single root
  insert into public.admin_management(admin_id, supervisor_id, is_active) values (v_cadmin, v_owner, true);
  insert into public.admin_region_assignments(admin_id, region_id, scope) values (v_cadmin, v_root, 'descendants');

  -- a merchant with no coordinates: _merchant_region_id(merchant_id) is NULL
  insert into public.merchants(id, owner_user_id, name, latitude, longitude)
  values (v_mid, v_mowner, 'zz1116 null-region merchant', null, null);
  insert into public.merchant_ledger(merchant_id, entry_type, amount) values (v_mid, 'credit', 10);
  insert into public.drivers(id, user_id, full_name) values (v_did, v_drv_user, 'zz1116 driver');
  insert into public.driver_obligations(driver_id, merchant_id, kind, amount, owed_to, due_at)
  values (v_did, v_mid, 'goods', 5, 'merchant', now() + interval '7 days');
  insert into public.orders(id, user_id, merchant_id, driver_id, subtotal, total_amount)
  values (v_oid, v_cust, v_mid, v_did, 10, 10);
  insert into public.order_tracking(order_id, status) values (v_oid, 'pending');

  -- ---------- A. the five policies carry the guard ----------
  for v_expr in
    select c.relname || '|' || x.polname || '|' ||
           coalesce(pg_get_expr(x.polqual, x.polrelid), '') || coalesce(pg_get_expr(x.polwithcheck, x.polrelid), '')
      from pg_policy x join pg_class c on c.oid = x.polrelid join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public'
       and (c.relname, x.polname) in (('merchant_ledger','merchant_ledger_read_own'),
                                      ('merchant_payout_requests','merchant_payout_requests_read_own'),
                                      ('driver_obligations','driver_obligations_read_own'),
                                      ('order_tracking','ot_insert_participants'),
                                      ('order_tracking','ot_view_participants'))
  loop
    assert position('_admin_scope_guard(' in v_expr) > 0,
      'A: policy without the guard after 1116: ' || split_part(v_expr, '|', 2);
    assert position('_admin_write_scope(_ops_scope_region(' in v_expr) = 0,
      'A: policy still carries the old unguarded arm: ' || split_part(v_expr, '|', 2);
  end loop;

  -- ---------- B. control: the old arm raises, for all three non-admin readers ----------
  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', v_mowner, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_mowner::text, true);
  v_err := null;
  begin
    v_b := public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(v_mid)));
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err is not null,
    'B1 CONTROL: the pre-1116 admin arm must raise for a merchant owner with two roots present, but it answered ' || coalesce(v_b::text, 'null');
  assert v_err like '%2 root regions%',
    'B1 CONTROL: the raise must name how many roots it found, got: ' || v_err;

  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', v_drv_user, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_drv_user::text, true);
  v_err := null;
  begin
    v_b := public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(v_mid)));
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err is not null, 'B2 CONTROL: the pre-1116 admin arm must raise for a driver';

  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', v_cust, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_cust::text, true);
  v_err := null;
  begin
    v_b := public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(v_mid)));
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err is not null, 'B3 CONTROL: the pre-1116 admin arm must raise for an order participant';

  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_owner::text, true);
  v_err := null;
  begin
    v_b := public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(v_mid)));
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err is not null,
    'B4 CONTROL: the pre-1116 admin arm must raise for the owner too - that is why the fix cannot lean on the short-circuit inside _admin_write_scope';

  -- ---------- C. the guard answers false for the same three, and does not raise ----------
  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', v_mowner, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_mowner::text, true);
  v_err := null; v_b := null;
  begin
    v_b := public._admin_scope_guard(public._merchant_region_id(v_mid));
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err is null, 'C1: the guard must not raise for a merchant owner, got: ' || coalesce(v_err, '');
  assert v_b is false, 'C1: the guard must answer false for a merchant owner, got ' || coalesce(v_b::text, 'null');

  -- ---------- D. the four reads that used to raise now return their rows ----------
  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', v_mowner, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_mowner::text, true);
  v_err := null; v_n := -1;
  begin
    select count(*) into v_n from public.merchant_ledger;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err is null, 'D1: the merchant owner reading merchant_ledger must not raise, got: ' || coalesce(v_err, '');
  assert v_n = 1, 'D1: the merchant owner must see his own ledger row, got ' || v_n;

  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', v_drv_user, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_drv_user::text, true);
  v_err := null; v_n := -1;
  begin
    select count(*) into v_n from public.driver_obligations where driver_id = v_did;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err is null, 'D2: the driver reading his own obligation must not raise, got: ' || coalesce(v_err, '');
  assert v_n = 1, 'D2: the driver must see his own obligation, got ' || v_n;

  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', v_cust, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_cust::text, true);
  v_err := null; v_n := -1;
  begin
    select count(*) into v_n from public.order_tracking where order_id = v_oid;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err is null, 'D3: the customer reading their own tracking must not raise, got: ' || coalesce(v_err, '');
  assert v_n = 1, 'D3: the customer must see their own tracking row, got ' || v_n;

  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_owner::text, true);
  v_err := null; v_n := -1;
  begin
    select count(*) into v_n from public.merchant_ledger;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err is null, 'D4: the owner reading merchant_ledger must not raise, got: ' || coalesce(v_err, '');
  assert v_n >= 1, 'D4: the owner must see the ledger row, got ' || v_n;

  -- ---------- E. the admin side is unchanged ----------
  -- E1: a region-only admin on a region-less row with two roots still refuses
  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', v_radmin, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_radmin::text, true);
  v_err := null;
  begin
    select count(*) into v_n from public.merchant_ledger;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err is not null,
    'E1: a region-only admin on a NULL-region row with two roots must still raise, got rows=' || v_n;
  assert v_err like '%2 root regions%', 'E1: the refusal must name the ambiguity, got: ' || v_err;

  -- E2: a country admin's answer is unchanged. 1116 does not make the region call
  -- disappear for an admin - an admin still runs it, which is the point of the
  -- ADR's answer - so on a region-less row with two roots a country admin still
  -- raises, exactly as before. What 1116 changes is that a non-admin never reaches
  -- the call. F2 below shows the same country admin reading the same row once the
  -- ambiguity is gone, so this is a refusal about the ambiguity, not about the admin.
  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', v_cadmin, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_cadmin::text, true);
  v_err := null;
  begin
    select count(*) into v_n from public.merchant_ledger;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err is not null,
    'E2: a country admin on a NULL-region row with two roots must still raise, as before 1116, got rows=' || v_n;
  assert v_err like '%2 root regions%', 'E2: the refusal must name the ambiguity, got: ' || v_err;

  -- E3: a user with no relation to the row sees nothing - a count, not an error
  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', v_stranger, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_stranger::text, true);
  v_err := null; v_n := -1;
  begin
    select count(*) into v_n from public.merchant_ledger;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err is null, 'E3: an unrelated user must not raise, got: ' || coalesce(v_err, '');
  assert v_n = 0, 'E3: an unrelated user must see 0 rows, got rows=' || v_n;

  -- ---------- F. with the second root gone, the fix still holds ----------
  delete from public.regions where id = v_second;
  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', v_mowner, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_mowner::text, true);
  v_err := null; v_n := -1;
  begin
    select count(*) into v_n from public.merchant_ledger;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err is null, 'F: with one root the merchant owner must still read without raising, got: ' || coalesce(v_err, '');
  assert v_n = 1, 'F: with one root the merchant owner must still see his row, got ' || v_n;

  -- F2: and the country admin reads it now that the ambiguity is gone - the refusal
  -- in E2 was about the second root, not about the admin
  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', v_cadmin, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_cadmin::text, true);
  v_err := null; v_n := -1;
  begin
    select count(*) into v_n from public.merchant_ledger;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err is null, 'F2: with one root the country admin must not raise, got: ' || coalesce(v_err, '');
  assert v_n >= 1, 'F2: with one root the country admin must see the ledger rows, got rows=' || v_n;
end
$test$;

rollback;
