-- 963: get_admin_profile reports platform commission on the profile admin's own
--
-- Fixture: a country with two governorates. One active admin is assigned to the
-- first governorate, one active admin has no assignment, and one member sits in
-- each governorate. Four commission rows: 10 settled and 20 computed for the
-- member in the assigned governorate, 40 reversed for the same member, and 100
-- settled for the member in the other governorate. Before 963 every card reads 0
-- (the baseline body filters status = 'fulfilled', which nothing writes). After
-- it, the governorate admin's card reads 30, the owner's own card reads 130, and
-- the unassigned admin reads 0.
-- What is real here and what is not: this file runs against the real
-- get_admin_profile, _kpi_effective_regions, _user_in_regions, is_admin and
-- _is_active_admin_uid from the migration chain. Nothing under test is stubbed.
-- The one environment fact it depends on is how the caller's uid is presented.
-- The harness stub for auth.uid() reads request.jwt.claim.sub; the platform's
-- auth.uid() is not guaranteed to, and this file set only the legacy key. That
-- is one way a caller who is an active admin can come back as is_admin() = false
-- in CI, which is what 'Not authorized' at the top of get_admin_profile looks
-- like. Every call below sets both keys, so the same caller is presented the
-- same way in either environment.

BEGIN;

DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_admin uuid := gen_random_uuid();
  v_bare uuid := gen_random_uuid();
  v_member uuid := gen_random_uuid();
  v_member2 uuid := gen_random_uuid();
  v_country uuid := gen_random_uuid();
  v_gov uuid := gen_random_uuid();
  v_gov2 uuid := gen_random_uuid();
  v_scope uuid[];
  v_kpi uuid[];
  v_p jsonb;
  v_sum jsonb;
BEGIN
  INSERT INTO public.regions(id,code,parent_region_id,type,name_ar,name_en)
  VALUES (v_country,'963-COUNTRY',NULL,'country','963 country','963 Country'),
         (v_gov,'963-GOV',v_country,'governorate','963 gov','963 Gov'),
         (v_gov2,'963-GOV2',v_country,'governorate','963 gov 2','963 Gov 2');

  INSERT INTO auth.users(id,email) VALUES
    (v_owner,v_owner::text||'@example.invalid'),
    (v_admin,v_admin::text||'@example.invalid'),
    (v_bare,v_bare::text||'@example.invalid'),
    (v_member,v_member::text||'@example.invalid'),
    (v_member2,v_member2::text||'@example.invalid');
  INSERT INTO public.users(id,email,role,user_type) VALUES
    (v_owner,v_owner::text||'@example.invalid','owner','owner'),
    (v_admin,v_admin::text||'@example.invalid','admin','admin'),
    (v_bare,v_bare::text||'@example.invalid','admin','admin'),
    (v_member,v_member::text||'@example.invalid','driver','driver'),
    (v_member2,v_member2::text||'@example.invalid','driver','driver')
  -- ON CONFLICT DO NOTHING was the bug: inserting into auth.users fires
  -- on_auth_user_created, which creates the public row as a customer, so the
  -- insert below found a row, did nothing, and the fixture's "admin" stayed a
  -- customer. is_admin() was false, get_admin_profile refused at its first gate,
  -- and the failure surfaced as Not authorized with nothing to say why. The
  -- update makes the fixture say what the user is instead of hoping the insert
  -- wins.
  ON CONFLICT(id) DO UPDATE SET role = EXCLUDED.role,
                                user_type = EXCLUDED.user_type,
                                email = EXCLUDED.email;
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active)
  VALUES (v_admin,v_owner,true),(v_bare,v_owner,true);

  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope)
  VALUES (v_admin,v_gov,'descendants');

  INSERT INTO public.user_region_preferences(user_id,region_id,source)
  VALUES (v_member,v_gov,'manual'),(v_member2,v_gov2,'manual');

  -- 965: each row carries the region the earning happened in. The last one has
  -- none, so it is the unassigned bucket rather than anybody's regional total.
  INSERT INTO public.platform_commissions
    (member_id,reference_type,reference_id,gross_amount,commission_rate,
     commission_amount,net_amount,currency,status,region_id)
  VALUES
    (v_member, 'order',    gen_random_uuid(), 100,10, 10,  90,'EGP','settled', v_gov),
    (v_member, 'order',    gen_random_uuid(), 200,10, 20, 180,'EGP','computed',v_gov),
    (v_member, 'pos_sale', gen_random_uuid(), 400,10, 40, 360,'EGP','reversed',v_gov),
    (v_member2,'order',    gen_random_uuid(),1000,10,100, 900,'EGP','settled', v_gov2),
    (v_member2,'pos_sale', gen_random_uuid(), 500,10, 50, 450,'EGP','computed',NULL);

  -- The fixture has to be able to reach the function at all, and the two gates
  -- that can refuse it are is_admin() and the self-or-owner check. Asserting them
  -- here names the state when they fail; without this, a refused call surfaces as
  -- 'Not authorized' from inside get_admin_profile with nothing to say which gate
  -- raised it or what the caller looked like.
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_admin::text)::text, true);
  IF auth.uid() IS DISTINCT FROM v_admin THEN
    RAISE EXCEPTION '963 fixture: auth.uid() is %, expected the admin % (request.jwt.claim.sub=%, request.jwt.claims=%)',
      auth.uid(), v_admin, current_setting('request.jwt.claim.sub', true), current_setting('request.jwt.claims', true);
  END IF;
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION '963 fixture: is_admin() is false for %, whose users row is % and whose active admin_management rows number %',
      v_admin,
      (SELECT role || '/' || coalesce(user_type, '-') FROM public.users WHERE id = v_admin),
      (SELECT count(*) FROM public.admin_management WHERE admin_id = v_admin AND is_active);
  END IF;

  -- The helper and the wrapper it replaced agree for the same admin.
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_admin::text)::text, true);
  v_scope := public._user_effective_regions(v_admin, NULL);
  v_kpi := public._kpi_effective_regions(NULL);
  IF v_scope IS DISTINCT FROM v_kpi THEN
    RAISE EXCEPTION '963: _kpi_effective_regions (%) and _user_effective_regions (%) disagree for the same admin', v_kpi, v_scope;
  END IF;
  IF v_scope IS DISTINCT FROM ARRAY[v_gov] THEN
    RAISE EXCEPTION '963: the governorate admin scope is %, expected just the assigned governorate', v_scope;
  END IF;

  -- The admin's own card, without PLATFORM_REVENUE: the figure is a platform
  -- commission total, so it is absent and the card says so. Being an admin is not
  -- the permission, and a country-level admin's scope is the platform total on a
  -- single-country platform, so there is no scope-narrowed version to show instead.
  v_p := public.get_admin_profile(v_admin::text||'@example.invalid');
  IF v_p->>'total_earnings' IS NOT NULL THEN
    RAISE EXCEPTION '963: an admin without PLATFORM_REVENUE was shown total_earnings % on their own card', v_p->>'total_earnings';
  END IF;
  IF (v_p->>'revenue_visible')::boolean IS DISTINCT FROM false THEN
    RAISE EXCEPTION '963: revenue_visible is %, expected false for a caller without PLATFORM_REVENUE', v_p->>'revenue_visible';
  END IF;

  -- Grant the permission and the same card carries the figure: the permission is
  -- the gate, not the identity.
  -- MEMBER_VIEW too: platform_commission_summary returns NULL without it, and the
  -- point of the comparison below is the money, not that gate.
  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by)
  VALUES (v_admin, 'PLATFORM_REVENUE', v_owner),
         (v_admin, 'MEMBER_VIEW',      v_owner);
  v_p := public.get_admin_profile(v_admin::text||'@example.invalid');
  IF (v_p->>'total_earnings')::numeric IS DISTINCT FROM 30 THEN
    RAISE EXCEPTION '963: the admin holding PLATFORM_REVENUE sees total_earnings %, expected 30 (10 settled + 20 computed; reversed and the other governorate excluded)', v_p->>'total_earnings';
  END IF;
  IF (v_p->>'revenue_visible')::boolean IS DISTINCT FROM true THEN
    RAISE EXCEPTION '963: revenue_visible is %, expected true for a caller holding PLATFORM_REVENUE', v_p->>'revenue_visible';
  END IF;
  -- Same number on both surfaces, or the platform tells two totals for one figure.
  -- The window is the summary's own default (1970-01-01 .. now()), which is what
  -- the profile's all-time figure covers; the region scope is the caller's own in
  -- both, because this is the self-view. Both must equal 30, so an equality of two
  -- zeroes cannot pass this.
  v_sum := public.platform_commission_summary();
  IF v_sum ? 'error' THEN
    RAISE EXCEPTION '963: platform_commission_summary refused the comparison: %', v_sum;
  END IF;
  IF (v_sum->>'total_commission')::numeric IS DISTINCT FROM 30 THEN
    RAISE EXCEPTION '963: platform_commission_summary reports total_commission %, expected 30 for this admin''s scope', v_sum->>'total_commission';
  END IF;
  IF (v_p->>'total_earnings')::numeric IS DISTINCT FROM (v_sum->>'total_commission')::numeric THEN
    RAISE EXCEPTION '963: the profile says total_earnings % and platform_commission_summary says total_commission % - two surfaces, two totals, one figure',
      v_p->>'total_earnings', v_sum->>'total_commission';
  END IF;

  DELETE FROM public.admin_permission_grants WHERE admin_id = v_admin AND permission IN ('PLATFORM_REVENUE','MEMBER_VIEW');

  -- The owner sees the same card scoped to that admin, not platform-wide.
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_owner::text)::text, true);
  v_p := public.get_admin_profile(v_admin::text||'@example.invalid');
  IF (v_p->>'total_earnings')::numeric IS DISTINCT FROM 30 THEN
    RAISE EXCEPTION '963: the owner viewing the governorate admin sees %, expected 30', v_p->>'total_earnings';
  END IF;

  -- The owner's own card is platform-wide, and still excludes reversed.
  v_p := public.get_admin_profile(v_owner::text||'@example.invalid');
  IF (v_p->>'total_earnings')::numeric IS DISTINCT FROM 130 THEN
    RAISE EXCEPTION '963: the owner card is %, expected 130 (every assigned region, reversed excluded)', v_p->>'total_earnings';
  END IF;
  IF (v_p->>'earnings_unassigned')::numeric IS DISTINCT FROM 50 THEN
    RAISE EXCEPTION '963: the owner card reports earnings_unassigned %, expected 50', v_p->>'earnings_unassigned';
  END IF;

  -- And on the unrestricted scope the two surfaces still agree. A second scope is
  -- worth asserting because the region filter is the part the two functions
  -- resolve differently: the profile uses the subject's regions, the summary the
  -- caller's, and they coincide here only because this is the self-view.
  v_sum := public.platform_commission_summary();
  -- 180 = 130 assigned plus the 50 that belongs to no region. The platform total
  -- is the whole of the platform's commission, including the part no region owns.
  IF (v_sum->>'total_commission')::numeric IS DISTINCT FROM 180 THEN
    RAISE EXCEPTION '963: as the owner, platform_commission_summary reports total_commission %, expected 180 (130 assigned plus 50 unassigned)', v_sum->>'total_commission';
  END IF;
  IF (v_p->>'total_earnings')::numeric + (v_p->>'earnings_unassigned')::numeric
     IS DISTINCT FROM (v_sum->>'total_commission')::numeric THEN
    RAISE EXCEPTION '963: on the owner card the profile says % assigned plus % unassigned and the summary says % - two surfaces, two totals, one figure',
      v_p->>'total_earnings', v_p->>'earnings_unassigned', v_sum->>'total_commission';
  END IF;

  -- An active admin with no assignment reads 0, never the platform-wide number.
  v_p := public.get_admin_profile(v_bare::text||'@example.invalid');
  IF (v_p->>'total_earnings')::numeric IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION '963: the unassigned admin card is %, expected 0', v_p->>'total_earnings';
  END IF;

  -- An admin who is not the owner and not the subject is still refused. Assert the
  -- caller really is an admin first: without that, this case passes for the wrong
  -- reason when the caller is not an admin at all, because both gates raise the
  -- same 'Not authorized'.
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_admin::text)::text, true);
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION '963: the caller in the refusal case is not an admin, so a refusal here would prove nothing about the ownership gate';
  END IF;
  BEGIN
    v_p := public.get_admin_profile(v_bare::text||'@example.invalid');
    RAISE EXCEPTION '963: an admin read another admin''s profile without being owner';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE '%Not authorized%' THEN
      RAISE EXCEPTION '963: reading another admin''s profile raised % instead of Not authorized', SQLERRM;
    END IF;
  END;

  RAISE NOTICE '963_admin_profile_region_earnings_test: all assertions passed';
END $$;

SELECT 'PASS: 963_admin_profile_region_earnings_test.sql' AS result;
ROLLBACK;
