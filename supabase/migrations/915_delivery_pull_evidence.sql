-- 915: the captain's pull of the customer's delivery code becomes a record, and
--      the photo of that code at the door becomes evidence.
--
-- WHY THIS EXISTS
--   896 shipped the six-digit code and the QR on the server and gave the app no
--   screen to pull them from, so nothing in the system could say that a captain
--   had tried. A refusal claim then rested on his word alone, and the owner's
--   rule - a captain claiming the customer refused must prove he pulled the code
--   and that it was with the customer - could not be checked at all. This file
--   is the capture half: every attempt leaves a row with a server timestamp, and
--   the photo of the customer's QR at his door leaves a second row that is
--   paired with the first.
--
-- WHAT IT DOES NOT DO
--   It decides no money and gates no claim by itself. 912 owns the refusal
--   reasons, the customer debt, the merchant charge and the reversal. This file
--   only makes the facts exist. A migration that reads these rows to reject a
--   claim belongs to whoever owns that rule, not here.
--
-- THE PULL IS RECORDED ON EVERY ANSWER, NOT ONLY ON SUCCESS
--   The interesting pull is the one that fails: the customer would not open the
--   code, or the camera did not work. 896 kept only a counter on the order and
--   reset it on success, so a failed pull left a number with no time, no
--   outcome and no trace of who tried. _915_log_pull writes a row on all six
--   answers of captain_confirm_delivery_code - locked, no_code, code_used,
--   code_wrong (the ordinary attempt and the locking fifth) and code_ok - plus
--   the two outcomes only the app can report: customer_refused_to_show and
--   camera_unavailable.
--
-- THE CODE ITSELF IS NEVER STORED
--   The row carries sha256 of the submitted code, so two attempts can be
--   compared without keeping a live code in a second table. The hash is
--   pgcrypto's, from the extensions schema the baseline installs.
--
-- THE PHOTO IS EVIDENCE, NOT A PRECONDITION
--   Same judgement as 912: a rule that cannot fire until a photo is taken is not
--   a rule. The photo is what settles a contradiction, and its absence is
--   visible rather than decisive.
--
-- THE PAIRING WINDOW
--   15 minutes and 150 m are capture defaults, one constant each at the top of
--   captain_attach_qr_photo, so they move without touching anything else. A
--   photo taken hours after the last pull, or kilometres from the address, is
--   still stored; it is simply not paired, and the answer says so.
--
-- NUMBERING
--   915 is the number the CI team assigned after this file's first two choices
--   turned out to be taken: 906 is claimed twice on the remote (PR #810's
--   references-trigger file and the admin insurance switch), and the check that
--   found it was a fetch of every branch plus a listing of supabase/migrations on
--   each, not master's highest number. This repo assigns numbers at merge time,
--   by whoever merges (tool/check_migration_numbers.py, MERGE_RULE), so the file
--   is renamed again at merge if 915 is claimed first. 912, this lane's other
--   migration, is already on the remote and can land in either order because
--   this file touches no object 912 creates.
--
-- ROLLBACK
--   supabase/rollback/915_delivery_pull_evidence_rollback.sql drops the two
--   tables and the three functions and restores 896's confirm body byte for byte.

-- ─────────────── A0: what must already be true ───────────────────────────
DO $a915$
DECLARE
  v_bad text[] := ARRAY[]::text[];
  v_def text;
BEGIN
  IF to_regclass('public.orders') IS NULL THEN
    v_bad := array_append(v_bad, 'public.orders is missing');
  END IF;
  IF to_regclass('public.drivers') IS NULL THEN
    v_bad := array_append(v_bad, 'public.drivers is missing');
  END IF;
  IF to_regclass('public.delivery_incidents') IS NULL THEN
    v_bad := array_append(v_bad, 'public.delivery_incidents is missing');
  END IF;
  IF to_regprocedure('public.captain_confirm_delivery_code(uuid,text)') IS NULL THEN
    v_bad := array_append(v_bad, 'captain_confirm_delivery_code(uuid,text) is missing: 896 is not applied');
  END IF;
  IF to_regprocedure('extensions.digest(bytea,text)') IS NULL THEN
    v_bad := array_append(v_bad, 'pgcrypto digest is missing from the extensions schema');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'orders'
                    AND column_name = 'delivery_code_attempts') THEN
    v_bad := array_append(v_bad, 'orders.delivery_code_attempts is missing: 896 is not applied');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM storage.buckets WHERE id = 'delivery-proofs') THEN
    v_bad := array_append(v_bad, 'the delivery-proofs bucket is missing: 531 is not applied');
  END IF;
  -- Drift guard: refuse to overwrite a body that is not the one this file was
  -- written against. Another lane may have rewritten the confirm path, and
  -- replacing it blind would silently drop whatever they added.
  IF to_regprocedure('public.captain_confirm_delivery_code(uuid,text)') IS NOT NULL THEN
    v_def := pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure);
    IF position('_896_lock_message_ar' in v_def) = 0
       OR position('delivery_code_locked_until' in v_def) = 0
       OR position('_749_settle_obligation' in v_def) = 0 THEN
      v_bad := array_append(v_bad, 'captain_confirm_delivery_code is not 896''s body: refusing to overwrite it');
    END IF;
    IF position('order_delivery_pulls' in v_def) > 0 THEN
      v_bad := array_append(v_bad, 'captain_confirm_delivery_code already records pulls: another migration owns this');
    END IF;
  END IF;
  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '915 aborted: %', array_to_string(v_bad, '; ');
  END IF;
END
$a915$;

-- ─────────── every pull, with the time the server saw it ─────────────────
CREATE TABLE IF NOT EXISTS public.order_delivery_pulls (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  -- The delivery's own identity is the ride id; the order id is derived from it
  -- in the same transaction and kept because the money rules key off the order.
  ride_id uuid NOT NULL,
  driver_id uuid NOT NULL,
  user_id uuid NOT NULL,
  pulled_at timestamptz NOT NULL DEFAULT now(),
  outcome text NOT NULL CHECK (outcome = ANY (ARRAY[
    'code_ok'::text, 'code_wrong'::text, 'no_code'::text, 'code_used'::text,
    'locked'::text, 'customer_refused_to_show'::text, 'camera_unavailable'::text])),
  code_hash text,
  attempt_no integer,
  lat numeric(10,7),
  lon numeric(10,7),
  accuracy_m numeric(8,2),
  client_time timestamptz,
  -- A code outcome must carry the hash of the code that produced it, or the row
  -- says an attempt happened without saying what was attempted.
  CONSTRAINT order_delivery_pulls_code_shape CHECK (
    outcome NOT IN ('code_ok', 'code_wrong') OR code_hash IS NOT NULL)
);
CREATE INDEX IF NOT EXISTS order_delivery_pulls_order_idx
  ON public.order_delivery_pulls (order_id, pulled_at DESC);
CREATE INDEX IF NOT EXISTS order_delivery_pulls_driver_idx
  ON public.order_delivery_pulls (driver_id, pulled_at DESC);

ALTER TABLE public.order_delivery_pulls ENABLE ROW LEVEL SECURITY;
-- No policy and no client grant. A captain reaches his own pulls through the
-- answer of the function that writes them, and an admin through the review
-- surface; the raw table is not a client surface, and the hash is a secret.
REVOKE ALL ON public.order_delivery_pulls FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT ON public.order_delivery_pulls TO service_role;

-- ─────────── the evidence row a photo lands on ───────────────────────────
CREATE TABLE IF NOT EXISTS public.delivery_evidence (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE RESTRICT,
  ride_id uuid NOT NULL,
  incident_id uuid REFERENCES public.delivery_incidents(id) ON DELETE SET NULL,
  kind text NOT NULL CHECK (kind = ANY (ARRAY[
    'qr_at_door'::text, 'pickup_unsealed'::text, 'merchant_sealed'::text,
    'merchant_sealed_photo'::text, 'customer_claim'::text, 'refusal_goods'::text])),
  producer_role text NOT NULL CHECK (producer_role = ANY (ARRAY[
    'captain'::text, 'merchant'::text, 'customer'::text, 'admin'::text])),
  producer_user_id uuid NOT NULL,
  storage_path text NOT NULL,
  mime text,
  bytes integer,
  captured_lat numeric(10,7),
  captured_lon numeric(10,7),
  accuracy_m numeric(8,2),
  client_time timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  paired_pull_id bigint REFERENCES public.order_delivery_pulls(id) ON DELETE SET NULL,
  -- The pairing decision is stored, not only returned: a dispute is settled
  -- months later from this row, and the row must say what the caller was told.
  paired boolean NOT NULL DEFAULT false,
  contradicted_at timestamptz,
  contradicted_by uuid,
  contradiction_note text,
  superseded_by uuid REFERENCES public.delivery_evidence(id) ON DELETE SET NULL
);
CREATE INDEX IF NOT EXISTS delivery_evidence_order_idx
  ON public.delivery_evidence (order_id, kind, created_at DESC);

ALTER TABLE public.delivery_evidence ENABLE ROW LEVEL SECURITY;
-- Append-only for the three parties: no client INSERT, UPDATE or DELETE. Every
-- write goes through a SECURITY DEFINER function that checks who is asking, and
-- the only UPDATE anyone performs is an admin marking a row contradicted.
-- Evidence the party it implicates can edit is not evidence.
REVOKE ALL ON public.delivery_evidence FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON public.delivery_evidence TO service_role;

-- ─────────── the writer the confirm path calls ───────────────────────────
CREATE OR REPLACE FUNCTION public._915_log_pull(
  p_order uuid,
  p_driver uuid,
  p_user uuid,
  p_outcome text,
  p_code text,
  p_attempts integer)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_id bigint;
  v_hash text;
  v_ride uuid;
BEGIN
  IF p_order IS NULL OR p_driver IS NULL OR p_user IS NULL OR p_outcome IS NULL THEN
    RETURN NULL;
  END IF;
  -- A submission is hashed even when it is empty. The code shape CHECK needs a
  -- hash for code_wrong, and an empty submission is still an attempt: without
  -- the hash the insert raises, the attempt counter rolls back with it, and a
  -- caller can try blank codes for ever without ever being counted.
  IF p_code IS NOT NULL THEN
    v_hash := encode(extensions.digest(convert_to(coalesce(btrim(p_code), ''), 'UTF8'), 'sha256'), 'hex');
  END IF;
  SELECT r.id INTO v_ride FROM public.rides r
   WHERE r.order_id = p_order ORDER BY r.created_at DESC LIMIT 1;
  IF v_ride IS NULL THEN
    RETURN NULL;
  END IF;
  INSERT INTO public.order_delivery_pulls (order_id, ride_id, driver_id, user_id, outcome, code_hash, attempt_no)
  VALUES (p_order, v_ride, p_driver, p_user, p_outcome, v_hash, p_attempts)
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$function$;
REVOKE ALL ON FUNCTION public._915_log_pull(uuid, uuid, uuid, text, text, integer) FROM PUBLIC, anon, authenticated;

-- ─────────── what only the app can report: he tried and could not ────────
-- The two outcomes the server can never observe. Without this a captain whose
-- customer will not open the code has no way to leave the record that protects
-- him, and the screen would be telling him he had done something he had not.
CREATE OR REPLACE FUNCTION public.captain_record_qr_pull(
  p_ride_id uuid,
  p_outcome text DEFAULT 'customer_refused_to_show',
  p_lat numeric DEFAULT NULL,
  p_lon numeric DEFAULT NULL,
  p_accuracy_m numeric DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_d uuid;
  v_order public.orders%ROWTYPE;
  v_outcome text := nullif(btrim(coalesce(p_outcome, '')), '');
  v_id bigint;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_ride_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST');
  END IF;
  -- Only the two outcomes a client may claim. The code outcomes are written by
  -- captain_confirm_delivery_code, which is the only thing that can observe
  -- them; letting a client post 'code_ok' would let him manufacture the record
  -- this table exists to make honest.
  IF v_outcome IS NULL
     OR v_outcome NOT IN ('customer_refused_to_show', 'camera_unavailable') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_OUTCOME',
                              'allowed', jsonb_build_array('customer_refused_to_show', 'camera_unavailable'));
  END IF;
  SELECT o.* INTO v_order
    FROM public.rides r JOIN public.orders o ON o.id = r.order_id
   WHERE r.id = p_ride_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  SELECT d.id INTO v_d FROM public.drivers d WHERE d.user_id = v_uid;
  IF v_d IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DRIVER');
  END IF;
  -- The assignment is checked before anything is written. A row recorded against
  -- an order the caller is not carrying is worse than no row: it is evidence
  -- that points at the wrong delivery.
  IF v_order.driver_id IS DISTINCT FROM v_d THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_YOUR_ORDER');
  END IF;
  IF v_order.status = 'cancelled' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ORDER_CLOSED');
  END IF;
  INSERT INTO public.order_delivery_pulls (order_id, ride_id, driver_id, user_id, outcome, lat, lon, accuracy_m)
  VALUES (v_order.id, p_ride_id, v_d, v_uid, v_outcome, p_lat, p_lon, p_accuracy_m)
  RETURNING id INTO v_id;
  RETURN jsonb_build_object('ok', true, 'pull_id', v_id, 'outcome', v_outcome, 'pulled_at', now());
END;
$function$;

-- ─────────── the photo of the code at the door, and its pairing ──────────
CREATE OR REPLACE FUNCTION public.captain_attach_qr_photo(
  p_ride_id uuid,
  p_path text,
  p_lat numeric DEFAULT NULL,
  p_lon numeric DEFAULT NULL,
  p_accuracy_m numeric DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  -- Capture defaults, one place each. The window is how close in time a photo
  -- has to be to a pull to be the same moment; the radius is how close in space
  -- it has to be to the dropoff to be the same door.
  c_window constant interval := interval '15 minutes';
  c_radius constant numeric := 150;
  v_uid uuid := auth.uid();
  v_d uuid;
  v_order public.orders%ROWTYPE;
  v_path text := nullif(btrim(coalesce(p_path, '')), '');
  v_pull bigint;
  v_id uuid;
  v_mime text;
  v_bytes integer;
  v_drop_lat numeric;
  v_drop_lon numeric;
  v_far boolean := false;
  v_paired boolean := false;
  v_meta record;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_ride_id IS NULL OR v_path IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST');
  END IF;
  SELECT o.* INTO v_order
    FROM public.rides r JOIN public.orders o ON o.id = r.order_id
   WHERE r.id = p_ride_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  SELECT d.id INTO v_d FROM public.drivers d WHERE d.user_id = v_uid;
  IF v_d IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DRIVER');
  END IF;
  IF v_order.driver_id IS DISTINCT FROM v_d THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_YOUR_ORDER');
  END IF;
  IF v_order.status = 'cancelled' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ORDER_CLOSED');
  END IF;
  -- The path is the captain's own folder in the private bucket, keyed by the
  -- same ride id the upload used and the same id every call here takes. One
  -- identity, so the file, the pull row and the evidence row cannot drift apart.
  IF v_path !~ ('^' || p_ride_id::text || '/' || v_uid::text || '/[A-Za-z0-9._-]+$') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_PATH');
  END IF;
  SELECT o.metadata AS metadata INTO v_meta
    FROM storage.objects o
   WHERE o.bucket_id = 'delivery-proofs' AND o.name = v_path;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PHOTO_NOT_FOUND');
  END IF;
  v_mime := v_meta.metadata->>'mimetype';
  v_bytes := NULLIF(v_meta.metadata->>'size', '')::int;

  -- The pull this photo belongs to: the latest one before the moment the server
  -- received the photo. The device clock is not used to choose it, because a
  -- caller can set it; the row's own server timestamp is what a dispute reads.
  SELECT p.id INTO v_pull
    FROM public.order_delivery_pulls p
   WHERE p.ride_id = p_ride_id AND p.driver_id = v_d
     AND p.pulled_at >= now() - c_window
   ORDER BY p.pulled_at DESC
   LIMIT 1;

  -- A photo taken far from the dropoff is still stored and still evidence of
  -- something; it is simply not the door, and the answer says so instead of
  -- pretending otherwise.
  SELECT r.dropoff_latitude, r.dropoff_longitude INTO v_drop_lat, v_drop_lon
    FROM public.rides r WHERE r.id = p_ride_id;
  IF p_lat IS NOT NULL AND p_lon IS NOT NULL AND v_drop_lat IS NOT NULL AND v_drop_lon IS NOT NULL THEN
    v_far := (6371000 * 2 * asin(sqrt(
                power(sin(radians((p_lat - v_drop_lat) / 2)), 2)
              + cos(radians(v_drop_lat)) * cos(radians(p_lat))
              * power(sin(radians((p_lon - v_drop_lon) / 2)), 2)))) > c_radius;
  END IF;
  v_paired := v_pull IS NOT NULL AND NOT v_far;

  INSERT INTO public.delivery_evidence (
    order_id, ride_id, kind, producer_role, producer_user_id, storage_path,
    mime, bytes, captured_lat, captured_lon, accuracy_m, paired_pull_id, paired)
  VALUES (
    v_order.id, p_ride_id, 'qr_at_door', 'captain', v_uid, v_path,
    v_mime, v_bytes, p_lat, p_lon, p_accuracy_m, v_pull, v_paired)
  RETURNING id INTO v_id;

  RETURN jsonb_build_object(
    'ok', true,
    'evidence_id', v_id,
    'paired', v_paired,
    'paired_pull_id', v_pull,
    'near_dropoff', NOT v_far,
    'window_minutes', 15);
END;
$function$;

-- ─────────── 896's confirm path, with the pull written on every answer ────
-- Whole body, not an anchored splice: the six inserts have to sit inside
-- branches a splice cannot see, and the A0 block above refuses to run if the
-- body on disk is not the one this file was written against.
CREATE OR REPLACE FUNCTION public.captain_confirm_delivery_code(p_order_id uuid, p_code text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  o public.orders%ROWTYPE;
  v_d uuid; v_d_user uuid;
  v_scanned boolean;
  v_code text := btrim(COALESCE(p_code, ''));
  v_attempts integer;
  v_lock constant interval := interval '15 minutes';   -- 896: the lock duration, in one place
  v_secs integer; v_minutes integer; v_msg text;       -- 896: what the locked screen shows
  v_ob_id uuid; v_ob_amount numeric; v_already boolean := false;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id, user_id INTO v_d, v_d_user FROM public.drivers WHERE user_id = auth.uid();
  IF v_d IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DRIVER'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  -- `<>` is NULL when the order has no captain, and a NULL branch does not
  -- refuse: the code of an unassigned order would have been accepted by
  -- whoever asked for it, and consumed. IS DISTINCT FROM refuses it, and the
  -- test pins the unassigned case so a later rewrite cannot drop it again.
  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;

  -- 896: the lock answers before the code does. A locked order refuses the
  -- right code as well, so the answer never leaks whether the guess was close.
  IF o.delivery_code_locked_until IS NOT NULL AND o.delivery_code_locked_until > now() THEN
    v_secs := ceil(extract(epoch FROM (o.delivery_code_locked_until - now())))::int;
    v_minutes := GREATEST(1, ceil(v_secs / 60.0)::int);
    PERFORM public._915_log_pull(p_order_id, v_d, auth.uid(), 'locked', NULL, COALESCE(o.delivery_code_attempts, 0));
    RETURN jsonb_build_object('ok', false, 'code', 'LOCKED',
      'locked_until', o.delivery_code_locked_until,
      'retry_after_seconds', v_secs,
      'minutes_left', v_minutes,
      'message_ar', public._896_lock_message_ar(v_minutes));
  END IF;

  IF o.delivery_code IS NULL THEN
    PERFORM public._915_log_pull(p_order_id, v_d, auth.uid(), 'no_code', NULL, NULL);
    RETURN jsonb_build_object('ok', false, 'code', 'NO_CODE');
  END IF;
  IF o.delivery_code_used_at IS NOT NULL THEN
    PERFORM public._915_log_pull(p_order_id, v_d, auth.uid(), 'code_used', v_code, NULL);
    RETURN jsonb_build_object('ok', false, 'code', 'CODE_ALREADY_USED');
  END IF;

  -- 896: every wrong attempt counts, and the fifth one is the one that locks.
  IF o.delivery_code <> v_code THEN
    v_attempts := COALESCE(o.delivery_code_attempts, 0) + 1;
    IF v_attempts >= 5 THEN
      UPDATE public.orders
         SET delivery_code_attempts = v_attempts,
             delivery_code_locked_until = now() + v_lock
       WHERE id = p_order_id;
      v_secs := extract(epoch FROM v_lock)::int;
      v_minutes := GREATEST(1, ceil(v_secs / 60.0)::int);
      PERFORM public._915_log_pull(p_order_id, v_d, auth.uid(), 'code_wrong', v_code, v_attempts);
      RETURN jsonb_build_object('ok', false, 'code', 'LOCKED', 'attempts', v_attempts,
        'locked_until', now() + v_lock,
        'retry_after_seconds', v_secs,
        'minutes_left', v_minutes,
        'message_ar', public._896_lock_message_ar(v_minutes));
    END IF;
    UPDATE public.orders SET delivery_code_attempts = v_attempts WHERE id = p_order_id;
    PERFORM public._915_log_pull(p_order_id, v_d, auth.uid(), 'code_wrong', v_code, v_attempts);
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_CODE', 'attempts', v_attempts,
      'attempts_left', 5 - v_attempts);
  END IF;

  UPDATE public.orders
     SET delivery_code_used_at = now(), delivery_code_attempts = 0, delivery_code_locked_until = NULL
   WHERE id = p_order_id;
  PERFORM public._915_log_pull(p_order_id, v_d, auth.uid(), 'code_ok', v_code, 0);
  -- Penalty: no trip-start scan for this batch.
  v_scanned := false;
  IF o.batch_id IS NOT NULL THEN
    v_scanned := EXISTS (SELECT 1 FROM public.merchant_trip_tokens
                          WHERE batch_id = o.batch_id AND used_at IS NOT NULL);
  END IF;
  -- The charge itself lives in _749_no_scan_penalty, shared with the two ride
  -- completion routes: confirming the code is not the only way a delivery
  -- closes, and the photo route never reaches this function. penalty_applied
  -- keeps its meaning - a penalty is due for this order - whether or not this
  -- call was the one that charged it.
  IF o.batch_id IS NOT NULL AND NOT v_scanned THEN
    PERFORM public._749_no_scan_penalty(p_order_id);
  END IF;

  -- 896: the code is the customer's own confirmation that the goods arrived,
  -- so it settles the same obligation the handoff and the remittance QR settle.
  -- The amount is the full obligation amount: a code accepted is not a claim
  -- about a shortfall, and a shortfall stays with merchant_stop_remittance,
  -- which carries the amount and the mode.
  SELECT id, amount INTO v_ob_id, v_ob_amount
    FROM public.driver_obligations
   WHERE order_id = p_order_id AND kind = 'goods' AND status = 'open'
   FOR UPDATE;
  IF v_ob_id IS NOT NULL THEN
    -- 896: the insurance account lock is taken before the settlement takes the
    -- commission account. That is the order the QR path uses (the insurance
    -- consume at 749:2174 and the release at 749:2197, then the commissions at
    -- 749:2206) and the order 894's hook now takes; two settlements for the same
    -- captain in opposite orders deadlock on those two rows.
    IF o.driver_id IS NOT NULL THEN
      PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = o.driver_id FOR UPDATE;
    END IF;
    PERFORM public._749_settle_obligation(v_ob_id, 'delivery_code_confirmed', v_ob_amount, v_ob_amount, 0, 0);
    -- The hold is the captain's money, and an order that is settled must not keep
    -- holding it. The QR path releases it in the same breath and so does 894's
    -- handoff hook; this path settles the same obligation, so it releases it too.
    -- Without this the reservation stays 'held' for good and the captain's
    -- available insurance shrinks by that amount every time a code settles a cash
    -- order - a leak with no error and no screen. _driver_insurance_release is
    -- idempotent.
    IF o.driver_id IS NOT NULL THEN
      PERFORM public._driver_insurance_release(o.driver_id, p_order_id);
    END IF;
    -- The shop's side of the handoff, the way the QR path confirms it
    -- (749:2198). The goods obligation this code just settled is the same one
    -- the shop answers for, and a handoff left open on a settled order is a row
    -- the shop is asked to answer with no money behind it: the obligation is
    -- already closed, so neither confirmation can settle anything from here.
    -- The guard is the QR path's, so a complaint or a resolved dispute is not
    -- overwritten.
    UPDATE public.direct_handoffs
       SET merchant_confirmed_at = COALESCE(merchant_confirmed_at, now()),
           driver_confirmed_at = COALESCE(driver_confirmed_at, now()),
           state = 'both_confirmed'
     WHERE order_id = p_order_id AND state NOT IN ('both_confirmed', 'complaint', 'resolved');
    RETURN jsonb_build_object('ok', true,
      'penalty_applied', (o.batch_id IS NOT NULL AND NOT v_scanned),
      'settled', true, 'settled_amount', v_ob_amount);
  END IF;
  -- Nothing open: either another confirmation settled it first, or this order
  -- never carried a goods obligation. The two are different answers, so the
  -- response distinguishes them instead of reporting already for both.
  v_already := EXISTS (SELECT 1 FROM public.driver_obligations
                        WHERE order_id = p_order_id AND kind = 'goods');
  RETURN jsonb_build_object('ok', true,
    'penalty_applied', (o.batch_id IS NOT NULL AND NOT v_scanned),
    'settled', false, 'already', v_already);
END;

$function$;

-- ─────────── the code confirmation, addressed the way the app addresses it ─
-- 896's function takes an order id and the app has a ride id; passing one where
-- the other is expected is how evidence lands on the wrong delivery. This
-- wrapper resolves the order from the ride in the same statement and hands the
-- order id to 896's body unchanged, so the screen carries exactly one identity.
CREATE OR REPLACE FUNCTION public.captain_confirm_delivery_code_for_ride(
  p_ride_id uuid,
  p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_order uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_ride_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST');
  END IF;
  SELECT r.order_id INTO v_order FROM public.rides r WHERE r.id = p_ride_id;
  IF v_order IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  RETURN public.captain_confirm_delivery_code(v_order, p_code);
END;
$function$;
REVOKE ALL ON FUNCTION public.captain_confirm_delivery_code_for_ride(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.captain_confirm_delivery_code_for_ride(uuid, text) TO authenticated;

REVOKE ALL ON FUNCTION public.captain_record_qr_pull(uuid, text, numeric, numeric, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.captain_record_qr_pull(uuid, text, numeric, numeric, numeric) TO authenticated;

REVOKE ALL ON FUNCTION public.captain_attach_qr_photo(uuid, text, numeric, numeric, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.captain_attach_qr_photo(uuid, text, numeric, numeric, numeric) TO authenticated;

-- ───────────────────────────── postcheck ─────────────────────────────────
DO $post915$
DECLARE
  v_bad text[] := ARRAY[]::text[];
  v_def text;
  v_hits integer;
BEGIN
  IF to_regclass('public.order_delivery_pulls') IS NULL THEN
    v_bad := array_append(v_bad, 'order_delivery_pulls was not created');
  END IF;
  IF to_regclass('public.delivery_evidence') IS NULL THEN
    v_bad := array_append(v_bad, 'delivery_evidence was not created');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_indexes
                  WHERE schemaname = 'public' AND tablename = 'order_delivery_pulls'
                    AND indexname = 'order_delivery_pulls_order_idx') THEN
    v_bad := array_append(v_bad, 'the pull lookup index is missing');
  END IF;
  IF to_regprocedure('public._915_log_pull(uuid,uuid,uuid,text,text,integer)') IS NULL THEN
    v_bad := array_append(v_bad, '_915_log_pull is missing');
  END IF;
  IF to_regprocedure('public.captain_record_qr_pull(uuid,text,numeric,numeric,numeric)') IS NULL THEN
    v_bad := array_append(v_bad, 'captain_record_qr_pull is missing');
  END IF;
  IF to_regprocedure('public.captain_attach_qr_photo(uuid,text,numeric,numeric,numeric)') IS NULL THEN
    v_bad := array_append(v_bad, 'captain_attach_qr_photo is missing');
  END IF;
  IF to_regprocedure('public.captain_confirm_delivery_code_for_ride(uuid,text)') IS NULL THEN
    v_bad := array_append(v_bad, 'the ride-addressed code confirmation is missing');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'delivery_evidence'
                    AND column_name = 'paired') THEN
    v_bad := array_append(v_bad, 'the pairing decision is not stored');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'order_delivery_pulls'
                    AND column_name = 'ride_id') THEN
    v_bad := array_append(v_bad, 'the pull row does not carry the delivery it belongs to');
  END IF;
  v_def := pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure);
  v_hits := (length(v_def) - length(replace(v_def, '_915_log_pull', ''))) / length('_915_log_pull');
  -- One insert per answer: locked, no_code, code_used, code_wrong twice (the
  -- ordinary attempt and the locking fifth) and code_ok.
  IF v_hits < 6 THEN
    v_bad := array_append(v_bad, 'the confirm path does not record a pull on every answer');
  END IF;
  IF position('_896_lock_message_ar' in v_def) = 0 OR position('_749_settle_obligation' in v_def) = 0 THEN
    v_bad := array_append(v_bad, 'the confirm path lost 896''s lock message or its settlement');
  END IF;
  IF position('o.driver_id IS DISTINCT FROM v_d' in v_def) = 0 THEN
    v_bad := array_append(v_bad, 'the confirm path no longer refuses an order that is not the caller''s, including an unassigned one');
  END IF;
  -- The other direction, and the reason it is here: `<>` against a NULL driver
  -- is NULL, not true, so a body carrying it lets an unassigned order through.
  -- A guard that only asserts the good fragment is present passes a body that
  -- contains both, so this one asserts the old comparison is gone.
  IF position('o.driver_id <> v_d' in v_def) > 0 THEN
    v_bad := array_append(v_bad, 'the confirm path still compares the driver with <> , which is NULL for an unassigned order and does not refuse');
  END IF;
  IF has_function_privilege('authenticated', 'public.captain_record_qr_pull(uuid,text,numeric,numeric,numeric)', 'EXECUTE') IS NOT TRUE THEN
    v_bad := array_append(v_bad, 'authenticated cannot call captain_record_qr_pull');
  END IF;
  IF has_function_privilege('anon', 'public.captain_record_qr_pull(uuid,text,numeric,numeric,numeric)', 'EXECUTE') IS TRUE THEN
    v_bad := array_append(v_bad, 'anon can call captain_record_qr_pull');
  END IF;
  IF has_function_privilege('authenticated', 'public._915_log_pull(uuid,uuid,uuid,text,text,integer)', 'EXECUTE') IS TRUE THEN
    v_bad := array_append(v_bad, 'authenticated can call the internal pull writer');
  END IF;
  IF has_table_privilege('authenticated', 'public.order_delivery_pulls', 'SELECT') IS TRUE THEN
    v_bad := array_append(v_bad, 'authenticated can read the pull table directly');
  END IF;
  IF has_table_privilege('authenticated', 'public.delivery_evidence', 'INSERT') IS TRUE THEN
    v_bad := array_append(v_bad, 'authenticated can write evidence directly');
  END IF;
  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '915 postcheck: %', array_to_string(v_bad, '; ');
  END IF;
END
$post915$;
