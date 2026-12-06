-- Run after 975 (and therefore after 968). Fixtures rolled back. pgTAP, 18 assertions.
--   A   the RPC exists, is SECURITY DEFINER, and pins search_path
--   B   the creation rule: active only when BOTH coordinates are present
--   C   a caller who is not an admin is refused
--   D   a merchant that does not exist answers merchant_not_found, not an exception
--   E   a shop with no pin cannot be activated - a named refusal, not a raw trigger error
--   F   a shop with a pin goes live, and the trigger computes its finance region
--   G   the audit row is written
--   H   a second activation changes nothing and moves no region
--   I   both creation paths call the rule instead of asserting 'active'
--   J   end to end: an owner approving a merchant work_request creates the shop
--       PENDING, and that shop cannot then be activated until it has a pin
--
-- The end-to-end approval path is exercised in section J, not just asserted at
-- the source: an owner JWT approves a merchant work_request and the resulting
-- shop is checked. Section I still asserts the source, because J proves one path
-- and I proves the other (the provider branch) was not left behind.
--
-- ROLE AND TRANSACTION: a `SET LOCAL ROLE` lasts to the end of the transaction,
-- not to the end of the block that set it. This file changes the JWT claims
-- instead of the role for exactly that reason, and sets them back explicitly.
BEGIN;

SELECT plan(24);

-- ---------------------------------------------------------------- fixtures --
CREATE TEMP TABLE t975 AS
SELECT gen_random_uuid() AS admin_uid,
       gen_random_uuid() AS plain_uid,
       gen_random_uuid() AS shop_nopin,
       gen_random_uuid() AS shop_pin,
       gen_random_uuid() AS shop_missing;

INSERT INTO auth.users (id, email, raw_user_meta_data)
  SELECT admin_uid, 'zz975-admin@example.invalid', '{"user_type":"admin"}'::jsonb FROM t975;
INSERT INTO public.users (id, email, full_name, role)
  SELECT admin_uid, 'zz975-admin@example.invalid', 'zz975 admin', 'owner' FROM t975;

INSERT INTO auth.users (id, email, raw_user_meta_data)
  SELECT plain_uid, 'zz975-plain@example.invalid', '{"user_type":"customer"}'::jsonb FROM t975;
INSERT INTO public.users (id, email, full_name, role)
  SELECT plain_uid, 'zz975-plain@example.invalid', 'zz975 plain', 'customer' FROM t975;

INSERT INTO public.merchants (id, name, status)
  SELECT shop_nopin, 'zz975 no pin', 'pending' FROM t975;
INSERT INTO public.merchants (id, name, status)
  SELECT shop_pin, 'zz975 pinned', 'pending' FROM t975;
-- Cairo. Whether it lands in a polygon or falls back to the country region, the
-- point of assertion F is that SOME region is computed, not which one.
UPDATE public.merchants SET latitude = 30.0444, longitude = 31.2357
 WHERE id = (SELECT shop_pin FROM t975);

-- ---------------------------------------------------------------- A ---------
SELECT ok(to_regprocedure('public.admin_activate_merchant(uuid)') IS NOT NULL,
  '975A: admin_activate_merchant(uuid) exists');
SELECT ok((SELECT prosecdef FROM pg_proc
            WHERE oid = to_regprocedure('public.admin_activate_merchant(uuid)')),
  '975A2: it is SECURITY DEFINER - it has to write a table the caller cannot');
SELECT ok((SELECT proconfig::text LIKE '%search_path=public, pg_temp%' FROM pg_proc
            WHERE oid = to_regprocedure('public.admin_activate_merchant(uuid)')),
  '975A3: search_path is pinned to public, pg_temp');

-- ---------------------------------------------------------------- B ---------
SELECT is(public._merchant_creation_status(NULL, NULL), 'pending',
  '975B: no coordinates means pending');
SELECT is(public._merchant_creation_status(30.0444, 31.2357), 'active',
  '975B2: both coordinates mean active');
SELECT is(public._merchant_creation_status(30.0444, NULL), 'pending',
  '975B3: latitude alone is not a pin');
SELECT is(public._merchant_creation_status(NULL, 31.2357), 'pending',
  '975B4: longitude alone is not a pin');

-- ---------------------------------------------------------------- C ---------
SELECT set_config('request.jwt.claims',
                  json_build_object('sub', (SELECT plain_uid FROM t975))::text, true);
SELECT throws_ok(format('SELECT public.admin_activate_merchant(%L)', (SELECT shop_pin FROM t975)),
  'P0001', 'Not authorized',
  '975C: a caller who is not an admin is refused');

-- ---------------------------------------------------------------- D ---------
SELECT set_config('request.jwt.claims',
                  json_build_object('sub', (SELECT admin_uid FROM t975))::text, true);
SELECT is(public.admin_activate_merchant((SELECT shop_missing FROM t975))->>'reason',
  'merchant_not_found',
  '975D: a merchant that does not exist answers merchant_not_found instead of raising');

-- ---------------------------------------------------------------- E ---------
SELECT throws_ok(format('SELECT public.admin_activate_merchant(%L)', (SELECT shop_nopin FROM t975)),
  '23514', NULL,
  '975E: a shop with no pin cannot be activated');

-- ---------------------------------------------------------------- F, G ------
CREATE TEMP TABLE t975_audit AS SELECT count(*) AS n FROM public.audit_log;

SELECT lives_ok(format('SELECT public.admin_activate_merchant(%L)', (SELECT shop_pin FROM t975)),
  '975F: a shop with a pin goes live');
SELECT is((SELECT status FROM public.merchants WHERE id = (SELECT shop_pin FROM t975)),
  'active',
  '975F2: its status is active');
SELECT ok((SELECT finance_region_id FROM public.merchants WHERE id = (SELECT shop_pin FROM t975)) IS NOT NULL,
  '975F3: the trigger computed a finance region - nobody typed one');
SELECT ok((SELECT count(*) FROM public.audit_log) > (SELECT n FROM t975_audit),
  '975G: an audit row was written');

-- ---------------------------------------------------------------- H ---------
CREATE TEMP TABLE t975_region AS
  SELECT finance_region_id AS r FROM public.merchants WHERE id = (SELECT shop_pin FROM t975);
SELECT is(public.admin_activate_merchant((SELECT shop_pin FROM t975))->>'changed', 'false',
  '975H: a second activation reports changed=false');
SELECT is((SELECT finance_region_id FROM public.merchants WHERE id = (SELECT shop_pin FROM t975)),
          (SELECT r FROM t975_region),
  '975H2: and it moves no finance region');

-- ---------------------------------------------------------------- I ---------
SELECT ok((SELECT position('_merchant_creation_status(NULL, NULL)' in prosrc) > 0
              AND position('r.service, ''active''' in prosrc) = 0
             FROM pg_proc WHERE oid = to_regprocedure('public.decide_work_request(uuid,text,text)')),
  '975I: decide_work_request computes the status instead of asserting active');
SELECT ok((SELECT position('_merchant_creation_status(NULL, NULL)' in prosrc) > 0
              AND position('''active'',' in prosrc) = 0
             FROM pg_proc WHERE oid = to_regprocedure('public._provision_business_target(uuid,text,text)')),
  '975I2: _provision_business_target does the same');


-- ---------------------------------------------------------------- J ---------
-- The loop the whole PR exists for: approval creates the shop, activation needs
-- the pin. Owner JWT: the claims are already set to the owner from section D.
INSERT INTO public.work_requests (user_id, account_type, service, display_name, id_card_path, status)
  SELECT plain_uid, 'merchant', 'restaurant', 'zz975 member shop', 'zz975/id.jpg', 'pending' FROM t972;

CREATE TEMP TABLE t975_wr AS
  SELECT id FROM public.work_requests WHERE user_id = (SELECT plain_uid FROM t972);

SELECT lives_ok(format('SELECT public.decide_work_request(%L, %L)', (SELECT id FROM t975_wr), 'approve'),
  '975J: an owner approves a merchant work_request');

SELECT is((SELECT count(*) FROM public.merchants WHERE owner_user_id = (SELECT plain_uid FROM t972)), 1::bigint,
  '975J2: approval created exactly one shop for the member');
SELECT is((SELECT status FROM public.merchants WHERE owner_user_id = (SELECT plain_uid FROM t972)), 'pending',
  '975J3: the shop is created PENDING, not active - the approval does not claim a pin it does not have');
SELECT ok((SELECT latitude IS NULL AND longitude IS NULL
             FROM public.merchants WHERE owner_user_id = (SELECT plain_uid FROM t972)),
  '975J4: and it carries no coordinates, which is why it could not be active');
SELECT is((SELECT status FROM public.work_requests WHERE id = (SELECT id FROM t975_wr)), 'approved',
  '975J5: the work_request itself is approved - the member is not left waiting');

SELECT throws_ok(
  format('SELECT public.admin_activate_merchant(%L)',
         (SELECT id FROM public.merchants WHERE owner_user_id = (SELECT plain_uid FROM t972))),
  '23514', NULL,
  '975J6: and that shop cannot be activated until someone gives it a pin');

SELECT * FROM finish();
ROLLBACK;
