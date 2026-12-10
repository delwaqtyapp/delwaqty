-- 1339: the merchant's 20 gets a way to be collected, and a refusal stops being
-- booked as a trip.
--
-- Two rulings by Main, 9 Dec 2026 20:45 EET, on 1338 as it stands at 6da9e531.
--
-- 1. THE MERCHANT'S 20 GETS A WAY TO BE COLLECTED.
--    The debt shape is right and this file does not change it: merchant_penalties
--    holds an outstanding row until insurance exists, and no insurance balance is
--    invented here to debit. What was missing is any path that could ever collect
--    it - no list, no index, no admin door - and a debt nobody can see is not a
--    debt, it is a row. This file adds the way to see it: a partial index on the
--    outstanding state, and a view that carries the merchant's name and how long
--    the row has waited, oldest first. It adds one admin door that settles a named
--    penalty and records who settled it and when.
--
--    The wallet debit behind that door is a stub that refuses: it raises
--    INSURANCE_NOT_LIVE and names the list and the door in the message, so the
--    door exists before the balance does and the refusal is honest rather than a
--    silent no-op. Insurance must not be switched on before this path exists; that
--    is the same condition, not a later one.
--
-- 2. A REFUSAL IS NOT A TRIP.
--    1338 booked the cash-collected door refusal as driver_earnings.type = 'trip',
--    so a refusal reads as a trip everywhere earnings are counted by type: the
--    captain's own screen overstates his trips and the platform's trip count is
--    wrong. It gets its own type, 'refusal_fee', and every place that groups by
--    type is taught what it is in this same file - a new type that nothing groups
--    on is the same problem with a different name.
--
--    The places that group by driver_earnings.type, and what this file does:
--      * 617 get_driver_earnings_summary - trip_net (type = 'trip') stays trips
--        only; 'refusal_fee' joins 'total' and 'count'; a 'refusal_fees' line is
--        added so the money is visible on its own, and 'trip_count' so a screen
--        that wants a trip number has an honest one. Anchored replace, pinned to
--        the body 617 leaves (4444fa07 / 1520).
--      * 231 driver_dashboard_stats - today's and this week's earnings counted
--        type IN ('trip','bonus','tip'). Both refusal branches join them:
--        'refusal_fee' and 'cancellation_compensation'. The second one was already
--        missing before 1339 - the platform-borne refusal has never appeared in a
--        captain's today total - and leaving the two branches on different sides of
--        the same screen was the tell. Anchored replace, pinned to the body the
--        chain leaves at this point (ddb12ef9 / 2705), which is 231's body after
--        749's two anchored patches - not 231's body itself.
--      * 231 get_driver_performance - sums every driver_earnings row for the day,
--        week, month and balance with no type filter, so it needs nothing. Read
--        and left alone; that is why it is not in the patch list below.
--      * 851 driver_earnings.bucket (generated) - ELSE 'earnings', so
--        'refusal_fee' lands in 'earnings', which is right: he holds the cash.
--        Nothing to change; the test proves the bucket rather than assuming it.
--      * 1338 captain_report_customer_refused(uuid,text,boolean) - the write
--        itself, 'trip' to 'refusal_fee'. Anchored replace, pinned to the body
--        1338 leaves (b4921c92 / 11931).
--      * 1338's pgTAP file asserted type = 'trip' for that row. The assertion
--        moves to 'refusal_fee' with this file, because the behaviour is what
--        changed.
--      * lib/features/driver/presentation/pages/driver_earnings_page.dart labels
--        an unknown type 'Adjustment'; the app patch that ships with this file
--        gives the row its own label in both languages.
--
-- Agent: arrival-penalty lane

-- ─────────── 1a. the way to find an outstanding penalty ───────────
-- The queue reads oldest first, and only the rows that are still owed. A partial
-- index is what keeps that read off a table that grows with every cancellation.
CREATE INDEX IF NOT EXISTS merchant_penalties_outstanding_idx
  ON public.merchant_penalties (state, created_at)
  WHERE state = 'outstanding';

COMMENT ON INDEX public.merchant_penalties_outstanding_idx IS
  '1339: the outstanding queue, oldest first. Without it an unpaid penalty is a row nobody can find, which is what a debt is not.';

-- Who settled it and why, beside the collected_at and collected_from that 1338
-- already left. Null until the row is settled.
ALTER TABLE public.merchant_penalties
  ADD COLUMN IF NOT EXISTS collected_by uuid,
  ADD COLUMN IF NOT EXISTS settle_note text;

COMMENT ON COLUMN public.merchant_penalties.collected_by IS
  '1339: auth.uid() of the admin who settled this penalty, written by admin_settle_merchant_penalty. Null while outstanding.';
COMMENT ON COLUMN public.merchant_penalties.settle_note IS
  '1339: the admin''s note on the settlement, if any.';

-- security_invoker = true on purpose: the view can never be a way around the
-- table's own RLS. The table has no policies, so only the owner and service_role
-- read through it - which is who works the queue. An admin settles by id through
-- the door below, which is SECURITY DEFINER and guards itself.
CREATE OR REPLACE VIEW public.merchant_penalties_outstanding
WITH (security_invoker = true) AS
SELECT p.id,
       p.merchant_id,
       m.name AS merchant_name,
       m.owner_user_id,
       p.order_id,
       p.ride_id,
       p.driver_id,
       p.kind,
       p.amount,
       p.captain_share,
       p.platform_share,
       p.currency,
       p.reason,
       p.accepted_distance_km,
       p.created_at,
       (now() - p.created_at) AS outstanding_for
  FROM public.merchant_penalties p
  LEFT JOIN public.merchants m ON m.id = p.merchant_id
 WHERE p.state = 'outstanding';

COMMENT ON VIEW public.merchant_penalties_outstanding IS
  '1339: every merchant penalty still owed, with the merchant''s name and how long it has waited. Oldest first is the queue order; order by created_at.';

REVOKE ALL ON public.merchant_penalties_outstanding FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.merchant_penalties_outstanding TO service_role;

-- ─────────── 1b. the debit, which refuses until insurance is live ───────────
-- A stub that refuses is honest; a stub that returns quietly is a settlement that
-- did not happen. This is the one line that changes when the insurance wallet
-- exists, and until then it names what unblocks it, because a server rule that
-- blocks a person must name the surface that unblocks them.
CREATE OR REPLACE FUNCTION public._merchant_penalty_debit(p_penalty public.merchant_penalties)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  RAISE EXCEPTION 'INSURANCE_NOT_LIVE: the merchant penalty debit has no balance to draw on yet, so % % for order % stays outstanding. It is listed in public.merchant_penalties_outstanding and settled through public.admin_settle_merchant_penalty; when the insurance wallet exists, this function is the one place that changes.',
    p_penalty.amount, p_penalty.currency, left(p_penalty.order_id::text, 8)
    USING ERRCODE = 'P0001';
END;
$function$;

COMMENT ON FUNCTION public._merchant_penalty_debit(public.merchant_penalties) IS
  '1339: the merchant penalty debit. A stub that refuses with INSURANCE_NOT_LIVE until the insurance balance exists - it never invents one.';

REVOKE ALL ON FUNCTION public._merchant_penalty_debit(public.merchant_penalties) FROM PUBLIC, anon, authenticated;

-- ─────────── 1c. the door ───────────
-- Settles one named penalty, records who and when, and refuses with a code the
-- screen can show instead of an error page. The debit runs first: if it refuses,
-- nothing is marked settled, so the row is never collected by a path that did not
-- collect anything.
CREATE OR REPLACE FUNCTION public.admin_settle_merchant_penalty(p_penalty_id uuid, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_row public.merchant_penalties%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF NOT public.is_admin() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  SELECT * INTO v_row FROM public.merchant_penalties WHERE id = p_penalty_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND', 'penalty_id', p_penalty_id);
  END IF;
  -- 361's region scope on the row itself, the same test 1344's five admin functions
  -- apply. is_admin() says he may settle a penalty; the region says whose. Without
  -- it a scoped admin settles another region's penalty and collects a debt he has
  -- no authority over - the same hole as an admin list that reads every region.
  IF NOT public._admin_scope_allows(public._merchant_region(v_row.merchant_id)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN', 'penalty_id', p_penalty_id);
  END IF;
  IF v_row.state <> 'outstanding' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_OUTSTANDING',
                              'penalty_id', v_row.id, 'state', v_row.state);
  END IF;

  BEGIN
    PERFORM public._merchant_penalty_debit(v_row);
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM LIKE 'INSURANCE_NOT_LIVE%' THEN
      RETURN jsonb_build_object(
        'ok', false,
        'code', 'INSURANCE_NOT_LIVE',
        'penalty_id', v_row.id,
        'amount', v_row.amount,
        'currency', v_row.currency,
        'state', v_row.state,
        'detail', SQLERRM);
    END IF;
    RAISE;
  END;

  UPDATE public.merchant_penalties
     SET state = 'collected',
         collected_at = now(),
         collected_by = v_uid,
         collected_from = 'insurance_wallet',
         settle_note = p_note
   WHERE id = v_row.id;

  RETURN jsonb_build_object(
    'ok', true,
    'code', 'SETTLED',
    'penalty_id', v_row.id,
    'merchant_id', v_row.merchant_id,
    'amount', v_row.amount,
    'currency', v_row.currency,
    'settled_by', v_uid,
    'settled_at', now());
END;
$function$;

COMMENT ON FUNCTION public.admin_settle_merchant_penalty(uuid, text) IS
  '1339: the admin door for one outstanding merchant penalty. Records who settled it and when; refuses with INSURANCE_NOT_LIVE while the debit has no balance, and leaves the row outstanding when it does.';

REVOKE ALL ON FUNCTION public.admin_settle_merchant_penalty(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_settle_merchant_penalty(uuid, text) TO authenticated, postgres, service_role;

-- ─────────── 2a. the type ───────────
-- The full 849 set plus one. 849 already widened this check once for
-- cancellation_compensation; re-adding that set with 'refusal_fee' appended keeps
-- it a superset, so no row that exists today can fail the new constraint.
ALTER TABLE public.driver_earnings DROP CONSTRAINT IF EXISTS driver_earnings_type_check;
ALTER TABLE public.driver_earnings ADD CONSTRAINT driver_earnings_type_check
  CHECK (type = ANY (ARRAY['trip'::text, 'bonus'::text, 'tip'::text,
                           'withdrawal'::text, 'adjustment'::text,
                           'cancellation_compensation'::text, 'refusal_fee'::text]));

-- ─────────── 2b. the three bodies that group by type ───────────
-- Anchored replaces, each pinned to the body the chain leaves, each refusing
-- unless the anchor occurs exactly once, each postchecked by re-reading the
-- installed body. A body that does not match the pin is a body this file was not
-- written against, and patching it anyway is how a rollback lands on the wrong
-- text later.
--
-- THE PIN IS THE BODY THE CHAIN HAS HERE, NOT THE BODY THE FILE THAT DEFINED THE
-- FUNCTION LEFT. For (b) those are two different bodies: 231 defines it and 749
-- patches it, so the chain's body at 1339 is 749's. A pin taken from the defining
-- file refuses on every head - correctly, and uselessly - and the refusal reads
-- like a broken database instead of a wrong ancestor. When a body is patched
-- between its definition and this file, the pin comes from the last patcher.
DO $patch$
DECLARE
  v_def text;
  v_new text;
  v_md5 text;
  v_len integer;
  v_n integer;
  -- the cash-collected refusal, which 1338 books as a trip
  c_old constant text := $lit$(v_driver, v_ride, p_order_id, 'trip', v_fee - v_commission, 'EGP',$lit$;
  c_new constant text := $lit$(v_driver, v_ride, p_order_id, 'refusal_fee', v_fee - v_commission, 'EGP',$lit$;
  -- the captain's dashboard: today and this week
  d_old constant text := $lit$IN ('trip','bonus','tip')$lit$;
  d_new constant text := $lit$IN ('trip','bonus','tip','refusal_fee','cancellation_compensation')$lit$;
  -- the earnings summary: the two lists that make up total and count
  s_old constant text := $lit$IN ('trip', 'bonus', 'tip', 'adjustment')$lit$;
  s_new constant text := $lit$IN ('trip', 'bonus', 'tip', 'adjustment', 'refusal_fee')$lit$;
  s_net constant text := $lit$'trip_net', COALESCE(sum(amount) FILTER (WHERE type = 'trip'), 0),$lit$;
  s_net_new constant text := $lit$'trip_net', COALESCE(sum(amount) FILTER (WHERE type = 'trip'), 0),
    'refusal_fees', COALESCE(sum(amount) FILTER (WHERE type = 'refusal_fee'), 0),
    'trip_count', count(*) FILTER (WHERE type = 'trip'),$lit$;
BEGIN
  -- (a) 1338's 3-arg refusal report: the write itself
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'b4921c92efc6946561812c3288d9b3f2' OR v_len IS DISTINCT FROM 11931 THEN
    RAISE EXCEPTION '1339: captain_report_customer_refused is md5 % length %, not the body 1338 leaves (b4921c92 / 11931); refusing to patch a body this file was not written against', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, c_old, ''))) / length(c_old);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1339: the trip booking for a collected refusal occurs % times in captain_report_customer_refused, expected exactly 1', v_n;
  END IF;
  v_new := replace(v_def, c_old, c_new);
  EXECUTE v_new;

  -- (b) driver_dashboard_stats, 231's body as 749 leaves it: today's and this
  --     week's earnings
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.driver_dashboard_stats(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'ddb12ef98f88a6397a031e6b0c3c5c25' OR v_len IS DISTINCT FROM 2705 THEN
    RAISE EXCEPTION '1339: driver_dashboard_stats is md5 % length %, not the body 749 leaves (ddb12ef9 / 2705 = 231''s body after 749''s patches); refusing to patch a body this file was not written against', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public.driver_dashboard_stats(uuid)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, d_old, ''))) / length(d_old);
  IF v_n <> 2 THEN
    RAISE EXCEPTION '1339: the today/week earnings filter occurs % times in driver_dashboard_stats, expected exactly 2', v_n;
  END IF;
  v_new := replace(v_def, d_old, d_new);
  EXECUTE v_new;

  -- (c) 617 get_driver_earnings_summary: total and count, plus its own lines
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.get_driver_earnings_summary(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '4444fa07682ff31a89d27c53ab57139a' OR v_len IS DISTINCT FROM 1520 THEN
    RAISE EXCEPTION '1339: get_driver_earnings_summary is md5 % length %, not the body 617 leaves (4444fa07 / 1520); refusing to patch a body this file was not written against', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public.get_driver_earnings_summary(uuid)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, s_old, ''))) / length(s_old);
  IF v_n <> 2 THEN
    RAISE EXCEPTION '1339: the total/count type list occurs % times in get_driver_earnings_summary, expected exactly 2', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, s_net, ''))) / length(s_net);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1339: the trip_net line occurs % times in get_driver_earnings_summary, expected exactly 1', v_n;
  END IF;
  v_new := replace(replace(v_def, s_old, s_new), s_net, s_net_new);
  EXECUTE v_new;
END
$patch$;

-- ─────────── 3. postcheck: the file proves what it did ───────────
DO $post$
DECLARE
  v_def text;
  v_bucket text;
BEGIN
  IF to_regclass('public.merchant_penalties_outstanding') IS NULL THEN
    RAISE EXCEPTION '1339 postcheck: merchant_penalties_outstanding is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_indexes
                  WHERE schemaname = 'public'
                    AND indexname = 'merchant_penalties_outstanding_idx') THEN
    RAISE EXCEPTION '1339 postcheck: merchant_penalties_outstanding_idx is missing';
  END IF;
  IF to_regprocedure('public.admin_settle_merchant_penalty(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '1339 postcheck: admin_settle_merchant_penalty is missing';
  END IF;
  IF position('INSURANCE_NOT_LIVE' in pg_get_functiondef('public._merchant_penalty_debit(public.merchant_penalties)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1339 postcheck: the penalty debit no longer refuses with INSURANCE_NOT_LIVE, so a settlement would mark a row collected without collecting it';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conname = 'driver_earnings_type_check'
       AND conrelid = 'public.driver_earnings'::regclass
       AND pg_get_constraintdef(oid) LIKE '%refusal_fee%') THEN
    RAISE EXCEPTION '1339 postcheck: driver_earnings_type_check does not accept refusal_fee';
  END IF;

  -- The bucket is generated from the type; if 851's expression ever stops falling
  -- through to 'earnings', a refusal fee would land in a bucket nobody reads.
  SELECT pg_get_expr(adbin, adrelid) INTO v_bucket
    FROM pg_attrdef WHERE adrelid = 'public.driver_earnings'::regclass
     AND adnum = (SELECT attnum FROM pg_attribute
                   WHERE attrelid = 'public.driver_earnings'::regclass AND attname = 'bucket');
  IF v_bucket IS NULL OR position('cancellation_compensation' in v_bucket) = 0 THEN
    RAISE EXCEPTION '1339 postcheck: the driver_earnings bucket expression is %, not the one 851 leaves; a new type cannot be shown to land in earnings', COALESCE(v_bucket, 'null');
  END IF;

  v_def := pg_get_functiondef('public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure);
  IF position('''refusal_fee''' in v_def) = 0 THEN
    RAISE EXCEPTION '1339 postcheck: the collected-refusal earning is still not refusal_fee';
  END IF;
  IF position('p_order_id, ''trip'', v_fee - v_commission' in v_def) > 0 THEN
    RAISE EXCEPTION '1339 postcheck: the collected-refusal earning is still booked as a trip';
  END IF;

  v_def := pg_get_functiondef('public.driver_dashboard_stats(uuid)'::regprocedure);
  IF position('refusal_fee' in v_def) = 0 THEN
    RAISE EXCEPTION '1339 postcheck: driver_dashboard_stats does not count refusal_fee, so a fee the captain was paid would vanish from today';
  END IF;
  IF position('cancellation_compensation' in v_def) = 0 THEN
    RAISE EXCEPTION '1339 postcheck: driver_dashboard_stats does not count cancellation_compensation, so the refusal the platform pays for would still vanish from today';
  END IF;

  v_def := pg_get_functiondef('public.get_driver_earnings_summary(uuid)'::regprocedure);
  IF position('refusal_fees' in v_def) = 0 OR position('trip_count' in v_def) = 0 THEN
    RAISE EXCEPTION '1339 postcheck: get_driver_earnings_summary has no refusal_fees or trip_count line';
  END IF;
  IF position('FILTER (WHERE type = ''trip''), 0)' in v_def) = 0 THEN
    RAISE EXCEPTION '1339 postcheck: trip_net no longer counts trips only';
  END IF;
END
$post$;
