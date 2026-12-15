-- Rollback for 1397: the five comparisons go back to the bare `<>` they had.
--
-- THIS REOPENS THE HOLE 1397 CLOSED. After this runs, an order or batch with no captain
-- assigned (driver_id NULL) passes the ownership guard in driver_reserve_for_order,
-- driver_accept_batch, captain_confirm_trip_start and captain_confirm_delivery_code again,
-- because `NULL <> v_d` is NULL and the IF does not fire; and the delivery-code comparison
-- is bare again, held only by 896's NO_CODE return in front of it. Check open orders and
-- batches with a NULL driver_id before running it, and run it only as the first half of a
-- reinstall that puts a fixed body back.
--
-- Pinned on the same fingerprints as 1397, in reverse: a body at its 1397 post-image is
-- spliced back and must land on the pre-image exactly (removal proof included); a body
-- already at the pre-image is left alone by name; a body at neither is refused with the
-- fingerprint it was found at. Five literal replace() calls, one per comparison, so
-- tool/sqlbody.py can read the rewrites - a rollback nobody can read is a rollback nobody
-- can check, and this one is the direction that puts a defect back.
--
--   driver_reserve_for_order(uuid)            2045/0f2bc0011fcfc0b8e85e4886f530c88e -> 2031/b4d5c30812e875b6ecf988f3c555bbb1
--   driver_accept_batch(uuid)                 3072/5a2fd01a9b0925c5f965e077d55d67a1 -> 3058/54327cbda907130b624809460072f268
--   captain_confirm_trip_start(text,uuid[])   6023/de1d96cc1e7746b1cdae1ea3d7b50980 -> 6009/b22e35266be0a768132c6cda2dab5af0
--   captain_confirm_delivery_code(uuid,text)  7898/84d31e1742d5bb4819df901e5d6e7c68 -> 7870/9575bab0bfc6051f12d7a20592433de1
--
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.

DO $rollback$
DECLARE
  v_src text;
  v_def text;
  v_new text;
BEGIN
  -- 1. driver_reserve_for_order - the driver comparison back to the bare comparison.
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.driver_reserve_for_order(uuid)'::regprocedure;
  IF length(v_src) = 2031 AND md5(v_src) = 'b4d5c30812e875b6ecf988f3c555bbb1' THEN
    RAISE NOTICE '1397 rollback: driver_reserve_for_order already carries the bare comparison, left alone';
  ELSIF length(v_src) = 2045 AND md5(v_src) = '0f2bc0011fcfc0b8e85e4886f530c88e' THEN
    v_def := pg_get_functiondef('public.driver_reserve_for_order(uuid)'::regprocedure);
    IF (length(v_def) - length(replace(v_def, $n1$  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n1$, ''))) <> length($n1$  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n1$) THEN
      RAISE EXCEPTION '1397 rollback: the corrected comparison in driver_reserve_for_order does not appear exactly once - body drifted, read it before reversing';
    END IF;
    v_new := replace(v_def,
      $n1$  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n1$,
      $o1$  IF NOT FOUND OR o.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o1$);
    EXECUTE v_new;
    SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
     WHERE p.oid = 'public.driver_reserve_for_order(uuid)'::regprocedure;
    IF length(v_src) <> 2031 OR md5(v_src) <> 'b4d5c30812e875b6ecf988f3c555bbb1' THEN
      RAISE EXCEPTION '1397 rollback: driver_reserve_for_order did not return to its pre-image (found % / %)', length(v_src), md5(v_src);
    END IF;
  ELSE
    RAISE EXCEPTION '1397 rollback: driver_reserve_for_order is neither the 1397 post-image (2045/0f2bc0011fcfc0b8e85e4886f530c88e) nor the pre-image; found % / %. Read the body before reversing it', length(v_src), md5(v_src);
  END IF;

  -- 2. driver_accept_batch - the driver comparison back to the bare comparison.
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.driver_accept_batch(uuid)'::regprocedure;
  IF length(v_src) = 3058 AND md5(v_src) = '54327cbda907130b624809460072f268' THEN
    RAISE NOTICE '1397 rollback: driver_accept_batch already carries the bare comparison, left alone';
  ELSIF length(v_src) = 3072 AND md5(v_src) = '5a2fd01a9b0925c5f965e077d55d67a1' THEN
    v_def := pg_get_functiondef('public.driver_accept_batch(uuid)'::regprocedure);
    IF (length(v_def) - length(replace(v_def, $n2$  IF NOT FOUND OR b.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n2$, ''))) <> length($n2$  IF NOT FOUND OR b.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n2$) THEN
      RAISE EXCEPTION '1397 rollback: the corrected comparison in driver_accept_batch does not appear exactly once - body drifted, read it before reversing';
    END IF;
    v_new := replace(v_def,
      $n2$  IF NOT FOUND OR b.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n2$,
      $o2$  IF NOT FOUND OR b.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o2$);
    EXECUTE v_new;
    SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
     WHERE p.oid = 'public.driver_accept_batch(uuid)'::regprocedure;
    IF length(v_src) <> 3058 OR md5(v_src) <> '54327cbda907130b624809460072f268' THEN
      RAISE EXCEPTION '1397 rollback: driver_accept_batch did not return to its pre-image (found % / %)', length(v_src), md5(v_src);
    END IF;
  ELSE
    RAISE EXCEPTION '1397 rollback: driver_accept_batch is neither the 1397 post-image (3072/5a2fd01a9b0925c5f965e077d55d67a1) nor the pre-image; found % / %. Read the body before reversing it', length(v_src), md5(v_src);
  END IF;

  -- 3. captain_confirm_trip_start - the driver comparison back to the bare comparison.
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.captain_confirm_trip_start(text,uuid[])'::regprocedure;
  IF length(v_src) = 6009 AND md5(v_src) = 'b22e35266be0a768132c6cda2dab5af0' THEN
    RAISE NOTICE '1397 rollback: captain_confirm_trip_start already carries the bare comparison, left alone';
  ELSIF length(v_src) = 6023 AND md5(v_src) = 'de1d96cc1e7746b1cdae1ea3d7b50980' THEN
    v_def := pg_get_functiondef('public.captain_confirm_trip_start(text,uuid[])'::regprocedure);
    IF (length(v_def) - length(replace(v_def, $n3$  IF NOT FOUND OR b.merchant_id <> tok.merchant_id OR b.driver_id IS DISTINCT FROM v_d THEN$n3$, ''))) <> length($n3$  IF NOT FOUND OR b.merchant_id <> tok.merchant_id OR b.driver_id IS DISTINCT FROM v_d THEN$n3$) THEN
      RAISE EXCEPTION '1397 rollback: the corrected comparison in captain_confirm_trip_start does not appear exactly once - body drifted, read it before reversing';
    END IF;
    v_new := replace(v_def,
      $n3$  IF NOT FOUND OR b.merchant_id <> tok.merchant_id OR b.driver_id IS DISTINCT FROM v_d THEN$n3$,
      $o3$  IF NOT FOUND OR b.merchant_id <> tok.merchant_id OR b.driver_id <> v_d THEN$o3$);
    EXECUTE v_new;
    SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
     WHERE p.oid = 'public.captain_confirm_trip_start(text,uuid[])'::regprocedure;
    IF length(v_src) <> 6009 OR md5(v_src) <> 'b22e35266be0a768132c6cda2dab5af0' THEN
      RAISE EXCEPTION '1397 rollback: captain_confirm_trip_start did not return to its pre-image (found % / %)', length(v_src), md5(v_src);
    END IF;
  ELSE
    RAISE EXCEPTION '1397 rollback: captain_confirm_trip_start is neither the 1397 post-image (6023/de1d96cc1e7746b1cdae1ea3d7b50980) nor the pre-image; found % / %. Read the body before reversing it', length(v_src), md5(v_src);
  END IF;

  -- 4+5. captain_confirm_delivery_code - both comparisons back to the bare comparisons.
  SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.captain_confirm_delivery_code(uuid,text)'::regprocedure;
  IF length(v_src) = 7870 AND md5(v_src) = '9575bab0bfc6051f12d7a20592433de1' THEN
    RAISE NOTICE '1397 rollback: captain_confirm_delivery_code already carries the bare comparisons, left alone';
  ELSIF length(v_src) = 7898 AND md5(v_src) = '84d31e1742d5bb4819df901e5d6e7c68' THEN
    v_def := pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure);
    IF (length(v_def) - length(replace(v_def, $n4$  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n4$, ''))) <> length($n4$  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n4$) THEN
      RAISE EXCEPTION '1397 rollback: the corrected driver comparison in captain_confirm_delivery_code does not appear exactly once - body drifted, read it before reversing';
    END IF;
    IF (length(v_def) - length(replace(v_def, $n5$  IF o.delivery_code IS DISTINCT FROM v_code THEN$n5$, ''))) <> length($n5$  IF o.delivery_code IS DISTINCT FROM v_code THEN$n5$) THEN
      RAISE EXCEPTION '1397 rollback: the corrected code comparison in captain_confirm_delivery_code does not appear exactly once - body drifted, read it before reversing';
    END IF;
    v_new := replace(v_def,
      $n4$  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$n4$,
      $o4$  IF NOT FOUND OR o.driver_id <> v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;$o4$);
    v_new := replace(v_new,
      $n5$  IF o.delivery_code IS DISTINCT FROM v_code THEN$n5$,
      $o5$  IF o.delivery_code <> v_code THEN$o5$);
    EXECUTE v_new;
    SELECT rtrim(p.prosrc, E'\n') INTO v_src FROM pg_proc p
     WHERE p.oid = 'public.captain_confirm_delivery_code(uuid,text)'::regprocedure;
    IF length(v_src) <> 7870 OR md5(v_src) <> '9575bab0bfc6051f12d7a20592433de1' THEN
      RAISE EXCEPTION '1397 rollback: captain_confirm_delivery_code did not return to its pre-image (found % / %)', length(v_src), md5(v_src);
    END IF;
  ELSE
    RAISE EXCEPTION '1397 rollback: captain_confirm_delivery_code is neither the 1397 post-image (7898/84d31e1742d5bb4819df901e5d6e7c68) nor the pre-image; found % / %. Read the body before reversing it', length(v_src), md5(v_src);
  END IF;
END
$rollback$;

NOTIFY pgrst, 'reload schema';
