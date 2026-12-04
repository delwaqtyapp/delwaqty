-- 734 rollback: restore the silent ok:true same-status branch.
DO $do734_rb$
DECLARE
  v_def text; v_new text; v_cnt int;
  v_pat text := $$  IF p_status=v_order.status THEN
    -- 734: a repeat confirm used to pass silently (ok:true); the merchant
    -- app now routes confirm/preparing/ready/delivering through this RPC,
    -- so the same-status call must say so instead of looking successful.
    RETURN jsonb_build_object('ok',false,'code','ALREADY_IN_STATUS','status',p_status);
  END IF;$$;
  v_rep text := $$  IF p_status=v_order.status THEN
    RETURN jsonb_build_object('ok',true,'code','OK','status',p_status);
  END IF;$$;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO v_def FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace AND p.proname = 'update_order_status';
  IF v_def IS NULL THEN RAISE EXCEPTION '734rb: update_order_status not found'; END IF;
  v_cnt := (length(v_def) - length(replace(v_def, v_pat, ''))) / length(v_pat);
  IF v_cnt <> 1 THEN
    RAISE EXCEPTION '734rb: update_order_status 734 branch changed, expected 1 got %', v_cnt;
  END IF;
  v_new := replace(v_def, v_pat, v_rep);
  EXECUTE v_new;
END $do734_rb$;

NOTIFY pgrst, 'reload schema';
