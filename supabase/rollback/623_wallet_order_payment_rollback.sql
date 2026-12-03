-- Rollback for 623: removes the wallet debit from create_order and restores
-- the 415 wallet refusal, patching the live text in place so every other line
-- of the production body stays as it is (566 key mandate, 550 search_path).
-- Guarded: it only runs while the body is still the 623 body.
-- No BEGIN/COMMIT: the applier owns the transaction.

DO $do$
DECLARE
  v_oid oid := 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text)'::regprocedure;
  v_def text := pg_get_functiondef(v_oid);
  v_new text;
  v_start text := E'  -- 623: wallet orders are debited here';
  v_refusal text := $r$  if p_payment_method = 'wallet' then
    raise exception 'WALLET_PAYMENT_NOT_AVAILABLE';
  end if;
$r$;
  v_pos int;
  v_tail text;
BEGIN
  IF position('623:' in v_def) = 0 THEN
    RAISE EXCEPTION '623 rollback: create_order is not the 623 body; review by hand';
  END IF;
  v_pos := position(v_start in v_def);
  IF v_pos = 0 THEN
    RAISE EXCEPTION '623 rollback: debit block start not found; review by hand';
  END IF;
  -- The debit block runs from its comment to the end of the wallet branch,
  -- which is the line before the 526 auto-accept comment.
  v_tail := substr(v_def, v_pos);
  IF position('  -- 526: auto-accept' in v_tail) = 0 THEN
    RAISE EXCEPTION '623 rollback: block end not found; review by hand';
  END IF;
  v_new := substr(v_def, 1, v_pos - 1)
        || v_refusal
        || substr(v_tail, position('  -- 526: auto-accept' in v_tail));
  EXECUTE v_new;

  v_def := pg_get_functiondef(v_oid);
  IF position('623:' in v_def) > 0 OR position('INSUFFICIENT_WALLET_BALANCE' in v_def) > 0 THEN
    RAISE EXCEPTION '623 rollback postcheck: debit block survived';
  END IF;
  IF position('WALLET_PAYMENT_NOT_AVAILABLE' in v_def) = 0 THEN
    RAISE EXCEPTION '623 rollback postcheck: wallet refusal not restored';
  END IF;
  IF position('INVALID_IDEMPOTENCY_KEY' in v_def) = 0 THEN
    RAISE EXCEPTION '623 rollback postcheck: the 566 key mandate is gone';
  END IF;
END
$do$;
