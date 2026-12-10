-- 1342: with the insurance_settings row gone, both predicates must read false and
-- the guard that refuses a closed feature must fire instead of being skipped.
--
-- Assertion 1 is the control: with the row present and both switches ON, the same
-- RPC is reached past the guard and answers NOT_FOUND (there is no such batch).
-- So a CAPTAIN_INSURANCE_OFF below is the guard firing, not the call failing early.
BEGIN;

SELECT plan(5);

INSERT INTO auth.users(id, email) VALUES
  ('c1342000-0000-4000-8000-000000000001', 'merchant1342@example.invalid');
UPDATE public.users SET role = 'merchant' WHERE id = 'c1342000-0000-4000-8000-000000000001';
INSERT INTO public.merchants(owner_user_id, name)
  VALUES ('c1342000-0000-4000-8000-000000000001', '1342 fixture shop');

SELECT set_config('request.jwt.claim.sub', 'c1342000-0000-4000-8000-000000000001', true);

UPDATE public.insurance_settings SET insurance_enabled = true, merchant_insurance_enabled = true WHERE id = 1;

-- 1. control: the switch is ON and the call gets past the guard.
SELECT is(
  public.merchant_accept_underinsured_captain(gen_random_uuid(), gen_random_uuid())->>'code',
  'NOT_FOUND',
  'control: with the settings row present and ON, the RPC reaches past the insurance guard'
);

DELETE FROM public.insurance_settings;

-- 2-3. the predicates read false, not NULL.
SELECT is(public._insurance_enabled(), false, 'missing row: _insurance_enabled() is false, not NULL');
SELECT is(public._merchant_insurance_enabled(), false, 'missing row: _merchant_insurance_enabled() is false, not NULL');

-- 4. the expression every guard actually evaluates.
SELECT ok(NOT public._insurance_enabled(), 'missing row: NOT _insurance_enabled() is true, so the guard fires');

-- 5. and the guard refuses the closed feature rather than settling.
SELECT is(
  public.merchant_accept_underinsured_captain(gen_random_uuid(), gen_random_uuid())->>'code',
  'CAPTAIN_INSURANCE_OFF',
  'missing row: the RPC refuses with CAPTAIN_INSURANCE_OFF instead of proceeding'
);

SELECT * FROM finish();
ROLLBACK;
