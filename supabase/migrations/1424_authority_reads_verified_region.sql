-- 1424: an authority decision stops reading the region the member writes for themselves.
--
-- WHY. `public._member_region_id(uuid)` is DISCOVERY: it returns the latest
-- `user_region_preferences` row whatever its source, including `member_choice`.
-- 971 made that explicit, added `public._member_verified_region_id(uuid)` as the
-- AUTHORITY answer (the latest row with `source = 'verified'`, which a member
-- cannot write), and repointed six money exits. It did not sweep the rest, and a
-- value the member controls still decides what an admin may do in sixteen other
-- functions - including who may sanction a member, who may delete an account, and
-- which admin is shown a payout request that a different admin will be allowed to
-- approve.
--
-- THE POPULATION IS THE CENSUS, NOT THE FILES. The pin list below was read from
-- production's `pg_proc` on 2026-12-25, not from the migration text, because the
-- two disagreed: 658:219 and 661:86 in the tree pass `_member_region_id` into
-- `_exec_requires_grant`, and the installed bodies of `_member_exec_sanction`
-- (fd77030a/3938) and `_member_exec_revoke_sanction` (2549973d/1948) contain
-- neither helper at all - their region argument is something else. A file-based
-- inventory was wrong about two of eight; the catalogue is the only list this
-- migration trusts, and every pin below is that catalogue's md5.
--
-- WHAT IS NOT TOUCHED, and each for a reason. Nine functions keep the discovery
-- helper because they answer "what should this person be shown or routed to",
-- not "what may this person do": get_active_campaigns, get_member_status,
-- get_member_timeline, get_escalation_events, get_live_share_session,
-- get_unread_notification_count, notify_campaign_events,
-- notify_complaint_notifications, and run_member_engines, which reads a region to
-- pick that region's reward configuration rather than to decide a permission.
-- The RLS policy files (358, 361, 362, 394, 405, 408, 412) are also out: they
-- scope which rows an admin sees, which is the same class of question and a
-- different change with a different blast radius. This migration does not scan
-- policies, and says so rather than implying a clean bill of health for them.
--
-- THE TWO HELPERS ARE REPOINTED AS WELL AS THE FOURTEEN CALL SITES. Fixing only
-- the direct callers would leave `_admin_member_scope` and
-- `_storage_doc_admin_scope` as the shape every future function copies, and the
-- next function written would be born with the defect. Both are thin wrappers
-- around `_ops_scope_region(_member_region_id(...))` - read before this file was
-- written - so the repoint is the same single-token change.
--
-- ROLLBACK. supabase/rollback/1424_authority_reads_verified_region_rollback.sql
-- reverses the token swap and then asserts every pinned md5 is back, so a
-- rollback that did not restore a body refuses instead of reporting success.
--
-- PRODUCTION IS NOT DESCRIBED AS COMPLETE BY THIS FILE. Production's high-water
-- is 1406 and 1262 is below that mark and unapplied; an applier that walks
-- everything above the high-water will never install it. This file does not
-- depend on 1262 - `_driver_insurance_repair_zero_holds` is named by exactly one
-- file in the tree, 1262 itself - so 1424 can be correct without it, but
-- production cannot be described as applied through 1424 while that hole is open.

DO $migration$
DECLARE
  v_targets text[] := ARRAY[
    '_admin_member_scope(uuid)',
    '_storage_doc_admin_scope(uuid,text)',
    'admin_delete_service_review(uuid)',
    'admin_list_payout_requests(text,integer)',
    'admin_lookup_wallet_holder(uuid)',
    'assign_complaint(uuid,uuid)',
    'delete_member_account(uuid,text,text)',
    'escalate_complaint(uuid,text)',
    'get_driver_documents(uuid)',
    'get_member_profile(uuid)',
    'issue_sanction(uuid,text,text,integer,numeric,text)',
    'revoke_sanction(uuid,text)',
    'request_member_deletion(uuid,text,text)',
    'set_commission_rate(text,text,numeric,date,text)',
    'submit_appeal(uuid,text)',
    'wallet_adjust(uuid,numeric,text)'
  ];
  v_pins text[] := ARRAY[
    '647b569bdf3d82b9d0fe5ddfce274668',
    'ee8423727002d2cc3d8cc6d49892e970',
    '98e097130f3ffb046e26bf84ce049840',
    '5fc5d69718c1d91767eea91819dbe4dc',
    '4f841dc9eb6b5dfef28ccb3d887c8ac5',
    '271e3844962a83149222aa06122e37c7',
    'a1bc4b6cc7620f0a9c6315b6754f4f40',
    '3c6c8ea4907288738c66ea1492af0510',
    '6b6443d1f0150e2112770ea1a35f6158',
    '874ad1e5d6172212f083adc2458fea5e',
    '6031f3212ac064a97775d1c073fd3c43',
    '953335ac6ae98b8005a94bf80c214c70',
    'c49ac613850eea1969d99ea403c19396',
    '978c472d6f8cd277ac3e3a25eb1af42a',
    '518f3ede653e4891cede7539baa1503a',
    '3596fb8d38a5e95687653e82297fa67c'
  ];
  v_leave text[] := ARRAY[
    'get_active_campaigns', 'get_member_status', 'get_member_timeline',
    'get_escalation_events', 'get_live_share_session',
    'get_unread_notification_count', 'notify_campaign_events',
    'notify_complaint_notifications', 'run_member_engines'
  ];
  v_def text;
  v_sig regprocedure;
  v_i int;
  v_actual text;
  v_repointed int := 0;
  v_remaining text;
BEGIN
  -- 1. The authority helper this file repoints at must be the one 971 defined.
  IF to_regprocedure('public._member_verified_region_id(uuid)') IS NULL THEN
    RAISE EXCEPTION '1424 aborted: public._member_verified_region_id(uuid) does not exist, so there is nothing to repoint at';
  END IF;
  v_def := pg_get_functiondef('public._member_verified_region_id(uuid)'::regprocedure);
  IF position('source' in v_def) = 0 OR position('verified' in v_def) = 0 THEN
    RAISE EXCEPTION '1424 aborted: _member_verified_region_id does not filter on a verified source, so it is not the authority answer this file assumes';
  END IF;

  -- 2. Every pin, before any DDL. A drifted body must fail here, not halfway.
  FOR v_i IN 1..array_length(v_targets, 1) LOOP
    BEGIN
      v_sig := ('public.' || v_targets[v_i])::regprocedure;
    EXCEPTION WHEN others THEN
      RAISE EXCEPTION '1424 aborted: % does not exist in public, so the census this file was cut from has drifted', v_targets[v_i];
    END;
    SELECT md5(prosrc) INTO v_actual FROM pg_proc WHERE oid = v_sig;
    IF v_actual IS DISTINCT FROM v_pins[v_i] THEN
      RAISE EXCEPTION '1424 aborted: % has md5 %, pinned %. The body this file was written against is not the body installed, so the repoint would edit text nobody has read', v_targets[v_i], v_actual, v_pins[v_i];
    END IF;
    IF position('_member_region_id(' in (SELECT prosrc FROM pg_proc WHERE oid = v_sig)) = 0 THEN
      RAISE EXCEPTION '1424 aborted: % does not call the discovery helper, so it is not a site this file is about', v_targets[v_i];
    END IF;
  END LOOP;

  -- 3. The repoint: one token, in every target's own definition.
  FOR v_i IN 1..array_length(v_targets, 1) LOOP
    v_sig := ('public.' || v_targets[v_i])::regprocedure;
    EXECUTE replace(pg_get_functiondef(v_sig), '_member_region_id(', '_member_verified_region_id(');
    v_repointed := v_repointed + 1;
  END LOOP;
  IF v_repointed <> array_length(v_targets, 1) THEN
    RAISE EXCEPTION '1424: repointed % of % targets', v_repointed, array_length(v_targets, 1);
  END IF;

  -- 4. Postcheck, per target.
  FOR v_i IN 1..array_length(v_targets, 1) LOOP
    v_sig := ('public.' || v_targets[v_i])::regprocedure;
    v_def := pg_get_functiondef(v_sig);
    IF position('_member_region_id(' in v_def) > 0 THEN
      RAISE EXCEPTION '1424 post: % still calls the discovery helper', v_targets[v_i];
    END IF;
    IF position('_member_verified_region_id(' in v_def) = 0 THEN
      RAISE EXCEPTION '1424 post: % does not call the authority helper after the repoint', v_targets[v_i];
    END IF;
  END LOOP;

  -- 5. The class scan. Not a list of the sixteen names: any public function that
  --    still calls the discovery helper and is not one of the nine named above
  --    fails this migration, so the seventeenth site cannot ship quietly.
  SELECT string_agg(p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')', ', ' ORDER BY p.proname)
    INTO v_remaining
    FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace
     AND p.prosrc LIKE '%_member_region_id(%'
     AND p.proname <> ALL (v_leave);
  IF v_remaining IS NOT NULL THEN
    RAISE EXCEPTION '1424 post: these functions still decide something from the discovery helper and are not on the discovery allowlist: %. Repoint them or add each to v_leave with its reason.', v_remaining;
  END IF;

  -- 6. A scan that found nothing because it looked at nothing is not a pass.
  IF NOT EXISTS (SELECT 1 FROM pg_proc p
                  WHERE p.pronamespace = 'public'::regnamespace
                    AND p.prosrc LIKE '%_member_region_id(%') THEN
    RAISE EXCEPTION '1424 post: no function in public calls the discovery helper at all, so the scan above examined nothing';
  END IF;

  RAISE NOTICE '1424: repointed % functions onto the authority helper; % functions remain on the discovery allowlist', v_repointed, array_length(v_leave, 1);
END
$migration$;
