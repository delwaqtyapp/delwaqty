DO $a$ DECLARE r numeric; BEGIN
 SELECT balance INTO r FROM public.merchant_commission_accounts WHERE merchant_id='00000000-0000-0000-0000-00000000000d';
 IF r IS DISTINCT FROM -8 THEN RAISE EXCEPTION 'seeded: shop with a manual adjust has balance % expected -8', r; END IF;
 RAISE NOTICE 'seeded manual-adjust shop ok';
END $a$;
