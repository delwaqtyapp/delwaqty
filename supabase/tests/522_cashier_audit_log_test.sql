-- Run after 471 and 522. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
BEGIN;
DO $$
DECLARE
  v_owner uuid := gen_random_uuid(); v_cashier uuid := gen_random_uuid();
  v_m uuid := gen_random_uuid(); v_b1 uuid := gen_random_uuid();
  a public.cashier_actor_t; v_id bigint; v_n int; v_state text; v_rows int;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (v_owner,'z522.owner@example.invalid'),(v_cashier,'z522.cashier@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status,latitude,longitude) VALUES (v_m,'z522-shop',v_owner,'food','active',30.0444,31.2357);
  INSERT INTO public.branches(id, merchant_id, name, is_primary) VALUES (v_b1,v_m,'z522-b1',true);
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, grace_days) VALUES (v_m,'522-K1','core_monthly','active',3);
  INSERT INTO public.merchant_staff(merchant_id,user_id,username,full_name,role,branch_id,must_change_password)
    VALUES (v_m,v_cashier,'z522cashier','Z','cashier',v_b1,false);

  -- writer works for owner, identity is server-derived
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  a := public._cashier_actor(v_m, NULL, NULL, NULL, false);
  v_id := public._cashier_audit(a, 'product.price_change', 'product', 'p1', '{"from":10,"to":12}');
  ASSERT v_id IS NOT NULL, '522 a: no id';
  SELECT count(*) INTO v_n FROM public.cashier_audit_log WHERE merchant_id = v_m AND actor_user_id = v_owner AND actor_kind = 'owner';
  ASSERT v_n = 1, '522 b: row missing/wrong actor';

  -- bad inputs refused
  BEGIN PERFORM public._cashier_audit(a, 'Bad Action', 'product'); ASSERT false, '522 c: bad action accepted';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN PERFORM public._cashier_audit(a, 'ok.action', 'product', NULL, '[1]'::jsonb); ASSERT false, '522 d: array details accepted';
  EXCEPTION WHEN check_violation THEN NULL; END;

  -- append-only, even for the migration role
  BEGIN UPDATE public.cashier_audit_log SET action = 'x.yyy' WHERE id = v_id; ASSERT false, '522 e: update allowed';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN DELETE FROM public.cashier_audit_log WHERE id = v_id; ASSERT false, '522 f: delete allowed';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN TRUNCATE public.cashier_audit_log; ASSERT false, '522 g: truncate allowed';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;

  -- owner can list; cashier (no can_see_reports) cannot
  SELECT count(*) INTO v_n FROM public.cashier_audit_list(v_m, NULL, 50, NULL, NULL);
  ASSERT v_n = 1, '522 h: owner list';
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_cashier, 'role', 'authenticated')::text, true);
  BEGIN PERFORM * FROM public.cashier_audit_list(v_m, NULL, 50, NULL, NULL); ASSERT false, '522 i: cashier listed';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;

  -- client roles hold no direct access
  ASSERT NOT has_table_privilege('authenticated', 'public.cashier_audit_log', 'SELECT'), '522 j: client select';
  ASSERT NOT has_table_privilege('anon', 'public.cashier_audit_log', 'INSERT'), '522 k: anon insert';
  ASSERT NOT has_function_privilege('authenticated', 'public._cashier_audit(public.cashier_actor_t,text,text,text,jsonb)', 'EXECUTE'), '522 l: client writer';

  -- pin recorded and matches
  ASSERT (SELECT pin FROM public.cashier_policy_pins WHERE table_name = 'cashier_audit_log') = public._cashier_policy_set_md5('cashier_audit_log'), '522 m: pin drift';
  -- a merchant delete may cascade into the log (and only that path may delete rows)
  PERFORM set_config('request.jwt.claims', '', true);
  DELETE FROM public.merchants WHERE id = v_m;
  SELECT count(*) INTO v_n FROM public.cashier_audit_log WHERE merchant_id = v_m;
  ASSERT v_n = 0, '522 n: cascade did not clear the log';
  RAISE NOTICE '522 audit log: all assertions passed';
END
$$;
ROLLBACK;
