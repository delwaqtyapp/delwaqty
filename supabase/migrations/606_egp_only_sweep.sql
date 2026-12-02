-- 606: EGP-only sweep (SAR is out entirely, EGP only; the app has not
-- launched in Saudi Arabia). These are the last two
-- currency defaults still saying 'SAR' at HEAD: wallets and topup_requests.
-- Already EGP before this migration: platform_commissions (227),
-- commission_rules / platform_settlements / regional_collections (500), and
-- every other currency column in the repo (delivery_pricing, driver_earnings,
-- driver_obligations, merchant_ledger, merchant_payout_requests, ride_pricing,
-- rides, payment_transactions, admin_provider_pricing 397, direct dues 529).
-- The three functions that used to write 'SAR' (set_commission_rate,
-- platform_commission_for_reference, submit_settlement_request) were rewritten
-- to 'EGP' by 500 and no later migration redefines them with 'SAR'; the live
-- wallet writers (410, 558) and the Dart wallet insert pass 'EGP' explicitly,
-- and no currency CHECK / allowlist exists anywhere. 600 (commissions branch,
-- not in master) flips the other five tables but not wallets, so the
-- topup_requests flip here overlaps it idempotently.
-- This migration flips the two remaining defaults, backfills existing 'SAR'
-- rows to 'EGP' (label only — rates are percentages, no amounts change), and
-- adds a CHECK (currency = 'EGP') on both tables so no future writer can
-- reintroduce SAR. Precondition aborts if a row carries a currency other than
-- EGP/SAR (an unknown currency must not be silently rewritten).
-- One-time backup (audit only): public.currency_606_backup captures every
-- row this migration relabels (table + row id + old currency) BEFORE the
-- UPDATEs run. The table is created by 606 itself at apply time (504
-- precedent: regions_name_fix_backup) and is kept afterwards as an audit
-- trail — no other migration writes to it, and the 606 rollback does NOT
-- restore rows from it: rows relabelled to 'EGP' stay 'EGP' after a
-- rollback; only the defaults go back to 'SAR' (see the rollback file). It may legitimately
-- be empty: every live writer already passes 'EGP' explicitly, so zero
-- 'SAR' rows may exist at apply time; an empty backup then correctly
-- records that nothing was relabelled. Only rows 606 changes ('SAR' rows)
-- are backed up; 'EGP' rows are untouched by 606 and need no backup.
-- Re-runnable. No top-level BEGIN/COMMIT.

-- 1. One-time backup table for the rows 606 relabels (504 pattern).
CREATE TABLE IF NOT EXISTS public.currency_606_backup (
  table_name text NOT NULL,
  row_id uuid NOT NULL,
  old_currency text NOT NULL,
  backed_up_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (table_name, row_id)
);
ALTER TABLE public.currency_606_backup ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.currency_606_backup FROM anon, authenticated;

DO $a606$
DECLARE
  v_bad int;
BEGIN
  SELECT count(*) INTO v_bad FROM public.wallets
   WHERE currency NOT IN ('EGP', 'SAR');
  IF v_bad > 0 THEN
    RAISE EXCEPTION '606: wallets has % rows with a currency other than EGP/SAR', v_bad;
  END IF;
  SELECT count(*) INTO v_bad FROM public.topup_requests
   WHERE currency NOT IN ('EGP', 'SAR');
  IF v_bad > 0 THEN
    RAISE EXCEPTION '606: topup_requests has % rows with a currency other than EGP/SAR', v_bad;
  END IF;

  -- 2. Back up every row 606 is about to relabel, BEFORE the UPDATEs.
  -- ON CONFLICT DO NOTHING keeps a re-run a no-op (rows are 'EGP' by then).
  INSERT INTO public.currency_606_backup (table_name, row_id, old_currency)
  SELECT 'wallets', id, currency FROM public.wallets WHERE currency = 'SAR'
  ON CONFLICT DO NOTHING;
  INSERT INTO public.currency_606_backup (table_name, row_id, old_currency)
  SELECT 'topup_requests', id, currency FROM public.topup_requests WHERE currency = 'SAR'
  ON CONFLICT DO NOTHING;

  UPDATE public.wallets SET currency = 'EGP' WHERE currency = 'SAR';
  UPDATE public.topup_requests SET currency = 'EGP' WHERE currency = 'SAR';
END;
$a606$;

ALTER TABLE public.wallets ALTER COLUMN currency SET DEFAULT 'EGP';
ALTER TABLE public.topup_requests ALTER COLUMN currency SET DEFAULT 'EGP';

ALTER TABLE public.wallets DROP CONSTRAINT IF EXISTS wallets_currency_egp_check;
ALTER TABLE public.wallets ADD CONSTRAINT wallets_currency_egp_check CHECK (currency = 'EGP');
ALTER TABLE public.topup_requests DROP CONSTRAINT IF EXISTS topup_requests_currency_egp_check;
ALTER TABLE public.topup_requests ADD CONSTRAINT topup_requests_currency_egp_check CHECK (currency = 'EGP');
