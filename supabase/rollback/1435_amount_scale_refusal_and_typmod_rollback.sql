-- 1435_amount_scale_refusal_and_typmod_rollback.sql
--
-- Puts both amount guards back the way 1380 and 1023 left them, and both columns back to bare numeric.
--
-- WHAT IT DOES NOT DO, and cannot: it does not restore a row above scale 2, because the migration refused
-- to round one and there is nothing to un-round. And it does not un-refuse a figure a caller was told about:
-- a refusal wrote no row, so there is no state to reverse - only the guard goes back.
--
-- The typmods go back to bare numeric rather than to another typmod: bare numeric is what the columns were,
-- and a rollback restores what it replaced.

DO $bodies$
DECLARE v_def text; v_hits integer;
BEGIN
  v_def := pg_get_functiondef('public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure);
  v_hits := (length(v_def) - length(replace(v_def, chr(10) || '     OR round(p_amount, 2) <> p_amount', ''))) / length(chr(10) || '     OR round(p_amount, 2) <> p_amount');
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1435 rollback: the third-decimal clause appears % time(s) in create_topup_request, not once. Nothing was changed.', v_hits;
  END IF;
  v_def := replace(v_def, chr(10) || '     OR round(p_amount, 2) <> p_amount', '');
  EXECUTE v_def;

  v_def := pg_get_functiondef('public.merchant_request_payout(numeric,uuid,text)'::regprocedure);
  IF position(' OR round(p_amount, 2) <> p_amount' in v_def) = 0 THEN
    RAISE EXCEPTION '1435 rollback: merchant_request_payout does not carry the third-decimal clause, so this rollback has nothing to remove from it. Nothing was changed.';
  END IF;
  v_def := replace(v_def, ' OR round(p_amount, 2) <> p_amount', '');
  EXECUTE v_def;
END $bodies$;

ALTER TABLE public.merchant_payout_requests ALTER COLUMN amount TYPE numeric;
ALTER TABLE public.merchant_ledger ALTER COLUMN amount TYPE numeric;

-- The record. Written only when the post-state is the one this rollback installs: neither body carries the
-- clause, and neither column carries a typmod.
DO $record$
DECLARE v_topup text; v_payout text; v_t1 text; v_t2 text;
BEGIN
  v_topup := pg_get_functiondef('public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure);
  v_payout := pg_get_functiondef('public.merchant_request_payout(numeric,uuid,text)'::regprocedure);
  SELECT format_type(atttypid, atttypmod) INTO v_t1
    FROM pg_attribute WHERE attrelid = 'public.merchant_payout_requests'::regclass AND attname = 'amount';
  SELECT format_type(atttypid, atttypmod) INTO v_t2
    FROM pg_attribute WHERE attrelid = 'public.merchant_ledger'::regclass AND attname = 'amount';
  IF to_regclass('supabase_migrations.rollback_records') IS NOT NULL
     AND position('round(p_amount, 2) <> p_amount' in v_topup) = 0
     AND position('round(p_amount, 2) <> p_amount' in v_payout) = 0
     AND v_t1 = 'numeric' AND v_t2 = 'numeric'
  THEN
    INSERT INTO supabase_migrations.rollback_records (version, reason)
    VALUES ('1435', 'rolled back 1435: neither create_topup_request nor merchant_request_payout refuses a third decimal any more, and merchant_payout_requests.amount and merchant_ledger.amount are bare numeric again. A figure with a third decimal can be stored and silently rounded, which is the state this migration was written to end')
    ON CONFLICT (version) DO UPDATE
      SET rolled_back_at = now(), reason = excluded.reason, operator = current_user;
  END IF;
END
$record$;
