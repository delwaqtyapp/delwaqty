-- Rollback for 623: removes the wallet debit from create_order and puts the
-- 415 wallet refusal back where it stood - immediately before the card
-- refusal - patching the live text in place so every other line of the
-- production body stays as it is (566 key mandate, 550 search_path).
-- Guarded: it only runs while the body is still the 623 body, and it
-- verifies the restored body against the pinned pre-623 image.
-- No BEGIN/COMMIT: the applier owns the transaction.

DO $do$
DECLARE
  v_oid oid := 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text)'::regprocedure;
  v_def text := pg_get_functiondef(v_oid);
  v_new text;
  v_md5 text;
  v_start text := E'\n\n  -- 623: wallet orders are debited here';
  v_end text := E'  -- 526: auto-accept';
  v_card text := E'  if p_payment_method = ''card'' then';
  v_refusal text := $r$  if p_payment_method = 'wallet' then
    raise exception 'WALLET_PAYMENT_NOT_AVAILABLE';
  end if;
$r$;
  p_start int;
  p_end int;
  p_card int;
BEGIN
  IF position('623:' in v_def) = 0 THEN
    RAISE EXCEPTION '623 rollback: create_order is not the 623 body; review by hand';
  END IF;

  -- 1. cut the debit block, leading blank line included
  p_start := position(v_start in v_def);
  IF p_start = 0 THEN
    RAISE EXCEPTION '623 rollback: debit block start not found; review by hand';
  END IF;
  p_end := position(v_end in v_def);
  IF p_end = 0 OR p_end < p_start THEN
    RAISE EXCEPTION '623 rollback: debit block end not found; review by hand';
  END IF;
  v_new := substr(v_def, 1, p_start - 1) || E'\n\n' || substr(v_def, p_end);

  -- 2. put the refusal back immediately before the card refusal
  p_card := position(v_card in v_new);
  IF p_card = 0 THEN
    RAISE EXCEPTION '623 rollback: card refusal anchor not found; review by hand';
  END IF;
  v_new := substr(v_new, 1, p_card - 1) || v_refusal || substr(v_new, p_card);

  EXECUTE v_new;

  -- 3. the restored body must be the pre-623 image, byte for byte
  v_def := pg_get_functiondef(v_oid);
  IF position('623:' in v_def) > 0 OR position('INSUFFICIENT_WALLET_BALANCE' in v_def) > 0 THEN
    RAISE EXCEPTION '623 rollback postcheck: debit block survived';
  END IF;
  IF position('WALLET_PAYMENT_NOT_AVAILABLE' in v_def) = 0 THEN
    RAISE EXCEPTION '623 rollback postcheck: wallet refusal not restored';
  END IF;
  v_md5 := md5((SELECT prosrc FROM pg_proc WHERE oid = v_oid));
  IF v_md5 <> 'd0d0d696bc52829b017d31f81fe6c1a8' THEN
    RAISE EXCEPTION '623 rollback postcheck: restored body md5 % is not the pre-623 image; review by hand', v_md5;
  END IF;
END
$do$;
