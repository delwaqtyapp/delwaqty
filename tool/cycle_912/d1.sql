DO $a$ DECLARE r numeric; BEGIN
 SELECT balance INTO r FROM public.merchant_commission_accounts WHERE merchant_id='00000000-0000-0000-0000-00000000000d';
 IF r IS DISTINCT FROM 7 THEN RAISE EXCEPTION 'after rollback: shop with a manual adjust has balance % expected 7', r; END IF;
 RAISE NOTICE 'after rollback manual-adjust shop ok';
END $a$;
