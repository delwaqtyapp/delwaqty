-- Run after migrations 803 and 815. Everything is rolled back.
--
-- The admin branch of update_service_booking_status can never carry a
-- p_final_price: a caller who is not the provider is refused with
-- PRICE_PROVIDER_ONLY before the UPDATE. So before 815 every admin status
-- change wrote NULL into the audit row's new_final_price while the row it
-- describes kept its own price. 815 records the stored value.
--
-- Two cases, both as the owner so no grant fixture is needed: a booking that
-- already holds a price (the defect: the audit row said NULL), and a booking
-- with no price (the stored value is NULL, and the audit row has to say so
-- rather than invent one).
BEGIN;

INSERT INTO auth.users(id, email) VALUES
 ('81500000-0000-4000-8000-0000000000c1','815-customer@815.invalid'),
 ('8a23b719-a923-4a18-bd6e-04972097fb4b','815-owner@815.invalid')
ON CONFLICT (id) DO NOTHING;
UPDATE public.users SET role='owner'
 WHERE id='8a23b719-a923-4a18-bd6e-04972097fb4b' AND role IS DISTINCT FROM 'owner';

INSERT INTO public.service_providers(id, user_id, name, category_type, is_available)
VALUES ('81500000-0000-4000-8000-0000000000f1','81500000-0000-4000-8000-0000000000c1','815 Provider','plumbing',true);

INSERT INTO public.service_bookings(id, user_id, provider_id, provider_name, category_type, scheduled_date, scheduled_time, status, estimated_price)
VALUES
 ('81500000-0000-4000-8000-0000000000b1','81500000-0000-4000-8000-0000000000c1',
  '81500000-0000-4000-8000-0000000000f1','815 Provider','plumbing',current_date,'10:00','pending',100),
 ('81500000-0000-4000-8000-0000000000b2','81500000-0000-4000-8000-0000000000c1',
  '81500000-0000-4000-8000-0000000000f1','815 Provider','plumbing',current_date,'11:00','pending',100);

-- The insert trigger normalizes final_price to NULL on every new booking, so the
-- priced fixture is priced by an UPDATE from this script's own role, the way the
-- provider's completion would leave it.
UPDATE public.service_bookings SET final_price = 150 WHERE id = '81500000-0000-4000-8000-0000000000b1';

DO $$
DECLARE
  v_owner uuid := '8a23b719-a923-4a18-bd6e-04972097fb4b';
  v_b1 uuid := '81500000-0000-4000-8000-0000000000b1';
  v_b2 uuid := '81500000-0000-4000-8000-0000000000b2';
  v_res jsonb;
  v_audit numeric;
  v_stored numeric;
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_owner,'role','authenticated')::text, true);

  -- A booking that holds a price: the audit row must carry it, not NULL.
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_res := public.update_service_booking_status(v_b1,'cancelled',NULL);
  EXECUTE 'RESET ROLE';
  ASSERT v_res->>'ok' = 'true',
    format('815 FAIL: the owner could not cancel a priced booking (%s)', v_res::text);

  SELECT final_price INTO v_stored FROM public.service_bookings WHERE id = v_b1;
  ASSERT v_stored = 150, format('815 FAIL: the stored price moved (%s)', v_stored);

  SELECT (after->>'new_final_price')::numeric INTO v_audit
    FROM public.audit_log
   WHERE action = 'SERVICE_BOOKING_STATUS_CHANGED' AND resource_id = v_b1::text;
  ASSERT v_audit IS NOT DISTINCT FROM v_stored,
    format('815 FAIL: the audit row recorded new_final_price %s for a booking whose stored price is %s',
           coalesce(v_audit::text,'NULL'), coalesce(v_stored::text,'NULL'));
  ASSERT EXISTS (SELECT 1 FROM public.audit_log
                  WHERE action = 'SERVICE_BOOKING_STATUS_CHANGED' AND resource_id = v_b1::text
                    AND after ? 'new_final_price'),
    '815 FAIL: the audit row has no new_final_price field at all';

  -- A booking with no price: the audit row says NULL because the row says NULL.
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_res := public.update_service_booking_status(v_b2,'cancelled',NULL);
  EXECUTE 'RESET ROLE';
  ASSERT v_res->>'ok' = 'true',
    format('815 FAIL: the owner could not cancel an unpriced booking (%s)', v_res::text);

  SELECT final_price INTO v_stored FROM public.service_bookings WHERE id = v_b2;
  SELECT (after->>'new_final_price')::numeric INTO v_audit
    FROM public.audit_log
   WHERE action = 'SERVICE_BOOKING_STATUS_CHANGED' AND resource_id = v_b2::text;
  ASSERT v_stored IS NULL AND v_audit IS NULL,
    format('815 FAIL: an unpriced booking reported price %s (stored %s)',
           coalesce(v_audit::text,'NULL'), coalesce(v_stored::text,'NULL'));
END $$;

ROLLBACK;
