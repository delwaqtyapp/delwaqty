-- 570: driver_confirm_settlement gets an attempt counter and lockout.
--
-- The settlement code is short; the driver could guess it without limit.
-- Mirrors _verify_delivery_handoff: 5 wrong codes lock the obligation for 10
-- minutes (LOCKED), and a successful confirm resets nothing because the code
-- is cleared. admin_create_settlement_code (issuing a fresh code) resets the
-- counter and the lock, which is the admin unlock path.
--
-- Method: in-place anchor patches of the live bodies (pg_get_functiondef).
-- A0: each anchor exactly once or the 570 marker present; execute posture is
-- re-checked after.

ALTER TABLE public.driver_obligations
  ADD COLUMN IF NOT EXISTS settlement_attempts integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS settlement_locked_until timestamptz;

DO $do$
DECLARE
  v_oid oid := to_regprocedure('public.driver_confirm_settlement(uuid,text)');
  v_def text;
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
  v_oid2 oid := to_regprocedure('public.admin_create_settlement_code(uuid)');
  v_def2 text;
  v_a2 text := 'SET settlement_code = v_code, updated_at = now()';
  v_n2 text := 'SET settlement_code = v_code, settlement_attempts = 0, settlement_locked_until = NULL, updated_at = now() /* 570 */';
BEGIN
  IF v_oid IS NULL OR v_oid2 IS NULL THEN
    RAISE EXCEPTION '570 A0: driver_confirm_settlement or admin_create_settlement_code missing';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('-- 570' in v_def) = 0 THEN
    IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
      RAISE EXCEPTION '570 A0: driver_confirm_settlement anchor not exactly once; md5(prosrc)=%',
        md5((SELECT prosrc FROM pg_proc WHERE oid = v_oid));
    END IF;
    EXECUTE replace(v_def, v_a1, v_n1);
  END IF;
  v_def2 := pg_get_functiondef(v_oid2);
  IF position('/* 570 */' in v_def2) = 0 THEN
    IF (length(v_def2) - length(replace(v_def2, v_a2, ''))) / length(v_a2) <> 1 THEN
      RAISE EXCEPTION '570 A0: admin_create_settlement_code anchor not exactly once; md5(prosrc)=%',
        md5((SELECT prosrc FROM pg_proc WHERE oid = v_oid2));
    END IF;
    EXECUTE replace(v_def2, v_a2, v_n2);
  END IF;
  IF position('-- 570' in pg_get_functiondef(v_oid)) = 0
     OR position('/* 570 */' in pg_get_functiondef(v_oid2)) = 0 THEN
    RAISE EXCEPTION '570: patch did not land';
  END IF;
  IF has_function_privilege('anon', v_oid, 'EXECUTE') OR has_function_privilege('anon', v_oid2, 'EXECUTE')
     OR NOT has_function_privilege('authenticated', v_oid, 'EXECUTE')
     OR NOT has_function_privilege('authenticated', v_oid2, 'EXECUTE') THEN
    RAISE EXCEPTION '570: execute posture moved';
  END IF;
END $do$;
