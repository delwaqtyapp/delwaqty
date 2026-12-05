-- Run after 688. Fixtures rolled back.
-- Verifies (ADM-006 + ADM-007 + ADM-009):
--   A. manage_offer create by a country admin holding OFFER_CREATE
--      lands (was FORBIDDEN);
--   B. manage_offer create by a customer is still FORBIDDEN;
--   C. manage_offer create by the merchant owner still works (control);
--   D. radar_overview by a country admin holding ANALYTICS_VIEW returns
--      data (was FORBIDDEN);
--   E. radar_overview by a customer raises FORBIDDEN;
--   F. radar_drilldown by the country admin returns rows for a seeded
--      signal (was FORBIDDEN);
--   G. radar_list_rules by the country admin lists the seeded signal;
--   H. radar_set_threshold by the country admin still raises FORBIDDEN
--      (writes stay owner-only);
--   I. radar_set_rule by the country admin still raises FORBIDDEN;
--   J. radar_set_threshold by the owner still works (control);
--   K. set_cancel_suspension_days by a country admin holding
--      SETTINGS_EDIT lands (was the owner-only message);
--   L. the same setter by an admin with NO grants is refused with
--      exactly the old message;
--   M. set_refusal_suspension_days by the country admin lands, and by
--      the ungranted admin is refused with exactly the old message;
--   N. the setter by the owner still works (control);
--   O. an out-of-range value is still refused (bounds kept);
--   P. a multi-region admin keeps radar_overview and the setter (688 asks
--      has_permission per assigned region, never with a NULL region).
--
-- The merchant has no coordinates, so its region scopes to the root
-- (361): the country admin needs OFFER_CREATE on the real root, as on
-- prod. The radar threshold fixture uses the columns named in the 527
-- queries.

BEGIN;

DO $$
DECLARE
  o  uuid := gen_random_uuid();
  a1 uuid := gen_random_uuid();
  a3 uuid := gen_random_uuid();
  mo uuid := gen_random_uuid();
  c1 uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid();
  r2 uuid := gen_random_uuid();
  v_root uuid;
  v jsonb;
  v_days integer;
  v_err text;
  v_offer jsonb;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (o,o::text||'@x.invalid'),(a1,a1::text||'@x.invalid'),
    (a3,a3::text||'@x.invalid'),(mo,mo::text||'@x.invalid'),
    (c1,c1::text||'@x.invalid');
  INSERT INTO public.users(id,email,role,account_status) VALUES
    (o,  o::text||'@x.invalid',  'owner',    'active'),
    (a1, a1::text||'@x.invalid', 'admin',    'active'),
    (a3, a3::text||'@x.invalid', 'admin',    'active'),
    (mo, mo::text||'@x.invalid', 'merchant', 'active'),
    (c1, c1::text||'@x.invalid', 'customer', 'active')
  ON CONFLICT (id) DO UPDATE SET role = excluded.role,
                                 account_status = excluded.account_status;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES
    (a1, o, true),
    (a3, o, true);
  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id) VALUES
    (r1,'T688-1','city','اختبار ٦٨٨',NULL);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by) VALUES
    (a1, r1, 'descendants', o),
    (a3, r1, 'descendants', o);
  SELECT id INTO v_root FROM public.regions
   WHERE parent_region_id IS NULL ORDER BY created_at LIMIT 1;
  IF v_root IS NOT NULL THEN
    INSERT INTO public.admin_permission_grants(admin_id, permission, region_id, granted_by) VALUES
      (a1, 'OFFER_CREATE', v_root, o),
      (a1, 'ANALYTICS_VIEW', v_root, o),
      (a1, 'SETTINGS_EDIT', v_root, o);
  END IF;
  INSERT INTO public.admin_permission_grants(admin_id, permission, region_id, granted_by) VALUES
    (a1, 'OFFER_CREATE', r1, o),
    (a1, 'ANALYTICS_VIEW', r1, o),
    (a1, 'SETTINGS_EDIT', r1, o);
  -- a3 holds nothing.
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (m1, mo, 't688 shop', 15, 20, 'active', true);
  INSERT INTO public.radar_thresholds(signal_key, kind, unit, amber, red, enabled)
  SELECT 'order_pending_unconfirmed', 'window', 'orders', 5, 10, true
  WHERE NOT EXISTS (SELECT 1 FROM public.radar_thresholds
                     WHERE signal_key = 'order_pending_unconfirmed');

  v_offer := jsonb_build_object('merchant_id', m1, 'title', 't688 offer',
    'description', 'test', 'discount_type', 'percentage', 'discount_value', 10,
    'minimum_order', 0, 'maximum_discount', 5, 'product_ids', '[]'::jsonb,
    'is_active', true, 'is_automatic', false);

  -- ─── A. OFFER_CREATE admin creates an offer ───────────────────────────
  PERFORM set_config('request.jwt.claim.sub', a1::text, true);
  v := public.manage_offer('create', v_offer);
  ASSERT v->>'ok' = 'true',
    format('688 A: OFFER_CREATE admin create failed: %s', v);
  ASSERT EXISTS (SELECT 1 FROM public.offers WHERE merchant_id = m1 AND title = 't688 offer'),
    '688 A: offer row missing';

  -- ─── B. customer still FORBIDDEN ──────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', c1::text, true);
  v := public.manage_offer('create', v_offer);
  ASSERT v->>'code' = 'FORBIDDEN',
    format('688 B: expected FORBIDDEN, got %s', v);

  -- ─── C. merchant owner still works (control) ──────────────────────────
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  v := public.manage_offer('create', jsonb_set(v_offer, '{title}', '"t688 owner offer"'));
  ASSERT v->>'ok' = 'true',
    format('688 C: merchant owner create failed: %s', v);

  -- ─── D. radar_overview for the ANALYTICS_VIEW admin ───────────────────
  PERFORM set_config('request.jwt.claim.sub', a1::text, true);
  v := public.radar_overview(60);
  ASSERT v->>'overall_level' IS NOT NULL AND v->'signals' IS NOT NULL,
    format('688 D: unexpected overview: %s', v);

  -- ─── E. radar_overview for a customer: FORBIDDEN ──────────────────────
  PERFORM set_config('request.jwt.claim.sub', c1::text, true);
  BEGIN
    v := public.radar_overview(60);
    v_err := 'NO ERROR';
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM;
  END;
  ASSERT v_err = 'FORBIDDEN',
    format('688 E: expected FORBIDDEN, got %s', v_err);

  -- ─── F/G. drilldown + list_rules for the admin ────────────────────────
  PERFORM set_config('request.jwt.claim.sub', a1::text, true);
  v := public.radar_drilldown('order_pending_unconfirmed', 50, 60);
  ASSERT v->>'signal' = 'order_pending_unconfirmed' AND v->'rows' IS NOT NULL,
    format('688 F: unexpected drilldown: %s', v);
  v := public.radar_list_rules();
  ASSERT v @> jsonb_build_array(jsonb_build_object('signal_key', 'order_pending_unconfirmed')),
    format('688 G: seeded signal missing from list_rules: %s', v);

  -- ─── H/I. radar writes stay owner-only ────────────────────────────────
  BEGIN
    v := public.radar_set_threshold('order_pending_unconfirmed', 6, 12, true);
    v_err := 'NO ERROR';
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM;
  END;
  ASSERT v_err = 'FORBIDDEN',
    format('688 H: expected FORBIDDEN, got %s', v_err);
  BEGIN
    v := public.radar_set_rule('order_pending_unconfirmed', 'ops', 'act en', 'act ar', false, true);
    v_err := 'NO ERROR';
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM;
  END;
  ASSERT v_err = 'FORBIDDEN',
    format('688 I: expected FORBIDDEN, got %s', v_err);

  -- ─── J. owner radar write still works (control) ───────────────────────
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  v := public.radar_set_threshold('order_pending_unconfirmed', 6, 12, true);
  ASSERT v->>'ok' = 'true',
    format('688 J: owner set_threshold failed: %s', v);

  -- ─── K. SETTINGS_EDIT admin sets the cancel suspension days ───────────
  PERFORM set_config('request.jwt.claim.sub', a1::text, true);
  v_days := public.set_cancel_suspension_days(7, 't688 test');
  ASSERT v_days = 7, format('688 K: expected 7, got %s', v_days);
  ASSERT (SELECT cancel_suspension_days FROM public.platform_settings WHERE id = 'default') = 7,
    '688 K: setting did not land';

  -- ─── L. ungranted admin refused with exactly the old message ──────────
  PERFORM set_config('request.jwt.claim.sub', a3::text, true);
  BEGIN
    v_days := public.set_cancel_suspension_days(8, 't688 test');
    v_err := 'NO ERROR';
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM;
  END;
  ASSERT v_err = 'Only the platform owner can change the cancellation suspension duration',
    format('688 L: wrong message: %s', v_err);

  -- ─── M. refusal setter: admin lands, ungranted refused ───────────────
  PERFORM set_config('request.jwt.claim.sub', a1::text, true);
  v_days := public.set_refusal_suspension_days(9, 't688 test');
  ASSERT v_days = 9, format('688 M: expected 9, got %s', v_days);
  PERFORM set_config('request.jwt.claim.sub', a3::text, true);
  BEGIN
    v_days := public.set_refusal_suspension_days(10, 't688 test');
    v_err := 'NO ERROR';
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM;
  END;
  ASSERT v_err = 'Only the platform owner can change the refusal suspension duration',
    format('688 M: wrong message: %s', v_err);

  -- ─── N. owner setter still works (control) ────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  v_days := public.set_cancel_suspension_days(11, 't688 test');
  ASSERT v_days = 11, format('688 N: expected 11, got %s', v_days);

  -- ─── O. bounds kept ───────────────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', a1::text, true);
  BEGIN
    v_days := public.set_cancel_suspension_days(0, 't688 test');
    v_err := 'NO ERROR';
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM;
  END;
  ASSERT v_err = 'Suspension duration must be between 1 and 365 days',
    format('688 O: wrong message: %s', v_err);

  -- ─── P. multi-region admin keeps access ───────────────────────────────
  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id)
    VALUES (r2,'T688-2','city','اختبار ٦٨٨-٢',NULL);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by)
    VALUES (a1, r2, 'descendants', o);
  INSERT INTO public.admin_permission_grants(admin_id, permission, region_id, granted_by)
    VALUES (a1, 'ANALYTICS_VIEW', r2, o),
           (a1, 'SETTINGS_EDIT', r2, o);
  PERFORM set_config('request.jwt.claim.sub', a1::text, true);
  v := public.radar_overview(60);
  ASSERT v->>'overall_level' IS NOT NULL AND v->'signals' IS NOT NULL,
    format('688 P: a multi-region admin lost radar_overview: %s', v);
  v_days := public.set_cancel_suspension_days(12, 't688 test');
  ASSERT v_days = 12,
    format('688 P: a multi-region admin lost the setter, got %s', v_days);

  PERFORM set_config('request.jwt.claim.sub', '', true);
END $$;

ROLLBACK;
