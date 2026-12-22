-- 1395: a confirmed side can still report, the merchant has a complaint
-- path, a handoff that has sat past the line announces itself, and the
-- owner cannot close a case the money has not closed. Re-cut of 1122
-- (PR #1781) above the 1394 high-water. Number issued by the acting DB
-- keeper 2026-12-15 (#1933 comment 7729442133).
--
-- WHY A RE-CUT, NOT A RENUMBER. 1122 was written against an older master
-- and pinned no body ("NO BODY IS PINNED" is its own header), so carrying
-- it forward by number alone would re-create three bodies on faith. This
-- file splices each of the four bodies it changes, pins the pre-image
-- and the post-image of every body it installs, refuses loudly on any
-- drift, and proves inside itself that removing the splices from each
-- installed body returns the pinned pre-image digest exactly. The two
-- new bodies (the merchant complaint path and the follow-up sweep) are
-- pinned at their post-image and refused if a different body already
-- holds either name. The fourth splice is the follow-up list itself:
-- 1395 records which side complained, and 533's list does not return
-- the side, so on the owner's screen a merchant's complaint and a
-- captain's read identically. The list now returns complaint_side
-- beside the reason it already returns.
--
-- PIN, DUAL-SOURCED. Stripped length and md5 of prosrc with trailing
-- newlines stripped, measured on production 2026-12-15 (resume-1044):
-- driver_file_handoff_complaint(uuid,text) 1890 /
-- 4ff37a5f42122d675f387f45810a6117, SECURITY DEFINER, search_path
-- public, pg_temp, EXECUTE for authenticated and not anon;
-- _direct_handoff_captain_change() 1638 /
-- 73c78d9e46e8d4146740ce8dfcb4c995, not SECURITY DEFINER, EXECUTE for
-- neither client role, behind trigger trg_direct_handoff_captain_change;
-- owner_resolve_handoff(uuid,text) 466 /
-- 33737ef0310d6d8773b55be4d494d51d, SECURITY DEFINER, EXECUTE for
-- authenticated and not anon; admin_list_handoff_followups(integer)
-- 731 / 9ce1e2f61a02a995ceae31756474b889, STABLE SECURITY DEFINER,
-- EXECUTE for authenticated and not anon (533's own grant loop).
-- merchant_file_handoff_complaint and
-- _handoff_followup_announce are absent. direct_handoffs holds 14
-- columns and zero rows - no complaint_side, and no complaint for the
-- backfill to label yet. pg_cron 1.6.4 runs 16 active jobs, none of
-- them a handoff follow-up. The master chain reproduces the four
-- pre-images byte-identically (533 builds owner_resolve_handoff and
-- admin_list_handoff_followups, 907 re-creates the other two, and no
-- later migration in the chain to 1feecb1a touches any of the four -
-- verified by extracting the chain bodies at 1feecb1a and matching
-- all four digests), so each pin names one body in both worlds.
-- Installed post-images: driver 2036 /
-- 61f58f2f22f464d33c61f621d17fe7ee, captain-change 2443 /
-- 6464d3512d0bde38067c27a6e0501564, owner-resolve 1191 /
-- 1d44f8e652c2e2969d255d5190310052, admin list 765 /
-- be7414d64d7c9532257d4c57ade91cb2, merchant complaint 1932 /
-- 387153bcf436f1a6c99a642ccfd80e6e, follow-up sweep 2198 /
-- cb3055095c0f93a3b6b99668c50a3e33.
--
-- THE STUCK CASE (1122's measurement, still the tree's shape). 894
-- settles the handoff money only at both_confirmed, and nothing puts a
-- timer on any handoff state. When one side confirms and the other
-- never does, the cash stays with the captain, the goods obligation
-- stays open, the commission is never posted, and nobody is told.
--
-- WHY A COMPLAINT IS THE WAY OUT, and not a new state. 533's
-- confirm_handoff refuses a row in ('complaint','resolved'), so a
-- complaint freezes confirmation instead of racing it: the side that
-- has not confirmed cannot push the row to both_confirmed afterwards,
-- and the owner is notified when the complaint is filed. The exit
-- already exists; what is missing is that the party who needs it
-- cannot reach it.
--
-- PART 1, the lock on the driver. 907 refuses the driver's complaint
-- when h.driver_confirmed_at IS NOT NULL. A captain who confirmed
-- first, against a merchant who never confirms, is the party with
-- something to report and he is the one refused. The splice narrows
-- the refusal to ('both_confirmed','resolved') - the states where the
-- money has already settled and a complaint has nothing left to
-- freeze - and records complaint_side = 'driver' beside the filer
-- 907 already records. Everything else in the body is the pinned
-- body, proven by the removal check.
--
-- PART 2, the merchant has no complaint path at any state. He gets
-- one at parity with the driver's: same reason bounds, same
-- one-per-handoff idempotence, same 5-in-24h rate limit, same owner
-- notification. Parity is why his own confirmation does not refuse
-- him either: the merchant who handed the cash over and confirmed is
-- the first confirmer in the case this file exists for. The owner
-- test is confirm_handoff's own (merchants.owner_user_id), so the two
-- agree on who the merchant is.
--
-- The record of who complained. complaint_filed_by (907) is a
-- drivers(id) and cannot hold a merchant, and a merchant does not
-- move between handoffs the way a captain does, so the side is what
-- needs recording: complaint_side, 'driver' or 'merchant', NULL on a
-- handoff nobody has complained about. Existing complaints are the
-- driver's - the merchant had no path until now - so the backfill
-- labels them 'driver' and nothing else.
--
-- The captain-change trigger, two splices. First, the backfill: 907
-- writes complaint_filed_by from the old driver on every complaint
-- the handoff carries, which on a merchant's complaint would name a
-- captain who never filed anything. The splice records the filer only
-- when the complaint's side is 'driver', and carries complaint_side
-- itself across the move like the other complaint facts. Second, the
-- settled lock: 907 silently reverts a captain change on a settled
-- handoff into a WARNING log line. A reassignment dropped into a log
-- line looks handled and is not, so the splice refuses it where the
-- person making it can see the refusal (HANDOFF_CAPTAIN_LOCKED) and
-- the handoff moves only through the dispute path. This is the one
-- behaviour change in this file beyond the complaint record; it is
-- 1122's own call, carried here as a named splice so it can be
-- judged - and rolled back - on its own.
--
-- PART 3, the list announces itself. admin_list_handoff_followups
-- (533) returns the stuck rows and nobody is told they exist. The
-- sweep notifies TWO audiences once per order through _notify_user
-- (489), whose idempotency key makes a repeat sweep a no-op. The
-- merchant, because he is the one who can confirm or complain; his
-- link is /merchant-dashboard/wallet, where the pending handoffs are
-- rendered - /admin/handoffs is not his screen and a link there is a
-- refusal, worse than no link. The platform owner, because the
-- follow-up list is his and he is the only side that can escalate;
-- his link is /admin/handoffs. One key per audience and per owner -
-- 'handoff_followup:merchant:<order>' and
-- 'handoff_followup:owner:<owner id>:<order>' - because a single
-- shared key makes the second insert a duplicate and exactly one of
-- the two people is ever told. Its own cron job every 30 minutes,
-- scheduled only when absent and never unscheduled first: an
-- unschedule-then-schedule gives the job a new jobid with an empty
-- run history on every re-apply, so a job that looks healthy has
-- never run. A job that already holds the name with a different
-- schedule or command is refused, not silently kept - changing it is
-- its own migration. The 30-minute interval is a choice, not a
-- measured number; tightening it is a one-line change if the owner
-- wants it.
--
-- PART 4, the owner cannot close a case the money has not closed.
-- owner_resolve_handoff (533) guarded on one thing: the row is not
-- already resolved. Nothing asked whether the goods obligation was
-- settled, so an owner could resolve a stuck handoff with its
-- obligation still open - taking the row out of both watchers,
-- closing the confirmation path (a resolved row cannot be
-- confirmed), and leaving the delivery-code route as the only way to
-- the money. The splice refuses the close while a goods obligation
-- for the order is open (OBLIGATION_OPEN) and settles nothing:
-- settling on resolve is a money decision, and refusing keeps the
-- case in both watchers with confirmation still available. Clear the
-- obligation, then close the follow-up.
--
-- PART 5, the list says who complained. complaint_side is recorded by
-- both complaint paths and carried across a captain change, but
-- admin_list_handoff_followups (533) returns the reason and not the
-- side, so the owner's screen shows the same card for a merchant's
-- complaint and a captain's - the two cases this file exists to
-- separate, indistinguishable where the owner acts on them. One pair
-- joins the object the list already builds: 'complaint_side' beside
-- 'complaint_reason'. Nothing else in the list moves: the same rows,
-- the same order, the same limit, the same owner refusal. A row
-- nobody complained about returns the side as NULL, which the screen
-- reads as no side to name.
--
-- THE STATES. Each pinned pre-image: the splices land and the
-- post-image is verified. Each post-image already present (a
-- re-run): certified, nothing written. Anything else - a drifted
-- body, a missing function, a changed posture, an anchor that moved,
-- a foreign body under a new name, a cron job holding the name with
-- another definition: refused loudly with the measured length and
-- md5. A drifted money body is read by a person, never spliced by a
-- carrier that cannot name what drifted.
--
-- WHAT IT DOES NOT DO: no expiry, no timer, no state that closes a
-- handoff on its own - how long a handoff may sit is the owner's
-- decision and it is unanswered. It changes no signature, grant,
-- SECURITY DEFINER flag, search_path or policy on the four spliced
-- bodies; it settles no obligation, posts no commission and moves no
-- money; the sweep only notifies. New refusals answer in the shape
-- each function already answers in.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint). Rollback:
-- supabase/rollback/1395_handoff_followup_recut_rollback.sql restores
-- the four pinned pre-images, drops the two new bodies, the cron job
-- and the column, and states that it reopens the deadlock. Depends on
-- 533 (the handoff table, confirm_handoff's complaint freeze,
-- owner_resolve_handoff, the follow-up list), 489 (_notify_user and
-- its idempotency key) and 907 (the driver complaint body, the
-- captain-change trigger and complaint_filed_by).

SET LOCAL lock_timeout = '10s';

-- ─── 0. precheck: the world this carrier splices, named before it writes ──
DO $pre1395$
DECLARE
  v_len int; v_md5 text; v_src text;
BEGIN
  IF to_regclass('public.direct_handoffs') IS NULL
     OR to_regclass('public.notifications') IS NULL
     OR to_regclass('public.driver_obligations') IS NULL
     OR to_regprocedure('public._notify_user(uuid,text,text,text,text,text,text,uuid,text,text,text,text)') IS NULL
     OR to_regprocedure('public.confirm_handoff(uuid)') IS NULL
     OR to_regprocedure('public._is_owner_uid(uuid)') IS NULL THEN
    RAISE EXCEPTION '1395: the handoff, obligation or notification objects are missing - nothing has been changed';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.direct_handoffs'::regclass
                    AND tgname = 'trg_direct_handoff_captain_change' AND NOT tgisinternal) THEN
    RAISE EXCEPTION '1395: trg_direct_handoff_captain_change is missing - not the pinned world; re-pin';
  END IF;

  -- driver: pre-image or post-image, nothing else
  IF to_regprocedure('public.driver_file_handoff_complaint(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '1395: driver_file_handoff_complaint(uuid,text) is missing - nothing has been changed';
  END IF;
  IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
       WHERE n.nspname = 'public' AND p.proname = 'driver_file_handoff_complaint') <> 1 THEN
    RAISE EXCEPTION '1395: driver_file_handoff_complaint has more than one overload - re-pin before splicing any of them';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.driver_file_handoff_complaint(uuid,text)'::regprocedure;
  v_len := length(rtrim(v_src, E'\n')); v_md5 := md5(rtrim(v_src, E'\n'));
  RAISE NOTICE '1395 driver pre-image: stripped length %, md5 %', v_len, v_md5;
  IF NOT ((v_len = 1890 AND v_md5 = '4ff37a5f42122d675f387f45810a6117')
       OR (v_len = 2036 AND v_md5 = '61f58f2f22f464d33c61f621d17fe7ee')) THEN
    RAISE EXCEPTION '1395: driver_file_handoff_complaint is not a body this carrier splices (live stripped length %, md5 %; pinned pre 1890 / 4ff37a5f42122d675f387f45810a6117, post 2036 / 61f58f2f22f464d33c61f621d17fe7ee) - re-pin after reading the difference. Nothing has been changed', v_len, v_md5;
  END IF;
  IF NOT (SELECT p.prosecdef FROM pg_proc p
           WHERE p.oid = 'public.driver_file_handoff_complaint(uuid,text)'::regprocedure) THEN
    RAISE EXCEPTION '1395: driver_file_handoff_complaint is not SECURITY DEFINER - not the pinned posture; re-pin';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.driver_file_handoff_complaint(uuid,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.driver_file_handoff_complaint(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '1395: driver_file_handoff_complaint EXECUTE posture drifted (authenticated yes, anon no is pinned) - re-pin';
  END IF;

  -- captain-change: pre-image or post-image, nothing else
  IF to_regprocedure('public._direct_handoff_captain_change()') IS NULL THEN
    RAISE EXCEPTION '1395: _direct_handoff_captain_change() is missing - nothing has been changed';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._direct_handoff_captain_change()'::regprocedure;
  v_len := length(rtrim(v_src, E'\n')); v_md5 := md5(rtrim(v_src, E'\n'));
  RAISE NOTICE '1395 captain-change pre-image: stripped length %, md5 %', v_len, v_md5;
  IF NOT ((v_len = 1638 AND v_md5 = '73c78d9e46e8d4146740ce8dfcb4c995')
       OR (v_len = 2443 AND v_md5 = '6464d3512d0bde38067c27a6e0501564')) THEN
    RAISE EXCEPTION '1395: _direct_handoff_captain_change is not a body this carrier splices (live stripped length %, md5 %; pinned pre 1638 / 73c78d9e46e8d4146740ce8dfcb4c995, post 2443 / 6464d3512d0bde38067c27a6e0501564) - re-pin after reading the difference. Nothing has been changed', v_len, v_md5;
  END IF;
  IF has_function_privilege('authenticated', 'public._direct_handoff_captain_change()', 'EXECUTE')
     OR has_function_privilege('anon', 'public._direct_handoff_captain_change()', 'EXECUTE') THEN
    RAISE EXCEPTION '1395: _direct_handoff_captain_change is executable by a client role - not the pinned posture; re-pin';
  END IF;

  -- owner-resolve: pre-image or post-image, nothing else
  IF to_regprocedure('public.owner_resolve_handoff(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '1395: owner_resolve_handoff(uuid,text) is missing - nothing has been changed';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.owner_resolve_handoff(uuid,text)'::regprocedure;
  v_len := length(rtrim(v_src, E'\n')); v_md5 := md5(rtrim(v_src, E'\n'));
  RAISE NOTICE '1395 owner-resolve pre-image: stripped length %, md5 %', v_len, v_md5;
  IF NOT ((v_len = 466 AND v_md5 = '33737ef0310d6d8773b55be4d494d51d')
       OR (v_len = 1191 AND v_md5 = '1d44f8e652c2e2969d255d5190310052')) THEN
    RAISE EXCEPTION '1395: owner_resolve_handoff is not a body this carrier splices (live stripped length %, md5 %; pinned pre 466 / 33737ef0310d6d8773b55be4d494d51d, post 1191 / 1d44f8e652c2e2969d255d5190310052) - re-pin after reading the difference. Nothing has been changed', v_len, v_md5;
  END IF;
  IF NOT (SELECT p.prosecdef FROM pg_proc p
           WHERE p.oid = 'public.owner_resolve_handoff(uuid,text)'::regprocedure) THEN
    RAISE EXCEPTION '1395: owner_resolve_handoff is not SECURITY DEFINER - not the pinned posture; re-pin';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.owner_resolve_handoff(uuid,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.owner_resolve_handoff(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '1395: owner_resolve_handoff EXECUTE posture drifted (authenticated yes, anon no is pinned) - re-pin';
  END IF;

  -- admin list: pre-image or post-image, nothing else
  IF to_regprocedure('public.admin_list_handoff_followups(integer)') IS NULL THEN
    RAISE EXCEPTION '1395: admin_list_handoff_followups(integer) is missing - nothing has been changed';
  END IF;
  IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
       WHERE n.nspname = 'public' AND p.proname = 'admin_list_handoff_followups') <> 1 THEN
    RAISE EXCEPTION '1395: admin_list_handoff_followups has more than one overload - re-pin before splicing any of them';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.admin_list_handoff_followups(integer)'::regprocedure;
  v_len := length(rtrim(v_src, E'\n')); v_md5 := md5(rtrim(v_src, E'\n'));
  RAISE NOTICE '1395 admin-list pre-image: stripped length %, md5 %', v_len, v_md5;
  IF NOT ((v_len = 731 AND v_md5 = '9ce1e2f61a02a995ceae31756474b889')
       OR (v_len = 765 AND v_md5 = 'be7414d64d7c9532257d4c57ade91cb2')) THEN
    RAISE EXCEPTION '1395: admin_list_handoff_followups is not a body this carrier splices (live stripped length %, md5 %; pinned pre 731 / 9ce1e2f61a02a995ceae31756474b889, post 765 / be7414d64d7c9532257d4c57ade91cb2) - re-pin after reading the difference. Nothing has been changed', v_len, v_md5;
  END IF;
  IF NOT (SELECT p.prosecdef FROM pg_proc p
           WHERE p.oid = 'public.admin_list_handoff_followups(integer)'::regprocedure) THEN
    RAISE EXCEPTION '1395: admin_list_handoff_followups is not SECURITY DEFINER - not the pinned posture; re-pin';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.admin_list_handoff_followups(integer)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.admin_list_handoff_followups(integer)', 'EXECUTE') THEN
    RAISE EXCEPTION '1395: admin_list_handoff_followups EXECUTE posture drifted (authenticated yes, anon no is pinned) - re-pin';
  END IF;

  -- the two new names: absent, or already this file's post-image
  IF to_regprocedure('public.merchant_file_handoff_complaint(uuid,text)') IS NOT NULL THEN
    SELECT p.prosrc INTO v_src FROM pg_proc p
     WHERE p.oid = 'public.merchant_file_handoff_complaint(uuid,text)'::regprocedure;
    v_len := length(rtrim(v_src, E'\n')); v_md5 := md5(rtrim(v_src, E'\n'));
    IF v_len <> 1932 OR v_md5 <> '387153bcf436f1a6c99a642ccfd80e6e' THEN
      RAISE EXCEPTION '1395: merchant_file_handoff_complaint already exists with a different body (stripped length %, md5 %) - read it before this carrier overwrites the name. Nothing has been changed', v_len, v_md5;
    END IF;
  END IF;
  IF to_regprocedure('public._handoff_followup_announce()') IS NOT NULL THEN
    SELECT p.prosrc INTO v_src FROM pg_proc p
     WHERE p.oid = 'public._handoff_followup_announce()'::regprocedure;
    v_len := length(rtrim(v_src, E'\n')); v_md5 := md5(rtrim(v_src, E'\n'));
    IF v_len <> 2198 OR v_md5 <> 'cb3055095c0f93a3b6b99668c50a3e33' THEN
      RAISE EXCEPTION '1395: _handoff_followup_announce already exists with a different body (stripped length %, md5 %) - read it before this carrier overwrites the name. Nothing has been changed', v_len, v_md5;
    END IF;
  END IF;
END
$pre1395$;

-- ─── 1. the column both complaint paths write, before either is installed ──
ALTER TABLE public.direct_handoffs
  ADD COLUMN IF NOT EXISTS complaint_side text;
ALTER TABLE public.direct_handoffs
  DROP CONSTRAINT IF EXISTS direct_handoffs_complaint_side_check;
ALTER TABLE public.direct_handoffs
  ADD CONSTRAINT direct_handoffs_complaint_side_check
  CHECK (complaint_side IS NULL OR complaint_side IN ('driver', 'merchant'));
COMMENT ON COLUMN public.direct_handoffs.complaint_side IS
  'which side filed the complaint: driver or merchant. NULL on a handoff nobody has complained about. complaint_filed_by names the captain and cannot hold a merchant, so the side is what a merchant complaint records.';
-- Rows that already carry a complaint are the driver's: the merchant had no
-- path until now. Production held zero handoff rows when this was measured;
-- the backfill is written for the chain and for any complaint filed between
-- the measurement and the apply.
UPDATE public.direct_handoffs SET complaint_side = 'driver'
 WHERE complaint_at IS NOT NULL AND complaint_side IS NULL;

-- ─── splice: driver_file_handoff_complaint ─────────────────────────────────
DO $driver1395$
DECLARE
  v_oid oid := to_regprocedure('public.driver_file_handoff_complaint(uuid,text)');
  v_src text; v_def text; v_new text; v_back text;
  v_len int; v_md5 text; v_hits int;
  v_old0 text := $adriver0$  IF h.state IN ('both_confirmed', 'resolved') OR h.driver_confirmed_at IS NOT NULL THEN
$adriver0$;
  v_new0 text := $bdriver0$  -- 1395: 907 refused a captain who had already confirmed. He is the first confirmer
  -- this file exists for, so only the settled states refuse him now.
  IF h.state IN ('both_confirmed', 'resolved') THEN
$bdriver0$;
  v_old1 text := $adriver1$         complaint_filed_by = h.driver_id
$adriver1$;
  v_new1 text := $bdriver1$         complaint_filed_by = h.driver_id, complaint_side = 'driver'
$bdriver1$;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  v_len := length(rtrim(v_src, E'\n')); v_md5 := md5(rtrim(v_src, E'\n'));
  IF v_len = 2036 AND v_md5 = '61f58f2f22f464d33c61f621d17fe7ee' THEN
    RAISE NOTICE '1395: driver already carries the post-image (2036 / 61f58f2f22f464d33c61f621d17fe7ee). Certified; nothing written.';
    RETURN;
  END IF;
  IF v_len <> 1890 OR v_md5 <> '4ff37a5f42122d675f387f45810a6117' THEN
    RAISE EXCEPTION '1395: driver drifted between precheck and splice (stripped length %, md5 %) - nothing has been changed', v_len, v_md5;
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_hits := (length(v_def) - length(replace(v_def, v_old0, ''))) / length(v_old0);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1395: driver anchor 0 appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_old1, ''))) / length(v_old1);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1395: driver anchor 1 appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_new := replace(v_def, v_old0, v_new0);
  v_new := replace(v_new, v_old1, v_new1);
  IF v_new = v_def THEN
    RAISE EXCEPTION '1395: the driver splice changed nothing';
  END IF;
  EXECUTE v_new;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  v_len := length(rtrim(v_src, E'\n')); v_md5 := md5(rtrim(v_src, E'\n'));
  RAISE NOTICE '1395 driver post-image: stripped length %, md5 %', v_len, v_md5;
  IF v_len <> 2036 OR v_md5 <> '61f58f2f22f464d33c61f621d17fe7ee' THEN
    RAISE EXCEPTION '1395: the installed driver body is stripped length %, md5 %, not 2036 / 61f58f2f22f464d33c61f621d17fe7ee - the splice did not land as measured', v_len, v_md5;
  END IF;
  -- The removal proof: taking the splices back out of the installed body must
  -- return the pinned pre-image digest exactly. Anything else means the rest
  -- of the body moved with the splice.
  v_back := replace(v_src, v_new0, v_old0);
  v_back := replace(v_back, v_new1, v_old1);
  IF length(rtrim(v_back, E'\n')) <> 1890
     OR md5(rtrim(v_back, E'\n')) <> '4ff37a5f42122d675f387f45810a6117' THEN
    RAISE EXCEPTION '1395: removing the driver splices does not restore the pre-image (stripped length %, md5 %) - the splice moved more than its change',
      length(rtrim(v_back, E'\n')), md5(rtrim(v_back, E'\n'));
  END IF;
  RAISE NOTICE '1395: the confirmed-first captain can report; removing the splices restores the pinned pre-image exactly';
END
$driver1395$;

-- ─── splice: _direct_handoff_captain_change ────────────────────────────────
DO $captain1395$
DECLARE
  v_oid oid := to_regprocedure('public._direct_handoff_captain_change()');
  v_src text; v_def text; v_new text; v_back text;
  v_len int; v_md5 text; v_hits int;
  v_old0 text := $acaptain0$  IF OLD.state IN ('both_confirmed', 'resolved') THEN
    RAISE WARNING '907: handoff % is %; it stays with the captain it names', OLD.order_id, OLD.state;
    NEW.driver_id := OLD.driver_id;
    RETURN NEW;
  END IF;
$acaptain0$;
  v_new0 text := $bcaptain0$  IF OLD.state IN ('both_confirmed', 'resolved') THEN
    -- 1395: a reassignment silently reverted into a log line looks handled and is not.
    -- Once the money for this handoff is settled the captain it names is the captain who
    -- is paid, so a change to it is refused where the person making it can see the
    -- refusal, and the handoff moves only through the dispute path.
    RAISE EXCEPTION 'HANDOFF_CAPTAIN_LOCKED: handoff % is % and stays with the captain it names (driver %). Moving it needs the dispute path, not an update.',
      OLD.order_id, OLD.state, OLD.driver_id
      USING ERRCODE = 'P0001';
  END IF;
$bcaptain0$;
  v_old1 text := $acaptain1$    NEW.driver_confirmed_at := NULL;
    NEW.complaint_filed_by := COALESCE(NEW.complaint_filed_by, OLD.complaint_filed_by, OLD.driver_id);
    NEW.complaint_at := COALESCE(NEW.complaint_at, OLD.complaint_at, now());
$acaptain1$;
  v_new1 text := $bcaptain1$    NEW.driver_confirmed_at := NULL;
    -- 1395: the filer is recorded only for a driver's complaint: complaint_filed_by is a
    -- drivers(id) and cannot hold a merchant, so a merchant's complaint must not gain a
    -- captain's name when the handoff later moves.
    IF COALESCE(NEW.complaint_side, OLD.complaint_side) = 'driver' THEN
      NEW.complaint_filed_by := COALESCE(NEW.complaint_filed_by, OLD.complaint_filed_by, OLD.driver_id);
    END IF;
    NEW.complaint_side := COALESCE(NEW.complaint_side, OLD.complaint_side);
    NEW.complaint_at := COALESCE(NEW.complaint_at, OLD.complaint_at, now());
$bcaptain1$;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  v_len := length(rtrim(v_src, E'\n')); v_md5 := md5(rtrim(v_src, E'\n'));
  IF v_len = 2443 AND v_md5 = '6464d3512d0bde38067c27a6e0501564' THEN
    RAISE NOTICE '1395: captain-change already carries the post-image (2443 / 6464d3512d0bde38067c27a6e0501564). Certified; nothing written.';
    RETURN;
  END IF;
  IF v_len <> 1638 OR v_md5 <> '73c78d9e46e8d4146740ce8dfcb4c995' THEN
    RAISE EXCEPTION '1395: captain-change drifted between precheck and splice (stripped length %, md5 %) - nothing has been changed', v_len, v_md5;
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_hits := (length(v_def) - length(replace(v_def, v_old0, ''))) / length(v_old0);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1395: captain-change anchor 0 appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_old1, ''))) / length(v_old1);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1395: captain-change anchor 1 appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_new := replace(v_def, v_old0, v_new0);
  v_new := replace(v_new, v_old1, v_new1);
  IF v_new = v_def THEN
    RAISE EXCEPTION '1395: the captain-change splice changed nothing';
  END IF;
  EXECUTE v_new;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  v_len := length(rtrim(v_src, E'\n')); v_md5 := md5(rtrim(v_src, E'\n'));
  RAISE NOTICE '1395 captain-change post-image: stripped length %, md5 %', v_len, v_md5;
  IF v_len <> 2443 OR v_md5 <> '6464d3512d0bde38067c27a6e0501564' THEN
    RAISE EXCEPTION '1395: the installed captain-change body is stripped length %, md5 %, not 2443 / 6464d3512d0bde38067c27a6e0501564 - the splice did not land as measured', v_len, v_md5;
  END IF;
  -- The removal proof: taking the splices back out of the installed body must
  -- return the pinned pre-image digest exactly. Anything else means the rest
  -- of the body moved with the splice.
  v_back := replace(v_src, v_new0, v_old0);
  v_back := replace(v_back, v_new1, v_old1);
  IF length(rtrim(v_back, E'\n')) <> 1638
     OR md5(rtrim(v_back, E'\n')) <> '73c78d9e46e8d4146740ce8dfcb4c995' THEN
    RAISE EXCEPTION '1395: removing the captain-change splices does not restore the pre-image (stripped length %, md5 %) - the splice moved more than its change',
      length(rtrim(v_back, E'\n')), md5(rtrim(v_back, E'\n'));
  END IF;
  RAISE NOTICE '1395: a merchant complaint gains no captain filer and a settled handoff refuses a captain change loudly; removing the splices restores the pinned pre-image exactly';
END
$captain1395$;

-- ─── splice: owner_resolve_handoff ─────────────────────────────────────────
DO $owner1395$
DECLARE
  v_oid oid := to_regprocedure('public.owner_resolve_handoff(uuid,text)');
  v_src text; v_def text; v_new text; v_back text;
  v_len int; v_md5 text; v_hits int;
  v_old0 text := $aowner0$BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
$aowner0$;
  v_new0 text := $bowner0$DECLARE v_ob uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  -- 1395: the money this handoff exists to settle. Closing the row while it is open
  -- would remove the case from the follow-up list and the sweep, and a resolved row
  -- cannot be confirmed (533:490), so the handoff path could never settle it afterwards.
  SELECT id INTO v_ob FROM public.driver_obligations
   WHERE order_id = p_order_id AND kind = 'goods' AND status = 'open'
   LIMIT 1;
  IF v_ob IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'OBLIGATION_OPEN',
      'message_ar', 'فيه مستحقات مفتوحة على الطلب ده. اقفلها الأول، بعدين اقفل المتابعة.',
      'message_en', 'This order still has an open goods obligation. Clear it first, then close the follow-up.');
  END IF;
$bowner0$;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  v_len := length(rtrim(v_src, E'\n')); v_md5 := md5(rtrim(v_src, E'\n'));
  IF v_len = 1191 AND v_md5 = '1d44f8e652c2e2969d255d5190310052' THEN
    RAISE NOTICE '1395: owner-resolve already carries the post-image (1191 / 1d44f8e652c2e2969d255d5190310052). Certified; nothing written.';
    RETURN;
  END IF;
  IF v_len <> 466 OR v_md5 <> '33737ef0310d6d8773b55be4d494d51d' THEN
    RAISE EXCEPTION '1395: owner-resolve drifted between precheck and splice (stripped length %, md5 %) - nothing has been changed', v_len, v_md5;
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_hits := (length(v_def) - length(replace(v_def, v_old0, ''))) / length(v_old0);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1395: owner-resolve anchor 0 appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_new := replace(v_def, v_old0, v_new0);
  IF v_new = v_def THEN
    RAISE EXCEPTION '1395: the owner-resolve splice changed nothing';
  END IF;
  EXECUTE v_new;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  v_len := length(rtrim(v_src, E'\n')); v_md5 := md5(rtrim(v_src, E'\n'));
  RAISE NOTICE '1395 owner-resolve post-image: stripped length %, md5 %', v_len, v_md5;
  IF v_len <> 1191 OR v_md5 <> '1d44f8e652c2e2969d255d5190310052' THEN
    RAISE EXCEPTION '1395: the installed owner-resolve body is stripped length %, md5 %, not 1191 / 1d44f8e652c2e2969d255d5190310052 - the splice did not land as measured', v_len, v_md5;
  END IF;
  -- The removal proof: taking the splice back out of the installed body must
  -- return the pinned pre-image digest exactly. Anything else means the rest
  -- of the body moved with the splice.
  v_back := replace(v_src, v_new0, v_old0);
  IF length(rtrim(v_back, E'\n')) <> 466
     OR md5(rtrim(v_back, E'\n')) <> '33737ef0310d6d8773b55be4d494d51d' THEN
    RAISE EXCEPTION '1395: removing the owner-resolve splice does not restore the pre-image (stripped length %, md5 %) - the splice moved more than its change',
      length(rtrim(v_back, E'\n')), md5(rtrim(v_back, E'\n'));
  END IF;
  RAISE NOTICE '1395: the owner cannot close a handoff whose goods obligation is open; removing the splice restores the pinned pre-image exactly';
END
$owner1395$;

-- ─── splice: admin_list_handoff_followups ──────────────────────────────────
DO $adminlist1395$
DECLARE
  v_oid oid := to_regprocedure('public.admin_list_handoff_followups(integer)');
  v_src text; v_def text; v_new text; v_back text;
  v_len int; v_md5 text; v_hits int;
  v_old0 text := $aadminlist0$'complaint_reason', complaint_reason, 'delivered_at', delivered_at$aadminlist0$;
  v_new0 text := $badminlist0$'complaint_reason', complaint_reason, 'complaint_side', complaint_side, 'delivered_at', delivered_at$badminlist0$;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  v_len := length(rtrim(v_src, E'\n')); v_md5 := md5(rtrim(v_src, E'\n'));
  IF v_len = 765 AND v_md5 = 'be7414d64d7c9532257d4c57ade91cb2' THEN
    RAISE NOTICE '1395: admin list already carries the post-image (765 / be7414d64d7c9532257d4c57ade91cb2). Certified; nothing written.';
    RETURN;
  END IF;
  IF v_len <> 731 OR v_md5 <> '9ce1e2f61a02a995ceae31756474b889' THEN
    RAISE EXCEPTION '1395: admin list drifted between precheck and splice (stripped length %, md5 %) - nothing has been changed', v_len, v_md5;
  END IF;
  v_def := pg_get_functiondef(v_oid);
  v_hits := (length(v_def) - length(replace(v_def, v_old0, ''))) / length(v_old0);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1395: admin-list anchor 0 appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_new := replace(v_def, v_old0, v_new0);
  IF v_new = v_def THEN
    RAISE EXCEPTION '1395: the admin-list splice changed nothing';
  END IF;
  EXECUTE v_new;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  v_len := length(rtrim(v_src, E'\n')); v_md5 := md5(rtrim(v_src, E'\n'));
  RAISE NOTICE '1395 admin-list post-image: stripped length %, md5 %', v_len, v_md5;
  IF v_len <> 765 OR v_md5 <> 'be7414d64d7c9532257d4c57ade91cb2' THEN
    RAISE EXCEPTION '1395: the installed admin-list body is stripped length %, md5 %, not 765 / be7414d64d7c9532257d4c57ade91cb2 - the splice did not land as measured', v_len, v_md5;
  END IF;
  -- The removal proof: taking the splice back out of the installed body must
  -- return the pinned pre-image digest exactly. Anything else means the rest
  -- of the body moved with the splice.
  v_back := replace(v_src, v_new0, v_old0);
  IF length(rtrim(v_back, E'\n')) <> 731
     OR md5(rtrim(v_back, E'\n')) <> '9ce1e2f61a02a995ceae31756474b889' THEN
    RAISE EXCEPTION '1395: removing the admin-list splice does not restore the pre-image (stripped length %, md5 %) - the splice moved more than its change',
      length(rtrim(v_back, E'\n')), md5(rtrim(v_back, E'\n'));
  END IF;
  RAISE NOTICE '1395: the follow-up list returns which side complained; removing the splice restores the pinned pre-image exactly';
END
$adminlist1395$;

-- ─── 2. the merchant complaint path, at parity with the driver's ──────────
DO $merchant1395$
DECLARE v_src text; v_len int; v_md5 text;
BEGIN
  IF to_regprocedure('public.merchant_file_handoff_complaint(uuid,text)') IS NOT NULL THEN
    RAISE NOTICE '1395: merchant_file_handoff_complaint already carries the post-image (1932 / 387153bcf436f1a6c99a642ccfd80e6e). Certified; nothing written.';
    RETURN;
  END IF;
  EXECUTE $create1395m$CREATE OR REPLACE FUNCTION public.merchant_file_handoff_complaint(p_order_id uuid, p_reason text)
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
$function$$create1395m$;
  REVOKE ALL ON FUNCTION public.merchant_file_handoff_complaint(uuid, text) FROM PUBLIC, anon;
  GRANT EXECUTE ON FUNCTION public.merchant_file_handoff_complaint(uuid, text) TO authenticated;
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.merchant_file_handoff_complaint(uuid,text)'::regprocedure;
  v_len := length(rtrim(v_src, E'\n')); v_md5 := md5(rtrim(v_src, E'\n'));
  RAISE NOTICE '1395 merchant post-image: stripped length %, md5 %', v_len, v_md5;
  IF v_len <> 1932 OR v_md5 <> '387153bcf436f1a6c99a642ccfd80e6e' THEN
    RAISE EXCEPTION '1395: the installed merchant body is stripped length %, md5 %, not 1932 / 387153bcf436f1a6c99a642ccfd80e6e', v_len, v_md5;
  END IF;
END
$merchant1395$;

-- ─── 3. the follow-up sweep and its own cron job ───────────────────────────
DO $announce1395$
DECLARE v_src text; v_len int; v_md5 text;
BEGIN
  IF to_regprocedure('public._handoff_followup_announce()') IS NOT NULL THEN
    RAISE NOTICE '1395: _handoff_followup_announce already carries the post-image (2198 / cb3055095c0f93a3b6b99668c50a3e33). Certified; nothing written.';
  ELSE
    EXECUTE $create1395a$CREATE OR REPLACE FUNCTION public._handoff_followup_announce()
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
$function$$create1395a$;
    REVOKE ALL ON FUNCTION public._handoff_followup_announce() FROM PUBLIC, anon, authenticated;
    SELECT p.prosrc INTO v_src FROM pg_proc p
     WHERE p.oid = 'public._handoff_followup_announce()'::regprocedure;
    v_len := length(rtrim(v_src, E'\n')); v_md5 := md5(rtrim(v_src, E'\n'));
    RAISE NOTICE '1395 announce post-image: stripped length %, md5 %', v_len, v_md5;
    IF v_len <> 2198 OR v_md5 <> 'cb3055095c0f93a3b6b99668c50a3e33' THEN
      RAISE EXCEPTION '1395: the installed announce body is stripped length %, md5 %, not 2198 / cb3055095c0f93a3b6b99668c50a3e33', v_len, v_md5;
    END IF;
  END IF;

  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    IF EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'handoff-followup-announce') THEN
      IF NOT EXISTS (SELECT 1 FROM cron.job
                      WHERE jobname = 'handoff-followup-announce'
                        AND schedule = '*/30 * * * *'
                        AND command LIKE '%_handoff_followup_announce()%') THEN
        RAISE EXCEPTION '1395: cron job handoff-followup-announce already exists with a different schedule or command - changing it is its own migration, not a side effect of this one';
      END IF;
      RAISE NOTICE '1395: cron job handoff-followup-announce already scheduled as */30. Certified; nothing written.';
    ELSE
      PERFORM cron.schedule('handoff-followup-announce', '*/30 * * * *',
                            $cmd$SELECT public._handoff_followup_announce()$cmd$);
      RAISE NOTICE '1395: cron job handoff-followup-announce scheduled every 30 minutes';
    END IF;
  END IF;
END
$announce1395$;

-- ─── 4. postcheck: the installed end state, read in both directions ────────
-- One direction is the fix: the confirmed-first captain and the merchant can
-- report, the sweep reaches both audiences on their own screens, and the
-- owner cannot close over an open obligation. The other is everything the
-- fix must not have moved: the settled-state refusals, the rate limits, the
-- complaint freeze, the postures, and the trigger that carries a complaint
-- across a captain change. A postcheck reading only the first direction
-- would pass bodies that refuse everything.
DO $post1395$
DECLARE
  v_src text; v_n int;
BEGIN
  -- the column and its constraint
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'direct_handoffs'
                    AND column_name = 'complaint_side' AND data_type = 'text' AND is_nullable = 'YES') THEN
    RAISE EXCEPTION '1395 postcheck: complaint_side is missing or has the wrong shape';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.direct_handoffs'::regclass
                    AND conname = 'direct_handoffs_complaint_side_check') THEN
    RAISE EXCEPTION '1395 postcheck: the complaint_side check constraint is missing';
  END IF;
  SELECT count(*) INTO v_n FROM public.direct_handoffs
   WHERE complaint_at IS NOT NULL AND complaint_side IS NULL;
  IF v_n <> 0 THEN
    RAISE EXCEPTION '1395 postcheck: % complaint row(s) carry no side - the backfill did not hold', v_n;
  END IF;

  -- driver: post-image, narrowed refusal, side recorded, the rest intact
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.driver_file_handoff_complaint(uuid,text)'::regprocedure;
  IF v_src IS NULL OR length(rtrim(v_src, E'\n')) <> 2036
     OR md5(rtrim(v_src, E'\n')) <> '61f58f2f22f464d33c61f621d17fe7ee' THEN
    RAISE EXCEPTION '1395 postcheck: driver is not the post-image 2036 / 61f58f2f22f464d33c61f621d17fe7ee';
  END IF;
  IF position('driver_confirmed_at IS NOT NULL' in v_src) > 0 THEN
    RAISE EXCEPTION '1395 postcheck: the driver complaint still refuses a captain who confirmed';
  END IF;
  IF position('''both_confirmed'', ''resolved''' in v_src) = 0
     OR position('RATE_LIMITED' in v_src) = 0
     OR position('complaint_side = ''driver''' in v_src) = 0
     OR position('handoff_complaint' in v_src) = 0 THEN
    RAISE EXCEPTION '1395 postcheck: the driver body lost its settled refusal, its rate limit, its side record or its owner notice';
  END IF;
  IF NOT (SELECT p.prosecdef FROM pg_proc p
           WHERE p.oid = 'public.driver_file_handoff_complaint(uuid,text)'::regprocedure)
     OR NOT has_function_privilege('authenticated', 'public.driver_file_handoff_complaint(uuid,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.driver_file_handoff_complaint(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '1395 postcheck: driver posture moved - this file changes no grant';
  END IF;

  -- merchant: post-image, owner test, parity guards, posture
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.merchant_file_handoff_complaint(uuid,text)'::regprocedure;
  IF v_src IS NULL OR length(rtrim(v_src, E'\n')) <> 1932
     OR md5(rtrim(v_src, E'\n')) <> '387153bcf436f1a6c99a642ccfd80e6e' THEN
    RAISE EXCEPTION '1395 postcheck: merchant is not the post-image 1932 / 387153bcf436f1a6c99a642ccfd80e6e';
  END IF;
  IF position('owner_user_id' in v_src) = 0
     OR position('complaint_side = ''merchant''' in v_src) = 0
     OR position('RATE_LIMITED' in v_src) = 0
     OR position('handoff_complaint_merchant' in v_src) = 0 THEN
    RAISE EXCEPTION '1395 postcheck: the merchant body lost its owner test, its side record, its rate limit or its owner notice';
  END IF;
  IF position('complaint_filed_by = ' in v_src) > 0 THEN
    RAISE EXCEPTION '1395 postcheck: the merchant path writes complaint_filed_by - a captain''s column';
  END IF;
  IF NOT (SELECT p.prosecdef FROM pg_proc p
           WHERE p.oid = 'public.merchant_file_handoff_complaint(uuid,text)'::regprocedure)
     OR NOT has_function_privilege('authenticated', 'public.merchant_file_handoff_complaint(uuid,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.merchant_file_handoff_complaint(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '1395 postcheck: merchant posture is not SECURITY DEFINER with EXECUTE for authenticated only';
  END IF;

  -- captain-change: post-image, side-aware filer, loud settled lock, trigger
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._direct_handoff_captain_change()'::regprocedure;
  IF v_src IS NULL OR length(rtrim(v_src, E'\n')) <> 2443
     OR md5(rtrim(v_src, E'\n')) <> '6464d3512d0bde38067c27a6e0501564' THEN
    RAISE EXCEPTION '1395 postcheck: captain-change is not the post-image 2443 / 6464d3512d0bde38067c27a6e0501564';
  END IF;
  IF position('HANDOFF_CAPTAIN_LOCKED' in v_src) = 0 THEN
    RAISE EXCEPTION '1395 postcheck: a settled handoff still changes captain silently';
  END IF;
  IF position('COALESCE(NEW.complaint_side, OLD.complaint_side) = ''driver''' in v_src) = 0 THEN
    RAISE EXCEPTION '1395 postcheck: the filer backfill is not side-aware - a merchant complaint would gain a captain''s name';
  END IF;
  IF has_function_privilege('authenticated', 'public._direct_handoff_captain_change()', 'EXECUTE')
     OR has_function_privilege('anon', 'public._direct_handoff_captain_change()', 'EXECUTE') THEN
    RAISE EXCEPTION '1395 postcheck: captain-change became executable by a client role';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.direct_handoffs'::regclass
                    AND tgname = 'trg_direct_handoff_captain_change' AND NOT tgisinternal) THEN
    RAISE EXCEPTION '1395 postcheck: trg_direct_handoff_captain_change is gone';
  END IF;

  -- announce: post-image, both audiences on their own screens, separate keys
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public._handoff_followup_announce()'::regprocedure;
  IF v_src IS NULL OR length(rtrim(v_src, E'\n')) <> 2198
     OR md5(rtrim(v_src, E'\n')) <> 'cb3055095c0f93a3b6b99668c50a3e33' THEN
    RAISE EXCEPTION '1395 postcheck: announce is not the post-image 2198 / cb3055095c0f93a3b6b99668c50a3e33';
  END IF;
  IF position('/merchant-dashboard/wallet' in v_src) = 0
     OR position('/admin/handoffs' in v_src) = 0 THEN
    RAISE EXCEPTION '1395 postcheck: the sweep does not reach both audiences on their own screens';
  END IF;
  IF position('handoff_followup:owner:' in v_src) = 0
     OR position('handoff_followup:merchant:' in v_src) = 0 THEN
    RAISE EXCEPTION '1395 postcheck: the sweep shares one key across two audiences, so only the first notice lands';
  END IF;
  IF has_function_privilege('authenticated', 'public._handoff_followup_announce()', 'EXECUTE')
     OR has_function_privilege('anon', 'public._handoff_followup_announce()', 'EXECUTE') THEN
    RAISE EXCEPTION '1395 postcheck: the sweep is executable by a client role - it is the cron''s, not a screen''s';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    IF NOT EXISTS (SELECT 1 FROM cron.job
                    WHERE jobname = 'handoff-followup-announce'
                      AND schedule = '*/30 * * * *' AND active) THEN
      RAISE EXCEPTION '1395 postcheck: the follow-up cron job is missing, inactive or on another schedule';
    END IF;
  END IF;

  -- owner-resolve: post-image, obligation guard before the close, posture
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.owner_resolve_handoff(uuid,text)'::regprocedure;
  IF v_src IS NULL OR length(rtrim(v_src, E'\n')) <> 1191
     OR md5(rtrim(v_src, E'\n')) <> '1d44f8e652c2e2969d255d5190310052' THEN
    RAISE EXCEPTION '1395 postcheck: owner-resolve is not the post-image 1191 / 1d44f8e652c2e2969d255d5190310052';
  END IF;
  IF position('OBLIGATION_OPEN' in v_src) = 0
     OR position('kind = ''goods''' in v_src) = 0
     OR position('status = ''open''' in v_src) = 0 THEN
    RAISE EXCEPTION '1395 postcheck: the owner can still close a handoff whose goods obligation is open';
  END IF;
  IF position('OBLIGATION_OPEN' in v_src) > position('SET state = ''resolved''' in v_src) THEN
    RAISE EXCEPTION '1395 postcheck: the obligation guard sits after the close - the row would already be resolved';
  END IF;
  IF position('FORBIDDEN' in v_src) = 0 OR position('INVALID_STATE' in v_src) = 0 THEN
    RAISE EXCEPTION '1395 postcheck: owner-resolve lost a refusal it had';
  END IF;
  IF NOT (SELECT p.prosecdef FROM pg_proc p
           WHERE p.oid = 'public.owner_resolve_handoff(uuid,text)'::regprocedure)
     OR NOT has_function_privilege('authenticated', 'public.owner_resolve_handoff(uuid,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.owner_resolve_handoff(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '1395 postcheck: owner-resolve posture moved - this file changes no grant';
  END IF;

  -- admin list: post-image, the side returned beside the reason, the rest intact
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.admin_list_handoff_followups(integer)'::regprocedure;
  IF v_src IS NULL OR length(rtrim(v_src, E'\n')) <> 765
     OR md5(rtrim(v_src, E'\n')) <> 'be7414d64d7c9532257d4c57ade91cb2' THEN
    RAISE EXCEPTION '1395 postcheck: admin list is not the post-image 765 / be7414d64d7c9532257d4c57ade91cb2';
  END IF;
  IF position('''complaint_side'', complaint_side' in v_src) = 0 THEN
    RAISE EXCEPTION '1395 postcheck: the follow-up list does not return which side complained - the owner cannot tell a merchant complaint from a captain one';
  END IF;
  IF position('''complaint_reason'', complaint_reason' in v_src) = 0
     OR position('''delivered_at'', delivered_at' in v_src) = 0
     OR position('''order_id'', order_id' in v_src) = 0
     OR position('FORBIDDEN' in v_src) = 0 THEN
    RAISE EXCEPTION '1395 postcheck: the follow-up list lost an output or its owner refusal';
  END IF;
  IF NOT (SELECT p.prosecdef FROM pg_proc p
           WHERE p.oid = 'public.admin_list_handoff_followups(integer)'::regprocedure)
     OR NOT has_function_privilege('authenticated', 'public.admin_list_handoff_followups(integer)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.admin_list_handoff_followups(integer)', 'EXECUTE') THEN
    RAISE EXCEPTION '1395 postcheck: admin-list posture moved - this file changes no grant';
  END IF;

  RAISE NOTICE '1395: the confirmed-first captain and the merchant can both report, the follow-up list returns which side complained, the stuck list announces itself to both audiences once each, and the owner cannot close over an open goods obligation; the settled refusals, rate limits, complaint freeze and postures stand';
END
$post1395$;

NOTIFY pgrst, 'reload schema';
