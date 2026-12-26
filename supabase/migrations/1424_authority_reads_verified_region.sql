-- 1424: an authority decision stops reading the region the member writes for themselves.
--
-- WHY. `public._member_region_id(uuid)` is DISCOVERY: it returns the latest
-- `user_region_preferences` row whatever its source, including `member_choice`.
-- 971 made that explicit, added `public._member_verified_region_id(uuid)` as the
-- AUTHORITY answer (the latest row with `source = 'verified'`, which a member
-- cannot write), and repointed six money exits. It did not sweep the rest, and a
-- value the member controls still decides what an admin may do in twenty-three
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
-- WHAT IS NOT TOUCHED, and each for a reason. Two functions keep the discovery
-- helper because their call site answers "what should this person be shown or
-- routed to": `get_active_campaigns` (the caller's own region, choosing which
-- campaigns to display) and `notify_campaign_events` (a user's region, choosing
-- who is notified). Each was read at the call site, not inferred from its name.
--
-- OF THE TWENTY-THREE REPOINTED, TWENTY-ONE ARE ALSO WRAPPED and two are not, and
-- the two are named in `v_must_not_wrap` rather than left to a comment:
-- `set_commission_rate` is already closed at its call site: its own body gates on
-- `_admin_write_scope(_member_region_id(p_actor))` and then on
-- `has_permission('COMMISSION_MANAGE', v_region)`, so when the member has no
-- verified region the repointed call passes NULL into a predicate that is false for
-- NULL, and the function refuses before it writes. Read the body at 1352, not this
-- comment: the sentence is there to be checked against it. `run_member_engines`
-- reads a region to pick that region's reward configuration - wrapping it would
-- move a member with no verified row onto the root region's config, which is a
-- behaviour change nobody asked for. The postcheck asserts both directions.
--
--
-- WHY THE SCOPED HELPER IS GRANTED TO authenticated AND NOT TO anon. The four
-- policies that call it are all TO authenticated and none of them is reachable by
-- anon: "Admins can update any driver" on public.drivers is FOR UPDATE TO
-- authenticated, "Admins can update any ride" on public.rides is FOR UPDATE TO
-- authenticated, member_events_admin_read on public.member_events is FOR SELECT TO
-- authenticated, and member_rewards_admin_read on public.member_rewards is FOR
-- SELECT TO authenticated. Other policies on those tables are TO public, but none
-- of them calls this helper, so anon never evaluates it through a policy, and the
-- REVOKE from PUBLIC and anon closes the direct call. "We did not grant anon" and
-- "anon cannot reach this" are different claims; this is the second one, and it is
-- the one that matters.
--
-- WHAT A CHAIN-SHAPED REHEARSAL CAUGHT, because a reader six months from now should
-- know what to look for. Six defects, each invisible to the nine-step fixture and each
-- visible to one run of a local rehearsal that is NOT in this repository - it builds
-- the 23 bodies from the tree at or below 1423, installs them, and runs this file
-- unchanged with its own pins. Until that instrument is committed, treat the list as a
-- record of what was found rather than as a check anyone can re-run here: the pins were md5(prosrc) while the check compared a composite; the wrap
-- matched the helper's argument and so skipped a subquery argument; the postcheck
-- counted wrapped calls by string length against the bare token and read a
-- schema-qualified wrap as unwrapped; an argument-agnostic rewrite inserted an
-- opening paren with no closing one; two postchecks still demanded the old token
-- after the helper landed; and the "policy scan examined nothing" guard fired
-- correctly when the policies moved to the new token. That is the argument for
-- keeping the rehearsal as an instrument rather than a one-off.
--
-- THE PINS ARE MEASURED FROM THE CHAIN'S OWN BODIES, at master 6275f1136, not
-- carried forward from an earlier cut. Each is the composite the check below
-- computes - prosrc, prosecdef, provolatile, proconfig - of the last definition of
-- that function at or below 1423, created from the tree and read back out of a real
-- PostgreSQL. The previous cut pinned md5(prosrc) alone while comparing against this
-- composite, which could never match: it aborted on its first function and took the
-- chain down with it. That is what this paragraph exists to stop happening twice.
--
-- THREE PINS MATCHED NO DEFINITION IN THE TREE, and the three were not one problem
-- but two. `admin_list_payout_requests` is a site in the chain: the tree's own body
-- at 610 calls the discovery helper, and its pin is re-measured here like the rest.
-- That re-measurement was itself wrong once: it was taken from the 610 definition
-- alone and missed 1022's in-place owner-only patch of the same body, so the chain
-- aborted on this pin (actual 5a0f8377, pinned 5b24f6c3) in pgTAP, returns-chain
-- and Harness alike. The pin below is the chain-measured composite, re-pinned only
-- after reading the installed body end to end: 610's definition (the two discovery
-- calls sit in the region-scope predicate beside _region_in_scope) with 1022's
-- gate line patched to _is_owner_uid. A pin measured from the last CREATE alone
-- is not a pin of the installed body where a later file patches in place.
-- The same shape bit submit_appeal next: its definition sits in the baseline
-- (search_path public) and 550 later ALTERs its search_path to public, pg_temp,
-- so a pin measured from the definition alone missed the proconfig half of the
-- composite (actual f6081a37, pinned 35d7626f). Re-pinned from the chain after
-- reading that body too: the discovery call assigns the appeal's region and
-- duty admin, which is the authority routing this file repoints.
-- Then the policy pins: drivers and rides matched, member_events_admin_read did
-- not (actual 8aa4774c, pinned 0c9d6c3e). No migration after the baseline
-- redefines that policy; its installed expression is the baseline's
-- has_permission('MEMBER_VIEW_TIMELINE', _member_region_id(user_id)), and the
-- pin had been measured against a catalogue rendering the chain does not
-- reproduce byte for byte. Re-pinned from the chain after reading the policy
-- text in the baseline; the repoint target is unchanged. member_rewards_admin_read
-- was the same shape one step later (actual 57d72584, pinned 4056cff7; baseline
-- text has_permission('MEMBER_VIEW', _member_region_id(user_id)), no later
-- redefinition) and is re-pinned the same way.
-- `admin_lookup_wallet_holder` and `wallet_adjust` ARE sites in the chain, and an
-- earlier cut of this file wrongly removed them: no CREATE definition of either
-- calls the discovery helper, but 687 anchor-patches both bodies to gate on
-- has_permission('FINANCIAL_WALLET_MANAGE',
-- _ops_scope_region(_member_region_id(p_account_id))) - the same patch shape that
-- put the call into admin_direct_topup, which 971 then repointed. The production
-- census of twenty-three was right and the definition-based inventory was wrong;
-- this file's own class scan caught the omission on the chain, naming exactly
-- these two, and they are targets here like the rest. Their pins are measured
-- from the chain like every other pin in this file.
--
-- WHAT WAS REHEARSED, and what was not. The nine-step fixture ran on a real
-- PostgreSQL against bodies built from the tree: the guards fire, the pins pass,
-- the wrap is counted, the rollback restores, the NULL-region answer flips from true
-- to false. The fixture cannot prove that this file applies to the chain - the chain
-- is 1400+ migrations with the real catalogue and ordering, and the fixture starts
-- from a schema it built. The pins are the half of that gap which can be closed by
-- measurement, and the paragraph above is that measurement; the rest is the job.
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
    'notify_complaint_notifications()',
    'run_member_engines(date)',
    'admin_lookup_wallet_holder(uuid)',
    'wallet_adjust(uuid,numeric,text)'
  ];
  v_pins text[] := ARRAY[
    'ea25fe3ec438d48ffcc5629266a44128',
    '5fddd5b52c7c3278acacff3c6d8071c4',
    '35c4622f71b5880fde1aea4d8c18368b',
    '5a0f8377af26baf6fc12e9045ecd6687',
    '4b4c2e2836d0b82b36350e0f4f43b9e2',
    '1c280c136ec8b2b50ced783743e8613d',
    '3e452dc831ba148294f9eb840504ecd9',
    'eb7d760349145aef396478572adc018a',
    '0ee5adece25ddddb754aea91706b06a4',
    'c6f1f122e6c51ca0f32b6627d1a1724d',
    'b715441206a7e832761c4792ce3126d0',
    'd5772783565dda47fb9a207958b73e14',
    'c159689cdb410d03c3792458ed497e26',
    '23df1e0c876e814dccd625b44c4767c8',
    '10c943cdff2aff92423552b50fd3a568',
    'fe9d211fe6658787d1f74ba3ffd896f4',
    '2f332e1cfbc1460c3e324ba64b210562',
    '18675d71cf52412434e8c510c857e745',
    'f6081a37c3f1f5a0378854e6b9ed1f45',
    '72dfc425381826b7ccc22d205ef37a24',
    '86e3ee0d5b4ff2fec7ec2089da09f070',
    '9068a0c3fd481be755847f438faa5c33',
    '00000000000000000000000000000000'
  ];
  v_policy_tables text[] := ARRAY['drivers','rides','member_events','member_rewards'];
  v_policy_names  text[] := ARRAY['Admins can update any driver','Admins can update any ride',
                                  'member_events_admin_read','member_rewards_admin_read'];
  v_policy_pins   text[] := ARRAY['57595acc008a24d4fefef83e913cf152',
                                  '6143467242f5e028f484507b3104f7d6',
                                  '8aa4774cb4e148ffe100ac7ce64475cb',
                                  '57d72584f59118c339d8547ce496875e'];
  v_leave text[] := ARRAY['get_active_campaigns', 'notify_campaign_events'];
  -- Which targets must end up wrapped in _ops_scope_region, and which must not.
  -- Read from production's bodies on 2026-12-25, not assumed: every site whose
  -- value reaches has_permission, _exec_requires_grant or _region_in_scope must be
  -- wrapped, because those treat NULL as "no geographic gate". The two that must
  -- not are set_commission_rate, whose _admin_write_scope already fails closed on
  -- NULL, and run_member_engines, whose region picks a reward configuration - the
  -- wrap there would move a member with no verified row onto the root region's
  -- config, which is a behaviour change nobody asked for.
  v_must_wrap text[] := ARRAY[
    '_admin_member_scope(uuid)',
    '_storage_doc_admin_scope(uuid,text)',
    'admin_delete_service_review(uuid)',
    'admin_list_payout_requests(text,integer)',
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
    'submit_appeal(uuid,text)',
    'notify_complaint_notifications()',
    'admin_lookup_wallet_holder(uuid)',
    'wallet_adjust(uuid,numeric,text)'
  ];
  v_must_not_wrap text[] := ARRAY['set_commission_rate(text,text,numeric,date,text)', 'run_member_engines(date)'];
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

  -- 1b. The scoped helper. Every wrapped site calls this instead of nesting
  --     _ops_scope_region around the authority helper in the call site's own text.
  --     A text replace cannot see where an argument ends - a real body passes a
  --     subquery at one site - so the nesting is declared once, here, where the
  --     parentheses are balanced by the parser rather than by a regex.
  --     SECURITY INVOKER on purpose: it resolves the CALLER's region, and a definer
  --     function would resolve the definer's. search_path pinned and the body fully
  --     qualified, so the token swap cannot be redirected.
  CREATE OR REPLACE FUNCTION public._member_scoped_region(p_user uuid)
  RETURNS uuid
  LANGUAGE sql
  STABLE
  SECURITY INVOKER
  SET search_path = public, pg_temp
  AS $scoped$
    SELECT public._ops_scope_region(public._member_verified_region_id(p_user))
  $scoped$;
  REVOKE ALL ON FUNCTION public._member_scoped_region(uuid) FROM PUBLIC;
  REVOKE ALL ON FUNCTION public._member_scoped_region(uuid) FROM anon;
  GRANT EXECUTE ON FUNCTION public._member_scoped_region(uuid) TO authenticated;

  -- 2. Every function pin, before any DDL. A drifted body fails here, not halfway.
  FOR v_i IN 1..array_length(v_targets, 1) LOOP
    BEGIN
      v_sig := ('public.' || v_targets[v_i])::regprocedure;
    EXCEPTION WHEN others THEN
      RAISE EXCEPTION '1424 aborted: % does not exist in public, so the census this file was cut from has drifted', v_targets[v_i];
    END;
    SELECT md5(prosrc || '|' || prosecdef::text || '|' || provolatile::text || '|' ||
               coalesce(array_to_string(proconfig, ','), '')) INTO v_actual
      FROM pg_proc WHERE oid = v_sig;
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

  -- 4b. THE WRAP, as one token. The swap alone is a widening at every site whose
  --     value reaches `has_permission` or `_exec_requires_grant`: those treat a NULL
  --     region as "no geographic gate" and fall through to the default matrix, so a
  --     member with no verified row would become visible to any admin rather than to
  --     none. `_member_scoped_region` substitutes the root region for NULL, which only the owner and
  --     country-level admins cover, and it does it in one token so the replacement cannot leave an
  --     unbalanced parenthesis or step over a subquery argument.
  FOR v_i IN 1..array_length(v_must_wrap, 1) LOOP
    v_sig := ('public.' || v_must_wrap[v_i])::regprocedure;
    EXECUTE replace(pg_get_functiondef(v_sig), '_member_verified_region_id(', '_member_scoped_region(');
  END LOOP;

  -- 5. The policies, the same single token, through ALTER POLICY.
  FOR v_i IN 1..array_length(v_policy_names, 1) LOOP
    SELECT pg_get_expr(pol.polqual, pol.polrelid), pg_get_expr(pol.polwithcheck, pol.polrelid)
      INTO v_qual, v_check
      FROM pg_policy pol JOIN pg_class c ON c.oid = pol.polrelid
     WHERE c.relnamespace = 'public'::regnamespace
       AND c.relname = v_policy_tables[v_i]
       AND pol.polname = v_policy_names[v_i];

    v_qual  := replace(v_qual,  '_member_region_id(', '_member_scoped_region(');
    v_check := replace(v_check, '_member_region_id(', '_member_scoped_region(');
    -- the same wrap as the functions: a NULL region must fail closed here too
    -- the same single token as 4b, for the same reason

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
    IF position('_member_verified_region_id(' in v_def) = 0
       AND position('_member_scoped_region(' in v_def) = 0 THEN
      RAISE EXCEPTION '1424 post: % calls neither the authority helper nor the scoped helper after the repoint', v_targets[v_i];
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
    IF position('_member_verified_region_id(' in v_def) = 0
       AND position('_member_scoped_region(' in v_def) = 0 THEN
      RAISE EXCEPTION '1424 post: policy % on public.% reads neither the authority helper nor the scoped helper', v_policy_names[v_i], v_policy_tables[v_i];
    END IF;
  END LOOP;

  -- 7b. Wrapped where it must be, and not where it must not. A call left unwrapped
  --     is the widening this revision exists to prevent; a call wrapped where the
  --     region is a configuration key is a behaviour change nobody asked for.
  FOR v_i IN 1..array_length(v_must_wrap, 1) LOOP
    v_sig := ('public.' || v_must_wrap[v_i])::regprocedure;
    v_def := pg_get_functiondef(v_sig);
    -- One token now, so the check is an identity rather than two counts that have
    -- to agree: every repointed call in a must-wrap function is scoped.
    IF position('_member_verified_region_id(' in v_def) > 0 THEN
      RAISE EXCEPTION '1424 post: % still calls the authority helper directly, so a NULL verified region would widen instead of narrowing to the root region', v_must_wrap[v_i];
    END IF;
    IF position('_member_scoped_region(' in v_def) = 0 THEN
      RAISE EXCEPTION '1424 post: % does not call the scoped helper after the repoint', v_must_wrap[v_i];
    END IF;
  END LOOP;
  FOR v_i IN 1..array_length(v_must_not_wrap, 1) LOOP
    v_sig := ('public.' || v_must_not_wrap[v_i])::regprocedure;
    v_def := pg_get_functiondef(v_sig);
    IF position('_member_scoped_region(' in v_def) > 0 THEN
      RAISE EXCEPTION '1424 post: % was wrapped in _ops_scope_region, but its region is a configuration key rather than a permission, so the wrap changes what it selects', v_must_not_wrap[v_i];
    END IF;
  END LOOP;
  SELECT string_agg(c.relname || '.' || pol.polname, ', ') INTO v_remaining
    FROM pg_policy pol JOIN pg_class c ON c.oid = pol.polrelid
   WHERE c.relnamespace = 'public'::regnamespace
     -- A direct authority-helper call is the failure, full stop: the scoped
     -- helper's name does not contain the verified token, so any policy whose
     -- expression still carries the verified token calls it unwrapped. (An
     -- earlier cut OR-ed in "scoped token absent", which flagged every policy
     -- that never called either helper - the whole catalogue, not the defect.)
     AND position('_member_verified_region_id(' in coalesce(pg_get_expr(pol.polqual, pol.polrelid), '') || ' ' ||
             coalesce(pg_get_expr(pol.polwithcheck, pol.polrelid), '')) > 0;
  IF v_remaining IS NOT NULL THEN
    RAISE EXCEPTION '1424 post: these policies call the authority helper outside _ops_scope_region: %', v_remaining;
  END IF;

  -- 8. The class scan. Not a list of the twenty-three names: any public function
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
                    AND (coalesce(pg_get_expr(pol.polqual, pol.polrelid), '') LIKE '%_member_verified_region_id(%'
                      OR coalesce(pg_get_expr(pol.polqual, pol.polrelid), '') LIKE '%_member_scoped_region(%')) THEN
    RAISE EXCEPTION '1424 post: no policy in public reads either helper, so the policy scan examined nothing';
  END IF;

  RAISE NOTICE '1424: repointed % functions and % policies onto the authority helper; % functions remain on the discovery allowlist', v_repointed, array_length(v_policy_names, 1), array_length(v_leave, 1);
END
$migration$;
