-- 954: finalize_driver_earnings settles driver earnings only. Run after 954.
-- Every fixture and resulting row is rolled back.
--
-- The fixture is the case the sweep got wrong: one member is a captain (drivers
-- row) and also a shop owner, so platform_commissions carries his driver rows
-- and his merchant rows under the same member_id. The commission rows are
-- written directly because the sweep reads only platform_commissions; no order
-- or POS sale has to exist for the sweep to take them.
--
-- Red on the pre-954 body: the payout includes the merchant 'order' and the
-- 'pos_sale' net amounts, and both rows are marked 'settled', which the rest of
-- the system reads as commission collected.
-- Green on 954: only 'order_driver' and 'ride' settle, the payout equals the
-- driver net exactly, and the merchant rows stay 'computed' and unlinked.
BEGIN;

-- No commission_rules fixture: the finaliser pays the commission amounts written
-- below, and commission_rules_one_active_idx (entity_type, entity_key) WHERE
-- is_active is unique, so inserting a rule here collides with the one CI seeds.

DO $$
DECLARE
  v_admin    uuid := gen_random_uuid();  -- the platform owner who runs the payout
  v_captain  uuid := gen_random_uuid();  -- captain and shop owner, one member_id
  v_d2_user  uuid := gen_random_uuid();  -- a second captain, driver rows only
  v_d1       uuid := gen_random_uuid();
  v_d2       uuid := gen_random_uuid();
  v_res      jsonb;
  v_status   text;
  v_link     uuid;
  v_payout   uuid;
  v_amount   numeric;
  v_n        int;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (v_admin,   v_admin::text   ||'@example.invalid'),
    (v_captain, v_captain::text ||'@example.invalid'),
    (v_d2_user, v_d2_user::text ||'@example.invalid');
  INSERT INTO public.users(id,email) VALUES
    (v_admin,   v_admin::text   ||'@example.invalid'),
    (v_captain, v_captain::text ||'@example.invalid'),
    (v_d2_user, v_d2_user::text ||'@example.invalid')
    ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role='owner'  WHERE id=v_admin;
  UPDATE public.users SET role='driver' WHERE id IN (v_captain, v_d2_user);

  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries)
    VALUES (v_d1,v_captain,'Synthetic captain who owns a shop','online',true,true,true),
           (v_d2,v_d2_user,'Synthetic captain','online',true,true,true);

  -- The captain's own driver earnings: the only rows the payout may take.
  INSERT INTO public.platform_commissions
    (member_id,reference_type,reference_id,gross_amount,commission_rate,
     commission_amount,net_amount,currency,status,created_at)
  VALUES
    (v_captain,'order_driver',gen_random_uuid(),100,7,7,93,'EGP','computed',now()-interval '2 days'),
    -- Merchant money written against the same member_id: his shop's orders and
    -- POS sales. Neither is a driver earning and neither may be settled here.
    (v_captain,'order',       gen_random_uuid(),200,3,6,194,'EGP','computed',now()-interval '2 days'),
    (v_captain,'pos_sale',    gen_random_uuid(),500,3,15,485,'EGP','computed',now()-interval '2 days'),
    -- A second captain, both driver-leg shapes: 'order_driver' and 'ride' (594).
    (v_d2_user,'order_driver',gen_random_uuid(),50,7,3.5,46.5,'EGP','computed',now()-interval '2 days'),
    (v_d2_user,'ride',        gen_random_uuid(),80,7,5.6,74.4,'EGP','computed',now()-interval '2 days');

  -- Run it as the platform owner. A NULL uid would be the cron path, which
  -- cannot insert a settlement row (platform_settlements.admin_id is NOT NULL),
  -- so the caller has to carry a uid: the claim below is what auth.uid() reads.
  -- The call itself is made as the owner rather than by SET ROLE authenticated,
  -- because 955 revokes EXECUTE from authenticated and service_role, and this
  -- test asserts which rows the sweep takes, not who may call it. SET ROLE here
  -- made this file depend on a grant that a later migration removes.
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  v_res := public.finalize_driver_earnings(now());

  IF v_res->>'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION '954: payout refused: %', v_res;
  END IF;

  -- 1. The captain's driver row settled and linked.
  SELECT status, settlement_id INTO v_status, v_link
    FROM public.platform_commissions
   WHERE member_id=v_captain AND reference_type='order_driver';
  IF v_status <> 'settled' OR v_link IS NULL THEN
    RAISE EXCEPTION '954: order_driver row not settled (status %, link %)', v_status, v_link;
  END IF;
  -- Held in its own variable: the assertions below reuse v_link for other rows.
  v_payout := v_link;

  -- 2. His POS sale row is untouched. This is the assertion the pre-954 body
  --    fails: it settled this row and paid its net amount out.
  SELECT status, settlement_id INTO v_status, v_link
    FROM public.platform_commissions
   WHERE member_id=v_captain AND reference_type='pos_sale';
  IF v_status <> 'computed' OR v_link IS NOT NULL THEN
    RAISE EXCEPTION '954: pos_sale row was taken by the driver payout (status %, link %)', v_status, v_link;
  END IF;

  -- 3. Same for the merchant order row.
  SELECT status, settlement_id INTO v_status, v_link
    FROM public.platform_commissions
   WHERE member_id=v_captain AND reference_type='order';
  IF v_status <> 'computed' OR v_link IS NOT NULL THEN
    RAISE EXCEPTION '954: merchant order row was taken by the driver payout (status %, link %)', v_status, v_link;
  END IF;

  -- 4. The payout is the driver net and nothing else. 93, not 93+194+485.
  SELECT amount INTO v_amount FROM public.platform_settlements WHERE id = v_payout;
  IF v_amount IS DISTINCT FROM 93 THEN
    RAISE EXCEPTION '954: captain payout is %, expected 93', v_amount;
  END IF;

  -- 5. The allowlist does not stop paying captains: the second one still settles,
  --    both his rows, for their net. An allowlist that excludes too much fails
  --    silently in the other direction.
  SELECT count(*) INTO v_n
    FROM public.platform_commissions
   WHERE member_id=v_d2_user AND status='settled' AND settlement_id IS NOT NULL;
  IF v_n <> 2 THEN
    RAISE EXCEPTION '954: second captain has % settled rows, expected 2', v_n;
  END IF;
  SELECT s.amount INTO v_amount
    FROM public.platform_settlements s
    JOIN public.platform_commissions pc ON pc.settlement_id = s.id
   WHERE pc.member_id = v_d2_user AND pc.reference_type = 'order_driver';
  IF v_amount IS DISTINCT FROM 120.9 THEN
    RAISE EXCEPTION '954: second captain payout is %, expected 120.9', v_amount;
  END IF;

  -- 6. The run reports the rows it settled: 1 + 2.
  IF (v_res->>'commissions')::int <> 3 THEN
    RAISE EXCEPTION '954: run reported % commissions, expected 3', v_res->>'commissions';
  END IF;

  RAISE NOTICE '954_finalize_driver_earnings_allowlist_test: all assertions passed';
END $$;

SELECT 'PASS: 954_finalize_driver_earnings_allowlist_test.sql' AS result;
ROLLBACK;
