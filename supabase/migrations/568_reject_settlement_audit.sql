-- 568: reject_settlement_request writes an audit row, matching approve.
--
-- approve_settlement_request records SETTLEMENT_APPROVED via write_audit;
-- reject_settlement_request (owner-only, moves no money) wrote nothing, so a
-- rejection left no trace beyond reviewed_by on the row. It now records
-- SETTLEMENT_REJECTED with the same detail shape plus the reason.
-- The self-approval check is NOT added: the function is owner-only and moves
-- no money (owner decision).
--
-- Method: the live function text is patched in place (pg_get_functiondef);
-- one PERFORM is inserted after the status UPDATE. A0 requires the anchor
-- exactly once and the patch absent.

DO $do$
DECLARE
  v_oid oid := 'public.reject_settlement_request(uuid,text)'::regprocedure;
  v_def text := pg_get_functiondef(v_oid);
  v_anchor text := E'         rejection_reason = p_reason\n   WHERE id = s.id;\n';
  v_add text := $g$  PERFORM public.write_audit('SETTLEMENT_REJECTED', 'platform_settlements', s.id::text,
    jsonb_build_object('admin', s.admin_id, 'amount', s.amount, 'region', s.region_id,
                       'reason', p_reason)); -- 568
$g$;
BEGIN
  IF position('-- 568' in v_def) > 0 THEN
    RAISE NOTICE '568: already applied';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '568 A0: reject_settlement_request anchor not found exactly once (body drifted); md5(prosrc)=%',
      md5((SELECT prosrc FROM pg_proc WHERE oid = v_oid));
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = v_oid)
     OR to_regprocedure('public.write_audit(text,text,text,jsonb)') IS NULL THEN
    RAISE EXCEPTION '568 A0: function is not SECURITY DEFINER or write_audit is missing';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_anchor || v_add);
  IF position('-- 568' in pg_get_functiondef(v_oid)) = 0 THEN
    RAISE EXCEPTION '568: patch did not land';
  END IF;
  IF has_function_privilege('anon', v_oid, 'EXECUTE')
     OR NOT has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '568: execute posture moved';
  END IF;
END $do$;
