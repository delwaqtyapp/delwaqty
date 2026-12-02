-- Run after 562. Fixtures rolled back.
BEGIN;
DO $$
DECLARE
  o uuid := gen_random_uuid(); a uuid := gen_random_uuid(); b uuid := gen_random_uuid();
  n int; r_id uuid;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (o,o::text||'@example.invalid'),(a,a::text||'@example.invalid'),(b,b::text||'@example.invalid');
  UPDATE public.users SET role='owner' WHERE id=o;
  INSERT INTO public.financial_permissions(user_id, permission, granted_by)
    VALUES (a, 'manage_receiving_accounts', o);
  DELETE FROM public.financial_receiving_accounts WHERE method IN ('instapay','other');
  INSERT INTO public.financial_receiving_accounts(method, display_name, account_identifier, is_active)
    VALUES ('instapay','zz562 active','x',true), ('other','zz562 inactive','y',false);

  -- anon: nothing
  SET LOCAL ROLE anon;
  PERFORM set_config('request.jwt.claims','{}',true);
  PERFORM set_config('request.jwt.claim.sub','',true);
  SELECT count(*) INTO n FROM public.financial_receiving_accounts;
  ASSERT n = 0, '562: anon reads receiving accounts';
  RESET ROLE;

  -- plain authenticated: no rows at all (601 dropped the broad
  -- receiving_accounts_select_active policy; identifiers are only reachable
  -- through the masked get_active_receiving_accounts RPC)
  PERFORM set_config('request.jwt.claim.sub', b::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',b,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.financial_receiving_accounts;
  ASSERT n = 0, format('601: plain user should see 0 rows, saw %s', n);
  BEGIN
    INSERT INTO public.financial_receiving_accounts(method, display_name, account_identifier) VALUES ('bank_transfer','zz562','z');
    RAISE EXCEPTION 'ZZ562 insert' USING ERRCODE='ZZ562';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  UPDATE public.financial_receiving_accounts SET account_identifier='hacked';
  GET DIAGNOSTICS n = ROW_COUNT;  ASSERT n = 0, '562: plain user updated rows';
  DELETE FROM public.financial_receiving_accounts;
  GET DIAGNOSTICS n = ROW_COUNT;  ASSERT n = 0, '562: plain user deleted rows';
  RESET ROLE;

  -- permission holder: sees all, writes
  PERFORM set_config('request.jwt.claim.sub', a::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',a,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.financial_receiving_accounts WHERE display_name LIKE 'zz562%';
  ASSERT n = 2, format('562: admin should see both rows, saw %s', n);
  INSERT INTO public.financial_receiving_accounts(method, display_name, account_identifier) VALUES ('bank_transfer','zz562 new','z');
  UPDATE public.financial_receiving_accounts SET account_identifier='ok' WHERE method='bank_transfer';
  GET DIAGNOSTICS n = ROW_COUNT;  ASSERT n = 1, '562: admin update failed';
  DELETE FROM public.financial_receiving_accounts WHERE method='bank_transfer';
  GET DIAGNOSTICS n = ROW_COUNT;  ASSERT n = 1, '562: admin delete failed';
  RESET ROLE;
END $$;
ROLLBACK;
