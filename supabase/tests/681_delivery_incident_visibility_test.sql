-- Run after 681. Fixtures rolled back.
-- Verifies (R4-CAP-08):
--   A. a captain reports a problem and the report is stored (ok:true);
--   B. the reporter reads his own report back through the RPC, with
--      kind/note/status;
--   C. another captain sees nothing through the RPC;
--   D. the owner is notified about the new report (incident-<id> key);
--   E. the reporter reads his own row directly from the table (the
--      policy + grant), while another captain reads zero rows.

BEGIN;

DO $$
DECLARE
  c uuid := gen_random_uuid();   -- customer
  u1 uuid := gen_random_uuid();  -- driver 1 (reporter)
  u2 uuid := gen_random_uuid();  -- driver 2 (not the reporter)
  o_user uuid := gen_random_uuid(); -- owner
  d1 uuid := gen_random_uuid();
  d2 uuid := gen_random_uuid();
  v1 uuid := gen_random_uuid();
  m_user uuid := gen_random_uuid();
  m uuid := gen_random_uuid();
  o uuid := gen_random_uuid();
  r uuid := gen_random_uuid();
  a jsonb;
  v_inc uuid;
  v_items jsonb;
  v_n int;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (c,c::text||'@example.invalid'),(m_user,m_user::text||'@example.invalid'),
    (u1,u1::text||'@example.invalid'),(u2,u2::text||'@example.invalid'),
    (o_user,o_user::text||'@example.invalid');
  INSERT INTO public.users(id,email,language,role) VALUES
    (c,c::text||'@example.invalid','ar','customer'),
    (m_user,m_user::text||'@example.invalid','ar','merchant'),
    (u1,u1::text||'@example.invalid','ar','driver'),
    (u2,u2::text||'@example.invalid','ar','driver'),
    (o_user,o_user::text||'@example.invalid','ar','owner')
    ON CONFLICT(id) DO UPDATE SET language = excluded.language,
                                  role = excluded.role;
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,current_latitude,current_longitude)
    VALUES
    (d1,u1,'681 driver one','online',true,true,true,30,31),
    (d2,u2,'681 driver two','online',true,true,true,30,31);
  INSERT INTO public.vehicles(id,driver_id,category,plate_number,is_active)
    VALUES (v1,d1,'motorcycle','681-1',true);
  UPDATE public.drivers SET active_vehicle_id=v1, location_updated_at=now() WHERE id=d1;
  INSERT INTO public.merchants(id,name,owner_user_id,latitude,longitude)
    VALUES (m,'681 merchant',m_user,30,31);
  INSERT INTO public.orders(id,user_id,merchant_id,subtotal,total_amount,delivery_fee,delivery_latitude,delivery_longitude,payment_method,status,dispatch_status)
    VALUES (o,c,m,100,120,20,30.001,31.001,'cash','ready','OFFERED');
  INSERT INTO public.rides(id,rider_id,driver_id,order_id,merchant_id,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude,status,payment_method,service_type)
    VALUES (r,c,d1,o,m,30,31,30.001,31.001,'matched','cash','courier');

  -- A: the reporter files the report.
  PERFORM pg_temp.as_user(u1);
  a := public.report_delivery_incident(r, 'breakdown', 'engine stopped');
  IF (a->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '681 A: report failed: %', a; END IF;
  v_inc := (a->>'incident_id')::uuid;

  -- B: the reporter reads it back through the RPC.
  v_items := public.get_my_delivery_incidents();
  IF jsonb_array_length(v_items) <> 1 THEN RAISE EXCEPTION '681 B: reporter must see exactly his report, got %', v_items; END IF;
  IF v_items->0->>'kind' <> 'breakdown' THEN RAISE EXCEPTION '681 B: kind mismatch, got %', v_items; END IF;
  IF v_items->0->>'note' <> 'engine stopped' THEN RAISE EXCEPTION '681 B: note mismatch, got %', v_items; END IF;
  IF v_items->0->>'status' <> 'open' THEN RAISE EXCEPTION '681 B: status must be open, got %', v_items; END IF;

  -- C: another captain sees nothing through the RPC.
  PERFORM pg_temp.as_user(u2);
  v_items := public.get_my_delivery_incidents();
  IF v_items <> '[]'::jsonb THEN RAISE EXCEPTION '681 C: non-reporter must see no reports, got %', v_items; END IF;

  -- D: the owner was notified about the new report.
  IF NOT EXISTS (SELECT 1 FROM public.notifications
                  WHERE user_id = o_user
                    AND idempotency_key = 'incident-' || v_inc::text) THEN
    RAISE EXCEPTION '681 D: owner got no incident notice';
  END IF;

  -- E: direct table read — reporter sees his row, another captain none.
  PERFORM set_config('role','authenticated',true);
  PERFORM pg_temp.as_user(u1);
  SELECT count(*) INTO v_n FROM public.delivery_incidents WHERE id = v_inc;
  IF v_n <> 1 THEN RAISE EXCEPTION '681 E: reporter must read his own row, got %', v_n; END IF;
  PERFORM pg_temp.as_user(u2);
  SELECT count(*) INTO v_n FROM public.delivery_incidents WHERE id = v_inc;
  IF v_n <> 0 THEN RAISE EXCEPTION '681 E: non-reporter must read zero rows, got %', v_n; END IF;
  PERFORM set_config('role','none',true);
END $$;

ROLLBACK;
