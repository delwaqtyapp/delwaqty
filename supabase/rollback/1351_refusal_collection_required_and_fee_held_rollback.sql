-- Rollback for 1351: the hold trigger, the reason-only refusal route, and the held-fee
-- read go away.
--
-- No top-level BEGIN/COMMIT. Runs on a database where 1338, 1339 and 1344 are applied.
--
-- What this restores, stated rather than implied: after this rollback the
-- reason-only route does not exist at all. It does NOT restore 1344's version of that
-- route, because that version decided the cash position from the arrival gate and paid
-- the captain the full fee on a guess - which is the behaviour 1351 exists to remove,
-- and re-installing it in a rollback would put the hole back with no note in the chain.
-- A caller that still sends a reason and no collection answer gets "function not
-- found", which is a refusal at the door rather than a payment on a guess.
--
-- The hold trigger is dropped with it, so an unrecorded refusal goes back to recording
-- nothing and paying nothing. That is 1338's behaviour, which is a silent loss - the
-- reason 1351 exists. Rolling back is therefore a deliberate return to a known gap, not
-- a return to a safe state.
--
-- The two routes that predate this file - the two-argument body and the boolean one -
-- are not touched. This file did not create them and does not own their rollback.

-- the read first, so nothing can call it while the trigger is going away
DROP FUNCTION IF EXISTS public.admin_list_held_refusal_fees(integer);

-- the hold
DROP TRIGGER IF EXISTS trg_hold_refusal_fee_unrecorded ON public.delivery_incidents;
DROP FUNCTION IF EXISTS public._hold_refusal_fee_when_collection_unrecorded();

-- the reason-only route: dropped only if it is the body this file wrote. A route that
-- somebody else has since replaced is left alone and this rollback refuses, because
-- dropping a body this file did not write is how a rollback becomes a second change.
DO $r$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.captain_report_customer_refused(uuid,text,text)');
  IF v_src IS NULL THEN
    RETURN;  -- already gone
  END IF;
  IF position('COLLECTION_REQUIRED' in v_src) = 0 THEN
    RAISE EXCEPTION '1351 rollback: captain_report_customer_refused(uuid,text,text) is not the refusing body this file wrote; refusing to drop a route another migration owns';
  END IF;
  DROP FUNCTION public.captain_report_customer_refused(uuid, text, text);
END
$r$;

-- and prove the two older routes survived
DO $r$
BEGIN
  IF to_regprocedure('public.captain_report_customer_refused(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '1351 rollback: the two-argument refusal route is gone, and this file never owned it';
  END IF;
  IF to_regprocedure('public.captain_report_customer_refused(uuid,text,boolean)') IS NULL THEN
    RAISE EXCEPTION '1351 rollback: the boolean refusal route is gone, and this file never owned it';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_trigger
              WHERE tgname = 'trg_hold_refusal_fee_unrecorded'
                AND tgrelid = 'public.delivery_incidents'::regclass) THEN
    RAISE EXCEPTION '1351 rollback: the hold trigger still exists';
  END IF;
END
$r$;
