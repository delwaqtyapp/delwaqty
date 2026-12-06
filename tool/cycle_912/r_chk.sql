DO $c$ BEGIN
 IF (SELECT count(*) FROM public.customer_delivery_debts) <> 1 THEN RAISE EXCEPTION 'debt row lost'; END IF;
 IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid='public.customer_delivery_debts'::regclass) THEN RAISE EXCEPTION 'rls off'; END IF;
 RAISE NOTICE 'retained table re-applied: row kept, rls on';
END $c$;
