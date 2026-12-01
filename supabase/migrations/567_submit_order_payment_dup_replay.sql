-- 567: customer_submit_order_payment replays on a duplicate-key race.
--
-- The function looks the idempotency key up first and returns ALREADY_EXISTS,
-- but two simultaneous submits with the same key both miss the lookup and the
-- second INSERT then hits order_payments_idem_uidx (created_by,
-- idempotency_key) and surfaces a raw unique_violation to the customer.
-- Not a money hole (the unique index already stops the second row); the
-- customer just sees an error for a payment that was recorded. New behaviour:
-- the INSERT is wrapped in a sub-block; on unique_violation the existing row
-- is looked up and the same ALREADY_EXISTS replay is returned. Any other
-- unique_violation (no matching key row) is re-raised unchanged.
--
-- Method: the live function text is patched in place (pg_get_functiondef) so
-- every other line of the prod body stays as it is. A0 requires both anchors
-- exactly once and the patch absent.

DO $do$
DECLARE
  v_oid oid := 'public.customer_submit_order_payment(uuid,text,numeric,text,text,text,text,uuid)'::regprocedure;
  v_def text := pg_get_functiondef(v_oid);
  v_a1 text := E'  INSERT INTO public.order_payments(order_id, kind, amount, method, account_id,';
  v_a2 text := E'  RETURNING id INTO v_id;\n  PERFORM public._order_payment_notify(';
  v_n1 text := E'  BEGIN -- 567: duplicate-key replay\n';
  v_n2 text := $g$  RETURNING id INTO v_id;
  EXCEPTION WHEN unique_violation THEN
    IF p_idempotency_key IS NOT NULL AND p_idempotency_key <> '' THEN
      SELECT id INTO v_id FROM public.order_payments
       WHERE created_by = v_uid AND idempotency_key = p_idempotency_key;
      IF FOUND THEN
        RETURN jsonb_build_object('ok', true, 'id', v_id, 'code', 'ALREADY_EXISTS');
      END IF;
    END IF;
    RAISE;
  END;
  PERFORM public._order_payment_notify($g$;
BEGIN
  IF position('567: duplicate-key replay' in v_def) > 0 THEN
    RAISE NOTICE '567: already applied';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1
     OR (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 THEN
    RAISE EXCEPTION '567 A0: customer_submit_order_payment anchors not found exactly once (body drifted); md5(prosrc)=%',
      md5((SELECT prosrc FROM pg_proc WHERE oid = v_oid));
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = v_oid) THEN
    RAISE EXCEPTION '567 A0: function is not SECURITY DEFINER';
  END IF;
  v_def := replace(v_def, v_a1, v_n1 || v_a1);
  v_def := replace(v_def, v_a2, v_n2);
  EXECUTE v_def;
  IF position('567: duplicate-key replay' in pg_get_functiondef(v_oid)) = 0
     OR position('EXCEPTION' in pg_get_functiondef(v_oid)) = 0 THEN
    RAISE EXCEPTION '567: patch did not land';
  END IF;
  IF has_function_privilege('anon', v_oid, 'EXECUTE')
     OR NOT has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '567: execute posture moved';
  END IF;
END $do$;
