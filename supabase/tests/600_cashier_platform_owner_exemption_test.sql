-- 600: platform-owner shop exemption from cashier licensing. Wrapped.
BEGIN;
DO $$
DECLARE
  uo uuid := gen_random_uuid(); um uuid := gen_random_uuid();
  ua uuid := gen_random_uuid(); ux uuid := gen_random_uuid();
  mo uuid := gen_random_uuid(); mm uuid := gen_random_uuid(); ma uuid := gen_random_uuid();
  v_err text; v_res text;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (uo,uo::text||'@x.i'),(um,um::text||'@x.i'),(ua,ua::text||'@x.i'),(ux,ux::text||'@x.i');
  INSERT INTO public.users(id,email,role) VALUES
    (uo,uo::text||'@x.i','owner'),
    (um,um::text||'@x.i','merchant'),
    (ua,ua::text||'@x.i','admin'),
    (ux,ux::text||'@x.i','customer')
    ON CONFLICT(id) DO UPDATE SET role=EXCLUDED.role;
  INSERT INTO public.merchants(id,owner_user_id,name,type) VALUES
    (mo,uo,'600 owner shop','grocery'),
    (mm,um,'600 merchant shop','grocery'),
    (ma,ua,'600 admin shop','grocery');

  -- 600A: service/definer caller (no uid): owner shop is entitled with no
  -- license rows at all.
  ASSERT public.cashier_license_check(mo) IS NULL, '600A: owner shop not exempt';
  ASSERT public._cashier_has_pro(mo) IS TRUE, '600A: owner shop not pro';

  -- 600B: ordinary merchant shop unchanged: no license -> required, no pro.
  ASSERT public.cashier_license_check(mm) = 'LICENSE_REQUIRED', '600B: merchant shop changed';
  ASSERT public._cashier_has_pro(mm) IS FALSE, '600B: merchant shop pro changed';

  -- 600C: no widening for admins: an admin-owned shop is not exempt.
  ASSERT public.cashier_license_check(ma) = 'LICENSE_REQUIRED', '600C: admin shop exempt';
  ASSERT public._cashier_has_pro(ma) IS FALSE, '600C: admin shop pro';

  -- 600D: owner calling for their own shop (signed-in owner uid) passes the
  -- caller guard and gets the exemption.
  PERFORM set_config('request.jwt.claim.sub', uo::text, true);
  ASSERT public.cashier_license_check(mo) IS NULL, '600D: owner caller blocked';
  ASSERT public._cashier_has_pro(mo) IS TRUE, '600D: owner caller not pro';

  -- 600E: merchant calling for their own shop still needs a license.
  PERFORM set_config('request.jwt.claim.sub', um::text, true);
  ASSERT public.cashier_license_check(mm) = 'LICENSE_REQUIRED', '600E: merchant caller changed';
  ASSERT public._cashier_has_pro(mm) IS FALSE, '600E: merchant caller pro';

  -- 600F: caller guard intact - an unrelated signed-in uid still cannot ask
  -- about someone else's shop, exempt or not.
  PERFORM set_config('request.jwt.claim.sub', ux::text, true);
  BEGIN v_res := public.cashier_license_check(mo); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'Not authorized', '600F: outsider read owner shop: ' || v_err;
  BEGIN v_res := public.cashier_license_check(mm); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'Not authorized', '600F: outsider read merchant shop: ' || v_err;
  ASSERT public._cashier_has_pro(mo) IS FALSE, '600F: outsider pro oracle';
  ASSERT public._cashier_has_pro(mm) IS FALSE, '600F: outsider pro oracle 2';
  PERFORM set_config('request.jwt.claim.sub', '', true);

  -- 600G: exemption does not depend on license rows: give the merchant shop
  -- an active license and the owner shop stays exempt while the merchant
  -- shop flips to entitled by license, proving both paths coexist.
  INSERT INTO public.cashier_licenses(merchant_id,license_key,plan,status,grace_days)
    VALUES (mm,'6000-0000-0001','core','active',0);
  ASSERT public.cashier_license_check(mm) IS NULL, '600G: licensed merchant not entitled';
  ASSERT public.cashier_license_check(mo) IS NULL, '600G: owner shop regressed';

  -- 600H (#1150): the staff/device path (_cashier_actor gates on
  -- _cashier_entitlement_ok) honors the same exemption.
  ASSERT public._cashier_entitlement_ok(mo) IS TRUE, '600H: owner shop staff path paywalled';
  ASSERT public._cashier_entitlement_ok(ma) IS FALSE, '600H: admin shop staff path widened';
  DELETE FROM public.cashier_licenses WHERE merchant_id = mm;
  ASSERT public._cashier_entitlement_ok(mm) IS FALSE, '600H: merchant shop staff path changed';
END $$;
ROLLBACK;
