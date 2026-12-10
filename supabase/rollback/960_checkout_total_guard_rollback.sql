-- Rollback for 960: reverse the surgery, restore the twelve-argument create_order.
--
-- The guard block removed here is the block 960 inserted, matched byte for byte;
-- if it is not found exactly once, the body is not 960's and the rollback refuses
-- rather than guessing. The signature goes back to twelve arguments, grants are
-- re-issued from the dropped function's own ACL, and the restored body is pinned
-- against the same pre-image md5 960 measured.
--
-- Idempotent: a second run sees no thirteen-argument function and does nothing.
-- No top-level transaction control.

DO $rollback_960$
DECLARE
  v_oid oid := to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text,numeric)');
  v_def text;
  v_new text;
  v_acl aclitem[];
  v_guard text := $g$  -- 960: the total the customer was shown, checked before any money moves.
  -- The client computes the total it displays and sends it here; the server
  -- compares it with the total it just computed, after the platform credit has
  -- been spent. A difference of one piastre is a mismatch. NULL means the caller
  -- predates this parameter and takes the path it took before 960; 964 removes
  -- that allowance once the app sends the total.
  if p_expected_total is not null and v_total is distinct from p_expected_total then
    raise exception 'TOTAL_MISMATCH'
      using detail = format('the order total is %s, the client sent %s', v_total, p_expected_total);
  end if;

$g$;
  v_item record;
  v_role text;
BEGIN
  IF v_oid IS NULL THEN
    RAISE NOTICE '960 rollback: already rolled back';
    RETURN;
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF (length(v_def) - length(replace(v_def, v_guard, ''))) / length(v_guard) <> 1 THEN
    RAISE EXCEPTION '960 rollback: the 960 guard block is not in the body exactly once - refusing to guess';
  END IF;
  v_new := replace(v_def, v_guard, '');
  v_new := replace(v_new, ', p_expected_total numeric DEFAULT NULL::numeric)', ')');

  SELECT proacl INTO v_acl FROM pg_proc WHERE oid = v_oid;
  EXECUTE 'DROP FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text,numeric)';
  EXECUTE v_new;

  IF v_acl IS NOT NULL THEN
    FOR v_item IN SELECT grantee, privilege_type FROM aclexplode(v_acl) LOOP
      IF v_item.privilege_type <> 'EXECUTE' THEN
        CONTINUE;
      END IF;
      IF v_item.grantee = 0 THEN
        EXECUTE 'REVOKE EXECUTE ON FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text) FROM PUBLIC';
      ELSE
        SELECT rolname INTO v_role FROM pg_roles WHERE oid = v_item.grantee;
        IF v_role IS NOT NULL THEN
          EXECUTE format('GRANT EXECUTE ON FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text) TO %I', v_role);
        END IF;
      END IF;
    END LOOP;
  END IF;

  IF to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text,numeric)') IS NOT NULL THEN
    RAISE EXCEPTION '960 rollback: the thirteen-argument create_order survived the drop';
  END IF;
  SELECT prosrc INTO v_new FROM pg_proc
   WHERE oid = to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)');
  IF v_new IS NULL THEN
    RAISE EXCEPTION '960 rollback: the twelve-argument create_order was not restored';
  END IF;
  IF md5(v_new) <> 'MEASURE_ME_960' THEN
    RAISE EXCEPTION '960 rollback postcheck: the restored body is len %, md5 % - not the body 960 found', length(v_new), md5(v_new);
  END IF;
END
$rollback_960$;
