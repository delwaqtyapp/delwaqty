-- 1350: the merchant's appeal, and the admin's cancel that answers it.
--
-- Proves, in order: a waiver with no reason is refused and leaves nothing behind;
-- the refusal holds for an empty string, for whitespace and for NULL, because a
-- cancel nobody signed is the thing that makes the record useless later; a
-- non-admin cannot waive at all; an appeal with no words is refused; an appeal
-- with words opens one row, leaves the penalty outstanding, and a second appeal
-- for the same penalty is refused rather than queued twice; a merchant cannot
-- appeal another shop's penalty; the admin's waiver sets the state, the actor and
-- the note, cancels the open appeal that prompted it, and drops the row out of
-- the outstanding queue; the same row cannot be waived twice or waived after it
-- was collected; the attribution constraint refuses a waiver with no actor even
-- from a direct UPDATE; and the merchant's own reader reports the open appeal.
--
-- One case proves the region scope: an admin assigned region A is refused on a penalty in
-- region B and the row is unchanged, then an owner waives the same row so the refusal is
-- shown to be the scope rather than a fixture that could never be waived. That case has
-- not been executed anywhere yet; this file's other cases have run in CI on an earlier head.
--
-- Fixtures roll back.
BEGIN;

DO $$
DECLARE
  mo uuid := gen_random_uuid();   -- merchant owner
  mo2 uuid := gen_random_uuid();  -- a second shop's owner
  cu uuid := gen_random_uuid();   -- customer
  dr uuid := gen_random_uuid();   -- captain's user
  au uuid := gen_random_uuid();   -- admin, by the owner role
  dv uuid := gen_random_uuid();   -- captain
  m1 uuid := gen_random_uuid();
  m2 uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid();
  o2 uuid := gen_random_uuid();
  o3 uuid := gen_random_uuid();
  o4 uuid := gen_random_uuid();   -- p3's own order: 1338 makes (order_id, kind) unique
  p1 uuid := gen_random_uuid();   -- appealed, then waived
  p2 uuid := gen_random_uuid();   -- collected already
  p3 uuid := gen_random_uuid();   -- appeal left open for the reader check
  p4 uuid := gen_random_uuid();   -- the other shop's penalty
  v jsonb; st text; at text; who uuid; note text; ap uuid;
  au2 uuid := gen_random_uuid();  -- an admin scoped to one region, not an owner
  mo_b uuid := gen_random_uuid(); -- a shop owner in another region
  m_b uuid := gen_random_uuid();
  o_b uuid := gen_random_uuid();
  p_b uuid := gen_random_uuid();  -- outstanding, in the admin's non-region
  r_a uuid; r_b uuid;             -- the admin's region, and the penalty's
  pb_state text; pb_at text; pb_by text; pb_note text;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid'
    FROM unnest(ARRAY[mo,mo2,cu,dr,au]) x;
  -- on_auth_user_created (000_baseline:19451) already wrote these as customers,
  -- so the roles are set explicitly here; without it the admin door answers
  -- FORBIDDEN and the assertions about it prove nothing.
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid',
           CASE WHEN x = au THEN 'owner' ELSE 'customer' END,
           '1350 fixture', '+2010929'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[mo,mo2,cu,dr,au]) x ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner', user_type = 'owner', verification_status = 'approved'
   WHERE id = au;

  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open, delivery_fee, min_order,
                               latitude, longitude)
    VALUES (m1, mo, '1350 shop', 'active', true, 20, 20, 30.00000000, 31.00000000),
           (m2, mo2, '1350 other shop', 'active', true, 20, 20, 30.00000000, 31.00000000);

  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active,
                             accepts_deliveries, service_types, max_delivery_distance_km,
                             max_weight_kg, current_latitude, current_longitude, location_updated_at)
    VALUES (dv, dr, '1350 captain', 'approved', true, true, true, ARRAY['parcel']::text[],
            15, 20, 30.01000000, 31.01000000, now());

  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status,
                            payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o1, cu, m1, '1350 shop', dv, 'delivering', 'pending', 'cash', 100, 20, 120),
           (o2, cu, m1, '1350 shop', dv, 'delivering', 'pending', 'cash', 100, 20, 120),
           (o3, cu, m2, '1350 other shop', dv, 'delivering', 'pending', 'cash', 100, 20, 120),
           (o4, cu, m1, '1350 shop', dv, 'delivering', 'pending', 'cash', 100, 20, 120);

  INSERT INTO public.merchant_penalties(id, merchant_id, order_id, driver_id, kind, amount,
                                        captain_share, platform_share, reason)
    VALUES (p1, m1, o1, dv, 'cancel_after_captain_arrival', 20, 15, 5, '1350 fixture'),
           (p2, m1, o2, dv, 'cancel_after_captain_arrival', 20, 15, 5, '1350 fixture'),
           (p3, m1, o4, dv, 'cancel_after_captain_arrival', 20, 15, 5, '1350 fixture'),
           (p4, m2, o3, dv, 'cancel_after_captain_arrival', 20, 15, 5, '1350 fixture');
  UPDATE public.merchant_penalties
     SET state = 'collected', collected_at = now(), collected_from = 'manual'
   WHERE id = p2;

  -- ── 1. the merchant's door refuses words that are not words ───────────────
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_appeal_penalty(p1, '');
  ASSERT (v->>'code') = 'REASON_REQUIRED',
    '1350: an appeal with no words must be refused as REASON_REQUIRED, got '||coalesce(v->>'code','null');
  v := public.merchant_appeal_penalty(p1, '   ');
  ASSERT (v->>'code') = 'REASON_REQUIRED',
    '1350: an appeal of whitespace is not an appeal, got '||coalesce(v->>'code','null');
  v := public.merchant_appeal_penalty(p1, NULL);
  ASSERT (v->>'code') = 'REASON_REQUIRED',
    '1350: a NULL reason must be refused rather than stored as nothing, got '||coalesce(v->>'code','null');
  PERFORM set_config('role', 'none', true);  -- base tables: read as owner, not as authenticated
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchant_penalty_appeals WHERE penalty_id = p1),
    '1350: a refused appeal must not leave a row behind';
  PERFORM set_config('role', 'none', true);

  -- ── 2. an appeal with words opens one row and clears nothing ──────────────
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_appeal_penalty(p1, '  the captain arrived after I closed  ');
  ASSERT (v->>'ok') = 'true' AND (v->>'code') = 'APPEAL_OPENED',
    '1350: a real appeal must open, got '||coalesce(v->>'code','null');
  ap := (v->>'appeal_id')::uuid;
  PERFORM set_config('role', 'none', true);  -- base tables: read as owner, not as authenticated
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = p1) = 'outstanding',
    '1350: appealing must not clear the penalty; it puts it in front of an admin';
  PERFORM set_config('role', 'none', true);  -- base tables: read as owner, not as authenticated
  ASSERT (SELECT reason FROM public.merchant_penalty_appeals WHERE id = ap)
           = 'the captain arrived after I closed',
    '1350: the appeal must keep the merchant''s own words, trimmed of the padding he typed';
  v := public.merchant_appeal_penalty(p1, 'the same complaint again');
  ASSERT (v->>'code') = 'APPEAL_ALREADY_OPEN',
    '1350: a second open appeal on one penalty must be refused, got '||coalesce(v->>'code','null');
  PERFORM set_config('role', 'none', true);  -- base tables: read as owner, not as authenticated
  ASSERT (SELECT count(*) FROM public.merchant_penalty_appeals WHERE penalty_id = p1) = 1,
    '1350: the refused second appeal must not be queued behind the first';
  -- ── 3. and it cannot reach another shop's penalty ─────────────────────────
  v := public.merchant_appeal_penalty(p4, 'not my shop');
  ASSERT (v->>'code') = 'NOT_FOUND',
    '1350: another shop''s penalty must answer NOT_FOUND, got '||coalesce(v->>'code','null');
  PERFORM set_config('role', 'none', true);

  -- ── 4. the admin's cancel refuses to be anonymous ────────────────────────
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_waive_merchant_penalty(p1, 'a merchant is not an admin');
  ASSERT (v->>'code') = 'FORBIDDEN',
    '1350: a merchant must not waive a penalty, got '||coalesce(v->>'code','null');
  PERFORM set_config('role', 'none', true);

  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_waive_merchant_penalty(p1, '');
  ASSERT (v->>'code') = 'REASON_REQUIRED',
    '1350: a waiver with no reason must be refused as REASON_REQUIRED, got '||coalesce(v->>'code','null');
  v := public.admin_waive_merchant_penalty(p1, '     ');
  ASSERT (v->>'code') = 'REASON_REQUIRED',
    '1350: a waiver of whitespace is not a reason, got '||coalesce(v->>'code','null');
  v := public.admin_waive_merchant_penalty(p1, NULL);
  ASSERT (v->>'code') = 'REASON_REQUIRED',
    '1350: a NULL waiver reason must be refused, got '||coalesce(v->>'code','null');
  PERFORM set_config('role', 'none', true);  -- base tables: read as owner, not as authenticated
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = p1) = 'outstanding',
    '1350: a refused waiver must leave the penalty exactly as it was';
  PERFORM set_config('role', 'none', true);  -- base tables: read as owner, not as authenticated
  ASSERT (SELECT waived_at IS NULL AND waived_by IS NULL AND waive_note IS NULL
            FROM public.merchant_penalties WHERE id = p1),
    '1350: a refused waiver must not stamp the row as waived';
  PERFORM set_config('role', 'none', true);  -- base tables: read as owner, not as authenticated
  ASSERT (SELECT state FROM public.merchant_penalty_appeals WHERE id = ap) = 'open',
    '1350: a refused waiver must not answer the appeal';

  -- ── 5. a waiver with a reason is attributed and answers the appeal ────────
  v := public.admin_waive_merchant_penalty(p1, '  the shop was closed, the captain was early  ');
  ASSERT (v->>'ok') = 'true',
    '1350: a waiver with a reason must succeed, got '||coalesce(v->>'code','null');
  SELECT state, waived_by, waive_note INTO st, who, note
    FROM public.merchant_penalties WHERE id = p1;
  ASSERT st = 'waived', '1350: the penalty must be waived, got '||coalesce(st,'null');
  ASSERT who = au, '1350: the waiver must name the admin who signed it';
  ASSERT note = 'the shop was closed, the captain was early',
    '1350: the waiver must keep the admin''s own words, trimmed, got '||coalesce(note,'null');
  PERFORM set_config('role', 'none', true);  -- base tables: read as owner, not as authenticated
  ASSERT (SELECT state FROM public.merchant_penalty_appeals WHERE id = ap) = 'cancelled',
    '1350: the appeal the waiver answered must not stay open, got '
    ||coalesce((SELECT state FROM public.merchant_penalty_appeals WHERE id = ap),'null');
  PERFORM set_config('role', 'none', true);  -- base tables: read as owner, not as authenticated
  ASSERT (SELECT decided_by FROM public.merchant_penalty_appeals WHERE id = ap) = au,
    '1350: the cancelled appeal must record who cancelled it';
  PERFORM set_config('role', 'none', true);  -- base tables: read as owner, not as authenticated
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchant_penalties_outstanding WHERE id = p1),
    '1350: a waived penalty must leave the outstanding queue';

  -- ── 6. and it cannot be done twice, or after the money moved ──────────────
  v := public.admin_waive_merchant_penalty(p1, 'waiving it again');
  ASSERT (v->>'code') = 'ALREADY_WAIVED',
    '1350: waiving a waived penalty must be refused, got '||coalesce(v->>'code','null');
  v := public.admin_waive_merchant_penalty(p2, 'this one was collected');
  ASSERT (v->>'code') = 'ALREADY_COLLECTED',
    '1350: a collected penalty must not be waivable, got '||coalesce(v->>'code','null');
  PERFORM set_config('role', 'none', true);  -- base tables: read as owner, not as authenticated
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = p2) = 'collected',
    '1350: the refused waiver must not rewrite a collected row';
  PERFORM set_config('role', 'none', true);

  -- ── 7. the attribution is a constraint, not a convention ──────────────────
  BEGIN
    UPDATE public.merchant_penalties SET state = 'waived', waived_at = now() WHERE id = p3;
    RAISE EXCEPTION '1350: a waived row with no actor was accepted; a waiver nobody signed is not attributable';
  EXCEPTION WHEN check_violation THEN
    NULL;
  END;

  -- ── 8. the merchant's own reader says an appeal is open ───────────────────
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_appeal_penalty(p3, 'the customer cancelled before I accepted');
  ASSERT (v->>'ok') = 'true',
    '1350: the fixture appeal for the reader check must open, got '||coalesce(v->>'code','null');
  SELECT appeal_state INTO at FROM public.merchant_my_penalties(50) WHERE id = p3;
  ASSERT at = 'open',
    '1350: merchant_my_penalties must report the open appeal, got '||coalesce(at,'null');
  SELECT appeal_state INTO at FROM public.merchant_my_penalties(50) WHERE id = p2;
  ASSERT at IS NULL,
    '1350: a penalty nobody appealed must report no appeal state, got '||coalesce(at,'null');
  PERFORM set_config('role', 'none', true);

  -- ── 9. a scoped admin cannot waive another region's penalty ───────────────
  --
  -- The guard in front of the write is 361's _admin_scope_allows on the penalty's
  -- own merchant region. Every other case in this file drives an owner, and
  -- _admin_scope_allows returns true for an owner by design, so those cases prove
  -- only that the owner path still works. This one proves the refusal: an admin
  -- whose assignment covers region A is refused on a penalty in region B, and the
  -- row is unchanged afterwards. A guard that returns the right word after moving
  -- the money is not a guard, so the second assertion is the one that matters.
  SELECT id INTO r_a FROM public.regions WHERE is_active ORDER BY id LIMIT 1;
  SELECT id INTO r_b FROM public.regions WHERE is_active AND id <> r_a ORDER BY id LIMIT 1;
  ASSERT r_a IS NOT NULL AND r_b IS NOT NULL,
    '1350: the scope case needs two active regions and this database has fewer';

  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid'
    FROM unnest(ARRAY[au2,mo_b]) x;
  INSERT INTO public.users(id,email,role,full_name,phone,region_id)
    VALUES (au2, au2::text||'@example.invalid', 'admin', '1350 scoped admin', '+20109280001', r_a),
           (mo_b, mo_b::text||'@example.invalid', 'customer', '1350 region B shop', '+20109280002', r_b)
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, region_id = EXCLUDED.region_id;
  -- _is_active_admin_uid (000_baseline) needs an active admin_management row for a
  -- role='admin' user; without it is_admin() is false and the door refuses for the
  -- wrong reason, which would make this case prove nothing.
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active)
    VALUES (au2, au, true) ON CONFLICT (admin_id) DO UPDATE SET is_active = true;
  INSERT INTO public.admin_region_assignments(admin_id, region_id)
    VALUES (au2, r_a) ON CONFLICT (admin_id, region_id) DO NOTHING;

  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open, delivery_fee, min_order,
                               latitude, longitude)
    VALUES (m_b, mo_b, '1350 region B shop', 'active', true, 20, 20, 30.00000000, 31.00000000);
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status,
                            payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o_b, cu, m_b, '1350 region B shop', dv, 'delivering', 'pending', 'cash', 100, 20, 120);
  INSERT INTO public.merchant_penalties(id, merchant_id, order_id, driver_id, kind, amount,
                                        captain_share, platform_share, reason)
    VALUES (p_b, m_b, o_b, dv, 'cancel_after_captain_arrival', 20, 15, 5, '1350 region scope fixture');

  PERFORM set_config('request.jwt.claim.sub', au2::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_waive_merchant_penalty(p_b, 'region scope probe');
  ASSERT (v->>'ok') = 'false' AND (v->>'code') = 'FORBIDDEN',
    '1350: an admin assigned region A must be refused on a region-B penalty, got '||coalesce(v->>'code','null');
  PERFORM set_config('role', 'none', true);
  SELECT state, waived_at::text, waived_by::text, waive_note
    INTO pb_state, pb_at, pb_by, pb_note
    FROM public.merchant_penalties WHERE id = p_b;
  ASSERT pb_state = 'outstanding' AND pb_at IS NULL AND pb_by IS NULL AND pb_note IS NULL,
    '1350: the refused waiver must leave the row untouched, got state='||coalesce(pb_state,'null')
      ||' waived_at='||coalesce(pb_at,'null')||' waived_by='||coalesce(pb_by,'null');

  -- The same row through an owner, so the refusal above is the region scope and not a
  -- fixture that could never have been waived at all.
  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_waive_merchant_penalty(p_b, 'owner waives the same row');
  ASSERT (v->>'ok') = 'true' AND (v->>'code') = 'WAIVED',
    '1350: an owner must waive the row the scoped admin was refused, got '||coalesce(v->>'code','null');
  PERFORM set_config('role', 'none', true);

  RAISE NOTICE '1350 test: all assertions passed';
END $$;

ROLLBACK;
