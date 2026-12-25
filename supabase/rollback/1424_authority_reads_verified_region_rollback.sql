-- Rollback for 1424. Reverses the single token the migration changed, then
-- asserts every body is back to the md5 it had before the repoint. A rollback
-- that restores nothing refuses here instead of reporting success.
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
  v_sig regprocedure;
  v_i int;
  v_actual text;
BEGIN
  FOR v_i IN 1..array_length(v_targets, 1) LOOP
    v_sig := ('public.' || v_targets[v_i])::regprocedure;
    EXECUTE replace(pg_get_functiondef(v_sig), '_member_verified_region_id(', '_member_region_id(');
  END LOOP;

  FOR v_i IN 1..array_length(v_targets, 1) LOOP
    v_sig := ('public.' || v_targets[v_i])::regprocedure;
    SELECT md5(prosrc) INTO v_actual FROM pg_proc WHERE oid = v_sig;
    IF v_actual IS DISTINCT FROM v_pins[v_i] THEN
      RAISE EXCEPTION '1424 rollback: % is md5 % after the reversal, not the pinned %. The rollback did not restore the body it replaced', v_targets[v_i], v_actual, v_pins[v_i];
    END IF;
  END LOOP;

  RAISE NOTICE '1424 rollback: % bodies restored to their pinned md5', array_length(v_targets, 1);
END
$rollback$;
