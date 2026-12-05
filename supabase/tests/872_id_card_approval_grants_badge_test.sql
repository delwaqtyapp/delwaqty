-- Run after migration 872. Fixtures rolled back.
-- Verifies that an approved ID card actually verifies the account:
--   A1. a customer with no verified ID row cannot be badged (the 611 rule holds).
--   A2. a customer whose ID row is rejected cannot be badged.
--   A3. a merchant whose operating review is still pending cannot be badged.
--   A4. an active admin without VERIFICATION_GRANT cannot badge anyone.
--   A5. the owner can badge a customer with a verified ID row, the audit row is
--       written, and a direct grant still sends the generic badge notification.
--   A6. the owner can still revoke.
--   A7. decide_id_verification('approve') on a customer sets the row to verified
--       AND sets users.verified_badge, leaves users.verification_status alone, and
--       sends exactly ONE notification: its own "حسابك اتوثق", not the generic
--       badge one as well.
--   A8. the same decision on a merchant verifies the row and grants no badge, and
--       leaves verification_status pending.
-- Scope note: rows are inserted directly (submit needs a real storage object);
-- the decision path is exercised through the RPC exactly as the owner runs it.
BEGIN;

CREATE FUNCTION pg_temp.as_uid(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', u, 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

CREATE FUNCTION pg_temp.as_super() RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  EXECUTE 'RESET ROLE';
END $f$;

CREATE FUNCTION pg_temp.must_fail(stmt text, label text, st text DEFAULT 'P0001',
                                  msg_part text DEFAULT '') RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  BEGIN
    EXECUTE stmt;
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE <> st THEN
      RAISE EXCEPTION 'wrong error for %: got % (%), expected %', label, SQLSTATE, SQLERRM, st;
    END IF;
    IF msg_part <> '' AND position(msg_part in SQLERRM) = 0 THEN
      RAISE EXCEPTION 'wrong message for %: got %, expected to contain %', label, SQLERRM, msg_part;
    END IF;
    RETURN;
  END;
  RAISE EXCEPTION 'expected failure but succeeded: %', label;
END $f$;

DO $$
DECLARE
  o   uuid := gen_random_uuid();  -- owner
  a1  uuid := gen_random_uuid();  -- active admin, no VERIFICATION_GRANT
  c1  uuid := gen_random_uuid();  -- customer with a verified ID row
  c2  uuid := gen_random_uuid();  -- customer with no ID row
  c3  uuid := gen_random_uuid();  -- customer with a pending ID row (approved here)
  c4  uuid := gen_random_uuid();  -- customer with a rejected ID row
  m1  uuid := gen_random_uuid();  -- merchant, operating review pending, verified ID row
  m2  uuid := gen_random_uuid();  -- merchant, operating review pending, pending ID row
  v_c3 uuid;
  v_m2 uuid;
  n int;
  v_diag text;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT x, x::text || '@example.invalid'
      FROM unnest(ARRAY[o,a1,c1,c2,c3,c4,m1,m2]) x;
  -- handle_new_user creates the users row; roles and status are set explicitly.
  UPDATE public.users SET role='owner' WHERE id=o;
  UPDATE public.users SET role='admin' WHERE id=a1;
  UPDATE public.users SET role='merchant', user_type='merchant', verification_status='pending'
   WHERE id IN (m1,m2);
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by)
    VALUES (a1,o,true,o);

  INSERT INTO public.customer_id_verifications(user_id,id_card_path,status,rejection_reason)
    VALUES (c1, c1::text||'/verification/id.jpg', 'verified', NULL),
           (c4, c4::text||'/verification/id.jpg', 'rejected', 'الصورة مش واضحة'),
           (m1, m1::text||'/verification/id.jpg', 'verified', NULL);
  INSERT INTO public.customer_id_verifications(user_id,id_card_path,status)
    VALUES (c3, c3::text||'/verification/id.jpg', 'pending') RETURNING id INTO v_c3;
  INSERT INTO public.customer_id_verifications(user_id,id_card_path,status)
    VALUES (m2, m2::text||'/verification/id.jpg', 'pending') RETURNING id INTO v_m2;

  IF public._is_owner_uid(o) IS NOT TRUE OR public._is_active_admin_uid(o) IS NOT TRUE THEN
    RAISE EXCEPTION '872 fixture: o must be the owner';
  END IF;
  IF public._is_active_admin_uid(a1) IS NOT TRUE THEN
    RAISE EXCEPTION '872 fixture: a1 must be an active admin';
  END IF;

  -- ============ A1/A2/A3. the 611 eligibility rule still holds ============
  PERFORM pg_temp.as_uid(o);
  PERFORM pg_temp.must_fail('SELECT public.set_verified_badge('||quote_literal(c2::text)||', true)',
    '872 A1: a customer with no verified ID row', 'P0001', 'REVIEW_INCOMPLETE');
  PERFORM pg_temp.must_fail('SELECT public.set_verified_badge('||quote_literal(c4::text)||', true)',
    '872 A2: a customer whose ID row is rejected', 'P0001', 'REVIEW_INCOMPLETE');
  PERFORM pg_temp.must_fail('SELECT public.set_verified_badge('||quote_literal(m1::text)||', true)',
    '872 A3: a merchant whose operating review is pending', 'P0001', 'REVIEW_INCOMPLETE');
  PERFORM pg_temp.as_super();

  -- ============ A4. the grant gate is unchanged ============
  PERFORM pg_temp.as_uid(a1);
  PERFORM pg_temp.must_fail('SELECT public.set_verified_badge('||quote_literal(c1::text)||', true)',
    '872 A4: an admin without VERIFICATION_GRANT', '42501', 'Not authorized');
  PERFORM pg_temp.as_super();

  -- TEMPORARY PROBE, removed before the next report: the badge notice in A5
  -- never lands and nothing raises, so log the chain instead of guessing. The
  -- whole file rolls back, so the real bodies come back untouched.
  CREATE TEMP TABLE IF NOT EXISTS probe(id serial, msg text);
  INSERT INTO probe(msg)
    SELECT 'trigger rows=' || count(*) || ' enabled=' || coalesce(string_agg(tgenabled::text, ','), '-')
      FROM pg_trigger WHERE tgname = 'users_notify_account_changes';
  DECLARE
    v_def text;
  BEGIN
    v_def := pg_get_functiondef('public.notify_user_account_changes()'::regprocedure);
    v_def := overlay(v_def placing 'BEGIN INSERT INTO probe(msg) VALUES (''t-entry badge ''||coalesce(OLD.verified_badge::text,''null'')||''->''||coalesce(NEW.verified_badge::text,''null'')||'' status=''||coalesce(NEW.account_status,''null'')||'' anon=''||coalesce(NEW.anonymized_at::text,''null'')||'' suppress=''||coalesce(current_setting(''app.suppress_badge_notification'',true),''NULL'')||'' as=''||current_user);' from position('BEGIN' in v_def) for 5);
    v_def := replace(v_def, 'IF NEW.verified_badge IS DISTINCT FROM OLD.verified_badge',
      'INSERT INTO probe(msg) VALUES (''t-pre-badge''); IF NEW.verified_badge IS DISTINCT FROM OLD.verified_badge');
    v_def := replace(v_def, 'IF COALESCE(NEW.verified_badge, false) THEN',
      'INSERT INTO probe(msg) VALUES (''t-badge-branch''); IF COALESCE(NEW.verified_badge, false) THEN');
    v_def := replace(v_def, 'EXCEPTION WHEN OTHERS THEN',
      'EXCEPTION WHEN OTHERS THEN INSERT INTO probe(msg) VALUES (''t-exception: ''||SQLERRM);');
    EXECUTE v_def;
    v_def := pg_get_functiondef('public._notify_user(uuid,text,text,text,text,text,text,uuid,text,text,text,text)'::regprocedure);
    v_def := overlay(v_def placing 'BEGIN INSERT INTO probe(msg) VALUES (''n-entry key=''||coalesce(p_key,''NULL'')||'' as=''||current_user);' from position('BEGIN' in v_def) for 5);
    v_def := replace(v_def, 'IF p_user IS NULL OR p_key IS NULL THEN RETURN; END IF;',
      'IF p_user IS NULL OR p_key IS NULL THEN INSERT INTO probe(msg) VALUES (''n-early null''); RETURN; END IF;');
    v_def := replace(v_def, 'IF NOT FOUND THEN RETURN; END IF;',
      'IF NOT FOUND THEN INSERT INTO probe(msg) VALUES (''n-early user row not found''); RETURN; END IF;');
    v_def := replace(v_def, 'EXCEPTION WHEN OTHERS THEN',
      'EXCEPTION WHEN OTHERS THEN INSERT INTO probe(msg) VALUES (''n-exception: ''||SQLERRM);');
    EXECUTE v_def;
  END;

  -- ============ A5. the owner badges a customer with a verified ID row ============
  SELECT count(*) INTO n FROM public.notifications WHERE user_id=c1;
  DELETE FROM probe;
  PERFORM pg_temp.as_uid(o);
  PERFORM public.set_verified_badge(c1, true, 'بطاقته اتقبلت');
  PERFORM pg_temp.as_super();
  IF (SELECT verified_badge FROM public.users WHERE id=c1) IS NOT TRUE THEN
    RAISE EXCEPTION '872 A5: the badge must be set on the customer';
  END IF;
  IF (SELECT verified_badge_by FROM public.users WHERE id=c1) <> o
     OR (SELECT verified_badge_at FROM public.users WHERE id=c1) IS NULL THEN
    RAISE EXCEPTION '872 A5: the grant must record who and when';
  END IF;
  SELECT count(*) INTO n FROM public.audit_log
   WHERE action='VERIFIED_BADGE_GRANTED' AND resource='users' AND resource_id=c1::text;
  IF n <> 1 THEN
    RAISE EXCEPTION '872 A5: exactly one grant audit row expected, got %', n;
  END IF;
  -- a direct grant still notifies: the suppression is scoped to the decision
  IF (SELECT count(*) FROM public.notifications WHERE user_id=c1) <> n + 1 THEN
    SELECT string_agg(msg, ' || ' ORDER BY id) INTO v_diag FROM probe;
    RAISE EXCEPTION '872 A5 PROBE: grant wrote %, probe: %',
      (SELECT count(*) FROM public.notifications WHERE user_id=c1) - n, v_diag;
  END IF;

  -- ============ A6. revoke still works for a customer ============
  PERFORM pg_temp.as_uid(o);
  PERFORM public.set_verified_badge(c1, false, 'اختبار السحب');
  PERFORM pg_temp.as_super();
  IF (SELECT verified_badge FROM public.users WHERE id=c1) IS NOT FALSE THEN
    RAISE EXCEPTION '872 A6: the owner must still be able to revoke';
  END IF;

  -- ============ A7. the decision is what verifies the account ============
  PERFORM pg_temp.as_uid(o);
  PERFORM public.decide_id_verification(v_c3, 'approve');
  PERFORM pg_temp.as_super();
  IF (SELECT status FROM public.customer_id_verifications WHERE id=v_c3) <> 'verified' THEN
    RAISE EXCEPTION '872 A7: the row must be verified';
  END IF;
  IF (SELECT verified_badge FROM public.users WHERE id=c3) IS NOT TRUE THEN
    RAISE EXCEPTION '872 A7: the approval must set users.verified_badge';
  END IF;
  IF (SELECT verified_badge_by FROM public.users WHERE id=c3) <> o THEN
    RAISE EXCEPTION '872 A7: the badge must record the owner who approved';
  END IF;
  IF (SELECT verification_status FROM public.users WHERE id=c3) <> 'approved' THEN
    RAISE EXCEPTION '872 A7: users.verification_status must not move';
  END IF;
  SELECT count(*) INTO n FROM public.notifications WHERE user_id=c3;
  IF n <> 1 THEN
    RAISE EXCEPTION '872 A7: one approval must send exactly one notification, got %', n;
  END IF;
  IF (SELECT title FROM public.notifications WHERE user_id=c3) <> 'حسابك اتوثق' THEN
    RAISE EXCEPTION '872 A7: the notification must be the decision''s own, got %',
      (SELECT title FROM public.notifications WHERE user_id=c3);
  END IF;
  -- the one notification must be the decision's (it carries verification_id);
  -- with a total of 1, the generic badge message is provably suppressed.
  SELECT count(*) INTO n FROM public.notifications
   WHERE user_id=c3 AND data ->> 'verification_id' = v_c3::text;
  IF n <> 1 THEN
    RAISE EXCEPTION '872 A7: the decision notification must carry the verification id, got %', n;
  END IF;
  SELECT count(*) INTO n FROM public.audit_log
   WHERE action='VERIFIED_BADGE_GRANTED' AND resource='users' AND resource_id=c3::text;
  IF n <> 1 THEN
    RAISE EXCEPTION '872 A7: the decision must write one grant audit row, got %', n;
  END IF;
  SELECT count(*) INTO n FROM public.audit_log
   WHERE action='ID_VERIFICATION_VERIFIED' AND resource='customer_id_verifications'
     AND resource_id=v_c3::text;
  IF n <> 1 THEN
    RAISE EXCEPTION '872 A7: the decision audit row must still be written, got %', n;
  END IF;

  -- ============ A8. a merchant's ID decision grants no badge ============
  PERFORM pg_temp.as_uid(o);
  PERFORM public.decide_id_verification(v_m2, 'approve');
  PERFORM pg_temp.as_super();
  IF (SELECT status FROM public.customer_id_verifications WHERE id=v_m2) <> 'verified' THEN
    RAISE EXCEPTION '872 A8: the row must be verified';
  END IF;
  IF (SELECT verified_badge FROM public.users WHERE id=m2) IS NOT FALSE THEN
    RAISE EXCEPTION '872 A8: a merchant must not be badged by an ID card';
  END IF;
  IF (SELECT verification_status FROM public.users WHERE id=m2) <> 'pending' THEN
    RAISE EXCEPTION '872 A8: a merchant''s operating review must not move, got %',
      (SELECT verification_status FROM public.users WHERE id=m2);
  END IF;

  RAISE NOTICE '872 id card approval grants badge: all assertions passed';
END $$;

ROLLBACK;
