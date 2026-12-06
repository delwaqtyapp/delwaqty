import sys
# args: name fee_bal fee_clock both_bal both_clock rowsF rowsB
name,fb,fc,bb,bc=sys.argv[1:6]
F="'00000000-0000-0000-0000-00000000000f'";B="'00000000-0000-0000-0000-00000000000b'"
print(f"""DO $a$ DECLARE r record; n bigint; BEGIN
 SELECT balance, grace_started_at IS NOT NULL AS clk INTO r FROM public.merchant_commission_accounts WHERE merchant_id={F};
 IF r.balance <> {fb} OR r.clk IS DISTINCT FROM {fc} THEN RAISE EXCEPTION '{name}: fee-only shop balance=% clock=% expected {fb}/{fc}', r.balance, r.clk; END IF;
 SELECT balance, grace_started_at IS NOT NULL AS clk INTO r FROM public.merchant_commission_accounts WHERE merchant_id={B};
 IF r.balance <> {bb} OR r.clk IS DISTINCT FROM {bc} THEN RAISE EXCEPTION '{name}: both shop balance=% clock=% expected {bb}/{bc}', r.balance, r.clk; END IF;
 SELECT count(*) INTO n FROM public.merchant_commission_ledger;
 RAISE NOTICE '{name} ok, ledger rows=%', n;
END $a$;""")
