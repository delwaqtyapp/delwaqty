-- 1404: the merchant's appeal of an executed penalty, and the admin's
-- cancel that answers it (re-cut of #1750/1350 on the 1384 ground).
--
-- Proves, in order: an appeal with no words is refused and leaves nothing
-- behind; an appeal with words opens one row, leaves the penalty
-- outstanding, and a second appeal is refused rather than queued twice; a
-- merchant cannot appeal another shop's penalty, a penalty still awaiting
-- acknowledgement, or one already collected; collection refuses with
-- APPEAL_OPEN while an appeal is open and reaches the debit again once the
-- merchant withdraws it or an admin upholds it; a waiver with no reason is
-- refused, a non-admin cannot waive, an admin who is a party to the
-- penalty cannot waive it, and a scoped admin with the financial
-- permission waives inside his region and is refused outside it; a waiver
-- with a reason is attributed, cancels the open appeal, and drops the row
-- out of the outstanding queue; the same row cannot be waived twice or
-- after collection; the attribution constraint refuses a waiver with no
-- actor even from a direct UPDATE; the merchant's reader reports the open
-- appeal and keeps its 1384 columns; the admin list shows the waived row
-- with its cancelled appeal and still answers the 'review' queue.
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
  o4 uuid := gen_random_uuid();
  o5 uuid := gen_random_uuid();
  o6 uuid := gen_random_uuid();
  p1 uuid := gen_random_uuid();   -- appealed, then waived
  p2 uuid := gen_random_uuid();   -- collected already
  p3 uuid := gen_random_uuid();   -- appeal blocks settle, withdrawn, upheld
  p4 uuid := gen_random_uuid();   -- the other shop's penalty
  p5 uuid := gen_random_uuid();   -- still pending acknowledgement
  p6 uuid := gen_random_uuid();   -- disputed, for the review queue
  v jsonb; st text; at text; who uuid; note text; ap uuid;
  au2 uuid := gen_random_uuid();  -- an admin scoped to region A with the financial grant
  mo_b uuid := gen_random_uuid(); -- a shop owner in region B
  m_b uuid := gen_random_uuid();
  o_b uuid := gen_random_uuid();
  p_b uuid := gen_random_uuid();  -- outstanding, in region B
  m_a uuid := gen_random_uuid();  -- a shop in region A
  o_a uuid := gen_random_uuid();
  p_a uuid := gen_random_uuid();  -- outstanding, in region A
  r_a uuid; r_b uuid;
  pb_state text; pb_at text; pb_by text; pb_note text;
  m_party uuid := gen_random_uuid(); -- a shop owned by the owner-admin himself
  o_party uuid := gen_random_uuid();
  p_party uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid'
    FROM unnest(ARRAY[mo,mo2,cu,dr,au]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid',
           CASE WHEN x = au THEN 'owner' ELSE 'customer' END,
           '1404 fixture', '+2010939'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[mo,mo2,cu,dr,au]) x ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner', user_type = 'owner', verification_status = 'approved'
   WHERE id = au;

  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open, delivery_fee, min_order,
                               latitude, longitude)
    VALUES (m1, mo, '1404 shop', 'active', true, 20, 20, 30.00000000, 31.00000000),
           (m2, mo2, '1404 other shop', 'active', true, 20, 20, 30.00000000, 31.00000000);

  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active,
                             accepts_deliveries, service_types, max_delivery_distance_km,
                             max_weight_kg, current_latitude, current_longitude, location_updated_at)
    VALUES (dv, dr, '1404 captain', 'approved', true, true, true, ARRAY['parcel']::text[],
            15, 20, 30.01000000, 31.01000000, now());

  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status,
                            payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o1, cu, m1, '1404 shop', dv, 'delivering', 'pending', 'cash', 100, 20, 120),
           (o2, cu, m1, '1404 shop', dv, 'delivering', 'pending', 'cash', 100, 20, 120),
           (o3, cu, m2, '1404 other shop', dv, 'delivering', 'pending', 'cash', 100, 20, 120),
           (o4, cu, m1, '1404 shop', dv, 'delivering', 'pending', 'cash', 100, 20, 120),
           (o5, cu, m1, '1404 shop', dv, 'delivering', 'pending', 'cash', 100, 20, 120),
           (o6, cu, m1, '1404 shop', dv, 'delivering', 'pending', 'cash', 100, 20, 120);

  -- Executed penalties carry executed_at (1384's stamp constraint); the
  -- pending one carries its ack deadline.
  INSERT INTO public.merchant_penalties(id, merchant_id, order_id, driver_id, kind, amount,
                                        captain_share, platform_share, reason, state, executed_at)
    VALUES (p1, m1, o1, dv, 'cancel_after_captain_arrival', 20, 15, 5, '1404 fixture', 'outstanding', now()),
           (p2, m1, o2, dv, 'cancel_after_captain_arrival', 20, 15, 5, '1404 fixture', 'outstanding', now()),
           (p3, m1, o4, dv, 'cancel_after_captain_arrival', 20, 15, 5, '1404 fixture', 'outstanding', now()),
           (p4, m2, o3, dv, 'cancel_after_captain_arrival', 20, 15, 5, '1404 fixture', 'outstanding', now());
  INSERT INTO public.merchant_penalties(id, merchant_id, order_id, driver_id, kind, amount,
                                        captain_share, platform_share, reason, state, ack_deadline_at)
    VALUES (p5, m1, o5, dv, 'cancel_after_captain_arrival', 20, 15, 5, '1404 fixture', 'pending_ack', now() + interval '12 hours');
  INSERT INTO public.merchant_penalties(id, merchant_id, order_id, driver_id, kind, amount,
                                        captain_share, platform_share, reason, state, objected_at, objection_note)
    VALUES (p6, m1, o6, dv, 'cancel_after_captain_arrival', 20, 15, 5, '1404 fixture', 'disputed', now(), '1404 disputed fixture');
  UPDATE public.merchant_penalties
     SET state = 'collected', collected_at = now(), collected_from = 'manual'
   WHERE id = p2;

  -- ── 1. the merchant's door refuses words that are not words ───────────────
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_appeal_penalty(p1, '');
  ASSERT (v->>'code') = 'REASON_REQUIRED',
    '1404: an appeal with no words must be refused as REASON_REQUIRED, got '||coalesce(v->>'code','null');
  v := public.merchant_appeal_penalty(p1, '   ');
  ASSERT (v->>'code') = 'REASON_REQUIRED',
    '1404: an appeal of whitespace is not an appeal, got '||coalesce(v->>'code','null');
  v := public.merchant_appeal_penalty(p1, NULL);
  ASSERT (v->>'code') = 'REASON_REQUIRED',
    '1404: a NULL reason must be refused rather than stored as nothing, got '||coalesce(v->>'code','null');
  PERFORM set_config('role', 'none', true);
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchant_penalty_appeals WHERE penalty_id = p1),
    '1404: a refused appeal must not leave a row behind';

  -- ── 2. an appeal with words opens one row and clears nothing ──────────────
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_appeal_penalty(p1, '  the captain arrived after I closed  ');
  ASSERT (v->>'ok') = 'true' AND (v->>'code') = 'APPEAL_OPENED',
    '1404: a real appeal must open, got '||coalesce(v->>'code','null');
  ap := (v->>'appeal_id')::uuid;
  PERFORM set_config('role', 'none', true);
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = p1) = 'outstanding',
    '1404: appealing must not clear the penalty; it puts it in front of an admin';
  ASSERT (SELECT reason FROM public.merchant_penalty_appeals WHERE id = ap)
           = 'the captain arrived after I closed',
    '1404: the appeal must keep the merchant''s own words, trimmed of the padding he typed';
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_appeal_penalty(p1, 'the same complaint again');
  ASSERT (v->>'code') = 'APPEAL_ALREADY_OPEN',
    '1404: a second open appeal on one penalty must be refused, got '||coalesce(v->>'code','null');
  PERFORM set_config('role', 'none', true);
  ASSERT (SELECT count(*) FROM public.merchant_penalty_appeals WHERE penalty_id = p1) = 1,
    '1404: the refused second appeal must not be queued behind the first';

  -- ── 3. and it cannot reach another shop's penalty, a pending one, or a
  --       collected one ──────────────────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_appeal_penalty(p4, 'not my shop');
  ASSERT (v->>'code') = 'NOT_FOUND',
    '1404: another shop''s penalty must answer NOT_FOUND, got '||coalesce(v->>'code','null');
  v := public.merchant_appeal_penalty(p5, 'too early');
  ASSERT (v->>'code') = 'NOT_OUTSTANDING',
    '1404: a penalty still awaiting acknowledgement has the objection door, not the appeal, got '||coalesce(v->>'code','null');
  v := public.merchant_appeal_penalty(p2, 'already collected');
  ASSERT (v->>'code') = 'ALREADY_COLLECTED',
    '1404: a collected penalty must not be appealable, got '||coalesce(v->>'code','null');
  PERFORM set_config('role', 'none', true);

  -- ── 4. collection cannot run over an open appeal ──────────────────────────
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_appeal_penalty(p3, 'the customer cancelled before I accepted');
  ASSERT (v->>'ok') = 'true',
    '1404: the fixture appeal for the settle guard must open, got '||coalesce(v->>'code','null');
  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  v := public.admin_settle_merchant_penalty(p3, 'collecting over an open appeal');
  ASSERT (v->>'ok') = 'false' AND (v->>'code') = 'APPEAL_OPEN',
    '1404: settle must refuse with APPEAL_OPEN while an appeal is open, got '||coalesce(v->>'code','null');
  PERFORM set_config('role', 'none', true);
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = p3) = 'outstanding',
    '1404: the refused settle must leave the penalty outstanding';

  -- The merchant withdraws: settle reaches the debit again (which refuses
  -- INSURANCE_NOT_LIVE today), proving the guard - not the fixture - was
  -- what stopped it.
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_withdraw_penalty_appeal(p3);
  ASSERT (v->>'ok') = 'true' AND (v->>'code') = 'APPEAL_WITHDRAWN',
    '1404: the merchant must be able to withdraw his own appeal, got '||coalesce(v->>'code','null');
  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  v := public.admin_settle_merchant_penalty(p3, 'after withdrawal');
  ASSERT (v->>'code') = 'INSURANCE_NOT_LIVE',
    '1404: after withdrawal settle must reach the debit again, got '||coalesce(v->>'code','null');

  -- Appeal again; the admin upholds: settle unblocked the same way, and
  -- the penalty stands.
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  v := public.merchant_appeal_penalty(p3, 'appealing again after withdrawing');
  ASSERT (v->>'ok') = 'true',
    '1404: a withdrawn appeal must not bar a fresh one, got '||coalesce(v->>'code','null');
  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  v := public.admin_uphold_merchant_penalty_appeal(p3, 'the arrival evidence is clear');
  ASSERT (v->>'ok') = 'true' AND (v->>'code') = 'APPEAL_UPHELD',
    '1404: the admin must be able to uphold the penalty over the appeal, got '||coalesce(v->>'code','null');
  v := public.admin_settle_merchant_penalty(p3, 'after uphold');
  ASSERT (v->>'code') = 'INSURANCE_NOT_LIVE',
    '1404: after uphold settle must reach the debit again, got '||coalesce(v->>'code','null');
  PERFORM set_config('role', 'none', true);
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = p3) = 'outstanding',
    '1404: an upheld appeal leaves the penalty outstanding';
  -- Ordered by seq, not created_at: this whole file is one transaction,
  -- so every appeal shares a now() and a created_at ordering would be a
  -- coin flip (security HOLD B1 on #1957).
  ASSERT (SELECT state FROM public.merchant_penalty_appeals
           WHERE penalty_id = p3 ORDER BY seq DESC LIMIT 1) = 'upheld',
    '1404: the newest appeal on p3 must read upheld';

  -- ── 5. the admin's cancel refuses to be anonymous ────────────────────────
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_waive_merchant_penalty(p1, 'a merchant is not an admin');
  ASSERT (v->>'code') = 'FORBIDDEN',
    '1404: a merchant must not waive a penalty, got '||coalesce(v->>'code','null');

  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  v := public.admin_waive_merchant_penalty(p1, '');
  ASSERT (v->>'code') = 'REASON_REQUIRED',
    '1404: a waiver with no reason must be refused as REASON_REQUIRED, got '||coalesce(v->>'code','null');
  v := public.admin_waive_merchant_penalty(p1, '     ');
  ASSERT (v->>'code') = 'REASON_REQUIRED',
    '1404: a waiver of whitespace is not a reason, got '||coalesce(v->>'code','null');
  v := public.admin_waive_merchant_penalty(p1, NULL);
  ASSERT (v->>'code') = 'REASON_REQUIRED',
    '1404: a NULL waiver reason must be refused, got '||coalesce(v->>'code','null');
  PERFORM set_config('role', 'none', true);
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = p1) = 'outstanding',
    '1404: a refused waiver must leave the penalty exactly as it was';
  ASSERT (SELECT waived_at IS NULL AND waived_by IS NULL AND waive_note IS NULL
            FROM public.merchant_penalties WHERE id = p1),
    '1404: a refused waiver must not stamp the row as waived';
  ASSERT (SELECT state FROM public.merchant_penalty_appeals WHERE id = ap) = 'open',
    '1404: a refused waiver must not answer the appeal';

  -- ── 6. a waiver with a reason is attributed and answers the appeal ────────
  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_waive_merchant_penalty(p1, '  the shop was closed, the captain was early  ');
  ASSERT (v->>'ok') = 'true' AND (v->>'code') = 'WAIVED',
    '1404: a waiver with a reason must succeed, got '||coalesce(v->>'code','null');
  PERFORM set_config('role', 'none', true);
  SELECT state, waived_by, waive_note INTO st, who, note
    FROM public.merchant_penalties WHERE id = p1;
  ASSERT st = 'waived', '1404: the penalty must be waived, got '||coalesce(st,'null');
  ASSERT who = au, '1404: the waiver must name the admin who signed it';
  ASSERT note = 'the shop was closed, the captain was early',
    '1404: the waiver must keep the admin''s own words, trimmed, got '||coalesce(note,'null');
  ASSERT (SELECT state FROM public.merchant_penalty_appeals WHERE id = ap) = 'cancelled',
    '1404: the appeal the waiver answered must not stay open';
  ASSERT (SELECT decided_by FROM public.merchant_penalty_appeals WHERE id = ap) = au,
    '1404: the cancelled appeal must record who cancelled it';
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchant_penalties_outstanding WHERE id = p1),
    '1404: a waived penalty must leave the outstanding queue';

  -- ── 7. and it cannot be done twice, or after the money moved ──────────────
  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_waive_merchant_penalty(p1, 'waiving it again');
  ASSERT (v->>'code') = 'ALREADY_WAIVED',
    '1404: waiving a waived penalty must be refused, got '||coalesce(v->>'code','null');
  v := public.admin_waive_merchant_penalty(p2, 'this one was collected');
  ASSERT (v->>'code') = 'ALREADY_COLLECTED',
    '1404: a collected penalty must not be waivable, got '||coalesce(v->>'code','null');
  v := public.admin_waive_merchant_penalty(p5, 'still pending');
  ASSERT (v->>'code') = 'NOT_OUTSTANDING',
    '1404: a pending penalty is cancelled through decide''s reject, not the waiver, got '||coalesce(v->>'code','null');
  PERFORM set_config('role', 'none', true);
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = p2) = 'collected',
    '1404: the refused waiver must not rewrite a collected row';

  -- ── 8. the attribution is a constraint, not a convention ──────────────────
  BEGIN
    UPDATE public.merchant_penalties SET state = 'waived', waived_at = now() WHERE id = p3;
    RAISE EXCEPTION '1404: a waived row with no actor was accepted; a waiver nobody signed is not attributable';
  EXCEPTION WHEN check_violation THEN
    NULL;
  END;

  -- ── 9. the merchant's own reader says an appeal is open, and keeps its
  --       1384 columns ───────────────────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_appeal_penalty(p3, 'one more appeal for the reader check');
  ASSERT (v->>'ok') = 'true',
    '1404: the fixture appeal for the reader check must open, got '||coalesce(v->>'code','null');
  SELECT appeal_state INTO at FROM public.merchant_my_penalties(50) WHERE id = p3;
  ASSERT at = 'open',
    '1404: merchant_my_penalties must report the open appeal, got '||coalesce(at,'null');
  SELECT appeal_state INTO at FROM public.merchant_my_penalties(50) WHERE id = p2;
  ASSERT at IS NULL,
    '1404: a penalty nobody appealed must report no appeal state, got '||coalesce(at,'null');
  SELECT state INTO st FROM public.merchant_my_penalties(50) WHERE id = p5 AND ack_deadline_at IS NOT NULL;
  ASSERT st = 'pending_ack',
    '1404: the reader must keep its 1384 columns, got '||coalesce(st,'null');
  PERFORM set_config('role', 'none', true);

  -- ── 10. the admin list shows the waiver and its appeal, and still
  --        answers the review queue ──────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role', 'authenticated', true);
  SELECT appeal_state INTO at FROM public.admin_list_merchant_penalties('waived', 50) WHERE id = p1;
  ASSERT at = 'cancelled',
    '1404: the admin list must show the waived row with its cancelled appeal, got '||coalesce(at,'null');
  SELECT state INTO st FROM public.admin_list_merchant_penalties('review', 50) WHERE id = p6;
  ASSERT st = 'disputed',
    '1404: the review queue must still carry the disputed fixture, got '||coalesce(st,'null');
  PERFORM set_config('role', 'none', true);

  -- ── 11. a party to the penalty cannot waive it ────────────────────────────
  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open, delivery_fee, min_order,
                               latitude, longitude)
    VALUES (m_party, au, '1404 party shop', 'active', true, 20, 20, 30.00000000, 31.00000000);
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status,
                            payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o_party, cu, m_party, '1404 party shop', dv, 'delivering', 'pending', 'cash', 100, 20, 120);
  INSERT INTO public.merchant_penalties(id, merchant_id, order_id, driver_id, kind, amount,
                                        captain_share, platform_share, reason, state, executed_at)
    VALUES (p_party, m_party, o_party, dv, 'cancel_after_captain_arrival', 20, 15, 5, '1404 party fixture', 'outstanding', now());
  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_waive_merchant_penalty(p_party, 'waiving my own shop''s debt');
  ASSERT (v->>'code') = 'PARTY_FORBIDDEN',
    '1404: the shop''s owner must not waive his own penalty, got '||coalesce(v->>'code','null');
  PERFORM set_config('role', 'none', true);
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = p_party) = 'outstanding',
    '1404: the party refusal must leave the row outstanding';

  -- ── 12. a scoped admin waives inside his region only ──────────────────────
  SELECT id INTO r_a FROM public.regions WHERE is_active ORDER BY id LIMIT 1;
  SELECT id INTO r_b FROM public.regions WHERE is_active AND id <> r_a ORDER BY id LIMIT 1;
  ASSERT r_a IS NOT NULL AND r_b IS NOT NULL,
    '1404: the scope case needs two active regions and this database has fewer';
  -- 1449: the two regions this block picks are real ones, so the shops are given boundaries of their own
  -- in empty ocean and stood inside them. Before 1449 the shops sat at (30, 31) and belonged to region A
  -- only because shop A's OWNER was stored there; the shop's own point now decides, and it has to decide
  -- the same thing the test means or the block proves nothing.
  INSERT INTO public.geo_admin_boundaries(region_id, level, geometry, source, source_ref)
    VALUES (r_a, 2, ST_Multi(ST_MakeEnvelope(43.999, -34.001, 44.001, -33.999, 4326)), 'zz1449', 'zz1449-1404a'),
           (r_b, 2, ST_Multi(ST_MakeEnvelope(44.999, -35.001, 45.001, -34.999, 4326)), 'zz1449', 'zz1449-1404b');

  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid'
    FROM unnest(ARRAY[au2,mo_b]) x;
  INSERT INTO public.users(id,email,role,full_name,phone,region_id)
    VALUES (au2, au2::text||'@example.invalid', 'admin', '1404 scoped admin', '+20109380001', r_a),
           (mo_b, mo_b::text||'@example.invalid', 'customer', '1404 region B shop', '+20109380002', r_b)
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, region_id = EXCLUDED.region_id;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active)
    VALUES (au2, au, true) ON CONFLICT (admin_id) DO UPDATE SET is_active = true;
  INSERT INTO public.admin_region_assignments(admin_id, region_id)
    VALUES (au2, r_a) ON CONFLICT (admin_id, region_id) DO NOTHING;
  -- The financial grant, scoped to region A: with it, the refusal on the
  -- region-B row is the scope speaking, not a missing permission.
  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by, region_id)
    VALUES (au2, 'FINANCIAL_SETTLEMENT_APPROVE', au, r_a);

  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open, delivery_fee, min_order,
                               latitude, longitude)
    VALUES (m_b, mo_b, '1404 region B shop', 'active', true, 20, 20, -35.00000000, 45.00000000),
           (m_a, mo, '1404 region A shop', 'active', true, 20, 20, -34.00000000, 44.00000000);
  -- 1449: the shop's region is the shop's own point, so shop A stands inside A's boundary and shop B
  -- inside B's. The owner's stored region is no longer what an authority door reads.
  UPDATE public.users SET region_id = r_a WHERE id = mo;
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status,
                            payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o_b, cu, m_b, '1404 region B shop', dv, 'delivering', 'pending', 'cash', 100, 20, 120),
           (o_a, cu, m_a, '1404 region A shop', dv, 'delivering', 'pending', 'cash', 100, 20, 120);
  INSERT INTO public.merchant_penalties(id, merchant_id, order_id, driver_id, kind, amount,
                                        captain_share, platform_share, reason, state, executed_at)
    VALUES (p_b, m_b, o_b, dv, 'cancel_after_captain_arrival', 20, 15, 5, '1404 region scope fixture', 'outstanding', now()),
           (p_a, m_a, o_a, dv, 'cancel_after_captain_arrival', 20, 15, 5, '1404 region scope fixture', 'outstanding', now());

  PERFORM set_config('request.jwt.claim.sub', au2::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_waive_merchant_penalty(p_b, 'region scope probe');
  ASSERT (v->>'ok') = 'false' AND (v->>'code') = 'FORBIDDEN',
    '1404: an admin assigned region A must be refused on a region-B penalty, got '||coalesce(v->>'code','null');
  PERFORM set_config('role', 'none', true);
  SELECT state, waived_at::text, waived_by::text, waive_note
    INTO pb_state, pb_at, pb_by, pb_note
    FROM public.merchant_penalties WHERE id = p_b;
  ASSERT pb_state = 'outstanding' AND pb_at IS NULL AND pb_by IS NULL AND pb_note IS NULL,
    '1404: the refused waiver must leave the row untouched, got state='||coalesce(pb_state,'null');

  -- Inside his region, with the grant, the same admin waives: the refusal
  -- above was the scope, not a fixture that could never be waived.
  PERFORM set_config('request.jwt.claim.sub', au2::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_waive_merchant_penalty(p_a, 'inside my region');
  ASSERT (v->>'ok') = 'true' AND (v->>'code') = 'WAIVED',
    '1404: the scoped admin must waive inside his region, got '||coalesce(v->>'code','null');

  -- And an owner waives the region-B row the scoped admin was refused.
  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  v := public.admin_waive_merchant_penalty(p_b, 'owner waives the same row');
  ASSERT (v->>'ok') = 'true' AND (v->>'code') = 'WAIVED',
    '1404: an owner must waive the row the scoped admin was refused, got '||coalesce(v->>'code','null');
  PERFORM set_config('role', 'none', true);

  RAISE NOTICE '1404 test: all assertions passed';
END $$;

ROLLBACK;
