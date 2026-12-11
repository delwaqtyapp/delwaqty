-- 1122: a confirmed side can still report, the merchant has a complaint path, and a
-- handoff that has sat past the line announces itself.
--
-- NUMBER 1122, ALLOCATED BY THE MERGE LANE. It is a MASTER-SIDE NUMBER ONLY. Production's
-- high-water is 877 and nothing above it goes to a production queue until the money chain
-- lands and is verified. This file can be written, reviewed and merged now; it cannot be
-- applied to production now, and it must not be added to any production manifest.
--
-- NO BODY IS PINNED. This file re-creates two bodies and pins neither by md5 nor by length,
-- so it carries no ordering requirement hidden inside a guard. Its edges are declared in
-- supabase/migrations/DEPENDENCIES.txt (533, 489, 907) where the returns-gap derivation
-- reads them.
--
-- HANDOFF DEADLOCK: a confirmed side must be able to report, and a silent handoff must
-- announce itself. Three parts, measured from the tree rather than from the screen.
--
-- THE STUCK CASE. 894:118 settles the handoff money only at v_state = 'both_confirmed',
-- and nothing in the tree puts a timer on any handoff state. So when one side confirms
-- and the other never does, the cash stays with the captain, the obligation stays open
-- and the commission is never posted. Nobody is told.
--
-- WHY A COMPLAINT IS THE WAY OUT, and not a new state. 533:490 makes confirm_handoff
-- refuse a row in ('complaint','resolved'), so a complaint freezes confirmation instead
-- of racing it: the side that has not confirmed cannot push the row to both_confirmed
-- afterwards, and the owner is notified when the complaint is filed. The exit already
-- exists; what is missing is that the party who needs it cannot reach it.
--
-- PART 1, the lock on the driver. 907:676 refuses the driver's complaint when
-- h.driver_confirmed_at IS NOT NULL. A captain who confirmed first, against a merchant
-- who never confirms, is the party with something to report and he is the one refused.
-- The guard narrows to ('both_confirmed','resolved'), which is the state where the money
-- has already settled and a complaint has nothing left to freeze.
--
-- PART 2, the merchant has no complaint path at any state. He gets one at parity with
-- the driver's: same reason bounds, same one-per-handoff idempotence, same 5-in-24h rate
-- limit, same owner notification. Parity is why his own confirmation does not refuse him
-- either: the merchant who handed the cash over and confirmed is the first confirmer in
-- the case this file exists for.
--
-- The record of who complained. complaint_filed_by (907:648-651) is a drivers(id) and
-- cannot hold a merchant, and a merchant does not move between handoffs the way a captain
-- does, so the side is what needs recording, not the filer: complaint_side, 'driver' or
-- 'merchant'. 907's captain-change trigger backfills complaint_filed_by from the old
-- driver; it must not do that to a merchant's complaint, or the record would name a
-- captain who never filed anything.
--
-- PART 3, the list announces itself. admin_list_handoff_followups (533:701-713) returns
-- the rows and nobody is told they exist. A sweep notifies TWO audiences once per order,
-- through _notify_user (489:2-22), whose idempotency key makes a repeat sweep a no-op
-- against the partial unique index at 000_baseline.sql:765.
--
--   The merchant, because he is the one who can confirm or complain. The first cut of this
--   sweep told only him, which left the follow-up list's own audience uninformed. His link
--   is /merchant-dashboard/wallet, where the pending handoffs are rendered
--   (merchant_module.dart:107-111 -> MerchantWalletPage -> PendingHandoffsSection);
--   /admin/handoffs is not his screen and a link there is a refusal, worse than no link.
--   The platform owner, because admin_list_handoff_followups is his (533:706) and he is the
--   only side that can escalate. His link is /admin/handoffs, his screen.
--
--   One key per audience, and per owner: 'handoff_followup:merchant:<order>' and
--   'handoff_followup:owner:<owner id>:<order>'. A single shared key makes the second
--   _notify_user call a duplicate, so exactly one of the two people is ever told, depending
--   on which ran first - and a test that asserts the key rather than the recipient reads
--   that as green. That is how the first cut passed its own test.
--
-- WHY ITS OWN CRON JOB. It could be added to the 10-minute chain at 533:845-849, and it
-- is not: that chain is money sweeps, an exception in this one would abort them for the
-- cycle, and a notification is the least important thing in that loop. A separate job
-- costs one more schedule and cannot take the money sweeps down with it.
--
-- THE 30-MINUTE INTERVAL IS A CHOICE, not a measured number. A stuck handoff holds real
-- money and half an hour is a long time to a merchant watching his till; the reason it is
-- not shorter is that the notice is idempotent and the cost of a shorter interval is only
-- a query, so tightening it to 10 minutes is a one-line change if the owner wants it.
--
-- PART 4, the owner cannot close a case the money has not closed. owner_resolve_handoff
-- (533:716-727) guarded on one thing: the row is not already resolved. Nothing asked whether
-- the goods obligation was settled, so an owner could resolve a stuck handoff with its
-- obligation still open - and that takes the row out of both watchers (533:709-711 and the
-- sweep above), closes the confirmation path (533:490 refuses a resolved row), and leaves
-- 896's delivery-code route as the only way to the money. On a stuck flow-2 order
-- owner_wallet_reconciliation does not cover it either, because it only reads orders that
-- have an order_direct_payments row (533:730-741).
--
-- The guard refuses; it does not settle. Settling on resolve is a money decision, and
-- refusing keeps the case in both watchers with confirmation still available. The order of
-- operations is: clear the obligation, then close the follow-up.
--
-- NOT IN THIS FILE, deliberately: no expiry, no timer, no state that closes a handoff on
-- its own. How long a handoff may sit is the owner's decision and it is unanswered.

DO $a0$
BEGIN
  IF to_regclass('public.direct_handoffs') IS NULL
     OR to_regclass('public.notifications') IS NULL
     OR to_regprocedure('public._notify_user(uuid,text,text,text,text,text,text,uuid,text,text,text,text)') IS NULL
     OR to_regprocedure('public.confirm_handoff(uuid)') IS NULL THEN
    RAISE EXCEPTION 'handoff deadlock aborted: the handoff or notification objects are missing';
  END IF;
END $a0$;

-- the column both complaint paths write, before either is re-created --
ALTER TABLE public.direct_handoffs
  ADD COLUMN IF NOT EXISTS complaint_side text;
ALTER TABLE public.direct_handoffs
  DROP CONSTRAINT IF EXISTS direct_handoffs_complaint_side_check;
ALTER TABLE public.direct_handoffs
  ADD CONSTRAINT direct_handoffs_complaint_side_check
  CHECK (complaint_side IS NULL OR complaint_side IN ('driver', 'merchant'));
COMMENT ON COLUMN public.direct_handoffs.complaint_side IS
  'which side filed the complaint: driver or merchant. NULL on a handoff nobody has complained about. complaint_filed_by names the captain and cannot hold a merchant, so the side is what a merchant complaint records.';
-- Rows that already carry a complaint are the driver's: the merchant had no path until now.
UPDATE public.direct_handoffs SET complaint_side = 'driver'
 WHERE complaint_at IS NOT NULL AND complaint_side IS NULL;


-- ---------------------------------------------------------------- part 1 --
-- 907's body, one clause narrower. Everything else is byte for byte 907:664-697.
CREATE OR REPLACE FUNCTION public.driver_file_handoff_complaint(p_order_id uuid, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE h public.direct_handoffs%ROWTYPE; v_uid uuid := auth.uid(); v_reason text := btrim(COALESCE(p_reason, ''));
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  IF char_length(v_reason) < 3 OR char_length(v_reason) > 300 THEN RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED'); END IF;
  SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND OR NOT EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = h.driver_id AND d.user_id = v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  -- 907 refused a captain who had already confirmed. He is the first confirmer this file
  -- exists for, so only the settled states refuse him now.
  IF h.state IN ('both_confirmed', 'resolved') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  IF h.state = 'complaint' THEN RETURN jsonb_build_object('ok', true, 'already', true); END IF;
  IF (SELECT count(*) FROM public.direct_handoffs x
       WHERE x.complaint_filed_by = h.driver_id
         AND x.complaint_at > now() - interval '24 hours') >= 5 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'RATE_LIMITED');
  END IF;
  UPDATE public.direct_handoffs
     SET state = 'complaint', complaint_reason = v_reason, complaint_at = now(),
         complaint_filed_by = h.driver_id, complaint_side = 'driver'
   WHERE order_id = p_order_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT u.id, 'شكوى سائق: لم يستلم أجرة التوصيل', 'الطلب ' || left(p_order_id::text, 8) || ' عليه شكوى من السائق.',
         'handoff_complaint', jsonb_build_object('order_id', p_order_id), 'normal', true
    FROM public.users u WHERE u.role = 'owner';
  RETURN jsonb_build_object('ok', true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.merchant_file_handoff_complaint(p_order_id uuid, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE h public.direct_handoffs%ROWTYPE; v_uid uuid := auth.uid(); v_reason text := btrim(COALESCE(p_reason, ''));
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  IF char_length(v_reason) < 3 OR char_length(v_reason) > 300 THEN RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED'); END IF;
  SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE;
  -- the same owner test confirm_handoff uses at 533:487, so the two agree on who the merchant is
  IF NOT FOUND OR NOT EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = h.merchant_id AND m.owner_user_id = v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  -- his own confirmation does not refuse him: he is the first confirmer in the case this exists for
  IF h.state IN ('both_confirmed', 'resolved') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  IF h.state = 'complaint' THEN RETURN jsonb_build_object('ok', true, 'already', true); END IF;
  IF (SELECT count(*) FROM public.direct_handoffs x
       WHERE x.merchant_id = h.merchant_id
         AND x.complaint_side = 'merchant'
         AND x.complaint_at > now() - interval '24 hours') >= 5 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'RATE_LIMITED');
  END IF;
  UPDATE public.direct_handoffs
     SET state = 'complaint', complaint_reason = v_reason, complaint_at = now(),
         complaint_side = 'merchant'
   WHERE order_id = p_order_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT u.id, 'شكوى تاجر: التسليم معلق', 'الطلب ' || left(p_order_id::text, 8) || ' عليه شكوى من التاجر.',
         'handoff_complaint_merchant', jsonb_build_object('order_id', p_order_id), 'normal', true
    FROM public.users u WHERE u.role = 'owner';
  RETURN jsonb_build_object('ok', true);
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_file_handoff_complaint(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_file_handoff_complaint(uuid, text) TO authenticated;

-- 907:605-637, with one change: a merchant's complaint does not get a captain's name
-- written into complaint_filed_by when the handoff later moves.
CREATE OR REPLACE FUNCTION public._direct_handoff_captain_change()
 RETURNS trigger LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.driver_id IS NOT DISTINCT FROM OLD.driver_id THEN RETURN NEW; END IF;
  IF OLD.state IN ('both_confirmed', 'resolved') THEN
    -- A reassignment that is dropped into a log line is the same defect as a guard that returns
    -- NULL: it looks handled and it is not. Once the money for this handoff is settled the captain
    -- it names is the captain who is paid, so a change to it is refused where the person making it
    -- can see the refusal, and the handoff moves only through the dispute path.
    RAISE EXCEPTION 'HANDOFF_CAPTAIN_LOCKED: handoff % is % and stays with the captain it names (driver %). Moving it needs the dispute path, not an update.',
      OLD.order_id, OLD.state, OLD.driver_id
      USING ERRCODE = 'P0001';
  END IF;
  IF OLD.state = 'complaint' OR NEW.state = 'complaint' OR NEW.complaint_filed_by IS NOT NULL THEN
    NEW.driver_confirmed_at := NULL;
    -- the filer is recorded only for a driver's complaint: complaint_filed_by is a drivers(id)
    IF COALESCE(NEW.complaint_side, OLD.complaint_side) = 'driver' THEN
      NEW.complaint_filed_by := COALESCE(NEW.complaint_filed_by, OLD.complaint_filed_by, OLD.driver_id);
    END IF;
    NEW.complaint_side := COALESCE(NEW.complaint_side, OLD.complaint_side);
    NEW.complaint_at := COALESCE(NEW.complaint_at, OLD.complaint_at, now());
    NEW.complaint_reason := COALESCE(NEW.complaint_reason, OLD.complaint_reason);
    NEW.state := 'complaint';
    RETURN NEW;
  END IF;
  NEW.driver_confirmed_at := NULL;
  NEW.state := CASE WHEN NEW.merchant_confirmed_at IS NOT NULL THEN 'merchant_confirmed' ELSE 'pending' END;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._direct_handoff_captain_change() FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------- part 3 --
-- One notice per order, per audience, ever, for a handoff that has sat past the 24-hour
-- line or is in complaint. The key is what makes a repeat sweep a no-op; the list itself is
-- unchanged.
CREATE OR REPLACE FUNCTION public._handoff_followup_announce()
 RETURNS integer LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE r RECORD; v_owner uuid; v_merchant_user uuid; v_n integer := 0;
BEGIN
  FOR r IN
    SELECT h.order_id, h.merchant_id, h.state, h.delivered_at
      FROM public.direct_handoffs h
     WHERE h.state = 'complaint'
        OR (h.state IN ('pending', 'merchant_confirmed', 'driver_confirmed')
            AND h.delivered_at < now() - interval '24 hours')
  LOOP
    -- The merchant: he can confirm or complain, and the pending handoffs are on his wallet
    -- screen. Not /admin/handoffs - that is the owner's screen and would refuse him.
    SELECT m.owner_user_id INTO v_merchant_user FROM public.merchants m WHERE m.id = r.merchant_id;
    IF v_merchant_user IS NOT NULL THEN
      PERFORM public._notify_user(
        v_merchant_user,
        'تسليم مستني تأكيد من أكتر من ٢٤ ساعة',
        'الطلب ' || left(r.order_id::text, 8) || ' لسه ' || r.state || '. افتح المحفظة و أكّد التسليم أو قدّم شكوى.',
        'A handoff has been waiting over 24 hours',
        'Order ' || left(r.order_id::text, 8) || ' is still ' || r.state || '. Open your wallet to confirm it or report a problem.',
        'handoff_followup', 'handoff', r.order_id, 'review',
        '/merchant-dashboard/wallet',
        'handoff_followup:merchant:' || r.order_id::text);
      v_n := v_n + 1;
    END IF;
    -- The platform owner: the audience of the follow-up list itself (533:706). One key per
    -- owner, because a key shared by several owners would let the first insert swallow the
    -- rest through the partial unique index.
    FOR v_owner IN SELECT u.id FROM public.users u WHERE u.role = 'owner' LOOP
      PERFORM public._notify_user(
        v_owner,
        'تسليم مستني تأكيد من أكتر من ٢٤ ساعة',
        'الطلب ' || left(r.order_id::text, 8) || ' لسه ' || r.state || '. راجعه من قائمة المتابعة.',
        'A handoff has been waiting over 24 hours',
        'Order ' || left(r.order_id::text, 8) || ' is still ' || r.state || '. Review it in the follow-up list.',
        'handoff_followup', 'handoff', r.order_id, 'review',
        '/admin/handoffs',
        'handoff_followup:owner:' || v_owner::text || ':' || r.order_id::text);
      v_n := v_n + 1;
    END LOOP;
  END LOOP;
  RETURN v_n;
END;
$function$;
REVOKE ALL ON FUNCTION public._handoff_followup_announce() FROM PUBLIC, anon, authenticated;

DO $cron$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    -- Schedule only when the job is absent, and never unschedule it first. An
    -- unschedule-then-schedule of the same name gives the job a new jobid with an empty
    -- run history on every re-apply, so a job that looks healthy has never run - the shape
    -- tool/check_cron_reschedule.py exists to catch, and the reason jobid 159 was trusted.
    -- A change to the command or the interval of an existing job is its own migration, with
    -- its own reason, not a side effect of re-applying this one.
    IF NOT EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'handoff-followup-announce') THEN
      PERFORM cron.schedule('handoff-followup-announce', '*/30 * * * *',
                            $cmd$SELECT public._handoff_followup_announce()$cmd$);
    END IF;
  END IF;
END $cron$;

-- ---------------------------------------------------------------- part 4 --
-- 533:716-727, with one addition: an open goods obligation refuses the close.
CREATE OR REPLACE FUNCTION public.owner_resolve_handoff(p_order_id uuid, p_notes text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE v_ob uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  -- The money this handoff exists to settle. Closing the row while it is open would remove
  -- the case from the follow-up list and the sweep, and a resolved row cannot be confirmed
  -- (533:490), so the handoff path could never settle it afterwards.
  SELECT id INTO v_ob FROM public.driver_obligations
   WHERE order_id = p_order_id AND kind = 'goods' AND status = 'open'
   LIMIT 1;
  IF v_ob IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'OBLIGATION_OPEN',
      'message_ar', 'فيه مستحقات مفتوحة على الطلب ده. اقفلها الأول، بعدين اقفل المتابعة.',
      'message_en', 'This order still has an open goods obligation. Clear it first, then close the follow-up.');
  END IF;
  UPDATE public.direct_handoffs SET state = 'resolved', resolved_by = auth.uid(), resolved_at = now(), resolve_notes = left(btrim(COALESCE(p_notes, '')), 300)
   WHERE order_id = p_order_id AND state <> 'resolved';
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- ------------------------------------------------------------- postcheck --
DO $pc$
DECLARE v_def text;
BEGIN
  SELECT pg_get_functiondef('public.driver_file_handoff_complaint(uuid,text)'::regprocedure) INTO v_def;
  IF position('driver_confirmed_at IS NOT NULL' in v_def) > 0 THEN
    RAISE EXCEPTION 'the driver complaint still refuses a captain who confirmed';
  END IF;
  SELECT pg_get_functiondef('public.merchant_file_handoff_complaint(uuid,text)'::regprocedure) INTO v_def;
  IF position('owner_user_id' in v_def) = 0 THEN
    RAISE EXCEPTION 'the merchant complaint does not authorize the merchant owner';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'direct_handoffs'
                    AND column_name = 'complaint_side') THEN
    RAISE EXCEPTION 'complaint_side was not added';
  END IF;
  SELECT pg_get_functiondef('public._handoff_followup_announce()'::regprocedure) INTO v_def;
  IF position('/merchant-dashboard/wallet' in v_def) = 0 OR position('/admin/handoffs' in v_def) = 0 THEN
    RAISE EXCEPTION 'the follow-up sweep does not reach both audiences: the merchant''s screen or the owner''s list is missing';
  END IF;
  IF position('handoff_followup:owner:' in v_def) = 0 OR position('handoff_followup:merchant:' in v_def) = 0 THEN
    RAISE EXCEPTION 'the follow-up sweep shares one key across two audiences, so only the first notice lands';
  END IF;
  SELECT pg_get_functiondef('public.owner_resolve_handoff(uuid,text)'::regprocedure) INTO v_def;
  IF position('OBLIGATION_OPEN' in v_def) = 0 OR position('kind = ''goods''' in v_def) = 0 THEN
    RAISE EXCEPTION 'the owner can still close a handoff whose goods obligation is open';
  END IF;
END $pc$;
