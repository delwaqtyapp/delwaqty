-- Rollback for 567: remove the sub-block.
DO $do$
DECLARE
  v_oid oid := 'public.customer_submit_order_payment(uuid,text,numeric,text,text,text,text,uuid)'::regprocedure;
  v_def text := pg_get_functiondef(v_oid);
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
  IF position(v_n1 in v_def) = 0 THEN
    RAISE NOTICE '567 rollback: patch not present';
    RETURN;
  END IF;
  v_def := replace(v_def, v_n1, '');
  v_def := replace(v_def, v_n2, E'  RETURNING id INTO v_id;\n  PERFORM public._order_payment_notify(');
  EXECUTE v_def;
  IF position('567: duplicate-key replay' in pg_get_functiondef(v_oid)) > 0 THEN
    RAISE EXCEPTION '567 rollback: patch still present';
  END IF;
END $do$;
