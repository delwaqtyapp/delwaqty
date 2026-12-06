DO $d$ DECLARE r jsonb; BEGIN
 INSERT INTO customer_delivery_debts(user_id,order_id,amount) VALUES ('00000000-0000-0000-0000-0000000000a3','00000000-0000-0000-0000-0000000000c1',15);
 INSERT INTO order_direct_payments VALUES ('00000000-0000-0000-0000-0000000000c1','paid_marked', now() + interval '30 minutes');
 PERFORM set_config('t.uid','00000000-0000-0000-0000-0000000000a3',false);
 r := public.get_my_order_block();
 IF (r->>'blocked') IS DISTINCT FROM 'true' OR (r->>'transfer_pending') IS DISTINCT FROM 'true' OR (r->'debts'->0->>'transfer_state') IS DISTINCT FROM 'paid_marked' OR (r->'debts'->0->>'shop_confirm_deadline') IS NULL THEN RAISE EXCEPTION 'block read wrong: %', r; END IF;
 IF position('الدعم' in (r->>'message_ar')) = 0 THEN RAISE EXCEPTION 'message does not point the customer at support: %', r; END IF;
 IF position('المهلة' in (r->>'message_ar')) <> 0 THEN RAISE EXCEPTION 'message still describes a transfer deadline'; END IF;
 -- a debt with no direct payment: no deadline talk
 UPDATE order_direct_payments SET state='confirmed';
 r := public.get_my_order_block();
 IF (r->>'transfer_pending') IS DISTINCT FROM 'false' OR position('المهلة' in (r->>'message_ar')) <> 0 OR position('الدعم' in (r->>'message_ar')) = 0 THEN RAISE EXCEPTION 'block message wrong without a pending transfer: %', r; END IF;
 DELETE FROM order_direct_payments;
 r := public.get_my_order_block();
 IF (r->>'blocked') IS DISTINCT FROM 'true' OR (r->>'transfer_pending') IS DISTINCT FROM 'false' THEN RAISE EXCEPTION 'no-transfer block wrong: %', r; END IF;
 RAISE NOTICE 'order block read ok';
END $d$;
