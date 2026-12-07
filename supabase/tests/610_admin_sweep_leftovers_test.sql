-- Run after migration 610. Fixtures rolled back.
-- Verifies:
--   A. M3: a non-owner demote/deactivate of a VERIFICATION_GRANT holder
--      fails fast with a named 'forbidden: owner only' 42501 (not the
--      generic 42501 the 477 delete trigger used to produce). 658's
--      _exec_requires_grant sits above that check, so a delegate with no
--      grant is refused earlier for the missing code: A pins that order,
--      and A2 grants the code and pins the owner-only rule itself;
--   B. L2 unchanged: a delegate with scope 'self' cannot grant in a
--      narrower sub-region;
--   C. L9: a NULL-region revoke audits the regions it actually deleted;
--   D. L10: the owner can SELECT user_active_role rows; a non-owner
--      non-self admin sees none;
--   E. M2: payout review / list / mark-paid / reverse are region-scoped
--      (REGION_FORBIDDEN out of scope, REGION_UNKNOWN for an
--      unresolvable merchant region, owner bypasses);
--   F. M4/M7: _wallet_credit rows carry user_id;
--   G. resolve_topup_receivers masks numbers for non-wallet roles;
--   H. L5: get_all_admins server-side search (incl. literal '%' escape)
--      and limit, with deterministic (created_at, id) row order;
--   I. F28: admin_lookup_wallet_holder (owner-only, holder + balance);
--   J. F39: admin_list_users search / role filter / pagination;
--   K. M4 seed + M8 audit + L6 deterministic key + execute posture.
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub',u,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

-- Runs a statement that MUST fail with the expected SQLSTATE (default 42501,
-- insufficient_privilege); success or a different error aborts the test.
CREATE FUNCTION pg_temp.must_fail(stmt text, label text, st text DEFAULT '42501') RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  BEGIN
    EXECUTE stmt;
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE <> st THEN
      RAISE EXCEPTION 'wrong error for %: got % (%), expected %', label, SQLSTATE, SQLERRM, st;
    END IF;
    RETURN;
  END;
  RAISE EXCEPTION 'expected failure but succeeded: %', label;
END $f$;

-- Like must_fail, but the error message must also contain msg.
CREATE FUNCTION pg_temp.must_fail_msg(stmt text, label text, msg text, st text DEFAULT '42501') RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  BEGIN
    EXECUTE stmt;
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE <> st THEN
      RAISE EXCEPTION 'wrong error for %: got % (%), expected %', label, SQLSTATE, SQLERRM, st;
    END IF;
    IF position(msg in SQLERRM) = 0 THEN
      RAISE EXCEPTION 'wrong message for %: got %, expected it to contain %', label, SQLERRM, msg;
    END IF;
    RETURN;
  END;
  RAISE EXCEPTION 'expected failure but succeeded: %', label;
END $f$;

DO $$
DECLARE
  o  uuid := gen_random_uuid();   -- owner
  a1 uuid := gen_random_uuid();   -- regional admin, scope 'self' on r1
  a2 uuid := gen_random_uuid();   -- subordinate in r1 (VERIFICATION_GRANT holder)
  a5 uuid := gen_random_uuid();   -- subordinate in r1 and r2 (M9 demote target)
  a9 uuid := gen_random_uuid();   -- region-scoped admin, 'descendants' on r1
  ac uuid := gen_random_uuid();   -- country admin, 'descendants' on the platform root
  c1 uuid := gen_random_uuid();   -- customer (wallet credit target)
  c2 uuid := gen_random_uuid();   -- customer (role grant + app switch target)
  m1 uuid := gen_random_uuid();   -- merchant owner, region r1
  m2 uuid := gen_random_uuid();   -- merchant owner, region r2
  m3 uuid := gen_random_uuid();   -- merchant owner, NO region preference
  r1 uuid := gen_random_uuid();
  r1c uuid := gen_random_uuid();  -- child of r1
  r2 uuid := gen_random_uuid();
  merch1 uuid := gen_random_uuid();
  merch2 uuid := gen_random_uuid();
  merch3 uuid := gen_random_uuid();
  req1 uuid := gen_random_uuid();
  req2 uuid := gen_random_uuid();
  req3 uuid := gen_random_uuid();
  n int;
  j jsonb;
  v_text text;
  v_ts timestamptz;
  v_num numeric;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (o,'owner610@example.invalid'),(a1,'a1-610@example.invalid'),
    (a2,'a2-610@example.invalid'),(a5,'a5-610@example.invalid'),
    (a9,'a9-610@example.invalid'),(ac,'ac-610@example.invalid'),(c1,'c1-610@example.invalid'),
    (c2,'c2-610@example.invalid'),(m1,'m1-610@example.invalid'),
    (m2,'m2-610@example.invalid'),(m3,'m3-610@example.invalid');
  INSERT INTO public.users(id,email,role)
    SELECT id, email, 'customer' FROM auth.users
    WHERE id IN (o,a1,a2,a5,a9,ac,c1,c2,m1,m2,m3)
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = o;
  UPDATE public.users SET role = 'admin' WHERE id IN (a1,a2,a5,a9,ac);
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by) VALUES
    (a1,o,true,o),(a2,a1,true,o),(a5,a1,true,o),(a9,o,true,o),(ac,o,true,o);
  -- 1007: one root region only. r1 and r2 are regions an admin is scoped to,
  -- not the platform root, so they hang under it; r1c stays a child of r1.
-- The subquery is repeated here rather than factored into a helper on purpose: a shared
-- helper would have to live in a migration, and a fixture-only function in the schema is
-- worse than one line repeated.
  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id) VALUES
    (r1,'T610-1','city','اختبار ١',(SELECT id FROM public.regions WHERE parent_region_id IS NULL)),
    (r1c,'T610-1C','district','اختبار ١ج',r1),
    (r2,'T610-2','city','اختبار ٢',(SELECT id FROM public.regions WHERE parent_region_id IS NULL));
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope,created_by) VALUES
    (a1,r1,'self',o),(a2,r1,'descendants',o),
    (a5,r1,'descendants',o),(a5,r2,'descendants',o),
    (a9,r1,'descendants',o), -- a9 stays region-scoped: 'descendants' on r1 covers r1 and r1c and nothing else.
    -- ac is the country admin M2 needs: 'descendants' on the platform root is what _is_country_admin_uid
    -- looks for. It has to be a second actor, because one assignment cannot be both country-level (the
    -- country gate) and out of scope for a sibling region (the region gate) once there is a single root.
    (ac,(SELECT id FROM public.regions WHERE parent_region_id IS NULL),'descendants',o);
  -- a1 holds ORDER_VIEW in r1 (the grant L2 lets it delegate from);
  -- a2 holds VERIFICATION_GRANT in r1 (the M3 fail-closed holder);
  -- a9 holds the payout-approval permission in r1.
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by) VALUES
    (a1,'ORDER_VIEW',r1,o),(a2,'VERIFICATION_GRANT',r1,o),
    (a9,'FINANCIAL_SETTLEMENT_APPROVE',r1,o),
    (ac,'FINANCIAL_SETTLEMENT_APPROVE',(SELECT id FROM public.regions WHERE parent_region_id IS NULL),o);
  -- merchant regions: m1 -> r1, m2 -> r2, m3 -> none.
  -- 971: the money exits read the AUTHORITY helper, which counts only a
  -- 'verified' row, so the fixture's regions are 'verified' rather than
  -- 'manual'. The product path that writes it is admin_assign_region_by_id
  -- (baseline:3837); the fixture writes it directly.
  INSERT INTO public.user_region_preferences(user_id,region_id,source) VALUES
    (m1,r1,'verified'),(m2,r2,'verified');
  INSERT INTO public.merchants(id,name,owner_user_id) VALUES
    (merch1,'M610 One',m1),(merch2,'M610 Two',m2),(merch3,'M610 Three',m3);
  INSERT INTO public.merchant_ledger(merchant_id,entry_type,amount,currency,description,created_by) VALUES
    (merch1,'credit',100,'EGP','fixture',o),
    (merch2,'credit',100,'EGP','fixture',o),
    (merch3,'credit',100,'EGP','fixture',o);
  INSERT INTO public.merchant_payout_requests(id,merchant_id,amount,currency,status,requested_by) VALUES
    (req1,merch1,10,'EGP','pending',m1),
    (req2,merch2,10,'EGP','pending',m2),
    (req3,merch3,10,'EGP','pending',m3);
  INSERT INTO public.platform_receiving_accounts(method_type,display_name,account_number,wallet_number,is_active) VALUES
    ('vodafone_cash','T610 Wallet','012345678901','01012345678',true);

  -- ===================== A. M3: fail fast, named error =====================
  -- a1 is a delegate with no grant of its own. 658 put _exec_requires_grant at
  -- the top of both execs, above 610's owner-only check, so the refusal here
  -- is the missing code - same 42501, earlier message. A2 grants the code and
  -- proves the owner-only rule is still the thing that stops the delegate.
  PERFORM pg_temp.must_fail_msg(
    format('SELECT public._admin_exec_role(%L,%L,%L,%L)', a1, a2, 'customer', '610 test'),
    'ungranted delegate demotes a VERIFICATION_GRANT holder',
    'Not authorized: ADMIN_ROLE_ASSIGN has not been granted to you');
  PERFORM pg_temp.must_fail_msg(
    format('SELECT public._admin_exec_deactivate(%L,%L,%L)', a1, a2, '610 test'),
    'ungranted delegate deactivates a VERIFICATION_GRANT holder',
    'Not authorized: ADMIN_SUSPEND has not been granted to you');
  -- the holder is untouched: still an active admin with the grant.
  SELECT role INTO v_text FROM public.users WHERE id = a2;
  IF v_text <> 'admin' THEN RAISE EXCEPTION '610 M3: failed demote must not change the role, got %', v_text; END IF;
  SELECT count(*) INTO n FROM public.admin_permission_grants
    WHERE admin_id = a2 AND permission = 'VERIFICATION_GRANT';
  IF n <> 1 THEN RAISE EXCEPTION '610 M3: the VERIFICATION_GRANT row must survive, got %', n; END IF;

  -- ============ A2. the owner-only rule survives 658 ============
  -- With the code granted the delegate clears the 658 guard and reaches 610's
  -- check, which is the refusal the original case A was written for.
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by) VALUES
    (a1,'ADMIN_ROLE_ASSIGN',NULL,o),(a1,'ADMIN_SUSPEND',NULL,o);
  PERFORM pg_temp.must_fail_msg(
    format('SELECT public._admin_exec_role(%L,%L,%L,%L)', a1, a2, 'customer', '610 test A2'),
    'granted delegate demotes a VERIFICATION_GRANT holder',
    'forbidden: owner only - demoting');
  PERFORM pg_temp.must_fail_msg(
    format('SELECT public._admin_exec_deactivate(%L,%L,%L)', a1, a2, '610 test A2'),
    'granted delegate deactivates a VERIFICATION_GRANT holder',
    'forbidden: owner only - deactivating');
  DELETE FROM public.admin_permission_grants
    WHERE admin_id = a1 AND permission IN ('ADMIN_ROLE_ASSIGN','ADMIN_SUSPEND');
  -- still untouched after the granted attempts too
  SELECT role INTO v_text FROM public.users WHERE id = a2;
  IF v_text <> 'admin' THEN RAISE EXCEPTION '610 A2: failed demote must not change the role, got %', v_text; END IF;
  SELECT count(*) INTO n FROM public.admin_permission_grants
    WHERE admin_id = a2 AND permission = 'VERIFICATION_GRANT';
  IF n <> 1 THEN RAISE EXCEPTION '610 A2: the VERIFICATION_GRANT row must survive, got %', n; END IF;
  SELECT count(*) INTO n FROM public.admin_permission_grants
    WHERE admin_id = a1 AND permission IN ('ADMIN_ROLE_ASSIGN','ADMIN_SUSPEND');
  IF n <> 0 THEN RAISE EXCEPTION '610 A2: the fixture grants must be cleaned up, got %', n; END IF;

  -- ===================== B. L2 not changed: 'self' scope stays exact =====================
  PERFORM pg_temp.as_user(a1);
  PERFORM pg_temp.must_fail(
    format('SELECT public.grant_admin_permission(%L,%L,%L)', a2, 'ORDER_VIEW', r1c),
    'self-scope delegate must not grant in a sub-region');

  -- ===================== C. L9: NULL-region revoke audits regions =====================
  PERFORM pg_temp.as_user(o);
  PERFORM public.grant_admin_permission(a2, 'MEMBER_VIEW', r1);
  PERFORM public.grant_admin_permission(a2, 'MEMBER_VIEW', r2);
  PERFORM public.revoke_admin_permission(a2, 'MEMBER_VIEW', NULL);
  SELECT count(*) INTO n FROM public.admin_permission_grants
    WHERE admin_id = a2 AND permission = 'MEMBER_VIEW';
  IF n <> 0 THEN RAISE EXCEPTION '610 L9: NULL-region revoke must clear all in-scope rows, got %', n; END IF;
  -- (the ORDER BY is a tie inside one transaction -- now() is constant --
  -- so pin the row by the grants it records, not by recency alone.)
  SELECT details INTO j FROM public.activity_logs
    WHERE action = 'ADMIN_PERMISSION_REVOKED' AND resource_id = a2::text
      AND details->'grants' @> jsonb_build_array(jsonb_build_object('permission','MEMBER_VIEW'))
    ORDER BY "timestamp" DESC LIMIT 1;
  IF j IS NULL THEN RAISE EXCEPTION '610 L9: the revoke must audit'; END IF;
  IF jsonb_array_length(j->'regions') <> 2 THEN
    RAISE EXCEPTION '610 L9: the audit must list both deleted regions, got %', j->'regions';
  END IF;
  IF NOT (j->'regions' ? r1::text) OR NOT (j->'regions' ? r2::text) THEN
    RAISE EXCEPTION '610 L9: the audit regions must be r1 and r2, got %', j->'regions';
  END IF;
  IF jsonb_array_length(j->'grants') <> 2 THEN
    RAISE EXCEPTION '610 L9: the audit must list both deleted grants, got %', j->'grants';
  END IF;

  -- ===================== M9 (owner demote): regions + grants in the audit =====================
  PERFORM public.grant_admin_permission(a5, 'ORDER_VIEW', r1);
  PERFORM public.grant_admin_permission(a5, 'MEMBER_VIEW', r2);
  PERFORM public._admin_exec_role(o, a5, 'customer', '610 test');
  SELECT role INTO v_text FROM public.users WHERE id = a5;
  IF v_text <> 'customer' THEN RAISE EXCEPTION '610 M9: owner demote must set customer, got %', v_text; END IF;
  SELECT details INTO j FROM public.activity_logs
    WHERE action = 'ADMIN_PERMISSIONS_CLEARED_ON_ROLE_CHANGE' AND resource_id = a5::text
    ORDER BY "timestamp" DESC LIMIT 1;
  IF j IS NULL THEN RAISE EXCEPTION '610 M9: the role-change cleanup must audit'; END IF;
  IF jsonb_array_length(j->'regions') <> 2 THEN
    RAISE EXCEPTION '610 M9: the audit must list both cleared regions, got %', j->'regions';
  END IF;
  IF NOT (j->'grants' @> jsonb_build_array(jsonb_build_object('permission','ORDER_VIEW','region_id',r1::text)))
     OR NOT (j->'grants' @> jsonb_build_array(jsonb_build_object('permission','MEMBER_VIEW','region_id',r2::text))) THEN
    RAISE EXCEPTION '610 M9: the audit grants must carry (permission, region) pairs, got %', j->'grants';
  END IF;

  -- ===================== D. L10: owner SELECT on user_active_role =====================
  INSERT INTO public.user_active_role(user_id, role) VALUES (a2, 'merchant')
    ON CONFLICT (user_id) DO UPDATE SET role = EXCLUDED.role;
  PERFORM pg_temp.as_user(o);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.user_active_role WHERE user_id = a2;
  IF n <> 1 THEN RAISE EXCEPTION '610 L10: the owner must see the active-role row, got %', n; END IF;
  PERFORM pg_temp.as_user(a1);
  SELECT count(*) INTO n FROM public.user_active_role WHERE user_id = a2;
  IF n <> 0 THEN RAISE EXCEPTION '610 L10: a non-owner non-self admin must see no row, got %', n; END IF;
  RESET ROLE;

  -- ===================== E. M2: payout region scope =====================
  -- 1007 leaves exactly one root region, so the region gate can no longer be
  -- reached by a caller who passes the country gate: 'descendants' on the only
  -- root covers every region, and a caller without it is refused one line earlier
  -- with FORBIDDEN. What M2 can assert now is the model as it actually is, with
  -- each refusal named by the fixture state that caused it:
  --   owner                       passes both gates
  --   country admin (ac)          passes the country gate; REGION_UNKNOWN still fails closed
  --   region admin with the grant (a9)  refused by the country gate, which is why he can hold
  --                               FINANCIAL_SETTLEMENT_APPROVE and still approve nothing
  PERFORM pg_temp.as_user(o);
  j := public.admin_review_payout(req1, true, NULL);
  IF j->>'ok' <> 'true' THEN RAISE EXCEPTION '610 M2: owner review must succeed, got %', j; END IF;
  SELECT count(*) INTO n FROM public.merchant_ledger
    WHERE merchant_id = merch1 AND entry_type = 'debit' AND amount = 10;
  IF n <> 1 THEN RAISE EXCEPTION '610 M2: the approve must debit the merchant ledger'; END IF;
  -- a country admin passes the country gate and reviews an in-scope payout
  PERFORM pg_temp.as_user(ac);
  j := public.admin_review_payout(req2, true, NULL);
  IF j->>'ok' <> 'true' THEN RAISE EXCEPTION '610 M2: a country admin must review an in-scope payout, got %', j; END IF;
  -- an unresolvable region still fails closed for a country admin
  j := public.admin_review_payout(req3, true, NULL);
  IF j->>'code' <> 'REGION_UNKNOWN' THEN RAISE EXCEPTION '610 M2: unresolvable-region review must be REGION_UNKNOWN, got %', j; END IF;
  -- a region-scoped admin holding the grant is refused by the country gate.
  -- The refusal code is a bare FORBIDDEN, so the fixture state is asserted with it:
  -- active admin, grant held, in scope for the merchant's region. Without these
  -- three the assertion would pass for the wrong reason and the permission would
  -- look like it does something.
  PERFORM pg_temp.as_user(a9);
  j := public.admin_review_payout(req1, true, NULL);
  IF j->>'code' <> 'FORBIDDEN' THEN RAISE EXCEPTION '610 M2: a region-scoped admin must be refused by the country gate, got %', j; END IF;
  IF NOT public._is_active_admin_uid(a9) THEN
    RAISE EXCEPTION '610 M2: a9 must be an active admin, or the refusal above is about something else';
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RAISE EXCEPTION '610 M2: a9 must hold FINANCIAL_SETTLEMENT_APPROVE, or the refusal above is about the grant and not the country gate';
  END IF;
  IF NOT public._region_in_scope(a9, r1) THEN
    RAISE EXCEPTION '610 M2: a9 must be in scope for r1, or the refusal above is region scope and not the country gate';
  END IF;
  -- the same refusal on the list, for the same reason
  j := public.admin_list_payout_requests('all', 50);
  IF j->>'code' <> 'FORBIDDEN' THEN RAISE EXCEPTION '610 M2: a region-scoped admin must be refused the payout list by the country gate, got %', j; END IF;
  -- mark-paid and reverse carry the same gate (req2 was approved by ac above).
  j := public.admin_mark_payout_paid(req2, NULL);
  IF j->>'code' <> 'FORBIDDEN' THEN RAISE EXCEPTION '610 M2: a region-scoped admin must be refused mark-paid by the country gate, got %', j; END IF;
  PERFORM pg_temp.as_user(o);
  j := public.admin_mark_payout_paid(req2, NULL);
  IF j->>'ok' <> 'true' THEN RAISE EXCEPTION '610 M2: owner mark-paid must succeed, got %', j; END IF;
  j := public.admin_reverse_payout(req2, '610 test');
  IF j->>'ok' <> 'true' THEN RAISE EXCEPTION '610 M2: owner reverse must succeed, got %', j; END IF;
  SELECT status INTO v_text FROM public.merchant_payout_requests WHERE id = req2;
  IF v_text <> 'reversed' THEN RAISE EXCEPTION '610 M2: reverse must set status reversed, got %', v_text; END IF;

  -- ===================== F. M4/M7: _wallet_credit carries user_id =====================
  PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
  PERFORM public._wallet_credit(c1, 25.50, '610 test', 'test610', '61061061-0610-4610-8610-610610610610'::uuid);
  SELECT user_id INTO v_text FROM public.wallet_transactions
    WHERE reference_type = 'test610' AND reference_id = '61061061-0610-4610-8610-610610610610'::uuid;
  IF v_text IS NULL OR v_text::uuid <> c1 THEN
    RAISE EXCEPTION '610 M4: _wallet_credit must write user_id, got %', v_text;
  END IF;
  SELECT balance INTO v_num FROM public.wallets WHERE user_id = c1;
  IF v_num <> 25.50 THEN RAISE EXCEPTION '610 M4: the credit must land on the wallet, got %', v_num; END IF;

  -- ===================== G. resolve_topup_receivers masks for admins =====================
  PERFORM pg_temp.as_user(c1);
  j := public.resolve_topup_receivers();
  IF (j->'receivers'->0->>'account_number') <> '012345678901' THEN
    RAISE EXCEPTION '610 receivers: a customer must still see the full number, got %', j;
  END IF;
  PERFORM pg_temp.as_user(a1);
  j := public.resolve_topup_receivers();
  IF (j->'receivers'->0->>'account_number') <> '****8901' THEN
    RAISE EXCEPTION '610 receivers: an admin must see a masked number, got %', j;
  END IF;
  IF (j->'receivers'->0->>'wallet_number') <> '****5678' THEN
    RAISE EXCEPTION '610 receivers: an admin must see a masked wallet number, got %', j;
  END IF;
  PERFORM pg_temp.as_user(o);
  j := public.resolve_topup_receivers();
  IF (j->'receivers'->0->>'account_number') <> '****8901' THEN
    RAISE EXCEPTION '610 receivers: the owner must see a masked number here (full numbers live in get_active_receiving_accounts), got %', j;
  END IF;

  -- ===================== H. L5: get_all_admins server search =====================
  -- L5b: the fixtures were inserted in one transaction, so they share
  -- created_at; the id tiebreaker is what makes the row order total.
  -- (a5 is NOT in the expected set: the M9 demote above deleted its
  -- admin_management row, so get_all_admins no longer returns it.)
  SELECT string_agg(email, ',' ORDER BY created_at, id) INTO v_text
    FROM public.users WHERE id IN (o, a1, a2, a9);
  PERFORM pg_temp.as_user(o);
  SET LOCAL ROLE authenticated;
  j := public.get_all_admins('a2-610');
  IF jsonb_array_length(j) <> 1 THEN RAISE EXCEPTION '610 L5: search a2-610 must return exactly one row, got %', j; END IF;
  IF (j->0->>'email') <> 'a2-610@example.invalid' THEN RAISE EXCEPTION '610 L5: the search row must be a2, got %', j; END IF;
  j := public.get_all_admins('%');
  IF jsonb_array_length(j) <> 0 THEN RAISE EXCEPTION '610 L5: a literal %% must match nothing (escape), got %', j; END IF;
  j := public.get_all_admins(NULL, 1);
  IF jsonb_array_length(j) <> 1 THEN RAISE EXCEPTION '610 L5: p_limit 1 must return one row, got %', j; END IF;
  -- the returned row order must equal the (created_at, id) order above.
  j := public.get_all_admins(NULL, 200);
  IF (SELECT string_agg(x->>'email', ',' ORDER BY ord)
        FROM jsonb_array_elements(j) WITH ORDINALITY AS t(x, ord)
       WHERE (x->>'email') IN ('owner610@example.invalid','a1-610@example.invalid','a2-610@example.invalid','a9-610@example.invalid'))
     IS DISTINCT FROM v_text THEN
    RAISE EXCEPTION '610 L5: get_all_admins order must follow (created_at, id), got %', j;
  END IF;
  -- live field set is preserved (AdminAccount.fromRpc relies on these)
  j := public.get_all_admins('a2-610');
  IF NOT ((j->0) ?& ARRAY['id','email','full_name','role','is_active','region_id',
                          'region_name','scope','supervisor_id','supervisor_email',
                          'created_at','regions','permissions']) THEN
    RAISE EXCEPTION '610 L5: get_all_admins dropped a live field, got %', j->0;
  END IF;
  RESET ROLE;
  -- gate stays _is_country_admin_uid: an unknown caller gets an empty list
  PERFORM pg_temp.as_user(gen_random_uuid());
  SET LOCAL ROLE authenticated;
  IF public.get_all_admins() <> '[]'::jsonb THEN
    RAISE EXCEPTION '610 L5: unknown caller must get an empty list';
  END IF;
  RESET ROLE;

  -- ===================== I. F28: wallet holder lookup =====================
  PERFORM pg_temp.as_user(o);
  j := public.admin_lookup_wallet_holder(c2);
  IF j->>'ok' <> 'true' THEN RAISE EXCEPTION '610 F28: owner lookup must succeed, got %', j; END IF;
  IF (j->>'email') <> 'c2-610@example.invalid' THEN RAISE EXCEPTION '610 F28: lookup must return the holder email, got %', j; END IF;
  IF (j->>'balance')::numeric <> 0 THEN RAISE EXCEPTION '610 F28: c2 has no wallet, balance must be 0, got %', j; END IF;
  j := public.admin_lookup_wallet_holder(gen_random_uuid());
  IF j->>'code' <> 'ACCOUNT_NOT_FOUND' THEN RAISE EXCEPTION '610 F28: unknown account must be ACCOUNT_NOT_FOUND, got %', j; END IF;
  PERFORM pg_temp.as_user(a1);
  j := public.admin_lookup_wallet_holder(c2);
  IF j->>'code' <> 'FORBIDDEN_OWNER_ONLY' THEN RAISE EXCEPTION '610 F28: a non-owner lookup must be FORBIDDEN_OWNER_ONLY, got %', j; END IF;

  -- ===================== J. F39: admin users list =====================
  -- member scope: a regional admin (a1, r1 'self') sees only users in
  -- scope, and the total matches the rows; the owner sees everyone.
  PERFORM pg_temp.as_user(a1);
  SET LOCAL ROLE authenticated;
  j := public.admin_list_users('m2-610', NULL, 50, 0);
  IF (j->>'total')::int <> 0 OR jsonb_array_length(j->'users') <> 0 THEN
    RAISE EXCEPTION '610 F39: a regional admin must not list an out-of-scope user (m2, r2), got %', j;
  END IF;
  j := public.admin_list_users('m1-610', NULL, 50, 0);
  IF (j->>'total')::int <> 1 OR jsonb_array_length(j->'users') <> 1 THEN
    RAISE EXCEPTION '610 F39: a regional admin must list an in-scope user (m1, r1), got %', j;
  END IF;
  RESET ROLE;
  PERFORM pg_temp.as_user(o);
  SET LOCAL ROLE authenticated;
  j := public.admin_list_users('m2-610', NULL, 50, 0);
  IF (j->>'total')::int <> 1 THEN RAISE EXCEPTION '610 F39: the owner must list m2, got %', j; END IF;
  RESET ROLE;
  PERFORM pg_temp.as_user(o);
  SET LOCAL ROLE authenticated;
  j := public.admin_list_users('610', NULL, 50, 0);
  IF j->>'ok' <> 'true' THEN RAISE EXCEPTION '610 F39: admin list must succeed, got %', j; END IF;
  IF (j->>'total')::int < 10 THEN RAISE EXCEPTION '610 F39: search 610 must find the fixtures, got %', j; END IF;
  SELECT count(*) INTO n FROM jsonb_array_elements(j->'users') x
    WHERE (x->>'email') NOT LIKE '%610%';
  IF n <> 0 THEN RAISE EXCEPTION '610 F39: every search row must match the term'; END IF;
  j := public.admin_list_users(NULL, 'admin', 50, 0);
  SELECT count(*) INTO n FROM jsonb_array_elements(j->'users') x
    WHERE (x->>'role') <> 'admin' AND (x->>'user_type') <> 'admin';
  IF n <> 0 THEN RAISE EXCEPTION '610 F39: the role filter must return admins only'; END IF;
  -- the page's Admin chip means the whole admin tier, not just role='admin'.
  j := public.admin_list_users(NULL, 'admin_tier', 50, 0);
  SELECT count(*) INTO n FROM jsonb_array_elements(j->'users') x
    WHERE (x->>'role') NOT IN ('admin','owner','super_admin','country_admin','governorate_admin','center_admin','village_admin')
      AND (x->>'user_type') NOT IN ('admin','owner','super_admin','country_admin','governorate_admin','center_admin','village_admin');
  IF n <> 0 THEN RAISE EXCEPTION '610 F39: the admin_tier filter must return tier rows only'; END IF;
  IF (j->>'total')::int < 4 THEN RAISE EXCEPTION '610 F39: the admin_tier filter must find the fixture tier (o, a1, a2, a9), got %', j; END IF;
  -- (a5 was demoted to customer by the M9 section above, so 3 fixture
  -- admins remain: a1, a2, a9.)
  IF (j->>'total')::int < 3 THEN RAISE EXCEPTION '610 F39: the admin filter must find the fixture admins, got %', j; END IF;
  -- pagination is asserted by counts, not by row order: created_at ties
  -- inside one transaction make the order of equal rows unstable.
  j := public.admin_list_users('610', NULL, 2, 0);
  IF jsonb_array_length(j->'users') <> 2 THEN RAISE EXCEPTION '610 F39: page size 2 must return 2 rows, got %', j; END IF;
  n := (j->>'total')::int;
  j := public.admin_list_users('610', NULL, 2, n);
  IF jsonb_array_length(j->'users') <> 0 THEN RAISE EXCEPTION '610 F39: offset = total must return no rows, got %', j; END IF;
  j := public.admin_list_users('610', NULL, 2, n - 2);
  IF jsonb_array_length(j->'users') <> 2 THEN RAISE EXCEPTION '610 F39: the last page must return 2 rows, got %', j; END IF;
  j := public.admin_list_users(NULL, 'nope', 50, 0);
  IF j->>'code' <> 'INVALID_ROLE' THEN RAISE EXCEPTION '610 F39: unknown role must be INVALID_ROLE, got %', j; END IF;
  PERFORM pg_temp.as_user(c1);
  j := public.admin_list_users(NULL, NULL, 50, 0);
  IF j->>'code' <> 'FORBIDDEN' THEN RAISE EXCEPTION '610 F39: a customer list must be FORBIDDEN, got %', j; END IF;
  RESET ROLE;

  -- ===================== K. M4 seed + M8 audit + L6 key + posture =====================
  -- the 610 seed backfilled the flag on the 'default' row (554's seed had
  -- no COALESCE / singleton guard); the value stays false until enabled.
  SELECT feature_flags->>'multi_role_enabled' INTO v_text
    FROM public.platform_settings WHERE id = 'default';
  IF v_text <> 'false' THEN
    RAISE EXCEPTION '610 M4: multi_role_enabled must be seeded false on default, got %', v_text;
  END IF;
  -- the flag read is singleton-guarded in the patched function body.
  IF position('WHERE id = ''default''' in
      pg_get_functiondef('public.owner_grant_user_role(uuid,text,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '610 M4: the flag read must be singleton-guarded';
  END IF;
  -- L6: enable multi-role inside this transaction, grant, and check the
  -- notification key is the grant's own granted_at (not a random uuid).
  PERFORM pg_temp.as_user(o);
  UPDATE public.platform_settings
     SET feature_flags = COALESCE(feature_flags, '{}'::jsonb) || '{"multi_role_enabled": true}'::jsonb
   WHERE id = 'default';
  PERFORM public.owner_grant_user_role(c2, 'merchant', '610 test');
  SELECT granted_at INTO v_ts FROM public.user_roles WHERE user_id = c2 AND role = 'merchant';
  IF v_ts IS NULL THEN RAISE EXCEPTION '610 L6: the grant row must exist'; END IF;
  SELECT count(*) INTO n FROM public.notifications
    WHERE user_id = c2
      AND idempotency_key = 'user-role-granted-' || c2::text || '-merchant-' || to_char(v_ts, 'YYYYMMDDHH24MISSUS');
  IF n <> 1 THEN RAISE EXCEPTION '610 L6: exactly one notification must carry the deterministic key, got %', n; END IF;
  PERFORM public.owner_grant_user_role(c2, 'merchant', '610 test');
  SELECT count(*) INTO n FROM public.notifications
    WHERE user_id = c2
      AND idempotency_key LIKE 'user-role-granted-' || c2::text || '-merchant-%';
  IF n <> 1 THEN RAISE EXCEPTION '610 L6: a repeat grant must not notify twice, got %', n; END IF;
  -- L6 (audit): a repeat grant must not write a second USER_ROLE_GRANTED
  -- row either. The notification check above cannot catch this: the
  -- notification is saved by its deterministic key + ON CONFLICT, while
  -- the audit has no such guard -- it relied on FOUND, which a SELECT
  -- INTO between the INSERT and the test would clobber to always true.
  SELECT count(*) INTO n FROM public.activity_logs
    WHERE action = 'USER_ROLE_GRANTED' AND resource_id = c2::text;
  IF n <> 1 THEN RAISE EXCEPTION '610 L6: a repeat grant must not audit twice, got %', n; END IF;
  -- M8: the app switch is audited (c2 now holds merchant, so the switch is valid).
  PERFORM pg_temp.as_user(c2);
  PERFORM public.set_active_app_role('merchant');
  SELECT details INTO j FROM public.activity_logs
    WHERE action = 'USER_ACTIVE_ROLE_SET' AND resource_id = c2::text
    ORDER BY "timestamp" DESC LIMIT 1;
  IF j IS NULL THEN RAISE EXCEPTION '610 M8: the app switch must audit'; END IF;
  IF (j->>'role') <> 'merchant' THEN RAISE EXCEPTION '610 M8: the audit must record the new role, got %', j; END IF;
  -- execute posture of the new/changed functions.
  IF has_function_privilege('anon','public.admin_lookup_wallet_holder(uuid)','EXECUTE') THEN
    RAISE EXCEPTION '610 K: admin_lookup_wallet_holder must stay closed to anon';
  END IF;
  IF has_function_privilege('anon','public.admin_list_users(text,text,integer,integer)','EXECUTE') THEN
    RAISE EXCEPTION '610 K: admin_list_users must stay closed to anon';
  END IF;
  IF has_function_privilege('anon','public.get_all_admins(text,integer)','EXECUTE') THEN
    RAISE EXCEPTION '610 K: get_all_admins(text,integer) must stay closed to anon';
  END IF;
  IF NOT has_function_privilege('authenticated','public.admin_lookup_wallet_holder(uuid)','EXECUTE') THEN
    RAISE EXCEPTION '610 K: admin_lookup_wallet_holder must be callable by authenticated';
  END IF;
  IF NOT has_function_privilege('authenticated','public.admin_list_users(text,text,integer,integer)','EXECUTE') THEN
    RAISE EXCEPTION '610 K: admin_list_users must be callable by authenticated';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public'
                  AND tablename = 'user_active_role'
                  AND policyname = 'user_active_role_select_owner') THEN
    RAISE EXCEPTION '610 K: the L10 owner policy must exist';
  END IF;
END
$$;

ROLLBACK;
