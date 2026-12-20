-- Rollback for 1320: the three wallet funnels refuse a value that is not a finite number.
-- Restores each guard to the exact line the migration replaced, and refuses if the patched line is
-- not there to reverse.
DO $p_rwc$
DECLARE v_def text; v_n integer;
  v_a constant text := $q$  -- 1320: a credit is money coming in, so the amount must be a positive finite number. The old
  -- test was `p_amount <= 0`, and 'NaN' <= 0 is FALSE in Postgres because NaN sorts above every
  -- value, so a NaN credit passed the only guard there was and wrote a balance that no later
  -- comparison can reason about. NOT (x > 0 AND x < 'Infinity') is FALSE only for a finite value
  -- above zero.
  if p_amount is null or not (p_amount > 0 and p_amount < 'Infinity'::numeric) then
    return jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  end if;$q$;
  v_b constant text := $q$  if p_amount is null or p_amount <= 0 then return jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT'); end if;$q$;
BEGIN
  v_def := pg_get_functiondef('public._wallet_credit(uuid,numeric,text,text,uuid)'::regprocedure);
  IF position('p_amount is null or p_amount <= 0 then' in v_def) > 0 THEN
    RAISE NOTICE '1320: public._wallet_credit(uuid,numeric,text,text,uuid) still carries its zero-only test; nothing to roll back';
    RETURN;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1320: the guard in public._wallet_credit(uuid,numeric,text,text,uuid) appears % times, expected 1', v_n;
  END IF;
  EXECUTE replace(v_def, v_a, v_b);
END
$p_rwc$;
DO $p_rdw$
DECLARE v_def text; v_n integer;
  v_a constant text := $q$  IF p_amount IS NULL OR p_amount = 0 THEN RETURN NULL; END IF;
  -- 1320: a post is signed, so this guard cannot be `> 0`: a negative amount is a debit and is
  -- legitimate here, and zero is the no-op the line above already answers. What is not legitimate
  -- is a value that is not a finite number at all, and abs() is the form that leaves the sign
  -- alone: abs('NaN') is NaN and `NaN < 'Infinity'` is FALSE, so NaN and both infinities are
  -- refused while every finite value of either sign passes. It refuses loudly instead of returning
  -- NULL the way zero does, because a caller that computed a NaN has a bug and a silent no-op
  -- would let it believe the money moved.
  IF NOT (abs(p_amount) < 'Infinity'::numeric) THEN
    RAISE EXCEPTION '1320: this post refuses an amount that is not a finite number';
  END IF;$q$;
  v_b constant text := $q$  IF p_amount IS NULL OR p_amount = 0 THEN RETURN NULL; END IF;$q$;
BEGIN
  v_def := pg_get_functiondef('public._dwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure);
  -- Nothing to undo unless the finite guard is actually installed. The old test asked whether the
  -- guard was present and returned early when it was, which is the one state this rollback exists
  -- to reverse.
  IF position('IF NOT (abs(p_amount) < ' in v_def) = 0 THEN
    RAISE NOTICE '1320: public._dwallet_post(uuid,text,numeric,uuid,text,uuid) carries no finite-number guard; nothing to roll back';
    RETURN;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1320: the guard in public._dwallet_post(uuid,text,numeric,uuid,text,uuid) appears % times, expected 1', v_n;
  END IF;
  EXECUTE replace(v_def, v_a, v_b);
END
$p_rdw$;
DO $p_rmw$
DECLARE v_def text; v_n integer;
  v_a constant text := $q$  IF p_amount IS NULL OR p_amount = 0 THEN RETURN NULL; END IF;
  -- 1320: a post is signed, so this guard cannot be `> 0`: a negative amount is a debit and is
  -- legitimate here, and zero is the no-op the line above already answers. What is not legitimate
  -- is a value that is not a finite number at all, and abs() is the form that leaves the sign
  -- alone: abs('NaN') is NaN and `NaN < 'Infinity'` is FALSE, so NaN and both infinities are
  -- refused while every finite value of either sign passes. It refuses loudly instead of returning
  -- NULL the way zero does, because a caller that computed a NaN has a bug and a silent no-op
  -- would let it believe the money moved.
  IF NOT (abs(p_amount) < 'Infinity'::numeric) THEN
    RAISE EXCEPTION '1320: this post refuses an amount that is not a finite number';
  END IF;$q$;
  v_b constant text := $q$  IF p_amount IS NULL OR p_amount = 0 THEN RETURN NULL; END IF;$q$;
BEGIN
  v_def := pg_get_functiondef('public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure);
  -- Nothing to undo unless the finite guard is actually installed. The old test asked whether the
  -- guard was present and returned early when it was, which is the one state this rollback exists
  -- to reverse.
  IF position('IF NOT (abs(p_amount) < ' in v_def) = 0 THEN
    RAISE NOTICE '1320: public._mwallet_post(uuid,text,numeric,uuid,text,uuid) carries no finite-number guard; nothing to roll back';
    RETURN;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1320: the guard in public._mwallet_post(uuid,text,numeric,uuid,text,uuid) appears % times, expected 1', v_n;
  END IF;
  EXECUTE replace(v_def, v_a, v_b);
END
$p_rmw$;
DO $rpc_nan$
DECLARE v_def text;
BEGIN
  v_def := pg_get_functiondef('public._wallet_credit(uuid,numeric,text,text,uuid)'::regprocedure);
  IF position('p_amount <= 0' in v_def) = 0 THEN
    RAISE EXCEPTION 'rollback 1320 postcheck: _wallet_credit did not come back to its zero test';
  END IF;
  v_def := pg_get_functiondef('public._dwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure);
  IF position('abs(p_amount) < ''Infinity''' in v_def) > 0 THEN
    RAISE EXCEPTION 'rollback 1320 postcheck: _dwallet_post still carries the finite-number guard';
  END IF;
  v_def := pg_get_functiondef('public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure);
  IF position('abs(p_amount) < ''Infinity''' in v_def) > 0 THEN
    RAISE EXCEPTION 'rollback 1320 postcheck: _mwallet_post still carries the finite-number guard';
  END IF;
END
$rpc_nan$;
