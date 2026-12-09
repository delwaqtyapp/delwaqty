-- 1262_insurance_zero_hold_release_test.sql
--
-- One property: a reservation held at zero releases instead of raising 23514, so
-- the settlement that calls it can finish; and the repair flips zero-amount holds
-- and only those. Every assertion is a delta or a per-order fact, so nothing here
-- ages with the clock.
-- Agent: money-chain

BEGIN;
SELECT plan(16);

-- ── fixture: four captains, four orders. ──────────────────────────────────
-- No orders row is needed: driver_insurance_reservations.order_id carries no
-- foreign key (749:1254-1266).
INSERT INTO public.driver_insurance_accounts (driver_id, balance, reserved) VALUES
  ('2c000000-0000-4000-8000-0000000000a1',   0.00,  0.00),
  ('2c000000-0000-4000-8000-0000000000a2', 100.00, 50.00),
  ('2c000000-0000-4000-8000-0000000000a3',   0.00,  0.00),
  ('2c000000-0000-4000-8000-0000000000a4', 100.00, 25.00);

-- ── case 1: the guard. A hold of zero releases, and journals nothing. ─────
INSERT INTO public.driver_insurance_reservations (driver_id, order_id, amount, status)
VALUES ('2c000000-0000-4000-8000-0000000000a1','2c000000-0000-4000-8000-0000000000b1', 0.00, 'held');

SELECT ok(public._driver_insurance_release('2c000000-0000-4000-8000-0000000000a1',
                                           '2c000000-0000-4000-8000-0000000000b1'),
          'releasing a zero-amount hold returns true instead of raising 23514');

SELECT is((SELECT status FROM public.driver_insurance_reservations
            WHERE order_id = '2c000000-0000-4000-8000-0000000000b1'),
          'released', 'the zero-amount hold is flipped to released');

SELECT is((SELECT count(*)::integer FROM public.driver_insurance_ledger
            WHERE order_id = '2c000000-0000-4000-8000-0000000000b1' AND kind = 'release'),
          0, 'no release row is written into the ledger for a zero hold');

SELECT is((SELECT reserved FROM public.driver_insurance_accounts
            WHERE driver_id = '2c000000-0000-4000-8000-0000000000a1'),
          0.00::numeric, 'the account reserved is unchanged by a zero release');

-- ── case 2: a real hold still journals its release. ───────────────────────
INSERT INTO public.driver_insurance_reservations (driver_id, order_id, amount, status)
VALUES ('2c000000-0000-4000-8000-0000000000a2','2c000000-0000-4000-8000-0000000000b2', 50.00, 'held');

SELECT ok(public._driver_insurance_release('2c000000-0000-4000-8000-0000000000a2',
                                           '2c000000-0000-4000-8000-0000000000b2'),
          'releasing a 50.00 hold still returns true');

SELECT is((SELECT amount FROM public.driver_insurance_ledger
            WHERE order_id = '2c000000-0000-4000-8000-0000000000b2' AND kind = 'release'),
          (-50.00)::numeric, 'the 50.00 hold is journaled as -50.00');

SELECT is((SELECT reserved FROM public.driver_insurance_accounts
            WHERE driver_id = '2c000000-0000-4000-8000-0000000000a2'),
          0.00::numeric, 'the 50.00 comes off the account reserved');

-- ── case 3: the repair flips zero holds, and only zero holds. ─────────────
INSERT INTO public.driver_insurance_reservations (driver_id, order_id, amount, status) VALUES
  ('2c000000-0000-4000-8000-0000000000a3','2c000000-0000-4000-8000-0000000000b3',  0.00, 'held'),
  ('2c000000-0000-4000-8000-0000000000a4','2c000000-0000-4000-8000-0000000000b4', 25.00, 'held');

CREATE TEMP TABLE t_zero_before ON COMMIT DROP AS
  SELECT count(*)::integer AS n FROM public.driver_insurance_reservations
   WHERE status = 'held' AND amount = 0;

SELECT is(public._driver_insurance_release_zero_holds(),
          (SELECT n FROM t_zero_before),
          'the repair flips exactly the zero-amount holds that were held');

SELECT is((SELECT status FROM public.driver_insurance_reservations
            WHERE order_id = '2c000000-0000-4000-8000-0000000000b3'),
          'released', 'the zero hold the repair found is released');

SELECT ok((SELECT released_at IS NOT NULL FROM public.driver_insurance_reservations
            WHERE order_id = '2c000000-0000-4000-8000-0000000000b3'),
          'the repaired row carries a released_at');

SELECT is((SELECT status FROM public.driver_insurance_reservations
            WHERE order_id = '2c000000-0000-4000-8000-0000000000b4'),
          'held', 'a non-zero hold is not touched by the repair');

SELECT is(public._driver_insurance_release_zero_holds(), 0,
          'a second run flips nothing, so the repair is idempotent');

SELECT is((SELECT count(*)::integer FROM public.driver_insurance_reservations
            WHERE status = 'held' AND amount = 0),
          0, 'no zero-amount hold is left in status held');

-- ── case 4: the composed body is pinned, so a later splice cannot drop the
-- guard. The md5 and the length are the body 1262 installs; a migration that
-- re-emits this function has to come here and re-pin, which is the moment
-- somebody reads whether the guard survived.
SELECT is(md5(p.prosrc), 'e8c39fdf53bdba1bd4b6f226f1cdd1ad',
          'the installed _driver_insurance_release body is the one 1262 wrote')
  FROM pg_proc p WHERE p.oid = 'public._driver_insurance_release(uuid,uuid)'::regprocedure;

SELECT is(length(p.prosrc), 3020,
          'and its length is the pinned one')
  FROM pg_proc p WHERE p.oid = 'public._driver_insurance_release(uuid,uuid)'::regprocedure;

SELECT ok(position('IF r.amount <> 0 THEN' in p.prosrc) > 0,
          'the zero-amount guard is present in the installed body')
  FROM pg_proc p WHERE p.oid = 'public._driver_insurance_release(uuid,uuid)'::regprocedure;

SELECT * FROM finish();
ROLLBACK;
