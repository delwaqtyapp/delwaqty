-- 728 test. Requires migration 728. Everything is rolled back.
-- The batch wrapper must agree with public.working_hours_open_at at every
-- instant, including the NULL (no schedule rows) case, and answer several
-- merchants in one call. Fixture: Monday 2026-11-23, Cairo UTC+2.
begin;
create temporary table _t728(store uuid, nosched uuid, closed uuid);
insert into _t728 values(gen_random_uuid(), gen_random_uuid(), gen_random_uuid());
insert into public.merchants(id, owner_user_id, name, type, status, is_open)
select store, gen_random_uuid(), 'zz-test-728-store', 'restaurant', 'active', true from _t728 union all
select nosched, gen_random_uuid(), 'zz-test-728-nosched', 'restaurant', 'active', true from _t728 union all
select closed, gen_random_uuid(), 'zz-test-728-closed', 'restaurant', 'active', true from _t728;
insert into public.working_hours(merchant_id, day_of_week, open_time, close_time, is_closed)
select store, 1, '09:00'::time, '23:00'::time, false from _t728 union all
select closed, 1, '09:00'::time, '23:00'::time, true from _t728;
do $test$
declare
  t record;
  v_open boolean;
  v_closed boolean;
  v_null boolean;
  v_n integer;
begin
  select * into t from _t728;

  -- Midday Monday: the open store answers true, the closed-day store false.
  select is_open_now into v_open from public.working_hours_open_at_many(
    ARRAY[t.store, t.nosched, t.closed], '2026-11-23 12:00:00+02')
   where merchant_id = t.store;
  select is_open_now into v_closed from public.working_hours_open_at_many(
    ARRAY[t.store, t.nosched, t.closed], '2026-11-23 12:00:00+02')
   where merchant_id = t.closed;
  select is_open_now into v_null from public.working_hours_open_at_many(
    ARRAY[t.store, t.nosched, t.closed], '2026-11-23 12:00:00+02')
   where merchant_id = t.nosched;
  assert v_open IS TRUE, 'batch: open store true at noon';
  assert v_closed IS FALSE, 'batch: closed-day store false at noon';
  assert v_null IS NULL, 'batch: schedule-less merchant NULL';

  -- 02:00 at night (the V3-001 hour): the same store answers false.
  select is_open_now into v_open from public.working_hours_open_at_many(
    ARRAY[t.store], '2026-11-24 02:00:00+02')
   where merchant_id = t.store;
  assert v_open IS FALSE, 'batch: store closed at 02:00';

  -- Batch agrees with the single-merchant function at both instants.
  assert public.working_hours_open_at(t.store, '2026-11-23 12:00:00+02') IS TRUE
    AND public.working_hours_open_at(t.store, '2026-11-24 02:00:00+02') IS FALSE,
    'single-merchant function agrees';

  -- Empty input answers zero rows, never an error.
  select count(*) into v_n from public.working_hours_open_at_many(ARRAY[]::uuid[]);
  assert v_n = 0, 'batch: empty input, zero rows';

  -- Grants: authenticated and service_role may call it; anon may not.
  assert has_function_privilege('authenticated', 'public.working_hours_open_at_many(uuid[], timestamp with time zone)', 'EXECUTE'),
    'authenticated execute granted';
  assert not has_function_privilege('anon', 'public.working_hours_open_at_many(uuid[], timestamp with time zone)', 'EXECUTE'),
    'anon execute revoked';
end $test$;
select 'PASS728: batch open/closed agrees with working_hours_open_at, NULL for schedule-less, 02:00 closed' result;
rollback;
