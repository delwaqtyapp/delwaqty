DO $d$ DECLARE r jsonb; n int; BEGIN
 PERFORM set_config('t.uid','00000000-0000-0000-0000-0000000000a2',false);
 r := public.admin_list_disputed_refusal_fees();
 IF (r->>'ok') IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'list did not answer ok: %', r; END IF;
 IF jsonb_array_length(r->'disputes') IS DISTINCT FROM 0 THEN RAISE EXCEPTION 'listed before any dispute: %', r; END IF;
 PERFORM set_config('t.uid','00000000-0000-0000-0000-0000000000a1',false);
 IF (public.merchant_dispute_refusal_fee('00000000-0000-0000-0000-0000000000c1','not as described')->>'code') <> 'OK' THEN RAISE EXCEPTION 'dispute 1'; END IF;
 IF (public.merchant_dispute_refusal_fee('00000000-0000-0000-0000-0000000000c2')->>'code') <> 'OK' THEN RAISE EXCEPTION 'dispute 2'; END IF;
 -- who was told: c1 (region e1) -> owner a0 and a2; c2 (region e2) -> owner a0 and a6. Not a5 (no permission),
 -- not a7 (not an active admin), not a6 for c1, not a2 for c2.
 SELECT count(*) INTO n FROM notifications WHERE type='refusal_fee_dispute';
 IF n <> 4 THEN RAISE EXCEPTION 'notices=% expected 4', n; END IF;
 IF NOT EXISTS (SELECT 1 FROM notifications WHERE type='refusal_fee_dispute' AND user_id='00000000-0000-0000-0000-0000000000a2' AND data->>'order_id'='00000000-0000-0000-0000-0000000000c1')
  OR EXISTS (SELECT 1 FROM notifications WHERE type='refusal_fee_dispute' AND user_id='00000000-0000-0000-0000-0000000000a2' AND data->>'order_id'='00000000-0000-0000-0000-0000000000c2')
  OR NOT EXISTS (SELECT 1 FROM notifications WHERE type='refusal_fee_dispute' AND user_id='00000000-0000-0000-0000-0000000000a6' AND data->>'order_id'='00000000-0000-0000-0000-0000000000c2')
  OR EXISTS (SELECT 1 FROM notifications WHERE type='refusal_fee_dispute' AND user_id='00000000-0000-0000-0000-0000000000a6' AND data->>'order_id'='00000000-0000-0000-0000-0000000000c1')
  OR (SELECT count(*) FROM notifications WHERE type='refusal_fee_dispute' AND user_id='00000000-0000-0000-0000-0000000000a0') <> 2
  OR EXISTS (SELECT 1 FROM notifications WHERE type='refusal_fee_dispute' AND user_id IN ('00000000-0000-0000-0000-0000000000a5','00000000-0000-0000-0000-0000000000a7','00000000-0000-0000-0000-0000000000a1')) THEN
   RAISE EXCEPTION 'notices reached the wrong people: %', (SELECT jsonb_agg(jsonb_build_object('u',right(user_id::text,2),'o',right(data->>'order_id',2))) FROM notifications WHERE type='refusal_fee_dispute');
 END IF;
 -- the lists: each reviewer sees only his region; the owner sees both
 PERFORM set_config('t.uid','00000000-0000-0000-0000-0000000000a2',false);
 r := public.admin_list_disputed_refusal_fees();
 IF (r->>'ok') IS DISTINCT FROM 'true' OR jsonb_array_length(r->'disputes') IS DISTINCT FROM 1 OR (r->'disputes'->0->>'order_id') IS DISTINCT FROM '00000000-0000-0000-0000-0000000000c1' OR (r->'disputes'->0->>'merchant_note') IS DISTINCT FROM 'not as described' THEN RAISE EXCEPTION 'a2 list wrong: %', r; END IF;
 PERFORM set_config('t.uid','00000000-0000-0000-0000-0000000000a6',false);
 r := public.admin_list_disputed_refusal_fees();
 IF (r->>'ok') IS DISTINCT FROM 'true' OR jsonb_array_length(r->'disputes') IS DISTINCT FROM 1 OR (r->'disputes'->0->>'order_id') IS DISTINCT FROM '00000000-0000-0000-0000-0000000000c2' THEN RAISE EXCEPTION 'a6 list wrong: %', r; END IF;
 PERFORM set_config('t.uid','00000000-0000-0000-0000-0000000000a0',false);
 IF jsonb_array_length(public.admin_list_disputed_refusal_fees()->'disputes') IS DISTINCT FROM 2 THEN RAISE EXCEPTION 'owner should see both'; END IF;
 -- refused: an admin without the permission, a permission holder who is not an active admin, the shop owner
 PERFORM set_config('t.uid','00000000-0000-0000-0000-0000000000a5',false);
 IF (public.admin_list_disputed_refusal_fees()->>'code') <> 'FORBIDDEN' THEN RAISE EXCEPTION 'admin without the permission not refused'; END IF;
 PERFORM set_config('t.uid','00000000-0000-0000-0000-0000000000a7',false);
 r := public.admin_list_disputed_refusal_fees();
 IF r->>'code' IS DISTINCT FROM 'FORBIDDEN' AND jsonb_array_length(r->'disputes') <> 0 THEN RAISE EXCEPTION 'inactive admin sees disputes: %', r; END IF;
 PERFORM set_config('t.uid','00000000-0000-0000-0000-0000000000a1',false);
 IF (public.admin_list_disputed_refusal_fees()->>'code') <> 'FORBIDDEN' THEN RAISE EXCEPTION 'merchant not refused'; END IF;
 -- a reversed charge drops off
 INSERT INTO merchant_commission_ledger(merchant_id,kind,order_id,amount) VALUES ('00000000-0000-0000-0000-0000000000b1','refusal_delivery_fee_reversal','00000000-0000-0000-0000-0000000000c1',15);
 PERFORM set_config('t.uid','00000000-0000-0000-0000-0000000000a2',false);
 IF jsonb_array_length(public.admin_list_disputed_refusal_fees()->'disputes') IS DISTINCT FROM 0 THEN RAISE EXCEPTION 'reversed charge still listed'; END IF;
 RAISE NOTICE 'dispute read path ok (real permission and scope helpers)';
END $d$;
