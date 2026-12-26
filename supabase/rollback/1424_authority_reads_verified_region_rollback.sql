-- Rollback for 1424. Reverses the single token the migration changed, in every
-- function and every policy, then asserts each body is back to the md5 it had
-- before the repoint. A rollback that restores nothing refuses here instead of
-- reporting success, and a target that is missing is named rather than surfacing
-- as a regprocedure cast error.
--
-- No BEGIN; or COMMIT; in this file: the applier owns the transaction.

DO $rollback$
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
  v_sig regprocedure;
  v_i int;
  v_actual text;
  v_qual text;
  v_check text;
BEGIN
  FOR v_i IN 1..array_length(v_targets, 1) LOOP
    BEGIN
      v_sig := ('public.' || v_targets[v_i])::regprocedure;
    EXCEPTION WHEN others THEN
      RAISE EXCEPTION '1424 rollback: % is missing, so the body it should have restored cannot be checked', v_targets[v_i];
    END;
    EXECUTE replace(pg_get_functiondef(v_sig), '_member_verified_region_id(', '_member_region_id(');
  END LOOP;

  FOR v_i IN 1..array_length(v_policy_names, 1) LOOP
    SELECT pg_get_expr(pol.polqual, pol.polrelid), pg_get_expr(pol.polwithcheck, pol.polrelid)
      INTO v_qual, v_check
      FROM pg_policy pol JOIN pg_class c ON c.oid = pol.polrelid
     WHERE c.relnamespace = 'public'::regnamespace
       AND c.relname = v_policy_tables[v_i]
       AND pol.polname = v_policy_names[v_i];
    IF v_qual IS NULL AND v_check IS NULL THEN
      RAISE EXCEPTION '1424 rollback: policy % on public.% is missing, so the expression it should have restored cannot be checked', v_policy_names[v_i], v_policy_tables[v_i];
    END IF;

    v_qual  := replace(v_qual,  '_member_verified_region_id(', '_member_region_id(');
    v_check := replace(v_check, '_member_verified_region_id(', '_member_region_id(');

    IF v_qual IS NOT NULL AND v_check IS NOT NULL THEN
      EXECUTE format('ALTER POLICY %I ON public.%I USING (%s) WITH CHECK (%s)',
                     v_policy_names[v_i], v_policy_tables[v_i], v_qual, v_check);
    ELSIF v_qual IS NOT NULL THEN
      EXECUTE format('ALTER POLICY %I ON public.%I USING (%s)',
                     v_policy_names[v_i], v_policy_tables[v_i], v_qual);
    ELSE
      EXECUTE format('ALTER POLICY %I ON public.%I WITH CHECK (%s)',
                     v_policy_names[v_i], v_policy_tables[v_i], v_check);
    END IF;
  END LOOP;

  FOR v_i IN 1..array_length(v_targets, 1) LOOP
    v_sig := ('public.' || v_targets[v_i])::regprocedure;
    SELECT md5(prosrc) INTO v_actual FROM pg_proc WHERE oid = v_sig;
    IF v_actual IS DISTINCT FROM v_pins[v_i] THEN
      RAISE EXCEPTION '1424 rollback: % is md5 % after the reversal, not the pinned %. The rollback did not restore the body it replaced', v_targets[v_i], v_actual, v_pins[v_i];
    END IF;
  END LOOP;

  FOR v_i IN 1..array_length(v_policy_names, 1) LOOP
    SELECT md5(coalesce(pg_get_expr(pol.polqual, pol.polrelid), '') || '|' ||
               coalesce(pg_get_expr(pol.polwithcheck, pol.polrelid), ''))
      INTO v_actual
      FROM pg_policy pol JOIN pg_class c ON c.oid = pol.polrelid
     WHERE c.relnamespace = 'public'::regnamespace
       AND c.relname = v_policy_tables[v_i]
       AND pol.polname = v_policy_names[v_i];
    IF v_actual IS DISTINCT FROM v_policy_pins[v_i] THEN
      RAISE EXCEPTION '1424 rollback: policy % on public.% is md5 % after the reversal, not the pinned %', v_policy_names[v_i], v_policy_tables[v_i], v_actual, v_policy_pins[v_i];
    END IF;
  END LOOP;

  RAISE NOTICE '1424 rollback: % function bodies and % policies restored to their pinned md5', array_length(v_targets, 1), array_length(v_policy_names, 1);
END
$rollback$;
