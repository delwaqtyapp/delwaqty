-- 1424: an authority decision stops reading the region the member writes for themselves.
--
-- WHY. `public._member_region_id(uuid)` is DISCOVERY: it returns the latest
-- `user_region_preferences` row whatever its source, including `member_choice`.
-- 971 made that explicit, added `public._member_verified_region_id(uuid)` as the
-- AUTHORITY answer (the latest row with `source = 'verified'`, which a member
-- cannot write), and repointed six money exits. It did not sweep the rest, and a
-- value the member controls still decides what an admin may do in twenty-one
-- functions and four row-level policies - including who may sanction a member,
-- who may delete an account, which admin is shown a payout request that a
-- different admin will be allowed to approve, and which admin may read a
-- member's timeline or rewards.
--
-- THE POPULATION IS THE CENSUS, NOT THE FILES. The function pins below were read
-- from production's `pg_proc` on 2026-12-25, not from the migration text, because
-- the two disagreed: 658:219 and 661:86 in the tree pass `_member_region_id` into
-- `_exec_requires_grant`, and the installed bodies of `_member_exec_sanction`
-- (fd77030a/3938) and `_member_exec_revoke_sanction` (2549973d/1948) contain
-- neither helper at all - their region argument is something else. A file-based
-- inventory was wrong about two of eight.
--
-- THE SAME LESSON APPLIED TO POLICIES, AND IT CORRECTED THE COUNT. The first cut
-- of this file excluded seven policy files (358, 361, 362, 394, 405, 408, 412) as
-- "a different class of question". Production carries FOUR policies that use the
-- helper, and all four pass the subject's editable region into an authority
-- check: `drivers` "Admins can update any driver", `rides` "Admins can update any
-- ride", `member_events.member_events_admin_read` and
-- `member_rewards.member_rewards_admin_read`. That is the same defect, not a
-- different one - a member who edits their own preference changes which admin may
-- update their driver row and their ride, and which admin may read their timeline
-- and their rewards. Seven files was a file-based count; the catalogue says four
-- policies, and they are repointed here rather than deferred.
--
-- WHY THE FIRST LEAVE-LIST WAS WRONG, recorded because the next list will be
-- written the same way. It was argued from function names and roles instead of
-- from the call site. `get_member_status` sounds like a status read; it is
-- `has_permission('MEMBER_VIEW', _ops_scope_region(_member_region_id(p_member_id)))`
-- - a permission check over the subject's own editable region. The test that
-- decides a function belongs here is what its call site does with the region, not
-- what its name says about the function.
--
-- WHAT IS NOT TOUCHED, and each for a reason. Four functions keep the discovery
-- helper because their call site answers "what should this person be shown or
-- routed to": `get_active_campaigns` (the caller's own region, choosing which
-- campaigns to display), `notify_campaign_events` and
-- `notify_complaint_notifications` (a user's or complainant's region, choosing who
-- is notified), and `run_member_engines` (choosing which region's reward
-- configuration applies). Each was read at the call site, not inferred from its
-- name.
--
-- ROLLBACK. supabase/rollback/1424_authority_reads_verified_region_rollback.sql
-- reverses the token swap in every function and every policy and then asserts
-- every pinned md5 is back, so a rollback that did not restore a body refuses
-- instead of reporting success. A target missing at rollback time is named rather
-- than surfacing as a cast error.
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
    'get_escalation_events(uuid)',
    'get_live_share_session(uuid)',
    'get_member_profile(uuid)',
    'get_member_status(uuid)',
    'get_member_timeline(uuid,timestamp with time zone,integer)',
    'get_unread_notification_count(uuid)',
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
    '50a5d515c841bbaae5912c710cff55d7',
    '8e0227d12a540c81eef937a482778dd1',
    '874ad1e5d6172212f083adc2458fea5e',
    '7351d726fd4996014c087c73af582d0d',
    'a87dea99ea6359ea7d9e7e33672a693e',
    '3e544de3f081aaa97493a8603c6b7960',
    '6031f3212ac064a97775d1c073fd3c43',
    '953335ac6ae98b8005a94bf80c214c70',
    'c49ac613850eea1969d99ea403c19396',
    '978c472d6f8cd277ac3e3a25eb1af42a',
    '518f3ede653e4891cede7539baa1503a',
    '3596fb8d38a5e95687653e82297fa67c'
  ];
  v_policy_tables text[] := ARRAY['drivers','rides','member_events','member_rewards'];
  v_policy_names  text[] := ARRAY['Admins can update any driver','Admins can update any ride',
                                  'member_events_admin_read','member_rewards_admin_read'];
  v_policy_pins   text[] := ARRAY['57595acc008a24d4fefef83e913cf152',
                                  '6143467242f5e028f484507b3104f7d6',
                                  '8aa4774cb4e148ffe100ac7ce64475cb',
                                  '57d72584f59118c339d8547ce496875e'];
  v_leave text[] := ARRAY[
    'get_active_campaigns', 'notify_campaign_events',
    'notify_complaint_notifications', 'run_member_engines'
  ];
  v_def text;
  v_sig regprocedure;
  v_i int;
  v_actual text;
  v_repointed int := 0;
  v_remaining text;
  v_qual text;
  v_check text;
  v_pin text;
BEGIN
  -- 1. The authority helper this file repoints at must be the one 971 defined.
  IF to_regprocedure('public._member_verified_region_id(uuid)') IS NULL THEN
    RAISE EXCEPTION '1424 aborted: public._member_verified_region_id(uuid) does not exist, so there is nothing to repoint at';
  END IF;
  v_def := pg_get_functiondef('public._member_verified_region_id(uuid)'::regprocedure);
  IF position('source' in v_def) = 0 OR position('verified' in v_def) = 0 THEN
    RAISE EXCEPTION '1424 aborted: _member_verified_region_id does not filter on a verified source, so it is not the authority answer this file assumes';
  END IF;

  -- 2. Every function pin, before any DDL. A drifted body fails here, not halfway.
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

  -- 3. Every policy pin, on the same discipline. The pinned value is the md5 of
  --    the two expressions joined by '|', empty string where an expression is absent.
  FOR v_i IN 1..array_length(v_policy_names, 1) LOOP
    SELECT md5(coalesce(pg_get_expr(pol.polqual, pol.polrelid), '') || '|' ||
               coalesce(pg_get_expr(pol.polwithcheck, pol.polrelid), ''))
      INTO v_actual
      FROM pg_policy pol JOIN pg_class c ON c.oid = pol.polrelid
     WHERE c.relnamespace = 'public'::regnamespace
       AND c.relname = v_policy_tables[v_i]
       AND pol.polname = v_policy_names[v_i];
    IF v_actual IS NULL THEN
      RAISE EXCEPTION '1424 aborted: policy % on public.% does not exist, so the census this file was cut from has drifted', v_policy_names[v_i], v_policy_tables[v_i];
    END IF;
    IF v_actual IS DISTINCT FROM v_policy_pins[v_i] THEN
      RAISE EXCEPTION '1424 aborted: policy % on public.% has md5 %, pinned %', v_policy_names[v_i], v_policy_tables[v_i], v_actual, v_policy_pins[v_i];
    END IF;
  END LOOP;

  -- 4. The repoint: one token, in every target's own definition.
  FOR v_i IN 1..array_length(v_targets, 1) LOOP
    v_sig := ('public.' || v_targets[v_i])::regprocedure;
    EXECUTE replace(pg_get_functiondef(v_sig), '_member_region_id(', '_member_verified_region_id(');
    v_repointed := v_repointed + 1;
  END LOOP;
  IF v_repointed <> array_length(v_targets, 1) THEN
    RAISE EXCEPTION '1424: repointed % of % targets', v_repointed, array_length(v_targets, 1);
  END IF;

  -- 5. The policies, the same single token, through ALTER POLICY.
  FOR v_i IN 1..array_length(v_policy_names, 1) LOOP
    SELECT pg_get_expr(pol.polqual, pol.polrelid), pg_get_expr(pol.polwithcheck, pol.polrelid)
      INTO v_qual, v_check
      FROM pg_policy pol JOIN pg_class c ON c.oid = pol.polrelid
     WHERE c.relnamespace = 'public'::regnamespace
       AND c.relname = v_policy_tables[v_i]
       AND pol.polname = v_policy_names[v_i];

    v_qual  := replace(v_qual,  '_member_region_id(', '_member_verified_region_id(');
    v_check := replace(v_check, '_member_region_id(', '_member_verified_region_id(');

    IF v_qual IS NOT NULL AND v_check IS NOT NULL THEN
      EXECUTE format('ALTER POLICY %I ON public.%I USING (%s) WITH CHECK (%s)',
                     v_policy_names[v_i], v_policy_tables[v_i], v_qual, v_check);
    ELSIF v_qual IS NOT NULL THEN
      EXECUTE format('ALTER POLICY %I ON public.%I USING (%s)',
                     v_policy_names[v_i], v_policy_tables[v_i], v_qual);
    ELSIF v_check IS NOT NULL THEN
      EXECUTE format('ALTER POLICY %I ON public.%I WITH CHECK (%s)',
                     v_policy_names[v_i], v_policy_tables[v_i], v_check);
    ELSE
      RAISE EXCEPTION '1424: policy % on public.% has no expression to repoint', v_policy_names[v_i], v_policy_tables[v_i];
    END IF;
  END LOOP;

  -- 6. Postcheck, per function.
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

  -- 7. Postcheck, per policy.
  FOR v_i IN 1..array_length(v_policy_names, 1) LOOP
    SELECT coalesce(pg_get_expr(pol.polqual, pol.polrelid), '') || ' ' ||
           coalesce(pg_get_expr(pol.polwithcheck, pol.polrelid), '')
      INTO v_def
      FROM pg_policy pol JOIN pg_class c ON c.oid = pol.polrelid
     WHERE c.relnamespace = 'public'::regnamespace
       AND c.relname = v_policy_tables[v_i]
       AND pol.polname = v_policy_names[v_i];
    IF position('_member_region_id(' in v_def) > 0 THEN
      RAISE EXCEPTION '1424 post: policy % on public.% still reads the discovery helper', v_policy_names[v_i], v_policy_tables[v_i];
    END IF;
    IF position('_member_verified_region_id(' in v_def) = 0 THEN
      RAISE EXCEPTION '1424 post: policy % on public.% does not read the authority helper', v_policy_names[v_i], v_policy_tables[v_i];
    END IF;
  END LOOP;

  -- 8. The class scan. Not a list of the twenty-one names: any public function
  --    that still calls the discovery helper and is not one of the four named
  --    above fails this migration, so the twenty-second site cannot ship quietly.
  SELECT string_agg(p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')', ', ' ORDER BY p.proname)
    INTO v_remaining
    FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace
     AND p.prosrc LIKE '%_member_region_id(%'
     AND p.proname <> ALL (v_leave);
  IF v_remaining IS NOT NULL THEN
    RAISE EXCEPTION '1424 post: these functions still decide something from the discovery helper and are not on the discovery allowlist: %. Repoint them or add each to v_leave with its reason.', v_remaining;
  END IF;

  -- 9. The policy scan, for the same reason and with no allowlist: after this file
  --    no policy in public may read the discovery helper.
  SELECT string_agg(c.relname || '.' || pol.polname, ', ' ORDER BY c.relname, pol.polname)
    INTO v_remaining
    FROM pg_policy pol JOIN pg_class c ON c.oid = pol.polrelid
   WHERE c.relnamespace = 'public'::regnamespace
     AND (coalesce(pg_get_expr(pol.polqual, pol.polrelid), '') LIKE '%_member_region_id(%'
       OR coalesce(pg_get_expr(pol.polwithcheck, pol.polrelid), '') LIKE '%_member_region_id(%');
  IF v_remaining IS NOT NULL THEN
    RAISE EXCEPTION '1424 post: these policies still read the discovery helper: %', v_remaining;
  END IF;

  -- 10. A scan that found nothing because it looked at nothing is not a pass.
  --     The population is "functions that call either helper", not "functions that
  --     still call the discovery one": after a correct repoint the second set is
  --     empty by construction, and a guard written against it refuses a correct
  --     migration. This guard was caught doing exactly that by the fixture run,
  --     which is why it tests the authority side.
  IF NOT EXISTS (SELECT 1 FROM pg_proc p
                  WHERE p.pronamespace = 'public'::regnamespace
                    AND p.prosrc LIKE '%_member_verified_region_id(%') THEN
    RAISE EXCEPTION '1424 post: no function in public calls either helper, so the function scan examined nothing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policy pol JOIN pg_class c ON c.oid = pol.polrelid
                  WHERE c.relnamespace = 'public'::regnamespace
                    AND coalesce(pg_get_expr(pol.polqual, pol.polrelid), '') LIKE '%_member_verified_region_id(%') THEN
    RAISE EXCEPTION '1424 post: no policy in public reads the authority helper, so the policy scan examined nothing';
  END IF;

  RAISE NOTICE '1424: repointed % functions and % policies onto the authority helper; % functions remain on the discovery allowlist', v_repointed, array_length(v_policy_names, 1), array_length(v_leave, 1);
END
$migration$;
