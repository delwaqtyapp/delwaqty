-- 1386_captain_fee_server_flags_rollback.sql
--
-- Puts both captain_report_customer_refused bodies back to the ones the
-- chain ran before 1386, by reversing 1386's four anchored replaces per
-- signature and proving each restore by hash:
--   captain_report_customer_refused(uuid,text)          5ce33defba6b7e229cd0595197799c09 / 7978  (1338)
--   captain_report_customer_refused(uuid,text,boolean)  3d59a311ed58c629d6e73dfc9456ff73 / 12319  (1338 + 1339)
-- and refuses to overwrite a body that is not the one 1386 installed:
--   captain_report_customer_refused(uuid,text)          281d6f97924099d10585448cc4670242 / 9373
--   captain_report_customer_refused(uuid,text,boolean)  a1d89fa3cbac0866bacf8b0952aff41b / 13734
--
-- 1386 changed no table, column, or row - only two answer shapes - so there
-- is no data to guard and nothing to drop. Restoring the bodies restores
-- the old answers exactly: no captain_fee_paid / captain_fee_held keys,
-- which the #1942 client already renders as it did before 1386 (both flags
-- default false). Incidents, earnings, and refunds written while 1386 was
-- live are untouched; they are 1338/1339 records either way.

DO $fee2r$
DECLARE
  v_def text; v_md5 text; v_len integer; v_n integer;
  c_decl_new constant text := $lit$  v_existing uuid;
  v_existing_collection text;
BEGIN$lit$;
  c_decl_old constant text := $lit$  v_existing uuid;
BEGIN$lit$;
  c_already_a_new constant text := $lit$    SELECT i.id, i.refusal_fee_collection INTO v_existing, v_existing_collection
      FROM public.delivery_incidents i
     WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
       AND i.reporter_user_id = v_uid
     LIMIT 1;
    IF v_existing IS NOT NULL THEN
      -- 1386: a repeat tap reports the first report's fee disposition, read off
      -- the incident that recorded it. Collected and not_collected both posted
      -- an earning when the report was first made; anything else (unrecorded)
      -- posted nothing and the fee still waits on a person.
      RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                                'duplicate', true, 'incident_id', v_existing,
                                'captain_fee_paid', coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                                'captain_fee_held', NOT coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                                'status', v_order.status);
    END IF;$lit$;
  c_already_a_old constant text := $lit$    SELECT i.id INTO v_existing
      FROM public.delivery_incidents i
     WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
       AND i.reporter_user_id = v_uid
     LIMIT 1;
    IF v_existing IS NOT NULL THEN
      RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                                'duplicate', true, 'incident_id', v_existing,
                                'status', v_order.status);
    END IF;$lit$;
  c_already_b_new constant text := $lit$  SELECT i.id, i.refusal_fee_collection INTO v_existing, v_existing_collection
    FROM public.delivery_incidents i
   WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
   LIMIT 1;
  IF v_existing IS NOT NULL THEN
    -- 1386: same disposition as the repeat-authorization answer above, from
    -- the same incident row: posted when the first report posted it, held
    -- while it is still unrecorded.
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                              'duplicate', true, 'incident_id', v_existing,
                              'captain_fee_paid', coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                              'captain_fee_held', NOT coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                              'status', v_order.status);
  END IF;$lit$;
  c_already_b_old constant text := $lit$  SELECT i.id INTO v_existing
    FROM public.delivery_incidents i
   WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
   LIMIT 1;
  IF v_existing IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                              'duplicate', true, 'incident_id', v_existing,
                              'status', v_order.status);
  END IF;$lit$;
  c_ok_new constant text := $lit$  -- 1386: this path posts nothing to the captain (1338 F), so the fee is
  -- held: recorded, unpaid, waiting on the person who settles unrecorded
  -- incidents by hand. The client must not promise it yet.
  RETURN jsonb_build_object(
    'ok', true, 'code', 'OK', 'status', 'cancelled',
    'incident_id', v_incident,
    'fee_collected', v_paid,
    'refunded', v_credited,
    'delivery_fee_kept', case when v_paid then v_fee else 0 end,
    'captain_compensation', 0,
    'fee_collection', 'unrecorded',
    'captain_fee_paid', false,
    'captain_fee_held', true,
    'driver_id', v_driver);$lit$;
  c_ok_old constant text := $lit$  RETURN jsonb_build_object(
    'ok', true, 'code', 'OK', 'status', 'cancelled',
    'incident_id', v_incident,
    'fee_collected', v_paid,
    'refunded', v_credited,
    'delivery_fee_kept', case when v_paid then v_fee else 0 end,
    'captain_compensation', 0,
    'fee_collection', 'unrecorded',
    'driver_id', v_driver);$lit$;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure;
  IF v_md5 = '5ce33defba6b7e229cd0595197799c09' AND v_len = 7978 THEN
    RETURN; -- 1386 already applied to this body
  END IF;
  IF v_md5 IS DISTINCT FROM '281d6f97924099d10585448cc4670242' OR v_len IS DISTINCT FROM 9373 THEN
    RAISE EXCEPTION '1386: captain_report_customer_refused(uuid,text) is md5 % length %, not the live body this file was written against (281d6f97924099d10585448cc4670242 / 9373); refusing to patch a body it did not pin', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public.captain_report_customer_refused(uuid,text)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, c_decl_new, ''))) / length(c_decl_new);
  IF v_n <> 1 THEN RAISE EXCEPTION '1386: anchor c_decl_new occurs % times in captain_report_customer_refused(uuid,text), expected exactly 1', v_n; END IF;
  v_def := replace(v_def, c_decl_new, c_decl_old);
  v_n := (length(v_def) - length(replace(v_def, c_already_a_new, ''))) / length(c_already_a_new);
  IF v_n <> 1 THEN RAISE EXCEPTION '1386: anchor c_already_a_new occurs % times in captain_report_customer_refused(uuid,text), expected exactly 1', v_n; END IF;
  v_def := replace(v_def, c_already_a_new, c_already_a_old);
  v_n := (length(v_def) - length(replace(v_def, c_already_b_new, ''))) / length(c_already_b_new);
  IF v_n <> 1 THEN RAISE EXCEPTION '1386: anchor c_already_b_new occurs % times in captain_report_customer_refused(uuid,text), expected exactly 1', v_n; END IF;
  v_def := replace(v_def, c_already_b_new, c_already_b_old);
  v_n := (length(v_def) - length(replace(v_def, c_ok_new, ''))) / length(c_ok_new);
  IF v_n <> 1 THEN RAISE EXCEPTION '1386: anchor c_ok_new occurs % times in captain_report_customer_refused(uuid,text), expected exactly 1', v_n; END IF;
  v_def := replace(v_def, c_ok_new, c_ok_old);
  EXECUTE v_def;
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '5ce33defba6b7e229cd0595197799c09' OR v_len IS DISTINCT FROM 7978 THEN
    RAISE EXCEPTION '1386 postcheck: captain_report_customer_refused(uuid,text) is md5 % length %, not the body this file writes (5ce33defba6b7e229cd0595197799c09 / 7978)', v_md5, v_len;
  END IF;
END $fee2r$;

DO $fee3r$
DECLARE
  v_def text; v_md5 text; v_len integer; v_n integer;
  c_decl_new constant text := $lit$  v_existing uuid;
  v_existing_collection text;
  v_captain_uid uuid;
BEGIN$lit$;
  c_decl_old constant text := $lit$  v_existing uuid;
  v_captain_uid uuid;
BEGIN$lit$;
  c_already_a_new constant text := $lit$    SELECT i.id, i.refusal_fee_collection INTO v_existing, v_existing_collection
      FROM public.delivery_incidents i
     WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
       AND i.reporter_user_id = v_uid
     LIMIT 1;
    IF v_existing IS NOT NULL THEN
      -- 1386: a repeat tap reports the first report's fee disposition, read off
      -- the incident that recorded it. Collected and not_collected both posted
      -- an earning when the report was first made; anything else (unrecorded)
      -- posted nothing and the fee still waits on a person.
      RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                                'duplicate', true, 'incident_id', v_existing,
                                'captain_fee_paid', coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                                'captain_fee_held', NOT coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                                'status', v_order.status);
    END IF;$lit$;
  c_already_a_old constant text := $lit$    SELECT i.id INTO v_existing
      FROM public.delivery_incidents i
     WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
       AND i.reporter_user_id = v_uid
     LIMIT 1;
    IF v_existing IS NOT NULL THEN
      RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                                'duplicate', true, 'incident_id', v_existing,
                                'status', v_order.status);
    END IF;$lit$;
  c_already_b_new constant text := $lit$  SELECT i.id, i.refusal_fee_collection INTO v_existing, v_existing_collection
    FROM public.delivery_incidents i
   WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
   LIMIT 1;
  IF v_existing IS NOT NULL THEN
    -- 1386: same disposition as the repeat-authorization answer above, from
    -- the same incident row: posted when the first report posted it, held
    -- while it is still unrecorded.
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                              'duplicate', true, 'incident_id', v_existing,
                              'captain_fee_paid', coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                              'captain_fee_held', NOT coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                              'status', v_order.status);
  END IF;$lit$;
  c_already_b_old constant text := $lit$  SELECT i.id INTO v_existing
    FROM public.delivery_incidents i
   WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
   LIMIT 1;
  IF v_existing IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                              'duplicate', true, 'incident_id', v_existing,
                              'status', v_order.status);
  END IF;$lit$;
  c_ok_new constant text := $lit$  -- 1386: both branches above posted the captain's earning before this
  -- answer (refusal_fee when he collected the cash, cancellation_compensation
  -- when the platform guarantees it), so the fee is paid, never held, here.
  RETURN jsonb_build_object(
    'ok', true, 'code', 'OK', 'status', 'cancelled',
    'incident_id', v_incident,
    'fee_collected', p_fee_collected,
    'refunded', v_credited,
    'delivery_fee_kept', case when v_paid then v_fee else 0 end,
    'captain_amount', CASE WHEN p_fee_collected THEN v_fee - v_commission ELSE v_fee END,
    'commission_debt', CASE WHEN p_fee_collected THEN v_commission ELSE 0 END,
    'captain_fee_paid', true,
    'captain_fee_held', false,
    'driver_id', v_driver);$lit$;
  c_ok_old constant text := $lit$  RETURN jsonb_build_object(
    'ok', true, 'code', 'OK', 'status', 'cancelled',
    'incident_id', v_incident,
    'fee_collected', p_fee_collected,
    'refunded', v_credited,
    'delivery_fee_kept', case when v_paid then v_fee else 0 end,
    'captain_amount', CASE WHEN p_fee_collected THEN v_fee - v_commission ELSE v_fee END,
    'commission_debt', CASE WHEN p_fee_collected THEN v_commission ELSE 0 END,
    'driver_id', v_driver);$lit$;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure;
  IF v_md5 = '3d59a311ed58c629d6e73dfc9456ff73' AND v_len = 12319 THEN
    RETURN; -- 1386 already applied to this body
  END IF;
  IF v_md5 IS DISTINCT FROM 'a1d89fa3cbac0866bacf8b0952aff41b' OR v_len IS DISTINCT FROM 13734 THEN
    RAISE EXCEPTION '1386: captain_report_customer_refused(uuid,text,boolean) is md5 % length %, not the live body this file was written against (a1d89fa3cbac0866bacf8b0952aff41b / 13734); refusing to patch a body it did not pin', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, c_decl_new, ''))) / length(c_decl_new);
  IF v_n <> 1 THEN RAISE EXCEPTION '1386: anchor c_decl_new occurs % times in captain_report_customer_refused(uuid,text,boolean), expected exactly 1', v_n; END IF;
  v_def := replace(v_def, c_decl_new, c_decl_old);
  v_n := (length(v_def) - length(replace(v_def, c_already_a_new, ''))) / length(c_already_a_new);
  IF v_n <> 1 THEN RAISE EXCEPTION '1386: anchor c_already_a_new occurs % times in captain_report_customer_refused(uuid,text,boolean), expected exactly 1', v_n; END IF;
  v_def := replace(v_def, c_already_a_new, c_already_a_old);
  v_n := (length(v_def) - length(replace(v_def, c_already_b_new, ''))) / length(c_already_b_new);
  IF v_n <> 1 THEN RAISE EXCEPTION '1386: anchor c_already_b_new occurs % times in captain_report_customer_refused(uuid,text,boolean), expected exactly 1', v_n; END IF;
  v_def := replace(v_def, c_already_b_new, c_already_b_old);
  v_n := (length(v_def) - length(replace(v_def, c_ok_new, ''))) / length(c_ok_new);
  IF v_n <> 1 THEN RAISE EXCEPTION '1386: anchor c_ok_new occurs % times in captain_report_customer_refused(uuid,text,boolean), expected exactly 1', v_n; END IF;
  v_def := replace(v_def, c_ok_new, c_ok_old);
  EXECUTE v_def;
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '3d59a311ed58c629d6e73dfc9456ff73' OR v_len IS DISTINCT FROM 12319 THEN
    RAISE EXCEPTION '1386 postcheck: captain_report_customer_refused(uuid,text,boolean) is md5 % length %, not the body this file writes (3d59a311ed58c629d6e73dfc9456ff73 / 12319)', v_md5, v_len;
  END IF;
END $fee3r$;
