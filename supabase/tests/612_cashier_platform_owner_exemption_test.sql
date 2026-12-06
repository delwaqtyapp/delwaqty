-- 612: platform-owner shop exemption from cashier licensing. Wrapped.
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
  INSERT INTO public.merchants(id,owner_user_id,name,type,latitude,longitude) VALUES
    (mo,uo,'600 owner shop','grocery',30.0444,31.2357),
    (mm,um,'600 merchant shop','grocery',30.0444,31.2357),
    (ma,ua,'600 admin shop','grocery',30.0444,31.2357);

  -- 612A: service/definer caller (no uid): owner shop is entitled with no
  -- license rows at all.
  ASSERT public.cashier_license_check(mo) IS NULL, '612A: owner shop not exempt';
  ASSERT public._cashier_has_pro(mo) IS TRUE, '612A: owner shop not pro';

  -- 612B: ordinary merchant shop unchanged: no license -> required, no pro.
  ASSERT public.cashier_license_check(mm) = 'LICENSE_REQUIRED', '612B: merchant shop changed';
  ASSERT public._cashier_has_pro(mm) IS FALSE, '612B: merchant shop pro changed';

  -- 612C: no widening for admins: an admin-owned shop is not exempt.
  ASSERT public.cashier_license_check(ma) = 'LICENSE_REQUIRED', '612C: admin shop exempt';
  ASSERT public._cashier_has_pro(ma) IS FALSE, '612C: admin shop pro';

  -- 612D: owner calling for their own shop (signed-in owner uid) passes the
  -- caller guard and gets the exemption.
  PERFORM set_config('request.jwt.claim.sub', uo::text, true);
  ASSERT public.cashier_license_check(mo) IS NULL, '612D: owner caller blocked';
  ASSERT public._cashier_has_pro(mo) IS TRUE, '612D: owner caller not pro';

  -- 612E: merchant calling for their own shop still needs a license.
  PERFORM set_config('request.jwt.claim.sub', um::text, true);
  ASSERT public.cashier_license_check(mm) = 'LICENSE_REQUIRED', '612E: merchant caller changed';
  ASSERT public._cashier_has_pro(mm) IS FALSE, '612E: merchant caller pro';

  -- 612F: caller guard intact - an unrelated signed-in uid still cannot ask
  -- about someone else's shop, exempt or not.
  PERFORM set_config('request.jwt.claim.sub', ux::text, true);
  BEGIN v_res := public.cashier_license_check(mo); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'Not authorized', '612F: outsider read owner shop: ' || v_err;
  BEGIN v_res := public.cashier_license_check(mm); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'Not authorized', '612F: outsider read merchant shop: ' || v_err;
  ASSERT public._cashier_has_pro(mo) IS FALSE, '612F: outsider pro oracle';
  ASSERT public._cashier_has_pro(mm) IS FALSE, '612F: outsider pro oracle 2';
  PERFORM set_config('request.jwt.claim.sub', '', true);

  -- 612G: exemption does not depend on license rows: give the merchant shop
  -- an active license and the owner shop stays exempt while the merchant
  -- shop flips to entitled by license, proving both paths coexist.
  INSERT INTO public.cashier_licenses(merchant_id,license_key,plan,status,grace_days)
    VALUES (mm,'6120-0000-0001','core_monthly','active',0);
  ASSERT public.cashier_license_check(mm) IS NULL, '612G: licensed merchant not entitled';
  ASSERT public.cashier_license_check(mo) IS NULL, '612G: owner shop regressed';

  -- 612H (#1150): the staff/device path (_cashier_actor gates on
  -- _cashier_entitlement_ok) honors the same exemption.
  ASSERT public._cashier_entitlement_ok(mo) IS TRUE, '612H: owner shop staff path paywalled';
  ASSERT public._cashier_entitlement_ok(ma) IS FALSE, '612H: admin shop staff path widened';
  DELETE FROM public.cashier_licenses WHERE merchant_id = mm;
  ASSERT public._cashier_entitlement_ok(mm) IS FALSE, '612H: merchant shop staff path changed';
END $$;
ROLLBACK;
