-- Run after 1154 (which runs after 1116). Synthetic fixtures, rolled back.
-- DISPOSABLE-DATABASE-ONLY.
--
-- 1154: public._admin_member_scope must not evaluate the region call for a caller
-- who is not an admin. Its old body passed _ops_scope_region's result as an argument
-- to _admin_write_scope, so the call ran for everyone - including a member reading
-- their own row through one of the twenty-six policies that use this helper - and
-- with two root regions present it raised.
--
-- What this file proves:
--   A. the installed body is the one 1154 writes (md5), and it calls the guard and
--      no longer names the region call;
--   B. control: with two roots and a member with no region, the old body's
--      expression raises for that member, and the raise names both roots;
--   C. the new body answers false for the same member without raising, answers true
--      for the owner, and still raises for a country admin - the refusal an admin
--      keeps is unchanged;
--   D. the symptom: an unfiltered scan of driver_obligations as the driver no longer
--      raises (it used to raise inside the EXISTS subquery's read of public.drivers,
--      whose admin arm is this helper), and the driver still reads his own row;
--   E. the enumeration, and it is the part that keeps the fix honest: 1154 removes one
--      function from the set that passes the region call as an argument, and leaves
--      twenty-five RPC bodies and twenty policies in it. Both sets are pinned by name,
--      so the next one written the old way fails here by name and the remaining surface
--      is a list in the tree rather than a claim in a report;
--   F. with the second root gone the driver still reads, so the fix is not a fix
--      that only works while the ambiguity exists.
--
-- The second root and every fixture are inserted inside this file's transaction and
-- removed at the end of it; the rollback at the bottom is the guarantee.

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
  v_cadmin uuid := gen_random_uuid();
  v_mid uuid := gen_random_uuid();
  v_did uuid := gen_random_uuid();
  v_body text;
  v_n bigint;
  v_b boolean;
  v_err text;
  v_found text;
  v_unpinned text;
  v_absent text;
  c_pinned_fn constant text[] := ARRAY['_merchant_owner_or_scoped_admin','_storage_doc_admin_scope','add_order_items','admin_create_settlement_code','admin_set_default_delivery_radius','admin_set_delivery_pricing','assign_support_chat','cancel_order','close_support_chat','dispatch_order','driver_order_contacts','escalate_support_chat','get_driver_documents','get_support_room_contact','guard_default_delivery_radius','guard_delivery_pricing','merchant_dispatch_order_driver','merchant_reject_order','modify_reservation','order_has_linked_delivery','pos_void_sale','reopen_support_chat','route_support_chat','update_order_status','update_reservation_status'];
  -- The shape E1 sweeps for, as a pattern rather than two LIKEs on raw prosrc: a body
  -- that breaks the line after the parenthesis is the same call and a different string,
  -- and the LIKEs this replaced matched neither spelling of it.
  c_call_pattern constant text := '_admin_write_scope[[:space:]]*\([[:space:]]*(public\.)?_ops_scope_region[[:space:]]*\(';
  c_pinned_pol constant text[] := ARRAY['chat_complaint_links.chat_complaint_links_select_admin','chat_messages.admins delete messages','chat_messages.admins insert messages','chat_messages.admins select messages','chat_messages.admins update messages','chat_ratings.chat_ratings_select_admin','chat_rooms.admins delete rooms','chat_rooms.admins insert rooms','chat_rooms.admins select rooms','chat_rooms.admins update rooms','driver_obligations.driver_obligations_read_own','merchant_ledger.merchant_ledger_read_own','merchant_payout_requests.merchant_payout_requests_read_own','order_tracking.ot_insert_participants','order_tracking.ot_view_participants','product_inventory.inventory_delete_scoped_admin','product_inventory.inventory_insert_scoped_admin','product_inventory.inventory_update_scoped_admin','reservations.reservations_select_scoped_admin','reservations.reservations_update_scoped_admin'];
begin
  select count(*) into v_roots from public.regions where parent_region_id is null;
  select id into v_root from public.regions where parent_region_id is null limit 1;
  assert v_roots = 1,
    'A0: this test needs exactly one root region to start from, found ' || v_roots;

  -- ---------- A. the installed body is 1154's ----------
  select p.prosrc into v_body from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname = '_admin_member_scope';
  assert v_body is not null, 'A1: public._admin_member_scope(uuid) does not exist';
  assert md5(v_body) = 'd8736918bd56b38fbd1f84a65c376ed8',
    'A1: the installed body is not the one 1154 writes, md5 ' || md5(v_body);
  assert position('_admin_scope_guard(' in v_body) > 0,
    'A2: the body does not call the guard';
  assert position('_ops_scope_region(' in v_body) = 0,
    'A2: the body still names the region call';

  -- ---------- fixtures ----------
  insert into auth.users(id, email, raw_user_meta_data) values
    (v_owner,   'zz1154-owner@example.invalid',    '{"full_name":"zz1154 owner","user_type":"owner"}'::jsonb),
    (v_mowner,  'zz1154-merchant@example.invalid', '{"full_name":"zz1154 merchant","user_type":"merchant"}'::jsonb),
    (v_drv_user,'zz1154-driver@example.invalid',   '{"full_name":"zz1154 driver","user_type":"driver"}'::jsonb),
    (v_cadmin,  'zz1154-cadmin@example.invalid',   '{"full_name":"zz1154 cadmin","user_type":"admin"}'::jsonb);
  insert into public.users(id, email, role, account_status) values
    (v_owner,   'zz1154-owner@example.invalid',    'owner',    'active'),
    (v_mowner,  'zz1154-merchant@example.invalid', 'merchant', 'active'),
    (v_drv_user,'zz1154-driver@example.invalid',   'driver',   'active'),
    (v_cadmin,  'zz1154-cadmin@example.invalid',   'admin',    'active')
  on conflict (id) do update set role = excluded.role, account_status = excluded.account_status;

  insert into public.admin_management(admin_id, supervisor_id, is_active) values (v_cadmin, v_owner, true);
  insert into public.admin_region_assignments(admin_id, region_id, scope) values (v_cadmin, v_root, 'descendants');

  insert into public.regions(id, code, parent_region_id, country_code, type, name_ar, name_en)
  values (v_second, 'TEST-1035-' || substr(v_second::text, 1, 8), null, 'EG', 'country',
          'TEST-1035 second root', 'TEST-1035 second root');

  -- neither the driver nor the merchant owner has a user_region_preferences row, so
  -- _member_region_id is NULL for both - the state that made the call ambiguous
  insert into public.merchants(id, owner_user_id, name, latitude, longitude)
  values (v_mid, v_mowner, 'zz1154 null-region merchant', null, null);
  insert into public.drivers(id, user_id, full_name) values (v_did, v_drv_user, 'zz1154 driver');
  insert into public.driver_obligations(driver_id, merchant_id, kind, amount, owed_to, due_at)
  values (v_did, v_mid, 'goods', 5, 'merchant', now() + interval '7 days');

  -- ---------- B. control: the old body's expression raises for the member ----------
  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', v_drv_user, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_drv_user::text, true);
  v_err := null;
  begin
    v_b := public._admin_write_scope(public._ops_scope_region(public._member_region_id(v_drv_user)));
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err is not null,
    'B CONTROL: the pre-1154 body expression must raise for a member with no region and two roots, but it answered ' || coalesce(v_b::text, 'null');
  assert v_err like '%2 root regions%', 'B CONTROL: the raise must name the ambiguity, got: ' || v_err;

  -- ---------- C. the new body ----------
  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', v_drv_user, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_drv_user::text, true);
  v_err := null; v_b := null;
  begin
    v_b := public._admin_member_scope(v_drv_user);
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err is null, 'C1: the helper must not raise for a member, got: ' || coalesce(v_err, '');
  assert v_b is false, 'C1: the helper must answer false for a member, got ' || coalesce(v_b::text, 'null');

  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_owner::text, true);
  v_err := null; v_b := null;
  begin
    v_b := public._admin_member_scope(v_drv_user);
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err is null, 'C2: the helper must not raise for the owner, got: ' || coalesce(v_err, '');
  assert v_b is true, 'C2: the owner must still answer true, got ' || coalesce(v_b::text, 'null');

  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', v_cadmin, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_cadmin::text, true);
  v_err := null;
  begin
    v_b := public._admin_member_scope(v_drv_user);
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err is not null,
    'C3: a country admin on a member with no region and two roots must still raise, as before 1154, got ' || coalesce(v_b::text, 'null');
  assert v_err like '%2 root regions%', 'C3: the refusal must name the ambiguity, got: ' || v_err;

  -- ---------- D. the symptom ----------
  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', v_drv_user, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_drv_user::text, true);
  v_err := null; v_n := -1;
  begin
    select count(*) into v_n from public.driver_obligations;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err is null, 'D1: the unfiltered scan that used to raise must not raise, got: ' || coalesce(v_err, '');
  assert v_n >= 1, 'D1: the driver must see his own obligation in the scan, got rows=' || v_n;

  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', v_drv_user, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_drv_user::text, true);
  v_err := null; v_n := -1;
  begin
    select count(*) into v_n from public.drivers;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err is null, 'D2: the driver reading public.drivers must not raise, got: ' || coalesce(v_err, '');
  assert v_n = 1, 'D2: the driver must see exactly his own row, got rows=' || v_n;

  -- ---------- E. the enumeration ----------
  -- The set of functions that still carry the shape is pinned, not empty, and that is
  -- the honest answer: 1154 removes one of them (_admin_member_scope) and leaves
  -- twenty-five RPC bodies that call _admin_write_scope(_ops_scope_region(...)) the
  -- same way. Each needs its own read - some sit inside an IF that tests the admin
  -- first, which is safe because plpgsql IF is lazy, and some do not. They are named
  -- here so the next one written the old way fails this test, and so the remaining
  -- surface is a list in the tree rather than a claim in a report.
  -- Twenty-five and not the twenty-four an earlier version of this file pinned: that
  -- version matched the flat spelling of the call on raw prosrc, and
  -- _merchant_owner_or_scoped_admin and _storage_doc_admin_scope break the line after
  -- the parenthesis, so two bodies were invisible to it.
  -- review_driver_application is not in this set, and the reason is the tree rather than
  -- a measurement: 790 replaced its body and 791 re-created it without the shape, so a
  -- database built from these migrations does not carry it. A server whose chain stops
  -- before 790 still runs 394's body and does carry it - that is a fact about that
  -- server, not about this file, and this pin follows the migrations because that is
  -- what CI builds.
  -- _admin_scope_guard is excluded by name: the pattern is its selected CASE branch.
  -- The assertion reports the difference in both directions rather than the whole set:
  -- a pin that prints the whole set leaves the reader to run the query again, and
  -- a pin that prints "unpinned: x / absent: y" is already the fix.
  select string_agg(p.proname, ',' order by p.proname) into v_found
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public'
     and p.proname <> '_admin_scope_guard'
     and p.prosrc ~ c_call_pattern;

  select string_agg(f.x, ', ' order by f.x) into v_unpinned
    from unnest(string_to_array(coalesce(v_found, ''), ',')) as f(x)
   where f.x <> '' and f.x <> all (c_pinned_fn);
  select string_agg(p.x, ', ' order by p.x) into v_absent
    from unnest(c_pinned_fn) as p(x)
   where p.x <> all (string_to_array(coalesce(v_found, ''), ','));
  assert v_unpinned is null and v_absent is null,
    'E1: the set of functions with the argument-before-call shape changed. unpinned: '
      || coalesce(v_unpinned, '<none>') || ' / absent: ' || coalesce(v_absent, '<none>');

  -- The pattern has to match the spelling a LIKE cannot: the same call, broken after the
  -- parenthesis. Both halves are asserted - that the pattern matches it, and that the two
  -- LIKEs this file used before do not - because a pattern that matched everything would
  -- pass the first half on its own.
  assert E'begin\n  if not _admin_write_scope(\n       public._ops_scope_region(p_region)) then\n    return false;\n  end if;\nend' ~ c_call_pattern
     and E'begin\n  if not _admin_write_scope(\n       public._ops_scope_region(p_region)) then\n    return false;\n  end if;\nend' not like '%_admin_write_scope(_ops_scope_region(%'
     and E'begin\n  if not _admin_write_scope(\n       public._ops_scope_region(p_region)) then\n    return false;\n  end if;\nend' not like '%_admin_write_scope(public._ops_scope_region(%',
    'E3: the E1 pattern matches a call broken across a line break, and the two LIKE patterns it replaced do not - the case the previous pin let through';

  -- The twenty policies that carry the bare wrapper in their arm are pinned by name.
  -- They are not fixed here: each is written for an admin, but a permissive policy's arm
  -- is evaluated for every reader of the table, not only for the admin it was written
  -- for, so the same refusal can reach a non-admin covered by a different policy on the
  -- same table. Twenty, not the fifteen an earlier draft of this file named: the five it
  -- missed are driver_obligations_read_own, merchant_ledger_read_own,
  -- merchant_payout_requests_read_own, ot_insert_participants and ot_view_participants,
  -- which 1007's header had already counted as part of the same surface. Measured with
  -- this predicate on staging (877) and on production: twenty on both.
  select string_agg(t.tbl || '.' || t.pol, ',' order by t.tbl || '.' || t.pol) into v_found
    from (
      select c.relname tbl, x.polname pol,
             coalesce(pg_get_expr(x.polqual, x.polrelid), '') || coalesce(pg_get_expr(x.polwithcheck, x.polrelid), '') e
        from pg_policy x join pg_class c on c.oid = x.polrelid join pg_namespace n on n.oid = c.relnamespace
       where n.nspname = 'public'
    ) t
   where position('_admin_write_scope(_ops_scope_region(' in t.e) > 0;

  select string_agg(f.x, ', ' order by f.x) into v_unpinned
    from unnest(string_to_array(coalesce(v_found, ''), ',')) as f(x)
   where f.x <> '' and f.x <> all (c_pinned_pol);
  select string_agg(p.x, ', ' order by p.x) into v_absent
    from unnest(c_pinned_pol) as p(x)
   where p.x <> all (string_to_array(coalesce(v_found, ''), ','));
  assert v_unpinned is null and v_absent is null,
    'E2: the set of policies whose arm carries the bare wrapper changed. unpinned: '
      || coalesce(v_unpinned, '<none>') || ' / absent: ' || coalesce(v_absent, '<none>');

  -- ---------- F. with the second root gone ----------
  delete from public.regions where id = v_second;
  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', v_drv_user, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', v_drv_user::text, true);
  v_err := null; v_n := -1;
  begin
    select count(*) into v_n from public.driver_obligations;
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  assert v_err is null, 'F: with one root the scan must still not raise, got: ' || coalesce(v_err, '');
  assert v_n >= 1, 'F: with one root the driver must still see his obligation, got rows=' || v_n;
end
$test$;

rollback;
