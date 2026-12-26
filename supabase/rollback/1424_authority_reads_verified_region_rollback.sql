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
  v_sig regprocedure;
  v_i int;
  v_actual text;
  v_qual text;
  v_check text;
  v_def text;
BEGIN
  FOR v_i IN 1..array_length(v_targets, 1) LOOP
    BEGIN
      v_sig := ('public.' || v_targets[v_i])::regprocedure;
    EXCEPTION WHEN others THEN
      RAISE EXCEPTION '1424 rollback: % is missing, so the body it should have restored cannot be checked', v_targets[v_i];
    END;
    v_def := pg_get_functiondef(v_sig);
    -- reverse the two swaps the migration made: the scoped helper first, then the
    -- bare authority helper, both back to the discovery helper. One token each, so
    -- there is no nesting to unpick and no argument shape to guess at.
    v_def := replace(v_def, '_member_scoped_region(', '_member_region_id(');
    EXECUTE replace(v_def, '_member_verified_region_id(', '_member_region_id(');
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

    v_qual  := nullif(replace(replace(coalesce(v_qual, ''),  '_member_scoped_region(', '_member_region_id('), '_member_verified_region_id(', '_member_region_id('), '');
    v_check := nullif(replace(replace(coalesce(v_check, ''), '_member_scoped_region(', '_member_region_id('), '_member_verified_region_id(', '_member_region_id('), '');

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
    SELECT md5(prosrc || '|' || prosecdef::text || '|' || provolatile::text || '|' ||
               coalesce(array_to_string(proconfig, ','), '')) INTO v_actual
      FROM pg_proc WHERE oid = v_sig;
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

-- The helper goes too. A rollback that leaves a function behind is a rollback that
-- did not restore the schema it found, and the record below names it.
DROP FUNCTION IF EXISTS public._member_scoped_region(uuid);

-- The record. --require-record is the CI mode for a new or changed rollback file:
-- it wants the run recorded, and both of the two things a first version got wrong.
-- Guarded by to_regclass(), because a database that predates 1038 has no table and a
-- rollback must still run there. An upsert, because a bare INSERT is the one
-- statement in this file that cannot survive a second run, and a rollback refused
-- during an incident is worse than an unrecorded one.
DO $record$
BEGIN
  IF to_regclass('supabase_migrations.rollback_records') IS NOT NULL THEN
    INSERT INTO supabase_migrations.rollback_records (version, reason)
    VALUES ('1424', 'restores the 23 function bodies and 4 policies this migration repointed from the discovery helper to the authority helper, each to its pinned pre-image')
    ON CONFLICT (version) DO UPDATE
      SET rolled_back_at = now(), reason = excluded.reason, operator = current_user;
  END IF;
END
$record$;
