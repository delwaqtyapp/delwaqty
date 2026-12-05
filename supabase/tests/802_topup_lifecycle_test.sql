-- pgTAP for migration 802: a bank reference is single-use for good, an expired
-- request cannot be credited without the owner's stamped override, and
-- 'under_review' has a way in and a way out. Everything rolls back.
BEGIN;
SELECT plan(14);

SELECT lives_ok($setup$
DO $do$
DECLARE
  ow uuid := gen_random_uuid();
  ca uuid := gen_random_uuid();
  cb uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id, email)
    SELECT z, z::text || '@example.invalid' FROM unnest(ARRAY[ow, ca, cb]) z;
  INSERT INTO public.users(id, email, full_name, phone, role)
    SELECT z, z::text || '@example.invalid',
           CASE WHEN z = ca THEN '802 Customer A'
                WHEN z = cb THEN '802 Customer B'
                ELSE '802 Owner' END,
           '+20100000802' || left(z::text, 1),
           CASE WHEN z = ow THEN 'owner' ELSE 'customer' END
      FROM unnest(ARRAY[ow, ca, cb]) z
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = ow;

  -- one active receiving account so create_topup_request resolves a receiver
  INSERT INTO public.platform_receiving_accounts(method_type, display_name, is_active)
    VALUES ('instapay', '802 test receiver', true);

  CREATE TEMP TABLE _802_fx (k text PRIMARY KEY, v uuid);
  INSERT INTO _802_fx VALUES ('ow', ow), ('ca', ca), ('cb', cb);
END $do$;
$setup$, '802 SETUP');

-- ─── A. the reference is burned on approval ──────────────────────────────
SELECT lives_ok($t1$
DO $do$
DECLARE
  ow uuid := (SELECT v FROM _802_fx WHERE k = 'ow');
  ca uuid := (SELECT v FROM _802_fx WHERE k = 'ca');
  v jsonb; r1 uuid; v_bal numeric; v_st text;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', ca::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.create_topup_request(p_amount => 100, p_payment_method => 'instapay',
                                   p_transfer_reference => 'TRX-802-1');
  PERFORM set_config('role', 'none', true);
  IF NOT COALESCE((v ->> 'ok')::boolean, false) THEN
    RAISE EXCEPTION '802: the customer could not submit a top-up: %', v;
  END IF;
  r1 := (v ->> 'id')::uuid;

  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.approve_topup_request(r1);
  PERFORM set_config('role', 'none', true);
  IF NOT COALESCE((v ->> 'ok')::boolean, false) THEN
    RAISE EXCEPTION '802: the owner could not approve the first request: %', v;
  END IF;
  v_bal := (v ->> 'wallet_balance')::numeric;
  IF v_bal <> 100 THEN
    RAISE EXCEPTION '802: the wallet shows % after a 100 top-up', v_bal;
  END IF;

  SELECT state INTO v_st FROM public.topup_transfer_references
   WHERE payment_method = 'instapay' AND reference_norm = public._topup_ref_norm('TRX-802-1');
  IF v_st IS DISTINCT FROM 'approved' THEN
    RAISE EXCEPTION '802: the reference is % after approval, expected approved', v_st;
  END IF;

  -- the same transfer, submitted again
  PERFORM set_config('request.jwt.claim.sub', ca::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.create_topup_request(p_amount => 100, p_payment_method => 'instapay',
                                   p_transfer_reference => 'TRX-802-1');
  PERFORM set_config('role', 'none', true);
  IF COALESCE((v ->> 'ok')::boolean, false) THEN
    RAISE EXCEPTION '802: a burned reference was accepted again: %', v;
  END IF;
  IF v ->> 'code' NOT IN ('REFERENCE_ALREADY_USED', 'DUPLICATE_TRANSFER_REFERENCE') THEN
    RAISE EXCEPTION '802: the resubmission was refused with %', v ->> 'code';
  END IF;
  IF (SELECT balance FROM public.wallets WHERE user_id = ca) <> 100 THEN
    RAISE EXCEPTION '802: the resubmission moved money';
  END IF;
END $do$;
$t1$, '802 an approved transfer reference is burned and cannot fund a second top-up');

SELECT lives_ok($t2$
DO $do$
DECLARE
  ow uuid := (SELECT v FROM _802_fx WHERE k = 'ow');
  ca uuid := (SELECT v FROM _802_fx WHERE k = 'ca');
  v jsonb; r2 uuid; v_bal numeric;
BEGIN
  -- a pending row that predates 802: no reference record exists for it
  INSERT INTO public.topup_requests(account_id, amount, currency, payment_method,
                                    transfer_reference, status)
    VALUES (ca, 100, 'EGP', 'instapay', 'TRX-802-1', 'pending')
    RETURNING id INTO r2;

  SELECT balance INTO v_bal FROM public.wallets WHERE user_id = ca;

  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.approve_topup_request(r2);
  PERFORM set_config('role', 'none', true);

  IF COALESCE((v ->> 'ok')::boolean, false) THEN
    RAISE EXCEPTION '802: a second request carrying a burned reference was credited: %', v;
  END IF;
  IF v ->> 'code' NOT IN ('REFERENCE_ALREADY_USED', 'DUPLICATE_TRANSFER_REFERENCE') THEN
    RAISE EXCEPTION '802: the second approval was refused with %', v ->> 'code';
  END IF;
  IF (SELECT balance FROM public.wallets WHERE user_id = ca) IS DISTINCT FROM v_bal THEN
    RAISE EXCEPTION '802: the refused approval still moved the balance';
  END IF;
  IF (SELECT status FROM public.topup_requests WHERE id = r2) <> 'pending' THEN
    RAISE EXCEPTION '802: the refused request changed status';
  END IF;
END $do$;
$t2$, '802 a second approval of the same reference is refused even for a pre-existing request row');

-- ─── B. the attempt history outlives the request row ─────────────────────
SELECT lives_ok($t3$
DO $do$
DECLARE
  ow uuid := (SELECT v FROM _802_fx WHERE k = 'ow');
  ca uuid := (SELECT v FROM _802_fx WHERE k = 'ca');
  v jsonb; r uuid; v_n int; v_st text;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', ca::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.create_topup_request(p_amount => 50, p_payment_method => 'instapay',
                                   p_transfer_reference => 'TRX-802-DEL');
  PERFORM set_config('role', 'none', true);
  r := (v ->> 'id')::uuid;

  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.reject_topup_request(r, 'the amount does not match the deposit');
  PERFORM set_config('role', 'none', true);
  IF NOT COALESCE((v ->> 'ok')::boolean, false) THEN
    RAISE EXCEPTION '802: the owner could not reject: %', v;
  END IF;

  SELECT state INTO v_st FROM public.topup_transfer_references
   WHERE payment_method = 'instapay' AND reference_norm = public._topup_ref_norm('TRX-802-DEL');
  IF v_st IS DISTINCT FROM 'rejected' THEN
    RAISE EXCEPTION '802: the reference is % after a rejection, expected rejected', v_st;
  END IF;

  -- the request row goes away; the history must not
  DELETE FROM public.topup_requests WHERE id = r;

  SELECT count(*) INTO v_n FROM public.topup_reference_events
   WHERE request_id = r AND to_state = 'rejected';
  IF v_n <> 1 THEN
    RAISE EXCEPTION '802: % rejection events survived the request being deleted, expected 1', v_n;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.topup_transfer_references
                  WHERE payment_method = 'instapay'
                    AND reference_norm = public._topup_ref_norm('TRX-802-DEL')) THEN
    RAISE EXCEPTION '802: the reference record died with the request';
  END IF;
END $do$;
$t3$, '802 the reference attempt history survives the request row being deleted');

SELECT lives_ok($t4$
DO $do$
DECLARE
  ca uuid := (SELECT v FROM _802_fx WHERE k = 'ca');
  v jsonb; r uuid; v_n int; v_st text;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', ca::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.create_topup_request(p_amount => 60, p_payment_method => 'instapay',
                                   p_transfer_reference => 'TRX-802-CAN');
  r := (v ->> 'id')::uuid;
  v := public.cancel_my_topup_request(r, 'sent it twice');
  PERFORM set_config('role', 'none', true);
  IF NOT COALESCE((v ->> 'ok')::boolean, false) THEN
    RAISE EXCEPTION '802: the customer could not cancel: %', v;
  END IF;

  SELECT state INTO v_st FROM public.topup_transfer_references
   WHERE payment_method = 'instapay' AND reference_norm = public._topup_ref_norm('TRX-802-CAN');
  IF v_st IS DISTINCT FROM 'cancelled' THEN
    RAISE EXCEPTION '802: the reference is % after a cancellation, expected cancelled', v_st;
  END IF;

  SELECT count(*) INTO v_n FROM public.topup_reference_events
   WHERE request_id = r AND to_state = 'cancelled';
  IF v_n <> 1 THEN
    RAISE EXCEPTION '802: % cancellation events, expected 1', v_n;
  END IF;
  IF (SELECT status FROM public.topup_requests WHERE id = r) <> 'cancelled' THEN
    RAISE EXCEPTION '802: the request is not cancelled';
  END IF;
END $do$;
$t4$, '802 the reference attempt history survives the request being cancelled');

SELECT lives_ok($t5$
DO $do$
DECLARE
  cb uuid := (SELECT v FROM _802_fx WHERE k = 'cb');
  v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', cb::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.create_topup_request(p_amount => 60, p_payment_method => 'instapay',
                                   p_transfer_reference => 'TRX-802-CAN');
  PERFORM set_config('role', 'none', true);
  IF COALESCE((v ->> 'ok')::boolean, false) THEN
    RAISE EXCEPTION '802: another account claimed a reference it does not own: %', v;
  END IF;
  IF v ->> 'code' IS DISTINCT FROM 'REFERENCE_OWNED_BY_ANOTHER_USER' THEN
    RAISE EXCEPTION '802: the claim was refused with %', v ->> 'code';
  END IF;
END $do$;
$t5$, '802 another account cannot claim a reference someone else already used');

SELECT lives_ok($t6$
DO $do$
DECLARE
  ow uuid := (SELECT v FROM _802_fx WHERE k = 'ow');
  ca uuid := (SELECT v FROM _802_fx WHERE k = 'ca');
  v jsonb; r uuid; ref uuid;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', ca::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.create_topup_request(p_amount => 70, p_payment_method => 'instapay',
                                   p_transfer_reference => 'TRX-802-AMT');
  r := (v ->> 'id')::uuid;
  PERFORM set_config('role', 'none', true);

  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.reject_topup_request(r, 'amount differs');
  PERFORM set_config('role', 'none', true);

  PERFORM set_config('request.jwt.claim.sub', ca::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.create_topup_request(p_amount => 90, p_payment_method => 'instapay',
                                   p_transfer_reference => 'TRX-802-AMT');
  PERFORM set_config('role', 'none', true);
  IF COALESCE((v ->> 'ok')::boolean, false) THEN
    RAISE EXCEPTION '802: the customer moved the amount of a reference alone: %', v;
  END IF;
  IF v ->> 'code' IS DISTINCT FROM 'REFERENCE_AMOUNT_MISMATCH' THEN
    RAISE EXCEPTION '802: the amount change was refused with %', v ->> 'code';
  END IF;

  SELECT id INTO ref FROM public.topup_transfer_references
   WHERE payment_method = 'instapay' AND reference_norm = public._topup_ref_norm('TRX-802-AMT');

  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.owner_rebind_topup_reference(ref, 90, 'the deposit is 90, the request said 70');
  IF NOT COALESCE((v ->> 'ok')::boolean, false) THEN
    RAISE EXCEPTION '802: the owner could not rebind the reference: %', v;
  END IF;
  PERFORM set_config('role', 'none', true);

  PERFORM set_config('request.jwt.claim.sub', ca::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.create_topup_request(p_amount => 90, p_payment_method => 'instapay',
                                   p_transfer_reference => 'TRX-802-AMT');
  PERFORM set_config('role', 'none', true);
  IF NOT COALESCE((v ->> 'ok')::boolean, false) THEN
    RAISE EXCEPTION '802: the rebound reference was still refused: %', v;
  END IF;
END $do$;
$t6$, '802 a resubmitted reference with a different amount is refused until the owner rebinds it');

-- ─── C. expiry is a stamp, and the override is the owner's ───────────────
SELECT lives_ok($t7$
DO $do$
DECLARE
  ow uuid := (SELECT v FROM _802_fx WHERE k = 'ow');
  ca uuid := (SELECT v FROM _802_fx WHERE k = 'ca');
  v jsonb; r uuid; v_bal numeric; v_exp timestamptz;
BEGIN
  INSERT INTO public.topup_requests(account_id, amount, currency, payment_method,
                                    transfer_reference, status, created_at)
    VALUES (ca, 100, 'EGP', 'instapay', 'TRX-802-EXP', 'pending', now() - interval '20 days')
    RETURNING id, expires_at INTO r, v_exp;
  IF v_exp IS NULL OR v_exp >= now() THEN
    RAISE EXCEPTION '802: the expiry stamp on an old row is %', v_exp;
  END IF;

  SELECT COALESCE(balance, 0) INTO v_bal FROM public.wallets WHERE user_id = ca;

  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.approve_topup_request(r);
  PERFORM set_config('role', 'none', true);

  IF COALESCE((v ->> 'ok')::boolean, false) THEN
    RAISE EXCEPTION '802: an expired request was credited without an override: %', v;
  END IF;
  IF v ->> 'code' IS DISTINCT FROM 'REQUEST_EXPIRED' THEN
    RAISE EXCEPTION '802: the expired approval was refused with %', v ->> 'code';
  END IF;
  IF (SELECT COALESCE(balance, 0) FROM public.wallets WHERE user_id = ca) IS DISTINCT FROM v_bal THEN
    RAISE EXCEPTION '802: the refused approval moved the balance';
  END IF;
  IF (SELECT status FROM public.topup_requests WHERE id = r) <> 'pending' THEN
    RAISE EXCEPTION '802: the expired request changed status';
  END IF;
END $do$;
$t7$, '802 an expired request cannot be approved without the owner override');

SELECT lives_ok($t8$
DO $do$
DECLARE
  ow uuid := (SELECT v FROM _802_fx WHERE k = 'ow');
  v jsonb; r uuid; v_bal numeric; v_before numeric;
BEGIN
  SELECT id INTO r FROM public.topup_requests
   WHERE transfer_reference = 'TRX-802-EXP' ORDER BY created_at LIMIT 1;
  SELECT COALESCE(balance, 0) INTO v_before FROM public.wallets WHERE user_id = (SELECT v FROM _802_fx WHERE k = 'ca');

  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.owner_approve_expired_topup_request(r, '   ');
  IF v ->> 'code' IS DISTINCT FROM 'REASON_REQUIRED' THEN
    RAISE EXCEPTION '802: an override without a reason was not refused: %', v;
  END IF;
  IF (SELECT status FROM public.topup_requests WHERE id = r) <> 'pending' THEN
    RAISE EXCEPTION '802: a refused override changed the status';
  END IF;

  v := public.owner_approve_expired_topup_request(r, 'bank statement shows the deposit on 21 Nov');
  PERFORM set_config('role', 'none', true);
  IF NOT COALESCE((v ->> 'ok')::boolean, false) THEN
    RAISE EXCEPTION '802: the owner override was refused: %', v;
  END IF;

  SELECT balance INTO v_bal FROM public.wallets WHERE user_id = (SELECT v FROM _802_fx WHERE k = 'ca');
  IF v_bal IS DISTINCT FROM v_before + 100 THEN
    RAISE EXCEPTION '802: the override credited %, expected %', v_bal, v_before + 100;
  END IF;
  IF (SELECT status FROM public.topup_requests WHERE id = r) <> 'approved' THEN
    RAISE EXCEPTION '802: the overridden request is not approved';
  END IF;
  IF (SELECT override_by FROM public.topup_requests WHERE id = r) IS DISTINCT FROM ow THEN
    RAISE EXCEPTION '802: the override does not name the owner';
  END IF;
  IF (SELECT override_at FROM public.topup_requests WHERE id = r) IS NULL THEN
    RAISE EXCEPTION '802: the override carries no timestamp';
  END IF;
  IF (SELECT override_reason FROM public.topup_requests WHERE id = r) NOT LIKE '%21 Nov%' THEN
    RAISE EXCEPTION '802: the override reason was not recorded';
  END IF;
END $do$;
$t8$, '802 the owner override needs a reason and stamps who, when and why');

SELECT lives_ok($t9$
DO $do$
DECLARE
  ow uuid := (SELECT v FROM _802_fx WHERE k = 'ow');
  ca uuid := (SELECT v FROM _802_fx WHERE k = 'ca');
  v jsonb; r uuid; r2 uuid; v_bal numeric;
BEGIN
  SELECT id INTO r FROM public.topup_requests
   WHERE transfer_reference = 'TRX-802-EXP' ORDER BY created_at LIMIT 1;
  SELECT balance INTO v_bal FROM public.wallets WHERE user_id = ca;

  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.owner_approve_expired_topup_request(r, 'again');
  IF v ->> 'code' IS DISTINCT FROM 'ALREADY_PROCESSED' THEN
    RAISE EXCEPTION '802: the override was replayed: %', v;
  END IF;
  IF (SELECT balance FROM public.wallets WHERE user_id = ca) IS DISTINCT FROM v_bal THEN
    RAISE EXCEPTION '802: the replayed override credited again';
  END IF;

  -- a request that has not expired is not the override's business
  INSERT INTO public.topup_requests(account_id, amount, currency, payment_method,
                                    transfer_reference, status)
    VALUES (ca, 30, 'EGP', 'instapay', 'TRX-802-FRESH', 'pending')
    RETURNING id INTO r2;
  v := public.owner_approve_expired_topup_request(r2, 'no reason to override');
  PERFORM set_config('role', 'none', true);
  IF v ->> 'code' IS DISTINCT FROM 'NOT_EXPIRED' THEN
    RAISE EXCEPTION '802: the override accepted a request that has not expired: %', v;
  END IF;
END $do$;
$t9$, '802 the owner override cannot be replayed and is refused on a request that has not expired');

SELECT lives_ok($t10$
DO $do$
DECLARE
  ow uuid := (SELECT v FROM _802_fx WHERE k = 'ow');
  ca uuid := (SELECT v FROM _802_fx WHERE k = 'ca');
  v jsonb; r uuid; v_n int;
BEGIN
  INSERT INTO public.topup_requests(account_id, amount, currency, payment_method,
                                    transfer_reference, status, created_at)
    VALUES (ca, 100, 'EGP', 'instapay', 'TRX-802-SWP', 'under_review', now() - interval '20 days')
    RETURNING id INTO r;

  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.expire_stale_topup_requests();
  PERFORM set_config('role', 'none', true);
  IF NOT COALESCE((v ->> 'ok')::boolean, false) THEN
    RAISE EXCEPTION '802: the sweep refused the owner: %', v;
  END IF;

  IF (SELECT status FROM public.topup_requests WHERE id = r) <> 'expired' THEN
    RAISE EXCEPTION '802: a request in review past its window is still %',
      (SELECT status FROM public.topup_requests WHERE id = r);
  END IF;
  IF (SELECT state FROM public.topup_transfer_references
       WHERE payment_method = 'instapay' AND reference_norm = public._topup_ref_norm('TRX-802-SWP'))
     IS DISTINCT FROM 'expired' THEN
    RAISE EXCEPTION '802: the reference did not follow the request into expiry';
  END IF;
  SELECT count(*) INTO v_n FROM public.notifications
   WHERE user_id = ca AND type = 'topup_expired';
  IF v_n < 1 THEN
    RAISE EXCEPTION '802: the customer was not told the request expired';
  END IF;
END $do$;
$t10$, '802 the sweep expires a request that is under review');

-- ─── D. under_review has a way in and a way out ──────────────────────────
SELECT lives_ok($t11$
DO $do$
DECLARE
  ow uuid := (SELECT v FROM _802_fx WHERE k = 'ow');
  ca uuid := (SELECT v FROM _802_fx WHERE k = 'ca');
  v jsonb; r uuid; v_bal numeric;
BEGIN
  INSERT INTO public.topup_requests(account_id, amount, currency, payment_method,
                                    transfer_reference, status)
    VALUES (ca, 40, 'EGP', 'instapay', 'TRX-802-UR', 'pending')
    RETURNING id INTO r;
  SELECT COALESCE(balance, 0) INTO v_bal FROM public.wallets WHERE user_id = ca;

  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role', 'authenticated', true);

  v := public.admin_mark_topup_under_review(r, 'matching the statement');
  IF NOT COALESCE((v ->> 'ok')::boolean, false) THEN
    RAISE EXCEPTION '802: the owner could not mark the request under review: %', v;
  END IF;
  IF (SELECT status FROM public.topup_requests WHERE id = r) <> 'under_review' THEN
    RAISE EXCEPTION '802: the request is not under review';
  END IF;

  v := public.admin_return_topup_to_queue(r, 'statement did not arrive yet');
  IF NOT COALESCE((v ->> 'ok')::boolean, false) THEN
    RAISE EXCEPTION '802: the owner could not return it to the queue: %', v;
  END IF;
  IF (SELECT status FROM public.topup_requests WHERE id = r) <> 'pending' THEN
    RAISE EXCEPTION '802: the request is not back in the queue';
  END IF;

  PERFORM public.admin_mark_topup_under_review(r);
  v := public.approve_topup_request(r);
  IF NOT COALESCE((v ->> 'ok')::boolean, false) THEN
    RAISE EXCEPTION '802: a request in review could not be approved: %', v;
  END IF;
  IF (SELECT balance FROM public.wallets WHERE user_id = ca) IS DISTINCT FROM v_bal + 40 THEN
    RAISE EXCEPTION '802: approving from review credited the wrong amount';
  END IF;

  v := public.admin_return_topup_to_queue(r);
  IF v ->> 'code' IS DISTINCT FROM 'INVALID_TRANSITION' THEN
    RAISE EXCEPTION '802: an approved request went back to the queue: %', v;
  END IF;
  PERFORM set_config('role', 'none', true);
END $do$;
$t11$, '802 a request can go under review, back to the queue, and on to approval, and no other transition is allowed');

SELECT lives_ok($t12$
DO $do$
DECLARE
  ow uuid := (SELECT v FROM _802_fx WHERE k = 'ow');
  ca uuid := (SELECT v FROM _802_fx WHERE k = 'ca');
  v jsonb; r uuid; v_stamp timestamptz; v_after timestamptz; e jsonb;
BEGIN
  INSERT INTO public.topup_requests(account_id, amount, currency, payment_method,
                                    transfer_reference, status, created_at)
    VALUES (ca, 80, 'EGP', 'instapay', 'TRX-802-Q', 'pending', now() - interval '10 days')
    RETURNING id, expires_at INTO r, v_stamp;

  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.list_all_topup_requests('pending');
  SELECT x INTO e FROM jsonb_array_elements(v -> 'requests') x WHERE x ->> 'id' = r::text;
  IF e IS NULL THEN
    RAISE EXCEPTION '802: the queue does not show the request';
  END IF;
  IF (e ->> 'expires_at')::timestamptz IS DISTINCT FROM v_stamp THEN
    RAISE EXCEPTION '802: the queue reports %, the row says %', e ->> 'expires_at', v_stamp;
  END IF;
  IF (e ->> 'expires_soon')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '802: a request four days from its stamp is not marked expires_soon';
  END IF;

  -- shortening the window must not re-expire a row that was stamped under the
  -- old one
  IF EXISTS (SELECT 1 FROM public.platform_settings) THEN
    UPDATE public.platform_settings SET topup_request_expiry_days = 3;
    v := public.list_all_topup_requests('pending');
    SELECT x INTO e FROM jsonb_array_elements(v -> 'requests') x WHERE x ->> 'id' = r::text;
    IF (e ->> 'expires_at')::timestamptz IS DISTINCT FROM v_stamp THEN
      RAISE EXCEPTION '802: changing the setting moved the expiry of an existing request';
    END IF;
  END IF;

  SELECT expires_at INTO v_after FROM public.topup_requests WHERE id = r;
  IF v_after IS DISTINCT FROM v_stamp THEN
    RAISE EXCEPTION '802: the stored stamp moved';
  END IF;
  PERFORM set_config('role', 'none', true);
END $do$;
$t12$, '802 the queue reports the expiry stamped on the row, not a recomputation from the current setting');

SELECT lives_ok($t13$
DO $do$
DECLARE
  ow uuid := (SELECT v FROM _802_fx WHERE k = 'ow');
  r uuid; v_st text; v_ov timestamptz;
BEGIN
  SELECT id, override_at INTO r, v_ov FROM public.topup_requests
   WHERE override_at IS NOT NULL ORDER BY created_at LIMIT 1;
  IF r IS NULL THEN
    RAISE EXCEPTION '802: the fixture has no overridden request';
  END IF;

  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role', 'authenticated', true);
  PERFORM public.expire_stale_topup_requests();
  PERFORM set_config('role', 'none', true);

  SELECT status, override_at INTO v_st, v_ov FROM public.topup_requests WHERE id = r;
  IF v_st <> 'approved' THEN
    RAISE EXCEPTION '802: the sweep moved an approved request to %', v_st;
  END IF;
  IF v_ov IS NULL THEN
    RAISE EXCEPTION '802: the override stamp was lost';
  END IF;
END $do$;
$t13$, '802 the sweep never touches a request that was already approved or overridden');

SELECT * FROM finish();
ROLLBACK;
