-- Rollback 606: EGP-only sweep (wallets + topup_requests).
-- Restores the pre-606 state: the 'SAR' currency defaults on both columns
-- and drops the EGP CHECKs 606 added. No BEGIN/COMMIT (the runner wraps
-- the file). No backup table: prod has 0 SAR rows, so 606 relabelled
-- nothing and there are no rows to restore — rows stay 'EGP', only the
-- defaults go back to 'SAR'. No backup table is created or read here.
--
-- EGP-ONLY CAVEAT: SAR is out entirely, EGP only — the app has not
-- launched in Saudi Arabia. This rollback
-- deliberately reintroduces 'SAR' defaults and must ONLY be run as an
-- emergency undo of 606 (e.g. 606 was applied to the wrong database).
-- Re-applying migration 606 afterwards re-flips everything to EGP.
-- ORDERING: if 607 (commissions branch) also landed, apply the 607 rollback
-- FIRST. 607 repeats 606's default flips, so rolling 606 back first would
-- leave 607's EGP defaults in place and the restore incomplete.
--
-- The rollback ABORTS unless the database is in the post-606 state it
-- expects: both EGP CHECKs must exist, both defaults must currently be
-- 'EGP', and no row may carry a currency other than 'EGP'. Anything else
-- means 606 never ran here (nothing to undo) or was already rolled back —
-- abort loudly instead of leaving a half-rolled-back state.
DO $rb606$
DECLARE
  v_missing text;
  v_bad int;
BEGIN
  -- 606 applied? Both CHECK constraints must exist.
  SELECT string_agg(want.con, ', ')
    INTO v_missing
    FROM (VALUES
      ('public', 'wallets', 'wallets_currency_egp_check'),
      ('public', 'topup_requests', 'topup_requests_currency_egp_check')
    ) AS want(nsp, tbl, con)
   WHERE NOT EXISTS (
     SELECT 1 FROM pg_constraint pc
      JOIN pg_class t ON t.oid = pc.conrelid
      JOIN pg_namespace n ON n.oid = t.relnamespace
      WHERE pc.conname = want.con
        AND t.relname = want.tbl
        AND n.nspname = want.nsp
   );
  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION '606 rollback: 606 not applied, missing CHECK constraint(s): %', v_missing;
  END IF;

  -- Both defaults must currently be 'EGP' (606 ran, no rollback ran yet).
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema = 'public'
       AND column_name = 'currency'
       AND table_name IN ('wallets', 'topup_requests')
       AND column_default IS DISTINCT FROM '''EGP''::text'
  ) THEN
    RAISE EXCEPTION '606 rollback: currency default is not ''EGP'' on wallets/topup_requests; 606 not applied or already rolled back';
  END IF;

  -- No row may carry a currency other than 'EGP'. (Under 606's CHECK this
  -- is always true; a violation means the state is not post-606.)
  SELECT count(*) INTO v_bad FROM public.wallets WHERE currency NOT IN ('EGP');
  IF v_bad > 0 THEN
    RAISE EXCEPTION '606 rollback: wallets has % rows with a currency other than EGP', v_bad;
  END IF;
  SELECT count(*) INTO v_bad FROM public.topup_requests WHERE currency NOT IN ('EGP');
  IF v_bad > 0 THEN
    RAISE EXCEPTION '606 rollback: topup_requests has % rows with a currency other than EGP', v_bad;
  END IF;
END $rb606$;

-- Drop the EGP CHECKs first, then restore the pre-606 'SAR' defaults.
-- (No IF EXISTS on the DROPs: the DO block above already proved both
-- constraints exist, so a failure here is a real error, not a no-op.)
ALTER TABLE public.wallets DROP CONSTRAINT wallets_currency_egp_check;
ALTER TABLE public.topup_requests DROP CONSTRAINT topup_requests_currency_egp_check;

ALTER TABLE public.wallets ALTER COLUMN currency SET DEFAULT 'SAR';
ALTER TABLE public.topup_requests ALTER COLUMN currency SET DEFAULT 'SAR';
