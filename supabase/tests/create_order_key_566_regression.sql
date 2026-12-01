-- Run after 566. Fixtures rolled back.
-- The key guard runs before every other check, so no merchant fixture is
-- needed: a NULL or blank key is refused, and a real key gets past the guard
-- (and then stops at the next check, MISSING_DELIVERY_LOCATION).
BEGIN;
DO $$
DECLARE
  c uuid := gen_random_uuid(); k text; msg text;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (c,c::text||'@example.invalid');
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  FOREACH k IN ARRAY ARRAY[NULL, '', '   '] LOOP
    BEGIN
      PERFORM public.create_order(gen_random_uuid(), '[]'::jsonb, NULL, NULL, NULL, 'cash', NULL, NULL, k);
      RAISE EXCEPTION 'ZZ566 key % accepted', coalesce(k, 'NULL') USING ERRCODE = 'ZZ566';
    EXCEPTION WHEN raise_exception THEN
      GET STACKED DIAGNOSTICS msg = MESSAGE_TEXT;
      ASSERT msg = 'INVALID_IDEMPOTENCY_KEY', format('566: key %L gave %s', k, msg);
    END;
  END LOOP;
  -- a real key passes the guard (next failure is the delivery location check)
  BEGIN
    PERFORM public.create_order(gen_random_uuid(), '[]'::jsonb, NULL, NULL, NULL, 'cash', NULL, NULL, 'checkout-zz566');
    RAISE EXCEPTION 'ZZ566 unexpected success' USING ERRCODE = 'ZZ566';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS msg = MESSAGE_TEXT;
    ASSERT msg = 'MISSING_DELIVERY_LOCATION', format('566: real key stopped at %s', msg);
  END;
  RESET ROLE;
END $$;
ROLLBACK;
