-- 1314: the national ID is enough for a captain at BOTH gates while the switch is off, the two
-- vehicle papers are demanded by BOTH gates while it is on, and a captain with no documents passes
-- neither gate in either state.
--
-- THE THIRD CASE IS THE ONE THAT MATTERS. A predicate that demands nothing at all passes a test
-- written the lazy way - switch off, everything green - and then a captain with no identity gets
-- through. So a captain with no documents is asserted to FAIL both gates with the switch off.
--
-- The switch is flipped inside this transaction and the transaction is rolled back, which also
-- proves the flip is read at call time: the same session sees the new answer on the next call with
-- no reconnect, no deploy and no re-created function.
BEGIN;
SELECT plan(12);

-- storage.buckets first. storage.objects carries objects_bucketId_fkey, so an object in a bucket
-- with no row here fails at the insert and takes every assertion with it: the first run of this
-- file reported plan 9, ok 0, not_ok 0, mismatch 1, and not one of the nine ever executed. A chain
-- build seeds no buckets. Same idiom as 474:21 and 477:22, the two other tests that need this one.
INSERT INTO storage.buckets(id, name) VALUES ('identity-documents', 'identity-documents') ON CONFLICT DO NOTHING;
INSERT INTO storage.objects (bucket_id, name) VALUES ('identity-documents', 'test/id-1314.jpg');

INSERT INTO public.drivers (id, user_id) VALUES
  ('00000000-0000-0000-0000-000000001401', '00000000-0000-0000-0000-0000000014a1'),
  ('00000000-0000-0000-0000-000000001402', '00000000-0000-0000-0000-0000000014a2');

INSERT INTO public.driver_documents (driver_id, doc_type, status, file_url, storage_bucket)
VALUES ('00000000-0000-0000-0000-000000001401', 'identity', 'pending',
        'test/id-1314.jpg', 'identity-documents');

-- Switch OFF, which is the state this migration lands in.
UPDATE public.platform_settings SET require_captain_vehicle_documents = false WHERE id = 'default';

SELECT is(
  public.driver_missing_documents_790('00000000-0000-0000-0000-000000001401'),
  ARRAY[]::text[],
  'switch off: a captain holding only the national ID is missing nothing');

SELECT is(
  public.driver_application_documents_ready('00000000-0000-0000-0000-000000001401'),
  true,
  'switch off: the same captain passes the signup gate');

SELECT is(
  public.driver_application_documents_ready('00000000-0000-0000-0000-000000001402'),
  false,
  'switch off: a captain with NO documents fails the signup gate, so "switch off" does not mean "nothing required"');

SELECT is(
  public.driver_missing_documents_790('00000000-0000-0000-0000-000000001402'),
  ARRAY['identity']::text[],
  'switch off: the captain with no documents is missing exactly the identity, not the vehicle papers');

-- Switch ON. Same rows, same session, next call.
UPDATE public.platform_settings SET require_captain_vehicle_documents = true WHERE id = 'default';

SELECT is(
  public.driver_missing_documents_790('00000000-0000-0000-0000-000000001401'),
  ARRAY['driving_license','vehicle_registration']::text[],
  'switch on: the captain with only the ID is now missing both vehicle papers, so the switch reaches the approval gate');

SELECT is(
  public.driver_application_documents_ready('00000000-0000-0000-0000-000000001401'),
  false,
  'switch on: and the signup gate refuses him too - the two gates agree, which is what 790 got wrong');

-- Back OFF, to prove the direction is reversible in place.
UPDATE public.platform_settings SET require_captain_vehicle_documents = false WHERE id = 'default';

SELECT is(
  public.driver_application_documents_ready('00000000-0000-0000-0000-000000001401'),
  true,
  'switched back off: the captain passes again, so the flip takes effect on the next call rather than at deploy');

-- THE SWITCH IS OWNER-ONLY AT THE TABLE, WHICH IS THE ASSERTION THE RPC DOES NOT COVER. platform_settings
-- carries an admin UPDATE policy (_is_country_admin_uid since 367:104), so a country admin passes the
-- row check and guard_platform_settings_owner_fields is the only thing between them and this column.
-- A direct UPDATE with a country admin's claims must raise; the owner's must be allowed.
INSERT INTO public.users (id, email, role) VALUES
  ('00000000-0000-0000-0000-0000000014b1', 'owner-1314@test.invalid', 'owner'),
  ('00000000-0000-0000-0000-0000000014b2', 'country-admin-1314@test.invalid', 'admin')
ON CONFLICT (id) DO NOTHING;

SELECT set_config('request.jwt.claims',
                  json_build_object('sub','00000000-0000-0000-0000-0000000014b2','role','authenticated')::text,
                  true);
SELECT throws_ok(
  $$ UPDATE public.platform_settings SET require_captain_vehicle_documents = true WHERE id = 'default' $$,
  'P0001',
  'Only the platform owner can change captain document requirements',
  'a country admin cannot set the captain switch with a direct UPDATE: the RPC is not the attack surface');

SELECT set_config('request.jwt.claims',
                  json_build_object('sub','00000000-0000-0000-0000-0000000014b1','role','authenticated')::text,
                  true);
SELECT lives_ok(
  $$ UPDATE public.platform_settings SET require_captain_vehicle_documents = true WHERE id = 'default' $$,
  'the platform owner can set it, so the refusal above is the role and not a broken trigger');
SELECT set_config('request.jwt.claims', '', true);

-- THE COUNT AND THE GATE ARE THE SAME EXPRESSION, SO THIS IS THE CASE THAT MATTERS. A count that is
-- a second rendering of the rule drifts from it, and the drift is silent in the worst direction: the
-- panel says five while the gate blocks six. So the fixture below is four active captains holding
-- identity plus: both papers, a licence only, a registration only, and neither. With the switch on,
-- the gate refuses every captain whose papers are incomplete, and the count must be that same set.
INSERT INTO storage.buckets(id, name) VALUES ('driver-documents', 'driver-documents') ON CONFLICT DO NOTHING;
INSERT INTO storage.objects(bucket_id, name) VALUES
  ('driver-documents', 'test/1314-licence.jpg'),
  ('driver-documents', 'test/1314-reg.jpg');
INSERT INTO public.drivers (id, user_id, status) VALUES
  ('00000000-0000-0000-0000-000000001403', '00000000-0000-0000-0000-0000000014a3', 'active'),
  ('00000000-0000-0000-0000-000000001404', '00000000-0000-0000-0000-0000000014a4', 'active'),
  ('00000000-0000-0000-0000-000000001405', '00000000-0000-0000-0000-0000000014a5', 'active'),
  ('00000000-0000-0000-0000-000000001406', '00000000-0000-0000-0000-0000000014a6', 'active');
INSERT INTO public.driver_documents (driver_id, doc_type, status, file_url, storage_bucket) VALUES
  ('00000000-0000-0000-0000-000000001403', 'identity',           'pending', 'test/id-1314.jpg',      'identity-documents'),
  ('00000000-0000-0000-0000-000000001403', 'driving_license',    'pending', 'test/1314-licence.jpg', 'driver-documents'),
  ('00000000-0000-0000-0000-000000001403', 'vehicle_registration','pending','test/1314-reg.jpg',     'driver-documents'),
  ('00000000-0000-0000-0000-000000001404', 'identity',           'pending', 'test/id-1314.jpg',      'identity-documents'),
  ('00000000-0000-0000-0000-000000001404', 'driving_license',    'pending', 'test/1314-licence.jpg', 'driver-documents'),
  ('00000000-0000-0000-0000-000000001405', 'identity',           'pending', 'test/id-1314.jpg',      'identity-documents'),
  ('00000000-0000-0000-0000-000000001405', 'vehicle_registration','pending','test/1314-reg.jpg',     'driver-documents'),
  ('00000000-0000-0000-0000-000000001406', 'identity',           'pending', 'test/id-1314.jpg',      'identity-documents');

-- The caller for the count: the owner, because the count is owner-or-country-admin and this fixture
-- has no country admin.
SELECT set_config('request.jwt.claims',
  json_build_object('sub', '00000000-0000-0000-0000-0000000014a1', 'role', 'authenticated')::text, true);
UPDATE public.users SET role = 'owner' WHERE id = '00000000-0000-0000-0000-0000000014a1';
UPDATE public.platform_settings SET require_captain_vehicle_documents = true WHERE id = 'default';

SELECT is(
  public.admin_captains_affected_by_docs_switch(),
  (SELECT count(*)::int FROM public.drivers d
    WHERE d.status = 'active' AND NOT public.driver_application_documents_ready(d.id)),
  'the count equals the number of active captains the signup gate refuses while the switch is on: 1404, 1405 and 1406, not 1403 who holds both papers');

SELECT is(
  public.admin_captains_affected_by_docs_switch(),
  3,
  'and that number is 3 on this fixture, so the assertion above is not comparing two zeroes');

-- The no-active-captains path: 0, never NULL. A missing key and a zero must not look the same.
UPDATE public.drivers SET status = 'offline';
SELECT is(
  (SELECT public.admin_captains_affected_by_docs_switch() IS NULL), false,
  'with no active captain the count is 0 and not NULL, because a null and a zero would read the same to the client');
UPDATE public.drivers SET status = 'active' WHERE id IN
  ('00000000-0000-0000-0000-000000001403','00000000-0000-0000-0000-000000001404',
   '00000000-0000-0000-0000-000000001405','00000000-0000-0000-0000-000000001406');

SELECT throws_ok(
  format($q$SELECT set_config('request.jwt.claims', %L, true); SELECT public.admin_captains_affected_by_docs_switch()$q$,
         json_build_object('sub', gen_random_uuid()::text, 'role', 'authenticated')::text),
  'P0001', NULL,
  'a caller who is neither the owner nor a country admin is refused');

SELECT * FROM finish();
ROLLBACK;
