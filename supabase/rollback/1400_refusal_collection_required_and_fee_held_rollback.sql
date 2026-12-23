-- Rollback for 1400: the hold trigger, the reason-only refusal route, and the
-- held-fee read go away.
--
-- No top-level BEGIN/COMMIT. Runs on a database where 1338, 1339, 1386 and
-- 1398 are applied.
--
-- What this restores, stated rather than implied: after this rollback the
-- reason-only route does not exist at all. It does NOT restore any earlier
-- version of that route, because the behaviour 1400 exists to remove is a
-- refusal recorded as if the cash question had been answered.
-- A caller that still sends a reason and no collection answer gets
-- "function not found", which is a refusal at the door rather than a
-- payment on a guess.
--
-- The hold trigger is dropped with it, so an unrecorded refusal goes back
-- to recording nothing on the incident row and paying nothing: the fee is
-- owed invisibly again (1386's answer still says held, but no row carries
-- the hold and no list can find it). That is the known gap 1400 exists to
-- close. Rolling back is therefore a deliberate return to that gap, not a
-- return to a safe state. Held flags already written - the trigger's and
-- the backfill's alike - stay on their incidents and stay releasable
-- through 1398's door, which this file does not own: that door pays a
-- held fee on an open or ordinarily-resolved incident, and a rejected
-- refusal's fee is never held for it to refuse - 1398's reject door
-- clears the hold and this file's backfill never re-holds a rejected
-- row, marker included - so every flag the notice below counts names a
-- fee the door can still pay. No flag is cleared here.
--
-- The routes that predate this file - the two-argument body, the boolean
-- one, and 1398's four-argument wrapper - are not touched. This file did
-- not create them and does not own their rollback; the postcheck below
-- pins the two 1398 bodies to prove they survived byte-identical.

-- Held flags stay, counted out loud rather than cleared in silence: the
-- trigger's holds and the backfill's holds alike remain on their incidents
-- and stay releasable through 1398's door, which this file does not own -
-- open and ordinarily-resolved incidents alike, since that door pays
-- both and refuses only a rejected refusal, whose fee is never held.
-- Clearing them here would unhold fees captains are still owed; a fee
-- already released carries no flag and is untouched either way.
DO $r1400_notice$
DECLARE v_held bigint;
BEGIN
  SELECT count(*) INTO v_held FROM public.delivery_incidents
   WHERE kind = 'customer_refused' AND refusal_fee_held;
  IF v_held > 0 THEN
    RAISE NOTICE '1400 rollback: % held refusal fee(s) stay flagged on their incidents and releasable through admin_release_held_refusal_fee, which pays a held fee on an open or ordinarily-resolved incident (a rejected refusal''s fee is never held: the reject door clears the hold and the backfill never re-holds it); this rollback unholds none of them', v_held;
  END IF;
END
$r1400_notice$;

-- the read first, so nothing can call it while the trigger is going away
DROP FUNCTION IF EXISTS public.admin_list_held_refusal_fees(integer);

-- the hold
DROP TRIGGER IF EXISTS trg_hold_refusal_fee_unrecorded ON public.delivery_incidents;
DROP FUNCTION IF EXISTS public._hold_refusal_fee_when_collection_unrecorded();

-- the reason-only route: dropped only if it is the body this file wrote. A route that
-- somebody else has since replaced is left alone and this rollback refuses, because
-- dropping a body this file did not write is how a rollback becomes a second change.
DO $r1400a$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.captain_report_customer_refused(uuid,text,text)');
  IF v_src IS NULL THEN
    RETURN;  -- already gone
  END IF;
  IF position('COLLECTION_REQUIRED' in v_src) = 0 THEN
    RAISE EXCEPTION '1400 rollback: captain_report_customer_refused(uuid,text,text) is not the refusing body this file wrote; refusing to drop a route another migration owns';
  END IF;
  DROP FUNCTION public.captain_report_customer_refused(uuid, text, text);
END
$r1400a$;

-- and prove the two older routes survived
DO $r1400$
DECLARE
  v_md5 text; v_len integer;
BEGIN
  IF to_regprocedure('public.captain_report_customer_refused(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '1400 rollback: the two-argument refusal route is gone, and this file never owned it';
  END IF;
  IF to_regprocedure('public.captain_report_customer_refused(uuid,text,boolean)') IS NULL THEN
    RAISE EXCEPTION '1400 rollback: the boolean refusal route is gone, and this file never owned it';
  END IF;
  IF to_regprocedure('public.captain_report_customer_refused(uuid,text,text,boolean)') IS NULL THEN
    RAISE EXCEPTION '1400 rollback: the four-argument refusal route is gone, and this file never owned it';
  END IF;
  SELECT md5(rtrim(p.prosrc, E'\n')), length(rtrim(p.prosrc, E'\n')) INTO v_md5, v_len
    FROM pg_proc p WHERE p.oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'f67d8ab62a0c1a86d520b931ba199d6e' OR v_len IS DISTINCT FROM 10428 THEN
    RAISE EXCEPTION '1400 rollback: the two-argument refusal route moved (found % / %); this file never owned it', v_len, v_md5;
  END IF;
  SELECT md5(rtrim(p.prosrc, E'\n')), length(rtrim(p.prosrc, E'\n')) INTO v_md5, v_len
    FROM pg_proc p WHERE p.oid = 'public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '7d4bb7f5fa2750aa0ff1f8be63cae6d7' OR v_len IS DISTINCT FROM 14789 THEN
    RAISE EXCEPTION '1400 rollback: the boolean refusal route moved (found % / %); this file never owned it', v_len, v_md5;
  END IF;
  IF EXISTS (SELECT 1 FROM pg_trigger
              WHERE tgname = 'trg_hold_refusal_fee_unrecorded'
                AND tgrelid = 'public.delivery_incidents'::regclass) THEN
    RAISE EXCEPTION '1400 rollback: the hold trigger still exists';
  END IF;
END
$r1400$;
