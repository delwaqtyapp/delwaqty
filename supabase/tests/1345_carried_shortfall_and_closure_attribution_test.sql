-- 1345 on both worlds: the chain it was written into, and production's shape.
--
-- The carrier has to be correct twice. On a fresh chain 1286 and 1289 both ran, so every statement in
-- 1345 has to be a no-op; on production neither ran, so the same statements have to do the work. A
-- test that only sees the first world proves the no-op and nothing else.
--
-- Production's shape is built by running 1345's own rollback, which is the exact inverse of every
-- change the carrier makes: it reverses the thirteen splices, drops the nine-argument primitive and
-- restores the six-argument one, drops 1289's columns, constraints, functions and index, and takes
-- 1286's marker out of the delivery code and the carry insert. Then the carrier runs against that
-- database and every object is asserted back, including the one thing that must not be lost: the
-- delivery-code body is the same body it was before the rollback, plus the refusal block and nothing
-- else. That is the check that a splice cannot take 1344's comparisons with it.
--
-- Then the carrier runs a third time and the four spliced bodies are compared byte for byte with what
-- the second run left, so a splice that is not idempotent fails here rather than on a re-apply.
--
-- Nothing here asks whether a body matches a hash recorded in a file. A hash answers "is this exact
-- body installed", which is the right question for a pin and the wrong one for whether a change
-- landed: the bodies here are re-emitted by later migrations, and 1344 changes two comparisons in the
-- delivery code.
--
-- Everything is inside one transaction that rolls back, so the chain is untouched afterwards.

BEGIN;

-- ── world 1: the fresh chain ────────────────────────────────────────────────
DO $w1$
DECLARE
  v_code text;
  v_qr   text;
BEGIN
  ASSERT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema='public' AND table_name='driver_obligations'
                    AND column_name='carried_at'),
    '1345: driver_obligations.carried_at is missing after the chain';

  SELECT prosrc INTO v_code FROM pg_proc
   WHERE oid = 'public.captain_confirm_delivery_code(uuid,text)'::regprocedure;
  ASSERT position('CARRIED_SHORTFALL_NOT_PAYABLE_BY_CODE' in v_code) > 0,
    '1345: the delivery code does not refuse a carried shortfall after the chain';
  ASSERT position('CARRIED_SHORTFALL_NOT_PAYABLE_BY_CODE' in v_code)
         < position('delivery_code_used_at = now()' in v_code),
    '1345: the refusal sits after the code is consumed, so it has a side effect';
  ASSERT position('delivery_code_confirmed' in v_code) > 0,
    '1345: the delivery code no longer settles an ordinary obligation';

  SELECT pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure) INTO v_qr;
  ASSERT position('carried_at' in v_qr) > 0,
    '1345: the carry insert does not stamp the marker';
  ASSERT position('gen_random_uuid(), v_short' in v_qr) > 0,
    '1345: the kill-switch branch does not hand the primitive a carry id';
  ASSERT position('v_carry_total := v_carry_total + v_short' in v_qr) > 0,
    '1345: the kill-switch branch does not accumulate the carried total';

  ASSERT to_regprocedure('public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric,jsonb,uuid,numeric)') IS NOT NULL,
    '1345: the nine-argument settlement primitive is missing';
  ASSERT to_regprocedure('public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric)') IS NULL,
    '1345: the six-argument primitive is still present beside the nine-argument one, so a six-argument call is ambiguous';

  ASSERT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema='public' AND table_name='driver_obligations'
                    AND column_name='shortfall_resolution'),
    '1345: driver_obligations.shortfall_resolution is missing';
  ASSERT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='driver_obligations_closure_attribution_check'),
    '1345: the closure attribution constraint is not on the table';
  ASSERT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='driver_obligations_shortfall_carry_fkey'
                  AND NOT condeferrable),
    '1345: the carry reference is missing or deferred';
  ASSERT EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname='public'
                  AND indexname='driver_obligations_carried_from_uidx'),
    '1345: the carry has no identity index';

  ASSERT position('admin_cash_dispute_upheld' in
           pg_get_functiondef('public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure)) > 0,
    '1345: the dispute uphold branch still records no attribution';
  ASSERT position('OBLIGATION_SHORTFALL_CASH_AT_DOOR' in
           pg_get_functiondef('public.merchant_stop_remittance(uuid,numeric,text,text,uuid)'::regprocedure)) > 0,
    '1345: cash mode still settles the full amount with no record of the declaration';
  ASSERT position('settled_amount = v_ob.amount, actual_amount = v_ob.amount' in
           pg_get_functiondef('public.driver_confirm_settlement(uuid,text)'::regprocedure)) > 0,
    '1345: driver_confirm_settlement does not record what it settled';
END $w1$;

-- the delivery-code body as the chain leaves it, to be compared with itself later
CREATE TEMP TABLE zz1345_code ON COMMIT DROP AS
SELECT pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure) AS def;

-- ── world 2: production's shape, built by running the carrier's own rollback ──
\i supabase/rollback/1345_carried_shortfall_and_closure_attribution_rollback.sql

DO $w2a$
DECLARE
  v_code text;
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM information_schema.columns
                      WHERE table_schema='public' AND table_name='driver_obligations'
                        AND column_name='carried_at'),
    '1345: carried_at survived the rollback, so the production half of this test proves nothing';
  ASSERT NOT EXISTS (SELECT 1 FROM information_schema.columns
                      WHERE table_schema='public' AND table_name='driver_obligations'
                        AND column_name='shortfall_resolution'),
    '1345: shortfall_resolution survived the rollback';
  SELECT prosrc INTO v_code FROM pg_proc
   WHERE oid = 'public.captain_confirm_delivery_code(uuid,text)'::regprocedure;
  ASSERT position('CARRIED_SHORTFALL' in v_code) = 0,
    '1345: the refusal survived the rollback, so the door this carrier closes is still shut by something else';
  ASSERT to_regprocedure('public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric)') IS NOT NULL,
    '1345: the six-argument primitive did not come back, so this is not the shape production is in';
  ASSERT to_regprocedure('public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric,jsonb,uuid,numeric)') IS NULL,
    '1345: the nine-argument primitive survived the rollback';
  RAISE NOTICE '1345: production''s shape is in place (no marker, no refusal, the six-argument primitive)';
END $w2a$;

\i supabase/migrations/1345_carried_shortfall_and_closure_attribution.sql


DO $w2b$
DECLARE
  v_code  text;
  v_before text;
  v_qr    text;
BEGIN
  ASSERT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema='public' AND table_name='driver_obligations'
                    AND column_name='carried_at'),
    '1345: the carrier did not add carried_at on a database that never had it - the production path is the one that matters';

  -- The delivery-code postcheck is an identity, not a token. The chain already holds the refusal
  -- (1286 landed on the chain), so a token assertion here would be satisfied by the pre-image and
  -- could not tell this carrier's work from a no-op. Comparing the whole body against the one the
  -- chain held can only pass if the carrier put the refusal in and moved nothing else: it detects
  -- both a missing refusal and a dropped line, and it is the check that catches a body installed
  -- whole instead of spliced when 1344 has landed.
  SELECT prosrc INTO v_code FROM pg_proc
   WHERE oid = 'public.captain_confirm_delivery_code(uuid,text)'::regprocedure;
  SELECT def INTO v_before FROM zz1345_code;
  ASSERT v_code IS NOT DISTINCT FROM v_before,
    '1345: the delivery-code body after the carrier is not the body the chain held. Either the carrier did not put the refusal in, or a line other than the refusal moved - the rollback and the carrier are not inverses here';

  SELECT pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure) INTO v_qr;
  ASSERT position('carried_at' in v_qr) > 0,
    '1345: the carrier did not stamp the carry insert';
  ASSERT position('gen_random_uuid(), v_short' in v_qr) > 0,
    '1345: the carrier did not move the kill-switch carry into the primitive';

  ASSERT to_regprocedure('public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric,jsonb,uuid,numeric)') IS NOT NULL,
    '1345: the carrier did not install the nine-argument primitive';
  ASSERT to_regprocedure('public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric)') IS NULL,
    '1345: the carrier left the six-argument primitive beside the nine-argument one';
  ASSERT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='driver_obligations_closure_attribution_check'),
    '1345: the carrier did not add the closure attribution constraint';
  ASSERT EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname='public'
                  AND indexname='driver_obligations_carried_from_uidx'),
    '1345: the carrier did not add the carry identity index';
  ASSERT position('admin_cash_dispute_upheld' in
           pg_get_functiondef('public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure)) > 0,
    '1345: the carrier did not record the uphold attribution';
  ASSERT position('OBLIGATION_SHORTFALL_CASH_AT_DOOR' in
           pg_get_functiondef('public.merchant_stop_remittance(uuid,numeric,text,text,uuid)'::regprocedure)) > 0,
    '1345: the carrier did not record the cash-at-door declaration';
END $w2b$;

-- ── and the third run, which has to change nothing ──────────────────────────
CREATE TEMP TABLE zz1345_bodies ON COMMIT DROP AS
SELECT 'delivery_code'::text AS f, prosrc AS body FROM pg_proc
  WHERE oid = 'public.captain_confirm_delivery_code(uuid,text)'::regprocedure
UNION ALL SELECT 'remittance_qr', prosrc FROM pg_proc
  WHERE oid = 'public.captain_confirm_remittance_qr(text)'::regprocedure
UNION ALL SELECT 'resolve_dispute', prosrc FROM pg_proc
  WHERE oid = 'public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure
UNION ALL SELECT 'stop_remittance', prosrc FROM pg_proc
  WHERE oid = 'public.merchant_stop_remittance(uuid,numeric,text,text,uuid)'::regprocedure
UNION ALL SELECT 'confirm_settlement', prosrc FROM pg_proc
  WHERE oid = 'public.driver_confirm_settlement(uuid,text)'::regprocedure
UNION ALL SELECT 'merchant_confirm', prosrc FROM pg_proc
  WHERE oid = 'public.merchant_confirm_obligation_paid(uuid)'::regprocedure
UNION ALL SELECT 'settle_from_insurance', prosrc FROM pg_proc
  WHERE oid = 'public.admin_settle_from_insurance(uuid,text)'::regprocedure;

\i supabase/migrations/1345_carried_shortfall_and_closure_attribution.sql

DO $w3$
DECLARE
  v_bad int;
BEGIN
  SELECT count(*) INTO v_bad FROM (
    SELECT f, body FROM zz1345_bodies
    EXCEPT
    SELECT 'delivery_code', prosrc FROM pg_proc
      WHERE oid = 'public.captain_confirm_delivery_code(uuid,text)'::regprocedure
    UNION ALL SELECT 'remittance_qr', prosrc FROM pg_proc
      WHERE oid = 'public.captain_confirm_remittance_qr(text)'::regprocedure
    UNION ALL SELECT 'resolve_dispute', prosrc FROM pg_proc
      WHERE oid = 'public.admin_resolve_cash_dispute(uuid,boolean,text)'::regprocedure
    UNION ALL SELECT 'stop_remittance', prosrc FROM pg_proc
      WHERE oid = 'public.merchant_stop_remittance(uuid,numeric,text,text,uuid)'::regprocedure
    UNION ALL SELECT 'confirm_settlement', prosrc FROM pg_proc
      WHERE oid = 'public.driver_confirm_settlement(uuid,text)'::regprocedure
    UNION ALL SELECT 'merchant_confirm', prosrc FROM pg_proc
      WHERE oid = 'public.merchant_confirm_obligation_paid(uuid)'::regprocedure
    UNION ALL SELECT 'settle_from_insurance', prosrc FROM pg_proc
      WHERE oid = 'public.admin_settle_from_insurance(uuid,text)'::regprocedure
  ) d;
  ASSERT v_bad = 0,
    format('1345: re-applying the carrier changed %s spliced body(ies); the thirteen splices are not idempotent', v_bad);
END $w3$;

ROLLBACK;
