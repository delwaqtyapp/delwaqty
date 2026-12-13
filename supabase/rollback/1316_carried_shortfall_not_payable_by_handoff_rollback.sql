-- Rollback for 1316: restore public.confirm_handoff(uuid) to the body 894, 896 and 907 left
-- behind, in which the handoff settles whichever goods obligation is open for the order at
-- its full amount.
--
-- This restores a defect on purpose: that is what a rollback is for. It reverses the two
-- splices in the opposite order to the migration and refuses to guess at a body it does not
-- recognise, so a body that was changed by something else after 1316 is left alone.
DO $r1316$
DECLARE
  v_def text;
  v_a text;
  v_b text;
  v_n int;
BEGIN
  IF to_regprocedure('public.confirm_handoff(uuid)') IS NULL THEN
    RAISE EXCEPTION 'r1316: public.confirm_handoff(uuid) is not present, so there is nothing to restore';
  END IF;

  v_def := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);

  IF position('v_ob_carried_at' in v_def) = 0 THEN
    RAISE NOTICE 'r1316: confirm_handoff does not read carried_at, so 1316 is not applied to this database';
    RETURN;
  END IF;

  -- (2) the guard, removed first so the declaration below is no longer referenced
  v_b := $q$    SELECT id, amount, carried_at INTO v_ob_id, v_ob_amount, v_ob_carried_at
      FROM public.driver_obligations
     WHERE order_id = p_order_id AND kind = 'goods' AND status = 'open'
     FOR UPDATE;
    -- 1316: a carried row is a debt created after this handoff was already confirmed: the
    -- cash that did not arrive when the captain settled short. This door records goods
    -- changing hands and holds no receipt for money, so it leaves that row open and owed,
    -- and it says so in its answer instead of reporting a settlement it did not make. The
    -- doors that record money received close it: the remittance QR, merchant_stop_remittance
    -- in cash mode, and the merchant's own confirmation of payment.
    IF v_ob_id IS NOT NULL AND v_ob_carried_at IS NOT NULL THEN
      RETURN jsonb_build_object('ok', true, 'settled', false,
                                'carried_shortfall_open', v_ob_amount,
                                'obligation_id', v_ob_id);
    END IF;
    IF v_ob_id IS NOT NULL THEN$q$;
  v_a := $q$    SELECT id, amount INTO v_ob_id, v_ob_amount
      FROM public.driver_obligations
     WHERE order_id = p_order_id AND kind = 'goods' AND status = 'open'
     FOR UPDATE;
    IF v_ob_id IS NOT NULL THEN$q$;
  v_n := (length(v_def) - length(replace(v_def, v_b, ''))) / length(v_b);
  IF v_n <> 1 THEN
    RAISE EXCEPTION 'r1316: the settlement guard 1316 installed appears % times, not once, so this file will not guess at a body it does not recognise. Nothing has been changed by this attempt.', v_n;
  END IF;
  v_def := replace(v_def, v_b, v_a);

  -- (1) the declaration
  v_b := $q$  v_state text; v_ob_id uuid; v_ob_amount numeric; v_drv uuid;
  v_ob_carried_at timestamptz;   -- 1316: set when the only open goods row is a carried shortfall$q$;
  v_a := $q$  v_state text; v_ob_id uuid; v_ob_amount numeric; v_drv uuid;$q$;
  v_n := (length(v_def) - length(replace(v_def, v_b, ''))) / length(v_b);
  IF v_n <> 1 THEN
    RAISE EXCEPTION 'r1316: the declaration 1316 added appears % times, not once, so this file will not guess at a body it does not recognise. Nothing has been changed by this attempt.', v_n;
  END IF;
  v_def := replace(v_def, v_b, v_a);

  EXECUTE v_def;
END
$r1316$;

DO $rpc1316$
DECLARE
  v_def text;
BEGIN
  v_def := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  IF position('v_ob_carried_at' in v_def) > 0 THEN
    RAISE EXCEPTION 'r1316 postcheck: confirm_handoff still reads carried_at after the rollback';
  END IF;
  IF position('carried_shortfall_open' in v_def) > 0 THEN
    RAISE EXCEPTION 'r1316 postcheck: confirm_handoff still answers with the carried shortfall after the rollback';
  END IF;
  IF position('_749_settle_obligation(v_ob_id' in v_def) = 0 THEN
    RAISE EXCEPTION 'r1316 postcheck: the restored body does not settle the handoff, so the rollback left a door that settles nothing';
  END IF;
END
$rpc1316$;
