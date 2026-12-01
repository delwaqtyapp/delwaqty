-- Rollback for 568: remove the audit call.
DO $do$
DECLARE
  v_oid oid := 'public.reject_settlement_request(uuid,text)'::regprocedure;
  v_def text := pg_get_functiondef(v_oid);
  v_add text := $g$  PERFORM public.write_audit('SETTLEMENT_REJECTED', 'platform_settlements', s.id::text,
    jsonb_build_object('admin', s.admin_id, 'amount', s.amount, 'region', s.region_id,
                       'reason', p_reason)); -- 568
$g$;
BEGIN
  IF position(v_add in v_def) = 0 THEN
    RAISE NOTICE '568 rollback: patch not present';
    RETURN;
  END IF;
  EXECUTE replace(v_def, v_add, '');
  IF position('-- 568' in pg_get_functiondef(v_oid)) > 0 THEN
    RAISE EXCEPTION '568 rollback: patch still present';
  END IF;
END $do$;
