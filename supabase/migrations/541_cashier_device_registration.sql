-- 541: cashier device registration (backlog step 5a). Server-issued device secret,
-- shown once, stored only as salted hash (471 scheme). Registration respects the plan's
-- device limit (538). Additive; nothing calls these until the Windows client does.
--
-- can_manage_devices is owner-only today: 471's role ceiling grants it to no
-- role, so a branch manager cannot register or disable a till even for its own
-- branch. The branch scoping below is therefore unreachable in practice and is
-- kept as a guard for the day the ceiling changes. Accepted for the trial.
--
-- Both RPCs are idempotent from the client's point of view: registering the
-- same name twice is DEVICE_NAME_TAKEN (the client must see that), but
-- disabling an already-disabled device of the same shop is SUCCESS with no
-- second audit row, because a retry from the outbox is not a permission
-- failure.
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.

DO $a0$
BEGIN
  IF to_regprocedure('public._cashier_assert_room(uuid,text)') IS NULL
     OR to_regprocedure('public._cashier_audit(public.cashier_actor_t,text,text,text,jsonb)') IS NULL
     OR to_regprocedure('public._cashier_device_secret_hash(bytea,text)') IS NULL
     OR to_regclass('public.cashier_devices') IS NULL THEN
    RAISE EXCEPTION '541 precondition failed: 471/522/538 objects missing';
  END IF;
END
$a0$;

-- Register: owner (or staff holding can_manage_devices; the role ceiling makes that owner-only today).
-- No device credentials needed (p_require_device=false): this is how the first device is created.
-- Returns the secret ONCE; it cannot be read again.
CREATE OR REPLACE FUNCTION public.cashier_register_device(
  p_merchant_id uuid, p_name text, p_branch_id uuid DEFAULT NULL, p_permissions jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  a public.cashier_actor_t;
  v_salt bytea := extensions.gen_random_bytes(16);
  v_secret text := encode(extensions.gen_random_bytes(32), 'hex');
  v_id uuid;
  v_name text := btrim(COALESCE(p_name, ''));
BEGIN
  a := public._cashier_actor(p_merchant_id, 'can_manage_devices', NULL, NULL, false);
  IF char_length(v_name) NOT BETWEEN 1 AND 60 THEN
    RAISE EXCEPTION 'invalid device name' USING ERRCODE = '22023';
  END IF;
  -- a branch-bound actor can only register devices for its own branch
  IF a.branch_id IS NOT NULL AND p_branch_id IS DISTINCT FROM a.branch_id THEN
    RAISE EXCEPTION 'NOT_ALLOWED' USING ERRCODE = '42501';
  END IF;
  PERFORM public._cashier_assert_room(p_merchant_id, 'devices');
  BEGIN
    INSERT INTO public.cashier_devices(merchant_id, name, branch_id, secret_salt, secret_hash, permissions, registered_by)
    VALUES (p_merchant_id, v_name, p_branch_id, v_salt,
            public._cashier_device_secret_hash(v_salt, v_secret),
            COALESCE(p_permissions, '{}'::jsonb), a.user_id)
    RETURNING id INTO v_id;
  EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'DEVICE_NAME_TAKEN' USING ERRCODE = 'P0001';
  END;
  PERFORM public._cashier_audit(a, 'device.register', 'cashier_device', v_id::text,
                                jsonb_build_object('name', v_name, 'branch_id', p_branch_id));
  RETURN jsonb_build_object('device_id', v_id, 'device_secret', v_secret, 'name', v_name);
END;
$f$;
REVOKE ALL ON FUNCTION public.cashier_register_device(uuid, text, uuid, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_register_device(uuid, text, uuid, jsonb) TO authenticated;

-- Disable: takes effect on the device's next call (the actor verifies status live).
CREATE OR REPLACE FUNCTION public.cashier_disable_device(p_merchant_id uuid, p_device_id uuid)
 RETURNS void
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE a public.cashier_actor_t; v_n integer;
BEGIN
  a := public._cashier_actor(p_merchant_id, 'can_manage_devices', NULL, NULL, false);
  UPDATE public.cashier_devices
     SET status = 'disabled', disabled_at = now(), disabled_by = a.user_id
   WHERE id = p_device_id AND merchant_id = p_merchant_id AND status = 'active'
     AND (a.branch_id IS NULL OR branch_id = a.branch_id);
  GET DIAGNOSTICS v_n = ROW_COUNT;
  IF v_n = 0 THEN
    -- Already disabled on this shop: a retry, not a refusal. No audit row,
    -- because nothing changed.
    IF EXISTS (SELECT 1 FROM public.cashier_devices d
                WHERE d.id = p_device_id AND d.merchant_id = p_merchant_id
                  AND d.status = 'disabled'
                  AND (a.branch_id IS NULL OR d.branch_id = a.branch_id)) THEN
      RETURN;
    END IF;
    RAISE EXCEPTION 'NOT_ALLOWED' USING ERRCODE = '42501';
  END IF;
  PERFORM public._cashier_audit(a, 'device.disable', 'cashier_device', p_device_id::text, '{}'::jsonb);
END;
$f$;
REVOKE ALL ON FUNCTION public.cashier_disable_device(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_disable_device(uuid, uuid) TO authenticated;
