-- Rollback for 570: strip the lockout patches, then drop the columns.
DO $do$
DECLARE
  v_oid oid := 'public.driver_confirm_settlement(uuid,text)'::regprocedure;
  v_oid2 oid := 'public.admin_create_settlement_code(uuid)'::regprocedure;
  v_def text := pg_get_functiondef(v_oid);
  v_def2 text := pg_get_functiondef(v_oid2);
  v_a1 text := E'  IF v_ob.settlement_code IS NULL OR v_ob.settlement_code <> p_code THEN\n    RETURN jsonb_build_object(''ok'', false, ''code'', ''INVALID_CODE'');\n  END IF;\n';
  v_n1 text := $g$  IF v_ob.settlement_locked_until IS NOT NULL AND v_ob.settlement_locked_until > now() THEN -- 570
    RETURN jsonb_build_object('ok', false, 'code', 'LOCKED', 'locked_until', v_ob.settlement_locked_until);
  END IF;
  IF v_ob.settlement_code IS NULL OR v_ob.settlement_code IS DISTINCT FROM btrim(COALESCE(p_code, '')) THEN
    UPDATE public.driver_obligations
       SET settlement_attempts = settlement_attempts + 1,
           settlement_locked_until = CASE WHEN settlement_attempts + 1 >= 5
                                          THEN now() + interval '10 minutes' ELSE NULL END,
           updated_at = now()
     WHERE id = p_obligation_id;
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_CODE');
  END IF;
$g$;
  v_a2 text := 'SET settlement_code = v_code, updated_at = now()';
  v_n2 text := 'SET settlement_code = v_code, settlement_attempts = 0, settlement_locked_until = NULL, updated_at = now() /* 570 */';
BEGIN
  IF position(v_n1 in v_def) > 0 THEN EXECUTE replace(v_def, v_n1, v_a1); END IF;
  IF position(v_n2 in v_def2) > 0 THEN EXECUTE replace(v_def2, v_n2, v_a2); END IF;
  IF position('-- 570' in pg_get_functiondef(v_oid)) > 0
     OR position('/* 570 */' in pg_get_functiondef(v_oid2)) > 0 THEN
    RAISE EXCEPTION '570 rollback: patch still present';
  END IF;
END $do$;
ALTER TABLE public.driver_obligations
  DROP COLUMN IF EXISTS settlement_attempts, DROP COLUMN IF EXISTS settlement_locked_until;
