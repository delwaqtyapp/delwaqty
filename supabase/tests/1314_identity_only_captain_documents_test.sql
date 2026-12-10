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
SELECT plan(7);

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

SELECT * FROM finish();
ROLLBACK;
