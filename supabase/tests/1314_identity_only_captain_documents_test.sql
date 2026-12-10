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
SELECT plan(9);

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

SELECT * FROM finish();
ROLLBACK;
