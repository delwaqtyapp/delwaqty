DO $c$ DECLARE n bigint; BEGIN SELECT count(*) INTO n FROM public.merchant_commission_ledger WHERE kind='adjust'; RAISE NOTICE 'adjust rows=%', n; END $c$;
