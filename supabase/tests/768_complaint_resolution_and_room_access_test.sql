-- Run after migration 768. Fixtures rolled back.
--   C.  resolve_complaint: only an admin, only resolved/rejected, a note is
--       required, it stamps status + note + resolved_at, it refuses a second
--       close, it notifies the complainant, and the complainant can read the
--       outcome on their own row.
--   J.  order_chat_join_admin takes every room of the order, including a
--       delivery room that is no longer active, and stamps the taker on each.
--   M.  Read access: before the join a country admin reads 0 messages from the
--       delivery room; after the join it reads them. An order with no open
--       complaint stays invisible even to a country admin (the restrictive
--       order-room gate is not simply open to admins).
--   A.  assign_complaint stamps chat_rooms.assigned_admin_id.
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub',u,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

CREATE FUNCTION pg_temp.must_fail(stmt text, label text, st text DEFAULT 'P0001') RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  BEGIN
    EXECUTE stmt;
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE <> st THEN
      RAISE EXCEPTION 'wrong error for %: got % (%), expected %', label, SQLSTATE, SQLERRM, st;
    END IF;
    RETURN;
  END;
  RAISE EXCEPTION 'expected failure but succeeded: %', label;
END $f$;

DO $$
DECLARE
  o    uuid := gen_random_uuid();   -- owner
  a1   uuid := gen_random_uuid();   -- country admin: resolves and joins
  a2   uuid := gen_random_uuid();   -- inactive admin (resolve negative)
  c1   uuid := gen_random_uuid();   -- complainant / customer
  d1   uuid := gen_random_uuid();   -- captain in the delivery room
  m1   uuid := gen_random_uuid();   -- merchant
  od1  uuid := gen_random_uuid();   -- order with an open complaint
  od2  uuid := gen_random_uuid();   -- order with no complaint
  cp1  uuid := gen_random_uuid();   -- complaint on od1
  cp2  uuid := gen_random_uuid();   -- complaint for the assignment test
  rm1  uuid := gen_random_uuid();   -- merchant room of od1
  rd1  uuid := gen_random_uuid();   -- delivery room of od1, no longer active
  rd2  uuid := gen_random_uuid();   -- delivery room of od2
  r0   uuid := gen_random_uuid();
  r2   uuid := gen_random_uuid();
  n int;
  v_status text;
  v_note text;
  v_resolved timestamptz;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT u, u::text||'@example.invalid'
      FROM unnest(ARRAY[o,a1,a2,c1,d1,m1]) u;
  INSERT INTO public.users(id,email,role)
    SELECT id, email, 'customer' FROM auth.users
     WHERE id IN (o,a1,a2,c1,d1,m1) ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = o;
  UPDATE public.users SET role = 'admin' WHERE id IN (a1,a2);
  UPDATE public.users SET role = 'merchant' WHERE id = m1;
  UPDATE public.users SET role = 'driver' WHERE id = d1;

  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id) VALUES
    (r0,'T768-0','country','اختبار ٧٦٨ ٠',NULL),
    (r2,'T768-2','governorate','اختبار ٧٦٨ ٢',r0);
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by) VALUES
    (a1,o,true,o),(a2,o,false,o);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope,created_by) VALUES
    (a1,r0,'descendants',o),(a2,r0,'descendants',o);

  INSERT INTO public.merchants(id,name,latitude,longitude) VALUES (m1,'T768 merchant',NULL,NULL)
    ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.orders(id,user_id,merchant_id,status,subtotal,total_amount,delivery_address)
    VALUES (od1,c1,m1,'delivered',100,100,'addr 1'),
           (od2,c1,m1,'delivered',50,50,'addr 2');

  INSERT INTO public.chat_rooms(id,room_type,participant_ids,order_id,order_chat_kind,is_active)
    VALUES (rm1,'order',ARRAY[c1,m1],od1,'merchant',true),
           (rd1,'order',ARRAY[c1,d1],od1,'delivery',false),
           (rd2,'order',ARRAY[c1,d1],od2,'delivery',false);
  INSERT INTO public.chat_messages(room_id,sender_id,message) VALUES
    (rd1,d1,'delivered it to the door'),
    (rd1,c1,'I never got it'),
    (rd2,d1,'other order message');

  -- Only cp1 exists here. cp2 is created in section A, because a second open
  -- complaint on od1 would switch the reviewer clause on before M1.
  INSERT INTO public.complaints(id,order_id,complainant_id,complaint_type,description,status)
    VALUES (cp1,od1,c1,'driver','Order marked delivered but never arrived','pending');

  -- ===================== C. resolve_complaint =====================
  PERFORM pg_temp.as_user(c1);
  PERFORM pg_temp.must_fail(
    format('SELECT public.resolve_complaint(%L,%L,%L)', cp1, 'resolved', 'done'),
    '768 C1: a customer cannot close a complaint');
  PERFORM pg_temp.must_fail(
    format('SELECT public.resolve_complaint(%L,%L,%L)', cp1, 'maybe', 'done'),
    '768 C2: an outcome other than resolved/rejected', '22023');
  PERFORM pg_temp.must_fail(
    format('SELECT public.resolve_complaint(%L,%L,%L)', cp1, 'resolved', '   '),
    '768 C3: a blank note', '22023');

  PERFORM pg_temp.as_user(a2);
  PERFORM pg_temp.must_fail(
    format('SELECT public.resolve_complaint(%L,%L,%L)', cp1, 'resolved', 'done'),
    '768 C4: an inactive admin cannot close a complaint');

  PERFORM pg_temp.as_user(a1);
  PERFORM public.resolve_complaint(cp1,'resolved','Refunded the delivery fee and coached the captain.');
  SELECT status, resolution_note, resolved_at INTO v_status, v_note, v_resolved
    FROM public.complaints WHERE id = cp1;
  IF v_status <> 'resolved' THEN RAISE EXCEPTION '768 C5: status must be resolved, got %', v_status; END IF;
  IF v_note IS NULL OR v_note = '' THEN RAISE EXCEPTION '768 C5: the note must be stamped'; END IF;
  IF v_resolved IS NULL THEN RAISE EXCEPTION '768 C5: resolved_at must be stamped'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.notifications
                  WHERE user_id = c1 AND type = 'complaint_resolved'
                    AND idempotency_key = 'complaint-resolved-'||cp1::text) THEN
    RAISE EXCEPTION '768 C6: the complainant must be notified';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.activity_logs
                  WHERE action = 'COMPLAINT_RESOLVED' AND resource_id = cp1::text) THEN
    RAISE EXCEPTION '768 C6: the close must be audited';
  END IF;
  PERFORM pg_temp.must_fail(
    format('SELECT public.resolve_complaint(%L,%L,%L)', cp1, 'rejected', 'second try'),
    '768 C7: a closed complaint cannot be closed twice');

  -- The complainant reads the outcome on their own row through RLS.
  PERFORM pg_temp.as_user(c1);
  EXECUTE 'SET LOCAL ROLE authenticated';
  SELECT resolution_note INTO v_note FROM public.complaints WHERE id = cp1;
  EXECUTE 'RESET ROLE';
  IF v_note IS NULL OR v_note NOT LIKE 'Refunded%' THEN
    RAISE EXCEPTION '768 C8: the complainant must see the resolution note, got %', COALESCE(v_note,'<null>');
  END IF;

  -- ===================== M (before). the gate is closed =====================
  PERFORM pg_temp.as_user(a1);
  EXECUTE 'SET LOCAL ROLE authenticated';
  SELECT count(*) INTO n FROM public.chat_messages WHERE room_id = rd1;
  EXECUTE 'RESET ROLE';
  IF n <> 0 THEN RAISE EXCEPTION '768 M1: before the join an admin must read 0 delivery messages, got %', n; END IF;

  -- ===================== J. the join =====================
  PERFORM pg_temp.as_user(a1);
  PERFORM public.order_chat_join_admin(od1);
  IF NOT EXISTS (SELECT 1 FROM public.chat_rooms WHERE id = rd1 AND a1 = ANY (participant_ids)) THEN
    RAISE EXCEPTION '768 J1: the join must add the admin to the inactive delivery room';
  END IF;
  SELECT count(*) INTO n FROM public.chat_rooms
   WHERE id IN (rm1, rd1) AND assigned_admin_id = a1 AND assigned_at IS NOT NULL;
  IF n <> 2 THEN RAISE EXCEPTION '768 J2: both rooms must be stamped as taken by the admin, got %', n; END IF;

  -- The reviewer clause itself: an open complaint on another order makes that
  -- order's rooms readable without any join.
  INSERT INTO public.complaints(order_id,complainant_id,complaint_type,description,status)
    VALUES (od2,c1,'driver','temporary reviewer-clause check','pending');
  PERFORM pg_temp.as_user(a1);
  EXECUTE 'SET LOCAL ROLE authenticated';
  SELECT count(*) INTO n FROM public.chat_messages WHERE room_id = rd2;
  EXECUTE 'RESET ROLE';
  IF n <> 1 THEN RAISE EXCEPTION '768 M1b: an open complaint must open the order rooms to the reviewer, got %', n; END IF;
  DELETE FROM public.complaints WHERE order_id = od2 AND status = 'pending';

  -- ===================== M (after). the room is readable =====================
  PERFORM pg_temp.as_user(a1);
  EXECUTE 'SET LOCAL ROLE authenticated';
  SELECT count(*) INTO n FROM public.chat_messages WHERE room_id = rd1;
  EXECUTE 'RESET ROLE';
  IF n <> 2 THEN RAISE EXCEPTION '768 M2: after the join the admin must read both delivery messages, got %', n; END IF;

  -- An order with no open complaint stays invisible even to a country admin.
  PERFORM pg_temp.as_user(a1);
  EXECUTE 'SET LOCAL ROLE authenticated';
  SELECT count(*) INTO n FROM public.chat_messages WHERE room_id = rd2;
  EXECUTE 'RESET ROLE';
  IF n <> 0 THEN RAISE EXCEPTION '768 M3: an order with no complaint must stay closed to the reviewer clause, got %', n; END IF;

  -- ===================== A. assignment stamps the rooms =====================
  INSERT INTO public.complaints(id,order_id,complainant_id,complaint_type,description,status)
    VALUES (cp2,od1,c1,'driver','Second complaint for the assignment test','pending');
  PERFORM pg_temp.as_user(a1);
  PERFORM public.assign_complaint(cp2, a1);
  SELECT count(*) INTO n FROM public.chat_rooms
   WHERE order_id = od1 AND assigned_admin_id = a1;
  IF n <> 2 THEN RAISE EXCEPTION '768 A1: assigning a complaint must stamp its order rooms, got %', n; END IF;

  RAISE NOTICE '768: all checks passed';
END $$;

ROLLBACK;
