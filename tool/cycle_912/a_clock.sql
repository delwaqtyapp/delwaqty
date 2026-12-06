-- grace snapshot (749) survives 912's _mwallet_post, and the clock reads the commission-only balance
DO $a$ DECLARE r record; BEGIN
 SELECT balance, grace_started_at IS NOT NULL clk, grace_hours_at_start hs INTO r FROM public.merchant_commission_accounts WHERE merchant_id='00000000-0000-0000-0000-00000000000b';
 IF NOT r.clk OR r.hs IS DISTINCT FROM 12 THEN RAISE EXCEPTION 'clock shop: clock=% snapshot=% expected true/12', r.clk, r.hs; END IF;
 SELECT balance, grace_started_at IS NOT NULL clk, grace_hours_at_start hs INTO r FROM public.merchant_commission_accounts WHERE merchant_id='00000000-0000-0000-0000-00000000000f';
 IF r.clk OR r.hs IS NOT NULL THEN RAISE EXCEPTION 'fee-only shop: clock=% snapshot=% expected false/null', r.clk, r.hs; END IF;
 SELECT balance, grace_started_at IS NOT NULL clk, grace_hours_at_start hs INTO r FROM public.merchant_commission_accounts WHERE merchant_id='00000000-0000-0000-0000-00000000000c';
 IF r.balance <> -15 OR r.clk OR r.hs IS NOT NULL THEN RAISE EXCEPTION 'reversed-commission shop: balance=% clock=% snapshot=% expected -15/false/null (item 6)', r.balance, r.clk, r.hs; END IF;
 RAISE NOTICE 'a_clock ok';
END $a$;
-- the two strings the 912 postcheck looks for
DO $a$ DECLARE p text; BEGIN
 SELECT prosrc INTO p FROM pg_proc WHERE oid='public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure;
 IF position('v_cbal' in p)=0 OR position('grace_hours_at_start' in p)=0 THEN RAISE EXCEPTION '912 _mwallet_post lacks v_cbal or the 749 snapshot'; END IF;
END $a$;
