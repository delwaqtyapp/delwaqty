-- 1372: tip recording closed on the server — the platform records no tip.
--
-- Number: 1372 by the recorded procedure (CONTRIBUTING "Migration
-- numbers", read live on master b4eb8fe6): highest on master is 1355;
-- claimed by open PRs at read time: 1356 (#1904, #1909), 1366 (#1905),
-- 1371 (#1907). Provisional until merge, as the procedure states; the
-- merge-time allocator settles it. No installed body reads its own
-- number; the 1372 markers in patched bodies are comments, so a
-- renumber is a rename plus a marker edit, nothing more.
--
-- Founder correction (Elsayed, 2026-12-12 16:38 EET, verbatim):
-- «وكمان البقشيش مش ليتسجل فى المنصه لان الدفع كاش ف مش هنجبر العميل
-- يسجل البقشيش الى اعطاه للكابتن ده بيقلل من مصداقيتنا فى السوق مع
-- العميل ومع الكابتن» — a tip is cash from the customer's hand to the
-- captain's hand, outside the platform: the platform neither asks for
-- a tip nor records one, takes no commission on it, and never asks the
-- customer to declare one.
--
-- The client half merged as #1910 (master b4eb8fe6): the in-app tip
-- ask/line is gone and lib/ has zero callers of driver_record_tip and
-- zero readers of driver_tips_ledger. Two server paths stayed callable
-- through the API, and this migration closes both:
--
--   1. public.driver_record_tip(uuid,numeric,text) (749 §4e) — the sole
--      writer of public.driver_tips_ledger (verified live on b4eb8fe6:
--      the only INSERT into that table in the repo is 749's; 1296
--      touches only its sequence). 749's grants block gave EXECUTE to
--      authenticated, so any signed-in customer or merchant could
--      still record a tip through PostgREST with no client involved.
--      Closure is two walls: the body becomes a refusal stub
--      (ok=false, code=TIPS_OFF_PLATFORM, writes nothing) and EXECUTE
--      is revoked from PUBLIC, anon and authenticated. The stub is
--      deliberate: a revoke alone leaves the recording logic one
--      future broad GRANT away from reopening; a refusing body cannot
--      record a tip under any grant. The signature stays, so nothing
--      that names the function breaks.
--
--   2. public.rate_ride(uuid,integer,text,numeric) (392, re-emitted by
--      424b) — p_tip was clamped to [0, fare] and stored on rides.tip.
--      Rides are a removed product and lib/ has zero callers, but the
--      parameter still recorded a tip through the API. Now any
--      non-zero p_tip is refused by name (TIPS_OFF_PLATFORM) and
--      writes nothing; rating without a tip (NULL or 0) is unchanged
--      and stores tip=0. Refusing the whole call on a tip attempt is
--      explicit and retryable — the caller re-rates without the tip —
--      and no silent partial success can record a tip the caller
--      believes was taken. EXECUTE stays with authenticated: the
--      rating itself is not the defect.
--
-- driver_tips_ledger itself is untouched: 749 already revoked every
-- table privilege from PUBLIC, anon and authenticated, so no client
-- role can read or write it directly. The table stays as history with
-- no writer. rides.tip stays as a column; no path writes a non-zero
-- value after this migration.
--
-- Money: neither closed path moved wallet money before (the tips
-- ledger never touched commission, insurance or the goods obligation,
-- by 749's design; rides.tip was a stored figure). This migration
-- moves no money either; it removes two recording surfaces.
--
-- Guards fail closed on drift: each body must carry its expected
-- anchor exactly once, or the 1372 marker if this file already ran.

-- ── Pre-guards: refuse on a drifted body ─────────────────────────────────
DO $g1372$
DECLARE v_src text; v_n int;
BEGIN
  SELECT p.prosrc INTO v_src
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'driver_record_tip';
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1372: driver_record_tip not found';
  END IF;
  IF position('TIPS_OFF_PLATFORM' in v_src) = 0 THEN
    v_n := (length(v_src) - length(replace(v_src, 'INSERT INTO public.driver_tips_ledger', '')))
           / length('INSERT INTO public.driver_tips_ledger');
    IF v_n <> 1 THEN
      RAISE EXCEPTION '1372: driver_record_tip ledger-insert anchor found % times, expected 1 (body drifted)', v_n;
    END IF;
  END IF;

  SELECT p.prosrc INTO v_src
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'rate_ride';
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1372: rate_ride not found';
  END IF;
  IF position('TIPS_OFF_PLATFORM' in v_src) = 0 THEN
    v_n := (length(v_src) - length(replace(v_src, 'Clamp tip to [0, fare]', '')))
           / length('Clamp tip to [0, fare]');
    IF v_n <> 1 THEN
      RAISE EXCEPTION '1372: rate_ride clamp anchor found % times, expected 1 (body drifted)', v_n;
    END IF;
  END IF;
END $g1372$;

-- ── 1. driver_record_tip: refusal stub ───────────────────────────────────
CREATE OR REPLACE FUNCTION public.driver_record_tip(p_order_id uuid, p_amount numeric, p_source text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- 1372: closed. A tip is cash hand-to-hand outside the platform
  -- (Founder correction 2026-12-12 16:38 EET): the platform neither
  -- asks for a tip nor records one. Every call is refused by name and
  -- writes nothing. EXECUTE is revoked from the client roles in this
  -- migration, so the API cannot reach this body at all; the refusal
  -- here is the second wall, so no future grant can reopen recording.
  RETURN jsonb_build_object('ok', false, 'code', 'TIPS_OFF_PLATFORM');
END;
$function$;

COMMENT ON FUNCTION public.driver_record_tip(uuid, numeric, text) IS
  '1372: closed. Tips are cash hand-to-hand off-platform (Founder correction 2026-12-12); this function refuses every call (TIPS_OFF_PLATFORM) and writes nothing. EXECUTE revoked from client roles.';

-- ── 2. rate_ride: a tip attempt is refused; rating is unchanged ──────────
CREATE OR REPLACE FUNCTION public.rate_ride(p_ride_id uuid, p_rating integer, p_feedback text DEFAULT NULL::text, p_tip numeric DEFAULT NULL::numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_fare numeric;
  v_tip numeric;
  v_pay_method text;
  v_collected_at timestamptz;
  v_status text;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'UNAUTHENTICATED');
  END IF;
  IF p_rating < 1 OR p_rating > 5 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_RATING');
  END IF;
  SELECT fare, payment_method, cash_collected_at, status
    INTO v_fare, v_pay_method, v_collected_at, v_status
    FROM public.rides WHERE id = p_ride_id AND rider_id = v_uid FOR UPDATE;
  IF v_fare IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NOT_YOUR_RIDE');
  END IF;
  -- Only a completed ride can be rated (matches the RLS predicate).
  IF v_status <> 'completed' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'RIDE_NOT_COMPLETED');
  END IF;
  -- A cash ride is rateable only after the cash was collected.
  IF v_pay_method = 'cash' AND v_collected_at IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'CASH_NOT_COLLECTED');
  END IF;
  -- 1372: tips are cash hand-to-hand off-platform (Founder correction
  -- 2026-12-12); the platform records no tip. A tip attempt is refused
  -- by name and writes nothing — the caller re-rates without the tip.
  -- Rating with no tip (NULL or 0) is unchanged and stores tip 0.
  IF p_tip IS NOT NULL AND p_tip <> 0 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'TIPS_OFF_PLATFORM');
  END IF;
  v_tip := 0;

  UPDATE public.rides
     SET rating = p_rating, feedback = p_feedback, tip = v_tip
   WHERE id = p_ride_id AND rider_id = v_uid;
  RETURN jsonb_build_object('ok', true, 'tip', v_tip);
END;
$function$;

COMMENT ON FUNCTION public.rate_ride(uuid, integer, text, numeric) IS
  '1372: rating only. A non-zero p_tip is refused (TIPS_OFF_PLATFORM) and writes nothing; tips are cash hand-to-hand off-platform (Founder correction 2026-12-12). Rating without a tip stores tip 0.';

-- ── ACLs: the API cannot reach tip recording; rating stays reachable ─────
REVOKE ALL ON FUNCTION public.driver_record_tip(uuid, numeric, text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.rate_ride(uuid, integer, text, numeric) FROM PUBLIC, anon;

-- ── Post-checks: the closure is proven inside the migration ──────────────
DO $p1372$
DECLARE v_n int;
BEGIN
  SELECT count(*) INTO v_n
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.prosrc ILIKE '%insert into public.driver_tips_ledger%';
  IF v_n <> 0 THEN
    RAISE EXCEPTION '1372: % function bodies still insert into driver_tips_ledger after closure', v_n;
  END IF;
  IF has_function_privilege('authenticated','public.driver_record_tip(uuid,numeric,text)','EXECUTE') THEN
    RAISE EXCEPTION '1372: authenticated still holds EXECUTE on driver_record_tip after closure';
  END IF;
  IF has_function_privilege('anon','public.driver_record_tip(uuid,numeric,text)','EXECUTE') THEN
    RAISE EXCEPTION '1372: anon holds EXECUTE on driver_record_tip after closure';
  END IF;
  IF NOT has_function_privilege('authenticated','public.rate_ride(uuid,integer,text,numeric)','EXECUTE') THEN
    RAISE EXCEPTION '1372: authenticated lost rate_ride EXECUTE — rating must stay reachable';
  END IF;
  IF position('TIPS_OFF_PLATFORM' in pg_get_functiondef('public.rate_ride(uuid,integer,text,numeric)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1372: rate_ride replacement did not land';
  END IF;
END $p1372$;
