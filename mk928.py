import os
os.chdir('/tmp/wt928')
view_new = open('/tmp/view_new.sql').read().rstrip() + '\n'
view_old = open('/tmp/view_old.sql').read()
start = view_old.index('CREATE OR REPLACE VIEW public.account_wallet_balances')
old = view_old[start:]
old = old.replace("\nREVOKE ALL ON public.account_day_totals      FROM PUBLIC, anon, authenticated;\n", "\n")
old = old.rstrip() + '\n'

header = """-- 928: the merchant's wallet headline told him two things that were not true.
--
-- 1. An order settled at 0% commission leaves no commission row. _mwallet_post
--    returns early when the amount is zero, and both commission ledgers carry
--    CHECK (amount <> 0), so "settled at zero" cannot be written as a row at
--    all. 851 read the absence of a row as "not settled yet", which meant the
--    first 0% order a merchant delivered froze his headline for good:
--    pending_commission_orders stuck at 1, available NULL, dues_known false,
--    and no writer able to repair it because the row it would need is illegal.
--    The inference now compares the commission the order's own rate would have
--    posted. An order whose rate is zero is settled with nothing to show for it.
--
-- 2. available summed merchant_cash_ledger. merchant_borne_excess rows are
--    memos: 749 writes them directly, copies balance_after, and leaves
--    merchant_cash_balances untouched - its own comment says "informational
--    ledger row (balance unchanged)". Summing the ledger therefore showed a
--    merchant his own uncovered insurance loss as money he could withdraw.
--    The cash side now reads merchant_cash_balances.balance, the number the
--    path that moves money maintains, so a row written outside
--    _merchant_cash_credit is a memo by construction and cannot become a
--    balance.
--
-- View only: no table, function, column or grant changes, so nothing that
-- writes money moves. my_wallet_summary reads these columns and needed no edit.
--
-- Drift guard: this replaces 851's definition whole, so it refuses to run
-- against anything that is not 851's view.

DO $drift$
DECLARE v_def text;
BEGIN
  IF to_regclass('public.account_wallet_balances') IS NULL THEN
    RAISE EXCEPTION '928 A0: account_wallet_balances is not in this database';
  END IF;
  v_def := pg_get_viewdef('public.account_wallet_balances'::regclass, true);
  IF position('merchant_cash_ledger' IN v_def) = 0 OR position('GROUP BY merchant_id) cl' IN v_def) = 0 THEN
    RAISE EXCEPTION '928 A0: account_wallet_balances is not the 851 definition this replaces - the cash side does not sum merchant_cash_ledger, so this file is running against a view someone else has already changed';
  END IF;
END $drift$;

"""

postcheck = """
-- \u2500\u2500 postcheck: both defects are gone from the definition that is live \u2500\u2500\u2500\u2500\u2500\u2500
DO $check$
DECLARE v_def text;
BEGIN
  v_def := pg_get_viewdef('public.account_wallet_balances'::regclass, true);
  IF position('merchant_cash_balances cb' IN v_def) = 0 THEN
    RAISE EXCEPTION '928 postcheck: the cash side is not reading merchant_cash_balances - a merchant_borne_excess memo would count as money he can take';
  END IF;
  IF position('cl.s' IN v_def) > 0 THEN
    RAISE EXCEPTION '928 postcheck: the ledger sum survived somewhere in the view (cl.s), so a memo can still reach a balance';
  END IF;
  IF position('get_commission_rate' IN v_def) = 0 OR position('_resolve_commission_rate' IN v_def) = 0 THEN
    RAISE EXCEPTION '928 postcheck: the pending inference does not compare against the effective rate, so a 0 percent order still freezes the headline';
  END IF;
  IF has_table_privilege('authenticated', 'public.account_wallet_balances', 'SELECT')
     OR has_table_privilege('anon', 'public.account_wallet_balances', 'SELECT') THEN
    RAISE EXCEPTION '928 postcheck: account_wallet_balances is readable by authenticated or anon directly';
  END IF;
  IF has_function_privilege('anon', 'public.my_wallet_summary(text,uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '928 postcheck: anon can execute my_wallet_summary';
  END IF;
END $check$;
"""

mig = header + view_new + "\nREVOKE ALL ON public.account_wallet_balances FROM PUBLIC, anon, authenticated;\n" + postcheck
open('supabase/migrations/928_wallet_summary_truth.sql', 'w').write(mig)

rb = """-- 928 rollback: restore 851's account_wallet_balances exactly as it stood.
--
-- The view is replaced whole in both directions, so the rollback puts back the
-- ledger sum and the row-existence inference that 851 shipped. It restores
-- nothing else because 928 changed nothing else: no table, no function, no
-- grant.

""" + old + "\nREVOKE ALL ON public.account_wallet_balances FROM PUBLIC, anon, authenticated;\n"
open('supabase/rollback/928_wallet_summary_truth_rollback.sql', 'w').write(rb)
print("migration", len(mig.splitlines()), "lines; rollback", len(rb.splitlines()))
