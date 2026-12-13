-- 1338: arrival evidence, the merchant's cancel-after-arrival penalty, and the
-- door-refusal money rules.
--
-- Owner decisions of 2026-12-09, WhatsApp conversation wachanconn-01M7V49XCMA74H1ZAXN9BFAKB,
-- agreed 15:44 ("اوافقك على كل البنود") and tightened at 15:45-15:48:
--
--   1. Merchant cancels after the captain arrived. It costs the merchant 20 EGP:
--      15 to the captain as compensation, 5 to the platform. He called the 20
--      "a deterrent on the merchant, compensation for the captain, and profit
--      for the platform, borne by the merchant who broke the terms" (15:45:32).
--      It applies only when the captain actually arrived AND the distance from
--      the position he accepted the order from to the shop is 1 km or more
--      (15:38:44, threshold fixed at 1 km on 15:42:25). The 20 is recorded as a
--      debt on the merchant, to be debited from the insurance balance once
--      insurance is live. Neither party sees the other's share and neither sees
--      the platform's 5 (15:31:18).
--      The captain's 15 is credited the moment the merchant cancels, not when
--      the merchant's 20 is collected: the platform carries that receivable.
--      That is deliberate, asked and answered before this file was merged. The
--      cheaper option - credit him only once the debt is collected - was
--      rejected: a captain who drove to a shop and was turned away must not
--      wait on a collection he can neither see nor influence, and "the captain
--      is never shorted" is a standing rule rather than a preference. Carrying
--      the receivable is the cost of a rule that keeps captains working; do
--      not optimise it into credit-on-collection without the owner's word.
--
--   1b. WHEN the 15 moves was re-decided by the owner on 2026-12-12 11:26
--      EET: «معلقة لحد إقرار التاجر، واعتراضه لمراجعة أدمن» - the penalty
--      stays pending until the merchant acknowledges it, and his objection
--      goes to admin review. The security review of this file (#1613) had
--      held on exactly this point: both halves of the evidence (the arrival
--      fix and the accepted distance) are stamped from the captain's own
--      submitted position, so the party paid supplied the only evidence
--      against the party charged. The amounts, the threshold and the
--      credit-before-collection rule above are untouched; what changes is
--      the trigger. The penalty is now born 'pending_ack' and moves no
--      money: no captain credit, no collectible debt. The shop owner's
--      acknowledgement executes it exactly once - the captain's 15 is
--      credited then (still before the merchant's 20 is collected, per
--      point 1) and the 20 becomes the outstanding debt 1339 collects. His
--      objection moves it to 'disputed' for an admin, who accepts (the same
--      one-time execution) or rejects (no money ever moves). A merchant who
--      does neither leaves it pending: the decision names no timeout, and
--      none is invented here.
--   2. Customer refuses at the door: pays the delivery fee only, the goods go
--      back to the shop, no penalty on anyone (15:41:29, 15:46:59). The fee is
--      the one recorded on the order, never a literal: the admin prices the fee
--      per area (15:48), so a number recomputed here could differ from the one
--      the customer was shown. A missing fee refuses the report; it is never
--      replaced by a default.
--   3. The captain keeps the whole delivery fee in hand and the platform's
--      commission on it is recorded as a debt in his wallet, taken at his next
--      top-up (15:41:39, confirmed 15:45:44).
--   4. If the customer refuses and walks away without paying even the fee, the
--      platform guarantees the fee to the captain (15:41:39).
--   5. The customer app's cancel is closed once the captain has arrived: two
--      paths remain, take the order or refuse at the door and pay the delivery
--      (15:39:01, agreed 15:44).
--
-- Distance is road distance; with no routing service available in this tree the
-- stated approximation is straight-line x 1.4 (15:44:25). haversine_km gives the
-- straight line, so every distance below is multiplied by 1.4 before it is
-- compared with a threshold, and the columns say so.
--
-- What this file does NOT do: it does not model the goods physically returning
-- to the shop (no return trip, no restock of food), it does not debit the
-- merchant's insurance balance (the switch is off and the debit is a later
-- item: the debt row carries the state for it), and it does not touch the
-- customer's 5-minute cancel window, which is a separate rule.
--
-- Every function this file replaces is pinned by the md5 and length of its
-- prosrc, so a body that moved since this was written aborts the whole file
-- instead of being patched on top of a body it was not written against. The pin
-- is the body the CHAIN leaves, after every later anchor patch (706 and 1175 on
-- accept_ride_request, 652 and 655 on cancel_order), not the body of the
-- migration that first wrote the function: pinning the first writer's body is a
-- red CI run on a body that is correct, which is what the first run of this file
-- did, and every pin check below prints the hash and length it found so the next
-- drift names itself.

-- ─────────────── A. the evidence, on the ride ────────────────────────────────
-- rides.driver_latitude/driver_longitude are the live position and are
-- overwritten while the trip runs, so the acceptance position is stamped into
-- its own columns: the penalty is measured from where he was when he took the
-- order, never from where he is when the merchant cancels (15:39:01: measuring
-- at cancel time lets a captain walk away and collect).
-- The distance types are sized for the worst case the haversine can return,
-- not for a city: half the earth's circumference is ~20,015 km straight-line,
-- ~28,021 km as the x1.4 road estimate, ~28,021,000 m. numeric(8,3) and
-- numeric(10,1) hold both with room to spare. The narrower types this file
-- first carried (numeric(6,3) / numeric(7,1)) overflowed past ~714 km and
-- ~71.4 km straight-line respectively, and the overflow raised inside
-- driver_arrive / accept_ride_request before the ride was updated - a bad
-- GPS stopping the delivery, the exact failure the comment below forbids.
-- An out-of-range distance now records unverified and the arrival and the
-- acceptance still complete (code-review HOLD H3 on #1899).
ALTER TABLE public.rides
  ADD COLUMN IF NOT EXISTS accepted_lat numeric(10,8),
  ADD COLUMN IF NOT EXISTS accepted_lon numeric(11,8),
  ADD COLUMN IF NOT EXISTS accepted_distance_km numeric(8,3),
  ADD COLUMN IF NOT EXISTS arrival_distance_m numeric(10,1),
  ADD COLUMN IF NOT EXISTS arrival_location_verified boolean NOT NULL DEFAULT false;

COMMENT ON COLUMN public.rides.accepted_distance_km IS
  '1338: road-distance estimate (straight line x 1.4) from the captain''s position at acceptance to the shop, stamped by accept_ride_request. Null when no position was known at acceptance; a null distance can never earn the 20 EGP penalty.';
COMMENT ON COLUMN public.rides.arrival_distance_m IS
  '1338: road-distance estimate (straight line x 1.4) from the captain''s position to the shop at the moment he pressed "arrived".';
COMMENT ON COLUMN public.rides.arrival_location_verified IS
  '1338: true only when the arrival fix was fresh (5 min) and within 300 m of the shop. The merchant penalty requires it; arrival itself is never refused for want of a fix, so a bad GPS cannot stop a delivery.';

-- ─────────────── B. stamp the acceptance position ───────────────────────────
DO $a$
DECLARE
  v_def text;
  v_anchor text := '  UPDATE ride_requests SET status = ''accepted'', responded_at = NOW()';
  v_add text;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.accept_ride_request(uuid,uuid)'));
  IF position('/* 1338 A:' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  -- The pinned body is what the CHAIN leaves, not what 217 wrote: 706 patched it
  -- (pin f4511102, 4307) and 1175 patched it again, so the live prosrc is 217 + 706
  -- + 1175. Pinning 217's own body is how the first CI run of this file went red at
  -- this line on a body that was in fact correct.
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.accept_ride_request(uuid,uuid)'::regprocedure))
       IS DISTINCT FROM 'a6b3b59feda18c684d1e26b8b80d1e23'
     OR length((SELECT prosrc FROM pg_proc WHERE oid = 'public.accept_ride_request(uuid,uuid)'::regprocedure))
       <> 4580 THEN
    RAISE EXCEPTION '1338 A: accept_ride_request is not the body the chain leaves (217 + 706 + 1175); expected % / %, found % / %. Reconcile drift before patching',
      'a6b3b59feda18c684d1e26b8b80d1e23', 4580,
      coalesce((SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public.accept_ride_request(uuid,uuid)'::regprocedure), 'absent'),
      coalesce((SELECT length(prosrc) FROM pg_proc WHERE oid = 'public.accept_ride_request(uuid,uuid)'::regprocedure), 0);
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '1338 A: anchor not found exactly once in accept_ride_request';
  END IF;
  v_add := $p$  /* 1338 A: where he was when he accepted, and how far the shop was from it. */
  UPDATE public.rides
     SET accepted_lat = COALESCE(drv.current_latitude, dl.latitude),
         accepted_lon = COALESCE(drv.current_longitude, dl.longitude),
         accepted_distance_km = CASE
           WHEN COALESCE(drv.current_latitude, dl.latitude) IS NOT NULL
            AND COALESCE(drv.current_longitude, dl.longitude) IS NOT NULL
           THEN ROUND((1.4 * public.haversine_km(
                  COALESCE(drv.current_latitude, dl.latitude)::float8,
                  COALESCE(drv.current_longitude, dl.longitude)::float8,
                  r0.pickup_latitude::float8, r0.pickup_longitude::float8))::numeric, 3)
         END
    FROM (SELECT r.pickup_latitude, r.pickup_longitude FROM public.rides r WHERE r.id = p_ride_id) r0
    LEFT JOIN public.driver_locations dl ON dl.driver_id = p_driver_id
   WHERE public.rides.id = p_ride_id;
$p$;
  EXECUTE replace(v_def, v_anchor, v_add || v_anchor);
  v_def := pg_get_functiondef(to_regprocedure('public.accept_ride_request(uuid,uuid)'));
  IF position('/* 1338 A:' in v_def) = 0 OR position('accepted_distance_km' in v_def) = 0 THEN
    RAISE EXCEPTION '1338 A postcheck failed for accept_ride_request';
  END IF;
END $a$;

-- ─────────────── C. stamp the arrival evidence ──────────────────────────────
-- Same signature, same refusal set, same trip event. The one addition is the
-- evidence: a fresh fix (5 min) and its distance to the shop. Arrival is never
-- refused for a missing or stale fix - a captain with a dead phone must still be
-- able to hand the order over - but only a verified arrival can earn the
-- merchant penalty, which is the point: the captain must not be able to press
-- "arrived" from home and take 15 EGP off a merchant (15:35:25).
DO $b$
BEGIN
  -- Idempotence, and it is the only block here that needs it in this form: A and G
  -- insert a marker into the body they patch and return early when it is there,
  -- but B replaces the whole function, so after one run the pin below would read
  -- this file's own body and abort a correct second run. The guard answers the
  -- state this file created, before the pin asks about the state 614 left.
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.driver_arrive(uuid,uuid)'::regprocedure))
       = 'e9ba6d4b947bcc05db2eeac0505aa7a9'
     AND length((SELECT prosrc FROM pg_proc WHERE oid = 'public.driver_arrive(uuid,uuid)'::regprocedure)) = 2282 THEN
    RETURN; -- already this file's driver_arrive
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.driver_arrive(uuid,uuid)'::regprocedure))
       IS DISTINCT FROM 'a7b602b63d49649cd1b9933b96cd9e4d'
     OR length((SELECT prosrc FROM pg_proc WHERE oid = 'public.driver_arrive(uuid,uuid)'::regprocedure)) <> 1077 THEN
    RAISE EXCEPTION '1338 B: driver_arrive is not the body 614 leaves; expected % / %, found % / %. Reconcile drift before patching',
      'a7b602b63d49649cd1b9933b96cd9e4d', 1077,
      coalesce((SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public.driver_arrive(uuid,uuid)'::regprocedure), 'absent'),
      coalesce((SELECT length(prosrc) FROM pg_proc WHERE oid = 'public.driver_arrive(uuid,uuid)'::regprocedure), 0);
  END IF;
END $b$;

CREATE OR REPLACE FUNCTION public.driver_arrive(p_ride_id uuid, p_driver_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  r rides%ROWTYPE;
  v_owner UUID;
  v_lat numeric(10,8);
  v_lon numeric(11,8);
  v_fix_at timestamptz;
  v_dist_m numeric(10,1);  -- sized with the column: a far fix records unverified, never overflows (H3)
  v_verified boolean := false;
BEGIN
  SELECT user_id INTO v_owner FROM drivers WHERE id = p_driver_id;
  IF v_owner IS DISTINCT FROM auth.uid() THEN
    RETURN jsonb_build_object('success', false, 'reason', 'forbidden');
  END IF;
  -- 614: a suspended or deactivated captain cannot progress a trip.
  IF NOT public._driver_operational(p_driver_id) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'driver_not_operational');
  END IF;
  SELECT * INTO r FROM rides WHERE id = p_ride_id FOR UPDATE;
  IF r.driver_id IS DISTINCT FROM p_driver_id THEN
    RETURN jsonb_build_object('success', false, 'reason', 'not_your_ride');
  END IF;
  IF r.status <> 'matched' THEN
    RETURN jsonb_build_object('success', false, 'reason', 'invalid_transition');
  END IF;

  -- 1338: the evidence. Straight line x 1.4 is the stated road-distance
  -- approximation (owner, 2026-12-09 15:44:25).
  SELECT COALESCE(d.current_latitude, dl.latitude),
         COALESCE(d.current_longitude, dl.longitude),
         COALESCE(d.location_updated_at, dl.updated_at)
    INTO v_lat, v_lon, v_fix_at
    FROM public.drivers d
    LEFT JOIN public.driver_locations dl ON dl.driver_id = d.id
   WHERE d.id = p_driver_id;
  IF v_lat IS NOT NULL AND v_lon IS NOT NULL AND v_fix_at IS NOT NULL
     AND v_fix_at > now() - interval '5 minutes' THEN
    v_dist_m := ROUND((1000 * 1.4 * public.haversine_km(
                  v_lat::float8, v_lon::float8,
                  r.pickup_latitude::float8, r.pickup_longitude::float8))::numeric, 1);
    v_verified := v_dist_m <= 300;
  END IF;

  UPDATE rides SET status = 'arrived', arrived_at = NOW(),
    driver_arrived_confirmed = true,
    arrival_distance_m = v_dist_m,
    arrival_location_verified = v_verified
  WHERE id = p_ride_id;
  INSERT INTO trip_events (ride_id, event_type, actor) VALUES (p_ride_id, 'driver_arrived', 'driver');
  RETURN jsonb_build_object('success', true, 'status', 'arrived',
                            'arrival_verified', v_verified,
                            'arrival_distance_m', v_dist_m);
END;
$function$;

-- ─────────────── D. a merchant can end a ride now, so the value exists ───────
-- 849 last set this set to rider/driver/system/admin/customer. A merchant
-- cancelling after the captain arrived is none of those, and recording it as
-- 'admin' would blame the platform for the merchant's decision.
DO $c849$
DECLARE
  v_bad text;
BEGIN
  SELECT string_agg(DISTINCT cancelled_by, ',') INTO v_bad
    FROM public.rides
   WHERE cancelled_by IS NOT NULL
     AND cancelled_by NOT IN ('rider', 'driver', 'system', 'admin', 'customer', 'merchant');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '1338 aborted: rides.cancelled_by has unexpected values: %', v_bad;
  END IF;
END
$c849$;

ALTER TABLE public.rides DROP CONSTRAINT IF EXISTS rides_cancelled_by_check;
ALTER TABLE public.rides ADD CONSTRAINT rides_cancelled_by_check
  CHECK ((cancelled_by = ANY (ARRAY['rider'::text, 'driver'::text, 'system'::text,
                                    'admin'::text, 'customer'::text, 'merchant'::text])));

-- ─────────────── E. the merchant's penalty, as its own record ───────────────
-- Not the commission wallet: that wallet locks the merchant's ordering after
-- 12 h or 500 EGP of debt, and a 20 EGP penalty for one cancellation must not
-- close a shop. The debt lives here with its state, so the insurance debit
-- (still switched off) has one row to collect and one place to say it did.
CREATE TABLE IF NOT EXISTS public.merchant_penalties (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id uuid NOT NULL,
  order_id uuid NOT NULL,
  ride_id uuid,
  driver_id uuid,
  kind text NOT NULL CHECK (kind IN ('cancel_after_captain_arrival')),
  amount numeric(10,2) NOT NULL CHECK (amount > 0),
  captain_share numeric(10,2) NOT NULL CHECK (captain_share >= 0),
  platform_share numeric(10,2) NOT NULL CHECK (platform_share >= 0),
  currency text NOT NULL DEFAULT 'EGP',
  -- The state machine of the 2026-12-12 11:26 decision. A penalty is born
  -- 'pending_ack' (recorded, no money moved), the shop owner's acknowledgement
  -- executes it to 'outstanding' (captain credited once, debt collectible),
  -- his objection moves it to 'disputed' (admin review, still no money), an
  -- admin accept executes it the same way, an admin reject ends it at
  -- 'rejected' with no money ever moved. 'collected' is 1339's settlement of
  -- an outstanding row; 'waived' predates this flow and is kept.
  state text NOT NULL DEFAULT 'pending_ack'
    CHECK (state IN ('pending_ack', 'disputed', 'outstanding', 'collected', 'waived', 'rejected')),
  acknowledged_at timestamptz,
  acknowledged_by uuid,
  objected_at timestamptz,
  objection_note text,
  decided_at timestamptz,
  decided_by uuid,
  decision_note text,
  executed_at timestamptz,
  collected_from text,
  collected_at timestamptz,
  accepted_distance_km numeric(8,3),
  arrival_distance_m numeric(10,1),
  reason text,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT merchant_penalties_split_adds_up CHECK (captain_share + platform_share = amount),
  -- Impossible states are unrepresentable, not merely unwritten: a disputed
  -- row without an objection, an executed row without its stamp, or a
  -- rejected row without the admin who rejected it cannot be inserted by
  -- any path, including a future one that forgets the stamps.
  CONSTRAINT merchant_penalties_disputed_has_objection
    CHECK (state <> 'disputed' OR objected_at IS NOT NULL),
  CONSTRAINT merchant_penalties_executed_has_stamp
    CHECK (state NOT IN ('outstanding', 'collected') OR executed_at IS NOT NULL),
  CONSTRAINT merchant_penalties_rejected_has_decision
    CHECK (state <> 'rejected' OR (decided_at IS NOT NULL AND decided_by IS NOT NULL))
);
CREATE UNIQUE INDEX IF NOT EXISTS merchant_penalties_order_kind_uidx
  ON public.merchant_penalties (order_id, kind);
CREATE INDEX IF NOT EXISTS merchant_penalties_merchant_idx
  ON public.merchant_penalties (merchant_id, created_at DESC);

-- No client grants at all: the split is the thing neither party may read, and a
-- policy cannot hide a column. The merchant reads his own rows through
-- merchant_my_penalties() below, which does not select the split.
--
-- The revoke is not decoration. RLS with no policies returns zero rows today,
-- which reads as closed, but what actually closes a table is the absence of the
-- grant: leaving the default ACL in place means authenticated still holds SELECT
-- and the only thing between a client and the rows is a policy list that is
-- empty by accident of this file. A grant nobody meant to give is a grant, so it
-- goes. Same shape as the 1294 and 1348 work.
ALTER TABLE public.merchant_penalties ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.merchant_penalties FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.merchant_my_penalties(p_limit integer DEFAULT 50)
 RETURNS TABLE (id uuid, order_id uuid, kind text, amount numeric, currency text,
                state text, reason text, created_at timestamptz,
                objected_at timestamptz, executed_at timestamptz, decided_at timestamptz)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN
    RETURN;
  END IF;
  -- Every shop the caller owns, not one picked by LIMIT 1: this list is the
  -- surface the merchant acknowledges or objects from, and a second shop's
  -- pending penalty hidden by an arbitrary pick is a claim nobody can act on.
  RETURN QUERY
    SELECT p.id, p.order_id, p.kind, p.amount, p.currency, p.state, p.reason, p.created_at,
           p.objected_at, p.executed_at, p.decided_at
      FROM public.merchant_penalties p
      JOIN public.merchants m ON m.id = p.merchant_id
     WHERE m.owner_user_id = v_uid
     ORDER BY p.created_at DESC
     LIMIT greatest(least(coalesce(p_limit, 50), 200), 1);
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_my_penalties(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_my_penalties(integer) TO authenticated, postgres, service_role;

-- ─────────────── E2. execution: the one place money moves ───────────────────
-- Both doors that can execute a penalty - the merchant's acknowledgement and
-- an admin's accept - come through here, so "exactly once" is one code path
-- with one row lock, not two paths that each hope the other did not run.
-- The transition is guarded twice: the row is taken FOR UPDATE, and the
-- UPDATE restates the state it read, so a second caller serialises behind
-- the lock and then sees 'outstanding' and answers ALREADY_EXECUTED without
-- writing anything. The captain's credit is an insert into the earnings
-- ledger whose one-row-per-order unique index is the second lock: a credit
-- that somehow raced past the state guard would raise and roll the whole
-- execution back rather than pay twice.
CREATE OR REPLACE FUNCTION public._execute_merchant_penalty(
  p_penalty_id uuid, p_actor uuid, p_via text, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_row public.merchant_penalties%ROWTYPE;
  v_captain_uid uuid;
  v_short text;
BEGIN
  SELECT * INTO v_row FROM public.merchant_penalties WHERE id = p_penalty_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND', 'penalty_id', p_penalty_id);
  END IF;
  -- An unknown via is refused by name (security HOLD non-blocking note on
  -- #1899): without this, a value naming neither door skips both
  -- via-guards below and executes a pending or disputed row. Unreachable
  -- by clients today - the function is revoked and its two callers pass
  -- literals - but the money path names its own doors.
  IF p_via IS NULL OR p_via NOT IN ('merchant_ack', 'admin_accept') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_VIA',
                              'penalty_id', v_row.id, 'via', p_via);
  END IF;
  IF v_row.state IN ('outstanding', 'collected') THEN
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_EXECUTED',
                              'penalty_id', v_row.id, 'state', v_row.state,
                              'executed_at', v_row.executed_at);
  END IF;
  IF p_via = 'merchant_ack' AND v_row.state = 'disputed' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'IN_ADMIN_REVIEW',
                              'penalty_id', v_row.id, 'state', v_row.state);
  END IF;
  IF p_via = 'admin_accept' AND v_row.state = 'pending_ack' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_DISPUTED',
                              'penalty_id', v_row.id, 'state', v_row.state);
  END IF;
  IF v_row.state NOT IN ('pending_ack', 'disputed') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_EXECUTABLE',
                              'penalty_id', v_row.id, 'state', v_row.state);
  END IF;
  -- A circular claim never executes (security HOLD F1-b on #1899). When the
  -- shop's owner and the penalty's driver are the same auth user there is
  -- no arm's-length dispute to review: the arrival evidence is
  -- self-supplied, the cancel self-issued, the objection self-filed, and
  -- execution would credit 15 of real earnings against a 20 debt the
  -- debit cannot yet collect - a repeatable manufactured-event payout, one
  -- per order. The refusal lives here, in the one money path, so neither
  -- door can execute it; reject remains the admin's decision for such
  -- rows, and the acknowledgement door already refuses the driver himself.
  IF v_row.driver_id IS NOT NULL AND EXISTS (
       SELECT 1
         FROM public.merchants m
         JOIN public.drivers d ON d.id = v_row.driver_id
        WHERE m.id = v_row.merchant_id
          AND m.owner_user_id = d.user_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CIRCULAR_CLAIM',
                              'penalty_id', v_row.id, 'state', v_row.state);
  END IF;

  UPDATE public.merchant_penalties
     SET state = 'outstanding',
         executed_at = now(),
         acknowledged_at = CASE WHEN p_via = 'merchant_ack' THEN now() ELSE acknowledged_at END,
         acknowledged_by = CASE WHEN p_via = 'merchant_ack' THEN p_actor ELSE acknowledged_by END,
         decided_at = CASE WHEN p_via = 'admin_accept' THEN now() ELSE decided_at END,
         decided_by = CASE WHEN p_via = 'admin_accept' THEN p_actor ELSE decided_by END,
         decision_note = CASE WHEN p_via = 'admin_accept' THEN p_note ELSE decision_note END
   WHERE id = v_row.id AND state = v_row.state;

  v_short := right(v_row.order_id::text, 6);

  -- The captain's share is credited now - at execution, not at collection of
  -- the merchant's 20: the platform carries the receivable, per the
  -- 2026-12-09 rule the 2026-12-12 decision left standing.
  IF v_row.driver_id IS NOT NULL AND v_row.captain_share > 0 THEN
    INSERT INTO public.driver_earnings
      (driver_id, ride_id, order_id, type, amount, currency, description)
    VALUES
      (v_row.driver_id, v_row.ride_id, v_row.order_id, 'cancellation_compensation',
       v_row.captain_share, v_row.currency,
       'Merchant cancelled after the captain arrived (order ' || left(v_row.order_id::text, 8) || ')');

    SELECT d.user_id INTO v_captain_uid FROM public.drivers d WHERE d.id = v_row.driver_id;
    IF v_captain_uid IS NOT NULL THEN
      INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
      VALUES (v_captain_uid,
              'تعويض إلغاء بعد وصولك',
              'الطلب ' || v_short || ' اتلغى بعد ما وصلت المحل، والغرامة اتنفذت. اتحسبلك ' ||
                trim(to_char(v_row.captain_share, 'FM999990.##')) || ' جنيه تعويض في محفظتك.',
              'order',
              jsonb_build_object('order_id', v_row.order_id, 'event', 'cancel_after_arrival',
                                 'penalty_id', v_row.id, 'amount', v_row.captain_share,
                                 'state', 'outstanding'),
              'normal', true);
    END IF;
  END IF;

  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT m.owner_user_id,
         'غرامة إلغاء بعد وصول الكابتن اتنفذت',
         'الطلب ' || v_short || ': غرامة ' ||
           trim(to_char(v_row.amount, 'FM999990.##')) ||
           ' جنيه بقت مستحقة عليك، وهتتخصم من رصيد التأمين لما يتفعل.',
         'order',
         jsonb_build_object('order_id', v_row.order_id, 'event', 'cancel_after_arrival_executed',
                            'penalty_id', v_row.id, 'penalty_amount', v_row.amount,
                            'state', 'outstanding'),
         'normal', true
    FROM public.merchants m WHERE m.id = v_row.merchant_id;

  PERFORM public.write_audit('MERCHANT_PENALTY_EXECUTED', 'merchant_penalties', v_row.id::text,
    jsonb_build_object('order_id', v_row.order_id, 'merchant_id', v_row.merchant_id,
                       'amount', v_row.amount, 'captain_share', v_row.captain_share,
                       'via', p_via, 'actor', p_actor));

  RETURN jsonb_build_object('ok', true, 'code', 'EXECUTED',
                            'penalty_id', v_row.id, 'order_id', v_row.order_id,
                            'amount', v_row.amount, 'currency', v_row.currency,
                            'state', 'outstanding', 'via', p_via,
                            'executed_at', now());
END;
$function$;
REVOKE ALL ON FUNCTION public._execute_merchant_penalty(uuid, uuid, text, text) FROM PUBLIC, anon, authenticated;

-- The merchant's acknowledgement: the only merchant-side door that moves
-- money, and only the shop's own owner holds it.
CREATE OR REPLACE FUNCTION public.merchant_ack_merchant_penalty(p_penalty_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_row public.merchant_penalties%ROWTYPE;
  v_owner uuid;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT * INTO v_row FROM public.merchant_penalties WHERE id = p_penalty_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND', 'penalty_id', p_penalty_id);
  END IF;
  SELECT m.owner_user_id INTO v_owner FROM public.merchants m WHERE m.id = v_row.merchant_id;
  IF v_owner IS NULL OR v_owner IS DISTINCT FROM v_uid THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN', 'penalty_id', v_row.id);
  END IF;
  -- The paid party cannot acknowledge his own claim (code-review HOLD H5 on
  -- #1899). The acknowledgement is the independent check the 2026-12-12
  -- decision puts between the captain's own evidence and his credit; when
  -- the shop owner and the penalty's driver are the same auth user, that
  -- check would be the claimant himself. Refuse here and leave that case
  -- the route the decision names: objection to admin review, which the
  -- objection door still allows him.
  IF v_row.driver_id IS NOT NULL AND EXISTS (
       SELECT 1 FROM public.drivers d
        WHERE d.id = v_row.driver_id AND d.user_id = v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SELF_ACK_FORBIDDEN', 'penalty_id', v_row.id);
  END IF;
  IF v_row.state IN ('rejected', 'waived') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_PENDING',
                              'penalty_id', v_row.id, 'state', v_row.state);
  END IF;
  RETURN public._execute_merchant_penalty(v_row.id, v_uid, 'merchant_ack', NULL);
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_ack_merchant_penalty(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_ack_merchant_penalty(uuid) TO authenticated, postgres, service_role;

-- The merchant's objection: hands the penalty to an admin and moves nothing.
-- Once objected, the merchant cannot execute it himself - the acknowledgement
-- door answers IN_ADMIN_REVIEW - because an objection that the objector can
-- silently withdraw by acknowledging is not a review, it is a delay.
CREATE OR REPLACE FUNCTION public.merchant_object_merchant_penalty(
  p_penalty_id uuid, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_row public.merchant_penalties%ROWTYPE;
  v_owner uuid;
  v_captain_uid uuid;
  v_short text;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT * INTO v_row FROM public.merchant_penalties WHERE id = p_penalty_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND', 'penalty_id', p_penalty_id);
  END IF;
  SELECT m.owner_user_id INTO v_owner FROM public.merchants m WHERE m.id = v_row.merchant_id;
  IF v_owner IS NULL OR v_owner IS DISTINCT FROM v_uid THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN', 'penalty_id', v_row.id);
  END IF;
  IF v_row.state = 'disputed' THEN
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_DISPUTED',
                              'penalty_id', v_row.id, 'state', v_row.state,
                              'objected_at', v_row.objected_at);
  END IF;
  IF v_row.state IN ('outstanding', 'collected') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_EXECUTED',
                              'penalty_id', v_row.id, 'state', v_row.state);
  END IF;
  IF v_row.state <> 'pending_ack' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_PENDING',
                              'penalty_id', v_row.id, 'state', v_row.state);
  END IF;

  UPDATE public.merchant_penalties
     SET state = 'disputed', objected_at = now(), objection_note = p_note
   WHERE id = v_row.id AND state = 'pending_ack';

  v_short := right(v_row.order_id::text, 6);
  IF v_row.driver_id IS NOT NULL THEN
    SELECT d.user_id INTO v_captain_uid FROM public.drivers d WHERE d.id = v_row.driver_id;
    IF v_captain_uid IS NOT NULL THEN
      INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
      VALUES (v_captain_uid,
              'تعويضك قيد مراجعة الإدارة',
              'التاجر اعترض على غرامة الطلب ' || v_short ||
                '، والموضوع عند الإدارة للمراجعة. لسه مفيش تعويض اتحسب، وهنبلغك بالقرار.',
              'order',
              jsonb_build_object('order_id', v_row.order_id, 'event', 'cancel_after_arrival_disputed',
                                 'penalty_id', v_row.id, 'amount', v_row.captain_share,
                                 'state', 'disputed'),
              'normal', true);
    END IF;
  END IF;

  PERFORM public.write_audit('MERCHANT_PENALTY_DISPUTED', 'merchant_penalties', v_row.id::text,
    jsonb_build_object('order_id', v_row.order_id, 'merchant_id', v_row.merchant_id,
                       'amount', v_row.amount, 'objection_note', p_note));

  RETURN jsonb_build_object('ok', true, 'code', 'DISPUTED',
                            'penalty_id', v_row.id, 'order_id', v_row.order_id,
                            'state', 'disputed', 'objected_at', now());
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_object_merchant_penalty(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_object_merchant_penalty(uuid, text) TO authenticated, postgres, service_role;

-- The captain's own view of his claims: his share and where it stands, never
-- the merchant's split. A pending or disputed claim is a claim, not a credit,
-- and this surface is where he can see the difference.
CREATE OR REPLACE FUNCTION public.captain_my_penalty_claims(p_limit integer DEFAULT 50)
 RETURNS TABLE (id uuid, order_id uuid, kind text, amount numeric, currency text,
                state text, created_at timestamptz, executed_at timestamptz)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_driver uuid;
BEGIN
  IF v_uid IS NULL THEN
    RETURN;
  END IF;
  SELECT d.id INTO v_driver FROM public.drivers d WHERE d.user_id = v_uid;
  IF v_driver IS NULL THEN
    RETURN;
  END IF;
  RETURN QUERY
    SELECT p.id, p.order_id, p.kind, p.captain_share, p.currency, p.state,
           p.created_at, p.executed_at
      FROM public.merchant_penalties p
     WHERE p.driver_id = v_driver
     ORDER BY p.created_at DESC
     LIMIT greatest(least(coalesce(p_limit, 50), 200), 1);
END;
$function$;
REVOKE ALL ON FUNCTION public.captain_my_penalty_claims(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.captain_my_penalty_claims(integer) TO authenticated, postgres, service_role;

-- The merchant's cancel, and the only path in this tree that charges him.
CREATE OR REPLACE FUNCTION public.merchant_cancel_order_after_arrival(p_order_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%ROWTYPE;
  v_merchant uuid;
  v_merchant_id uuid;
  v_ride public.rides%ROWTYPE;
  v_penalty numeric(10,2) := 20;         -- owner decision 2026-12-09 15:31:18
  v_captain_share numeric(10,2) := 15;   -- owner decision 2026-12-09 15:31:18
  v_platform_share numeric(10,2) := 5;   -- owner decision 2026-12-09 15:31:18
  v_threshold_km numeric(6,3) := 1.000;  -- owner decision 2026-12-09 15:42:25
  v_penalised boolean := false;
  v_penalty_id uuid;
  v_reason text;
  v_short text;
  v_captain_uid uuid;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;

  -- The orderer in this market is the merchant (owner, 2026-12-09), and only the
  -- shop's own owner carries the penalty. An admin cancels through the admin
  -- path, which charges nobody.
  v_merchant_id := v_order.merchant_id;
  SELECT m.owner_user_id INTO v_merchant FROM public.merchants m WHERE m.id = v_merchant_id;
  IF v_merchant IS NULL OR v_merchant IS DISTINCT FROM v_uid THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  IF v_order.status IN ('delivered', 'cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_CANCELLABLE', 'status', v_order.status);
  END IF;

  SELECT * INTO v_ride
    FROM public.rides r
   WHERE r.order_id = p_order_id
     AND r.status = 'arrived'
   ORDER BY r.created_at DESC
   LIMIT 1
   FOR UPDATE;
  IF v_ride.id IS NULL THEN
    -- Either the captain has not arrived, or he has already picked the goods up.
    -- Both are refused: this RPC exists for the arrival window and nothing else.
    RETURN jsonb_build_object('ok', false, 'code', 'CAPTAIN_NOT_AT_SHOP',
                              'order_status', v_order.status);
  END IF;

  -- The penalty needs both halves of his rule: the arrival is proved by a fresh
  -- fix at the shop, and the distance he accepted from is 1 km or more. Without
  -- the distance there is no penalty - a captain who accepted with no position
  -- cannot be shown to have travelled, and the merchant must not be charged on
  -- an unknown.
  v_penalised := v_ride.arrival_location_verified
                 AND v_ride.accepted_distance_km IS NOT NULL
                 AND v_ride.accepted_distance_km >= v_threshold_km;

  v_reason := COALESCE(NULLIF(btrim(COALESCE(p_reason, '')), ''),
                       'Merchant cancelled after the captain arrived');

  PERFORM public._finalize_order_cancel(
    p_order_id, 'merchant', v_reason, true, true, true, 'merchant');

  v_short := right(p_order_id::text, 6);

  IF v_penalised THEN
    -- Born pending, by the owner's 2026-12-12 11:26 decision: the evidence
    -- behind v_penalised is the captain's own submitted position, so this
    -- insert records the claim and moves no money - no earning row for the
    -- captain, no collectible debt for the merchant. Execution (the
    -- merchant's acknowledgement, or an admin's accept after his objection)
    -- is the only path that credits the captain, and it lives in
    -- _execute_merchant_penalty above.
    INSERT INTO public.merchant_penalties
      (merchant_id, order_id, ride_id, driver_id, kind, amount,
       captain_share, platform_share, currency, state,
       accepted_distance_km, arrival_distance_m, reason)
    VALUES
      (v_merchant_id, p_order_id, v_ride.id, v_ride.driver_id,
       'cancel_after_captain_arrival', v_penalty,
       v_captain_share, v_platform_share, 'EGP', 'pending_ack',
       v_ride.accepted_distance_km, v_ride.arrival_distance_m, v_reason)
    ON CONFLICT (order_id, kind) DO NOTHING
    RETURNING id INTO v_penalty_id;

    IF v_penalty_id IS NULL THEN
      SELECT p.id INTO v_penalty_id FROM public.merchant_penalties p
       WHERE p.order_id = p_order_id AND p.kind = 'cancel_after_captain_arrival';
    END IF;

    IF v_ride.driver_id IS NOT NULL THEN
      SELECT d.user_id INTO v_captain_uid FROM public.drivers d WHERE d.id = v_ride.driver_id;
      IF v_captain_uid IS NOT NULL THEN
        INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
        VALUES (v_captain_uid,
                'تعويضك قيد إقرار التاجر',
                'التاجر ألغى الطلب ' || v_short || ' بعد ما وصلت المحل. اتسجلت غرامة على التاجر، وتعويضك ' ||
                  trim(to_char(v_captain_share, 'FM999990.##')) ||
                  ' جنيه هيتحسب لما التاجر يقر بالغرامة أو الإدارة تقرر بعد اعتراضه.',
                'order',
                jsonb_build_object('order_id', p_order_id, 'event', 'cancel_after_arrival_pending',
                                   'penalty_id', v_penalty_id, 'amount', v_captain_share,
                                   'state', 'pending_ack'),
                'normal', true);
      END IF;
    END IF;

    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    VALUES (v_uid,
            'غرامة إلغاء بعد وصول الكابتن بانتظار إقرارك',
            'الطلب ' || v_short || ' اتلغى بعد ما الكابتن وصل المحل، ومسافة قبوله كانت ' ||
              trim(to_char(v_ride.accepted_distance_km, 'FM999990.##')) || ' كم. اتسجلت غرامة ' ||
              trim(to_char(v_penalty, 'FM999990.##')) ||
              ' جنيه معلقة: اقر بيها فتتنفذ وتتخصم من رصيد التأمين لما يتفعل، أو اعترض عليها فتروح لمراجعة الإدارة.',
            'order',
            jsonb_build_object('order_id', p_order_id, 'event', 'cancel_after_arrival',
                               'penalty_id', v_penalty_id,
                               'penalty_amount', v_penalty, 'state', 'pending_ack'),
            'normal', true);

    PERFORM public.write_audit('MERCHANT_CANCEL_AFTER_ARRIVAL', 'orders', p_order_id::text,
      jsonb_build_object('merchant_id', v_merchant_id, 'ride_id', v_ride.id,
                         'penalty_id', v_penalty_id, 'penalty_state', 'pending_ack',
                         'penalty_amount', v_penalty, 'captain_share', v_captain_share,
                         'platform_share', v_platform_share,
                         'accepted_distance_km', v_ride.accepted_distance_km,
                         'arrival_distance_m', v_ride.arrival_distance_m));
  END IF;

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'cancelled', true,
                            'penalised', v_penalised,
                            'penalty_id', v_penalty_id,
                            'penalty_amount', CASE WHEN v_penalised THEN v_penalty END,
                            'penalty_state', CASE WHEN v_penalised THEN 'pending_ack' END);
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_cancel_order_after_arrival(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_cancel_order_after_arrival(uuid, text) TO authenticated, postgres, service_role;
-- ─────────────── the third state: fee collection unrecorded ─────────────────
-- A refusal reports one of three things about the delivery fee: the captain collected
-- it in cash, he did not, or nobody said. The third is not a NULL to be read as
-- "no": an old build cannot answer, and a row that says "not collected" when nobody
-- asked is a row that pays the captain from the platform on a guess. 'unrecorded' is
-- what routes the money to a person: the incidents carrying it are the queue someone
-- works, merchant or ops, settling the fee with the captain by hand.
-- No DEFAULT, deliberately. A default of 'unrecorded' would stamp every incident in
-- the table, including the ones that are not refusals and have no delivery fee to
-- collect, and a value that means nothing for most rows reads later as an assertion
-- about them. The column is written only where it is known - both report paths list it
-- explicitly - and the CHECK below ties it to the incident kind, so a row that is not a
-- refusal cannot carry a fee-collection value at all.
ALTER TABLE public.delivery_incidents
  ADD COLUMN IF NOT EXISTS refusal_fee_collection text;

DO $fc$
DECLARE v_bad bigint;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conname = 'delivery_incidents_refusal_fee_collection_check') THEN
    -- If an earlier shape of this column left values on rows that are not refusals,
    -- the constraint cannot be added and the rows are the reason. Count first so the
    -- failure names a number instead of surfacing as a bare 23514.
    SELECT count(*) INTO v_bad
      FROM public.delivery_incidents
     WHERE refusal_fee_collection IS NOT NULL
       AND kind IS DISTINCT FROM 'customer_refused';
    IF v_bad > 0 THEN
      RAISE EXCEPTION '1338: % delivery_incident row(s) carry a refusal_fee_collection value but are not customer_refused incidents; the constraint cannot be added until those values are cleared or the rows are explained', v_bad;
    END IF;
    ALTER TABLE public.delivery_incidents
      ADD CONSTRAINT delivery_incidents_refusal_fee_collection_check
      CHECK (refusal_fee_collection IS NULL
             OR (kind = 'customer_refused'
                 AND refusal_fee_collection = ANY (ARRAY['collected'::text,
                                                         'not_collected'::text,
                                                         'unrecorded'::text])));
  END IF;
END
$fc$;

COMMENT ON COLUMN public.delivery_incidents.refusal_fee_collection IS
  'collected: the captain holds the cash. not_collected: the customer walked away. unrecorded: nobody asked, so the fee is settled by hand.';

-- ─────────────── F. the door refusal: who holds the delivery fee ────────────
-- Two signatures, two contracts, and the difference is what each one can know.
--
-- The 2-arg form is what every build in the tree calls. It closes the order and
-- records the incident, and it records fee collection as 'unrecorded', because that
-- build cannot answer. It moves NO money: not the delivery fee, not a conditional
-- payment, nothing. Paying here would pay some refusals twice - the captain who took
-- the cash and reports anyway - with nothing in the data to tell that from a customer
-- who walked away. Refusing the call instead would strand a captain who completed a
-- delivery with no way to close the order. So it closes, it records, and the fee
-- waits on the incident for a person.
--
-- The 3-arg form is the only path that can pay, because it is the only one that is
-- told the answer. Collected in cash: the fee is his, less the platform's commission,
-- which is posted as a wallet debt taken at his next top-up. Not collected: the
-- platform guarantees the fee and credits it in full, with no commission on money it
-- is paying itself.
--
-- The cost of the 2-arg shape is one manual settlement per old-build refusal, and it
-- is zero on any day no old build is in a hand. The app change that sends the answer
-- is what ends it.

-- The body below is 1234's, pinned first. It is replaced here deliberately: the pay
-- line is the one thing that must not survive, and the incident insert is the one
-- thing that must carry the third state. Everything else - the refund of total less
-- the fee, the finalizer, the idempotency, the audit - is 1234's, unchanged.
DO $refusal_pre$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '1260eca8284cfbf61708b88f71557887' OR v_len IS DISTINCT FROM 7928 THEN
    RAISE EXCEPTION '1338: the installed 2-arg captain_report_customer_refused is md5 % length %, not the body 1234 leaves (1260eca8284cfbf61708b88f71557887 / 7928); refusing to replace a body this file was not written against', v_md5, v_len;
  END IF;
END $refusal_pre$;

CREATE OR REPLACE FUNCTION public.captain_report_customer_refused(p_order_id uuid, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_ride uuid;
  v_driver uuid;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_fee numeric := 0;
  v_refund numeric := 0;
  v_already numeric := 0;
  v_credited numeric := 0;
  v_paid boolean := false;
  v_incident uuid;
  v_credit jsonb;
  v_existing uuid;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_order_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST');
  END IF;
  IF v_note IS NOT NULL AND char_length(v_note) > 300 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_TOO_LONG', 'max', 300);
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;

  -- Only the captain carrying this order may report it. The shared finalizer
  -- clears orders.driver_id when it closes the order, so a second tap from the
  -- same captain arrives with no driver left on the order: the incident's own
  -- reporter is what authorizes that repeat, and nobody else gets it.
  v_driver := v_order.driver_id;
  IF v_driver IS NULL OR NOT EXISTS (
       SELECT 1 FROM public.drivers d
        WHERE d.user_id = v_uid AND d.id = v_driver) THEN
    SELECT i.id INTO v_existing
      FROM public.delivery_incidents i
     WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
       AND i.reporter_user_id = v_uid
     LIMIT 1;
    IF v_existing IS NOT NULL THEN
      RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                                'duplicate', true, 'incident_id', v_existing,
                                'status', v_order.status);
    END IF;
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  SELECT r.id INTO v_ride
    FROM public.rides r
   WHERE r.order_id = p_order_id
   ORDER BY r.created_at DESC
   LIMIT 1;
  IF v_ride IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_RIDE');
  END IF;

  -- Idempotent: a second tap answers the first report instead of paying twice.
  SELECT i.id INTO v_existing
    FROM public.delivery_incidents i
   WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
   LIMIT 1;
  IF v_existing IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                              'duplicate', true, 'incident_id', v_existing,
                              'status', v_order.status);
  END IF;

  IF v_order.status IN ('delivered', 'cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_REFUSABLE', 'status', v_order.status);
  END IF;
  IF v_order.status <> 'delivering' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE', 'status', v_order.status);
  END IF;

  -- The customer's scan is the only proof of delivery. If it already happened,
  -- the delivery happened: this path must not close the order as a refusal.
  IF EXISTS (SELECT 1 FROM public.delivery_handoff_challenges c
              WHERE c.ride_id = v_ride AND c.stage = 'dropoff'
                AND c.verified_at IS NOT NULL) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DELIVERY_PROVEN',
                              'status', v_order.status);
  END IF;

  v_fee := greatest(coalesce(v_order.delivery_fee, 0), 0);
  v_refund := greatest(coalesce(v_order.total_amount, 0) - v_fee, 0);
  v_paid := v_order.payment_status = 'paid';

  -- 1338: the old build cannot say whether he collected the fee in cash, so the
  -- incident records the truth - unrecorded - and the money waits for a person.
  INSERT INTO public.delivery_incidents
    (ride_id, order_id, reporter_user_id, reporter_role, kind, note, status,
     refusal_fee_collection)
  VALUES (v_ride, p_order_id, v_uid, 'driver', 'customer_refused',
          coalesce(v_note, 'Customer did not take the delivery'), 'open',
          'unrecorded')
  RETURNING id INTO v_incident;

  -- The goods do not come back to the shop's shelf: they left with the captain.
  -- So no restock, and no automatic refund: the delivery fee stays behind.
  -- The return of the goods to the shop is not modelled yet (no return trip, no
  -- restock, no shop credit): that absence is a known gap, not an oversight.
  --
  -- Both sides record the cause as the customer, the ride included: a report
  -- that counts a captain's cancellation rate must not charge him for a
  -- customer's refusal, and he is the one person in this flow who did nothing
  -- wrong.
  PERFORM public._finalize_order_cancel(
    p_order_id, 'customer',
    coalesce(v_note, 'Customer did not take the delivery'),
    false, false, true, 'customer');

  -- 1229: what is still owed after every door's refunds, under this path's
  -- own ceiling - it keeps the delivery fee, so it can refund at most
  -- total - fee. The cap is summed over the order; the duplicate guard is per
  -- wallet, because 558:57's uniqueness key (user_id, type, reference_id) is
  -- one row per customer per order and a row another customer holds cannot
  -- collide with this one. When this customer's row exists this path credits
  -- nothing and says so instead of reporting a refund.
  v_already := public._order_refund_credited(p_order_id);
  v_refund := greatest(round(coalesce(v_order.total_amount, 0) - v_fee - v_already, 2), 0);
  IF v_paid AND v_refund > 0 AND v_order.user_id IS NULL THEN
    -- The same state the cancel documents: no path produces it, a legacy row
    -- can still be one, and the money stays visibly owed rather than the
    -- captain's report failing on an order he cannot close. Nothing is
    -- credited, and 'refunded' below reports 0.
    PERFORM public.write_audit(
      'REFUND_OWED_NO_CUSTOMER', 'orders', p_order_id::text,
      jsonb_build_object('reason', 'customer_refused', 'amount_owed', v_refund));
  ELSIF v_paid AND v_refund > 0
     AND NOT EXISTS (SELECT 1
                       FROM public.wallet_transactions wt
                       JOIN public.wallets w ON w.id = wt.wallet_id
                      WHERE wt.reference_type = 'refund' AND wt.reference_id = p_order_id
                        AND wt.type = 'credit'
                        AND w.user_id = v_order.user_id) THEN
    PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
    v_credit := public._wallet_credit(
      p_user_id := v_order.user_id,
      p_amount := v_refund,
      p_description := 'Refund for order ' || p_order_id::text
                       || ' not taken (delivery fee ' || v_fee::text || ' kept)',
      p_reference_type := 'refund',
      p_reference_id := p_order_id
    );
    IF coalesce((v_credit ->> 'ok')::boolean, false) IS NOT TRUE
       OR coalesce((v_credit ->> 'duplicate')::boolean, false) THEN
      RAISE EXCEPTION 'REFUND_CREDIT_FAILED: %', v_credit;
    END IF;
    v_credited := v_refund;
    v_already := round(v_already + v_refund, 2);
    -- 1229: refunded only when the customer has everything except the fee.
    IF v_already >= round(coalesce(v_order.total_amount, 0) - v_fee, 2) THEN
      UPDATE public.orders
         SET payment_status = 'refunded', updated_at = now()
       WHERE id = p_order_id;
    END IF;
  END IF;

  -- 1338: nothing is paid on this path. The old build cannot say whether the captain
  -- already holds the fee in cash, so paying here would pay some refusals twice, with
  -- nothing in the data to separate a walk-away from a captain who kept the money. The
  -- incident carries 'unrecorded' and the fee is settled with him by hand.

  RETURN jsonb_build_object(
    'ok', true, 'code', 'OK', 'status', 'cancelled',
    'incident_id', v_incident,
    'fee_collected', v_paid,
    'refunded', v_credited,
    'delivery_fee_kept', case when v_paid then v_fee else 0 end,
    'captain_compensation', 0,
    'fee_collection', 'unrecorded',
    'driver_id', v_driver);
END;
$function$;

REVOKE ALL ON FUNCTION public.captain_report_customer_refused(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.captain_report_customer_refused(uuid, text) TO authenticated, postgres, service_role;

CREATE OR REPLACE FUNCTION public.captain_report_customer_refused(p_order_id uuid, p_note text, p_fee_collected boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_ride uuid;
  v_driver uuid;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_fee numeric := 0;
  v_rate numeric;
  v_commission numeric := 0;
  v_refund numeric := 0;
  v_already numeric := 0;
  v_credited numeric := 0;
  v_paid boolean := false;
  v_incident uuid;
  v_credit jsonb;
  v_existing uuid;
  v_captain_uid uuid;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_order_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST');
  END IF;
  IF p_fee_collected IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FEE_COLLECTION_REQUIRED');
  END IF;
  IF v_note IS NOT NULL AND char_length(v_note) > 300 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_TOO_LONG', 'max', 300);
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;

  -- Only the captain carrying this order may report it. The shared finalizer
  -- clears orders.driver_id when it closes the order, so a second tap from the
  -- same captain arrives with no driver left on the order: the incident's own
  -- reporter is what authorizes that repeat, and nobody else gets it.
  v_driver := v_order.driver_id;
  IF v_driver IS NULL OR NOT EXISTS (
       SELECT 1 FROM public.drivers d
        WHERE d.user_id = v_uid AND d.id = v_driver) THEN
    SELECT i.id INTO v_existing
      FROM public.delivery_incidents i
     WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
       AND i.reporter_user_id = v_uid
     LIMIT 1;
    IF v_existing IS NOT NULL THEN
      RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                                'duplicate', true, 'incident_id', v_existing,
                                'status', v_order.status);
    END IF;
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  SELECT r.id INTO v_ride
    FROM public.rides r
   WHERE r.order_id = p_order_id
   ORDER BY r.created_at DESC
   LIMIT 1;
  IF v_ride IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_RIDE');
  END IF;

  -- Idempotent: a second tap answers the first report instead of paying twice.
  SELECT i.id INTO v_existing
    FROM public.delivery_incidents i
   WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
   LIMIT 1;
  IF v_existing IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                              'duplicate', true, 'incident_id', v_existing,
                              'status', v_order.status);
  END IF;

  IF v_order.status IN ('delivered', 'cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_REFUSABLE', 'status', v_order.status);
  END IF;
  IF v_order.status <> 'delivering' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE', 'status', v_order.status);
  END IF;

  -- The customer's scan is the only proof of delivery. If it already happened,
  -- the delivery happened: this path must not close the order as a refusal.
  IF EXISTS (SELECT 1 FROM public.delivery_handoff_challenges c
              WHERE c.ride_id = v_ride AND c.stage = 'dropoff'
                AND c.verified_at IS NOT NULL) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DELIVERY_PROVEN',
                              'status', v_order.status);
  END IF;

  -- 1338: the charge is the fee the order was priced at, never a literal and
  -- never a recomputation. The admin prices delivery per area (owner,
  -- 2026-12-09 15:48), so a number worked out here could differ from the one the
  -- customer saw at checkout, and charging a customer a number he never agreed
  -- to is the one thing this rule must not do.
  IF v_order.delivery_fee IS NULL OR v_order.delivery_fee <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DELIVERY_FEE_MISSING',
                              'message', 'The order carries no delivery fee, so the refusal has no charge to make. Fix the order''s fee first.');
  END IF;
  v_fee := v_order.delivery_fee;
  v_paid := v_order.payment_status = 'paid';

  INSERT INTO public.delivery_incidents
    (ride_id, order_id, reporter_user_id, reporter_role, kind, note, status,
     refusal_fee_collection)
  VALUES (v_ride, p_order_id, v_uid, 'driver', 'customer_refused',
          coalesce(v_note, 'Customer did not take the delivery'), 'open',
          CASE WHEN p_fee_collected THEN 'collected' ELSE 'not_collected' END)
  RETURNING id INTO v_incident;

  -- The goods do not come back to the shop's shelf: they left with the captain.
  -- So no restock, and no automatic refund: the delivery fee stays behind.
  -- Both sides record the cause as the customer, the ride included: a report
  -- that counts a captain's cancellation rate must not charge him for a
  -- customer's refusal, and he is the one person in this flow who did nothing
  -- wrong.
  PERFORM public._finalize_order_cancel(
    p_order_id, 'customer',
    coalesce(v_note, 'Customer did not take the delivery'),
    false, false, true, 'customer');

  -- 1229: what is still owed after every door's refunds, under this path's
  -- own ceiling - it keeps the delivery fee, so it can refund at most
  -- total - fee. The cap is summed over the order; the duplicate guard is per
  -- wallet, because 558:57's uniqueness key (user_id, type, reference_id) is
  -- one row per customer per order and a row another customer holds cannot
  -- collide with this one.
  v_already := public._order_refund_credited(p_order_id);
  v_refund := greatest(round(coalesce(v_order.total_amount, 0) - v_fee - v_already, 2), 0);
  IF v_paid AND v_refund > 0 AND v_order.user_id IS NULL THEN
    PERFORM public.write_audit(
      'REFUND_OWED_NO_CUSTOMER', 'orders', p_order_id::text,
      jsonb_build_object('reason', 'customer_refused', 'amount_owed', v_refund));
  ELSIF v_paid AND v_refund > 0
     AND NOT EXISTS (SELECT 1
                       FROM public.wallet_transactions wt
                       JOIN public.wallets w ON w.id = wt.wallet_id
                      WHERE wt.reference_type = 'refund' AND wt.reference_id = p_order_id
                        AND wt.type = 'credit'
                        AND w.user_id = v_order.user_id) THEN
    PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
    v_credit := public._wallet_credit(
      p_user_id := v_order.user_id,
      p_amount := v_refund,
      p_description := 'Refund for order ' || p_order_id::text
                       || ' not taken (delivery fee ' || v_fee::text || ' kept)',
      p_reference_type := 'refund',
      p_reference_id := p_order_id
    );
    IF coalesce((v_credit ->> 'ok')::boolean, false) IS NOT TRUE
       OR coalesce((v_credit ->> 'duplicate')::boolean, false) THEN
      RAISE EXCEPTION 'REFUND_CREDIT_FAILED: %', v_credit;
    END IF;
    v_credited := v_refund;
    v_already := round(v_already + v_refund, 2);
    IF v_already >= round(coalesce(v_order.total_amount, 0) - v_fee, 2) THEN
      UPDATE public.orders
         SET payment_status = 'refunded', updated_at = now()
       WHERE id = p_order_id;
    END IF;
  END IF;

  -- 1338, owner decision 2026-12-09 15:41-15:45: the fee is the captain's alone,
  -- the merchant takes no share of it.
  --   * collected in cash at the door: he already holds it. His earning is the
  --     fee less the platform's commission, and the commission is posted as a
  --     debt in his wallet, taken at his next top-up, so he keeps the whole fee
  --     in hand and the platform's right is recorded rather than lost.
  --   * not collected (the customer walked away): the platform guarantees the
  --     fee and credits it in full. There is no commission on money the platform
  --     itself is paying him.
  SELECT d.user_id INTO v_captain_uid FROM public.drivers d WHERE d.id = v_driver;

  IF p_fee_collected THEN
    -- 749's resolver, the same source settlement uses (749:1984): individual,
    -- then governorate, then platform, and it raises when no platform rate
    -- exists rather than booking a zero commission. The legacy
    -- get_commission_rate read a different table and disagreed with every
    -- other commission on this captain under any override.
    v_rate := public._resolve_commission_rate('driver', v_driver, public._driver_region(v_driver));
    IF v_rate IS NULL THEN
      RAISE EXCEPTION 'COMMISSION_RATE_MISSING driver' USING ERRCODE = 'P0001';
    END IF;
    v_commission := public.calculate_commission(v_fee, v_rate);
    INSERT INTO public.driver_earnings
      (driver_id, ride_id, order_id, type, amount, currency, description)
    VALUES
      (v_driver, v_ride, p_order_id, 'trip', v_fee - v_commission, 'EGP',
       'Delivery fee ' || v_fee::text || ' collected at the door, less '
       || v_rate::text || '% platform commission (order ' || left(p_order_id::text, 8) || ')');
    IF v_commission > 0 THEN
      PERFORM public._dwallet_post(v_driver, 'commission', -v_commission, p_order_id,
                                   'customer refused at the door: fee collected in cash', NULL);
    END IF;
    INSERT INTO public.platform_commissions
      (member_id, reference_type, reference_id, gross_amount, commission_rate,
       commission_amount, net_amount, currency, status)
    VALUES
      (v_captain_uid, 'order_driver', p_order_id, v_fee, v_rate, v_commission,
       v_fee - v_commission, 'EGP', 'computed')
    ON CONFLICT (reference_type, reference_id) DO NOTHING;
  ELSE
    INSERT INTO public.driver_earnings
      (driver_id, ride_id, order_id, type, amount, currency, description)
    VALUES
      (v_driver, v_ride, p_order_id, 'cancellation_compensation', v_fee, 'EGP',
       'Platform-borne delivery fee: the customer refused and did not pay (order '
       || left(p_order_id::text, 8) || ')');
  END IF;

  IF v_captain_uid IS NOT NULL THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    VALUES (v_captain_uid,
            CASE WHEN p_fee_collected THEN 'العميل رفض الطلب — التوصيل ليك' ELSE 'المنصة ضمنتلك التوصيل' END,
            CASE WHEN p_fee_collected
                 THEN 'العميل رفض استلام الطلب ' || right(p_order_id::text, 6) || '. التوصيل ' ||
                      trim(to_char(v_fee, 'FM999990.##')) || ' جنيه في إيدك، والبضاعة ترجع للمحل. عمولة المنصة ' ||
                      trim(to_char(v_commission, 'FM999990.##')) || ' جنيه اتسجلت في محفظتك وتتخصم مع أول تعبئة.'
                 ELSE 'العميل رفض استلام الطلب ' || right(p_order_id::text, 6) ||
                      ' ومشي من غير ما يدفع التوصيل. المنصة ضمنتلك ' ||
                      trim(to_char(v_fee, 'FM999990.##')) || ' جنيه في محفظتك.'
            END,
            'order',
            jsonb_build_object('order_id', p_order_id, 'event', 'customer_refused',
                               'fee_collected', p_fee_collected,
                               'captain_amount', CASE WHEN p_fee_collected THEN v_fee - v_commission ELSE v_fee END),
            'normal', true);
  END IF;

  IF v_order.merchant_id IS NOT NULL THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
    SELECT m.owner_user_id,
           'العميل رفض استلام الطلب',
           'الطلب ' || right(p_order_id::text, 6) || ' رجع للمحل لأن العميل رفضه عند الباب. مفيش غرامة عليك ولا نصيب ليك في التوصيل.',
           'order',
           jsonb_build_object('order_id', p_order_id, 'event', 'customer_refused',
                              'goods_returned', true),
           'normal', true
      FROM public.merchants m
     WHERE m.id = v_order.merchant_id AND m.owner_user_id IS NOT NULL;
  END IF;

  RETURN jsonb_build_object(
    'ok', true, 'code', 'OK', 'status', 'cancelled',
    'incident_id', v_incident,
    'fee_collected', p_fee_collected,
    'refunded', v_credited,
    'delivery_fee_kept', case when v_paid then v_fee else 0 end,
    'captain_amount', CASE WHEN p_fee_collected THEN v_fee - v_commission ELSE v_fee END,
    'commission_debt', CASE WHEN p_fee_collected THEN v_commission ELSE 0 END,
    'driver_id', v_driver);
END;
$function$;

REVOKE ALL ON FUNCTION public.captain_report_customer_refused(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.captain_report_customer_refused(uuid, text) TO authenticated, postgres, service_role;
REVOKE ALL ON FUNCTION public.captain_report_customer_refused(uuid, text, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.captain_report_customer_refused(uuid, text, boolean) TO authenticated, postgres, service_role;

-- ─────────────── G. the customer cannot cancel once the captain arrived ─────
DO $g$
DECLARE
  v_def text;
  v_anchor text;
  v_add text;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.cancel_order(uuid,text)'));
  IF position('/* 1338 C */' in v_def) > 0 THEN
    RETURN; -- already applied
  END IF;
  -- The pinned body is what the CHAIN leaves: 652 converted both ORDER_CANCEL calls
  -- and 655 converted them again, so 503's own body is three steps behind the live
  -- prosrc. The hash below is the 655 result, which is also the body in the
  -- production dump of 2026-12-06 (re-derived from 503 and checked against it).
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.cancel_order(uuid,text)'::regprocedure))
       IS DISTINCT FROM 'b4e561ad9eb7b66bd6f9fabbaa81b6e0'
     OR length((SELECT prosrc FROM pg_proc WHERE oid = 'public.cancel_order(uuid,text)'::regprocedure)) <> 4490 THEN
    RAISE EXCEPTION '1338 C: cancel_order is not the body the chain leaves (503 + 652 + 655); expected % / %, found % / %. Reconcile drift before patching',
      'b4e561ad9eb7b66bd6f9fabbaa81b6e0', 4490,
      coalesce((SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public.cancel_order(uuid,text)'::regprocedure), 'absent'),
      coalesce((SELECT length(prosrc) FROM pg_proc WHERE oid = 'public.cancel_order(uuid,text)'::regprocedure), 0);
  END IF;
  v_anchor := '    if v_order.status = ''delivering'' then
      return jsonb_build_object(''ok'', false, ''code'', ''OUT_FOR_DELIVERY'', ''status'', v_order.status);
    end if;';
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '1338 C: anchor not found exactly once in cancel_order';
  END IF;
  v_add := $c$    /* 1338 C */
    -- The rides are locked before arrival is read: driver_arrive takes the
    -- ride row FOR UPDATE, so locking here serialises this cancel against an
    -- arrival in flight. A plain EXISTS read 'matched', the arrival then
    -- committed, and the finalizer cancelled a ride that had arrived - with a
    -- refund - because nothing made the two wait for each other.
    perform 1 from public.rides r
     where r.order_id = v_order.id
     for update;
    if exists (select 1 from public.rides r
                where r.order_id = v_order.id
                  and r.arrived_at is not null
                  and r.status in ('arrived', 'inTrip')) then
      return jsonb_build_object('ok', false, 'code', 'CAPTAIN_ARRIVED', 'status', v_order.status);
    end if;
$c$;
  EXECUTE replace(v_def, v_anchor, v_anchor || E'\n' || v_add);
  v_def := pg_get_functiondef(to_regprocedure('public.cancel_order(uuid,text)'));
  IF position('/* 1338 C */' in v_def) = 0 OR position('CAPTAIN_ARRIVED' in v_def) = 0 THEN
    RAISE EXCEPTION '1338 C postcheck failed for cancel_order';
  END IF;
END $g$;

-- ─────────────── H. postchecks ──────────────────────────────────────────────
DO $post$
DECLARE
  v_ok boolean;
  v_src text;
  v_md5 text;
  v_len integer;
BEGIN
  -- the evidence columns are ours, not something a later file renamed
  IF (SELECT count(*) FROM information_schema.columns
       WHERE table_schema = 'public' AND table_name = 'rides'
         AND column_name IN ('accepted_lat','accepted_lon','accepted_distance_km',
                             'arrival_distance_m','arrival_location_verified')) <> 5 THEN
    RAISE EXCEPTION '1338 postcheck: the ride evidence columns are not all present';
  END IF;

  -- the penalty table refuses a split that does not add up
  BEGIN
    INSERT INTO public.merchant_penalties
      (merchant_id, order_id, kind, amount, captain_share, platform_share)
    VALUES (gen_random_uuid(), gen_random_uuid(), 'cancel_after_captain_arrival', 20, 15, 4);
    RAISE EXCEPTION '1338 postcheck: merchant_penalties accepted 15+4 for a 20 EGP penalty';
  EXCEPTION WHEN check_violation THEN
    NULL; -- expected
  END;

  -- the pending state machine refuses impossible rows, not just unwritten ones:
  -- an unknown state, a disputed row with no objection stamp, an executed row
  -- with no execution stamp, and a rejected row with no deciding admin must
  -- each be refused by the table itself, so no future path can write them.
  BEGIN
    INSERT INTO public.merchant_penalties
      (merchant_id, order_id, kind, amount, captain_share, platform_share, state)
    VALUES (gen_random_uuid(), gen_random_uuid(), 'cancel_after_captain_arrival', 20, 15, 5, 'executing');
    RAISE EXCEPTION '1338 postcheck: merchant_penalties accepted an unknown state';
  EXCEPTION WHEN check_violation THEN
    NULL; -- expected
  END;
  BEGIN
    INSERT INTO public.merchant_penalties
      (merchant_id, order_id, kind, amount, captain_share, platform_share, state)
    VALUES (gen_random_uuid(), gen_random_uuid(), 'cancel_after_captain_arrival', 20, 15, 5, 'disputed');
    RAISE EXCEPTION '1338 postcheck: merchant_penalties accepted a disputed row with no objection stamp';
  EXCEPTION WHEN check_violation THEN
    NULL; -- expected
  END;
  BEGIN
    INSERT INTO public.merchant_penalties
      (merchant_id, order_id, kind, amount, captain_share, platform_share, state)
    VALUES (gen_random_uuid(), gen_random_uuid(), 'cancel_after_captain_arrival', 20, 15, 5, 'outstanding');
    RAISE EXCEPTION '1338 postcheck: merchant_penalties accepted an outstanding row with no execution stamp';
  EXCEPTION WHEN check_violation THEN
    NULL; -- expected
  END;
  BEGIN
    INSERT INTO public.merchant_penalties
      (merchant_id, order_id, kind, amount, captain_share, platform_share, state)
    VALUES (gen_random_uuid(), gen_random_uuid(), 'cancel_after_captain_arrival', 20, 15, 5, 'rejected');
    RAISE EXCEPTION '1338 postcheck: merchant_penalties accepted a rejected row with no deciding admin';
  EXCEPTION WHEN check_violation THEN
    NULL; -- expected
  END;

  -- the cancel path records the claim and credits nobody: the body it
  -- installs must name the pending state and must not write an earning row.
  -- A credit at creation is the exact shape the 2026-12-12 decision removed,
  -- and it would return silently if a later edit re-added the insert.
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.merchant_cancel_order_after_arrival(uuid,text)'::regprocedure;
  IF position('pending_ack' in v_src) = 0 THEN
    RAISE EXCEPTION '1338 postcheck: merchant_cancel_order_after_arrival does not record the penalty as pending_ack';
  END IF;
  IF position('INSERT INTO public.driver_earnings' in v_src) > 0 THEN
    RAISE EXCEPTION '1338 postcheck: merchant_cancel_order_after_arrival credits the captain at creation, before any acknowledgement';
  END IF;

  -- the acknowledgement doors exist, and execution is not a client door
  IF to_regprocedure('public.merchant_ack_merchant_penalty(uuid)') IS NULL THEN
    RAISE EXCEPTION '1338 postcheck: merchant_ack_merchant_penalty is missing';
  END IF;
  IF to_regprocedure('public.merchant_object_merchant_penalty(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '1338 postcheck: merchant_object_merchant_penalty is missing';
  END IF;
  IF to_regprocedure('public.captain_my_penalty_claims(integer)') IS NULL THEN
    RAISE EXCEPTION '1338 postcheck: captain_my_penalty_claims is missing';
  END IF;
  IF has_function_privilege('anon', 'public.merchant_ack_merchant_penalty(uuid)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.merchant_object_merchant_penalty(uuid,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.captain_my_penalty_claims(integer)', 'EXECUTE') THEN
    RAISE EXCEPTION '1338 postcheck: anon can execute a penalty acknowledgement door';
  END IF;
  IF has_function_privilege('authenticated', 'public._execute_merchant_penalty(uuid,uuid,text,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public._execute_merchant_penalty(uuid,uuid,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '1338 postcheck: a client role can execute _execute_merchant_penalty directly, around the acknowledgement doors';
  END IF;
  -- the acknowledgement refuses the penalty's own driver: the paid party
  -- acknowledging his own claim is the conflict the pending-ack flow exists
  -- to break, and it returns silently if the self-check is ever edited out
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.merchant_ack_merchant_penalty(uuid)'::regprocedure;
  IF position('SELF_ACK_FORBIDDEN' in v_src) = 0 THEN
    RAISE EXCEPTION '1338 postcheck: merchant_ack_merchant_penalty no longer refuses the penalty''s own driver, so an owner-captain can acknowledge his own claim';
  END IF;
  -- execution itself refuses a circular claim (owner == driver), so no
  -- door - acknowledgement or admin accept - can credit a manufactured
  -- event; reject is the only decision such a row can receive
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public._execute_merchant_penalty(uuid,uuid,text,text)'::regprocedure;
  IF position('CIRCULAR_CLAIM' in v_src) = 0 THEN
    RAISE EXCEPTION '1338 postcheck: _execute_merchant_penalty no longer refuses a circular claim, so an owner-captain can manufacture a penalty and be credited for it';
  END IF;
  IF position('INVALID_VIA' in v_src) = 0 THEN
    RAISE EXCEPTION '1338 postcheck: _execute_merchant_penalty no longer refuses an unknown p_via, so a caller naming neither door skips both via-guards';
  END IF;
  -- the customer-cancel guard locks the order's rides before reading
  -- arrival, serialising it against driver_arrive's row lock; without the
  -- lock a cancel that reads 'matched' cancels a ride that then arrives
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.cancel_order(uuid,text)'::regprocedure;
  IF position('perform 1 from public.rides' in lower(v_src)) = 0 THEN
    RAISE EXCEPTION '1338 postcheck: cancel_order no longer locks the order''s rides before the CAPTAIN_ARRIVED check, so the cancel/arrival race is open';
  END IF;
  -- the distance columns hold the worst case the haversine can return
  -- (x1.4 road estimate), so a far fix records unverified instead of
  -- overflowing inside driver_arrive or accept_ride_request
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public'
                AND ((table_name = 'rides' AND column_name = 'accepted_distance_km' AND numeric_precision < 8)
                  OR (table_name = 'rides' AND column_name = 'arrival_distance_m' AND numeric_precision < 10)
                  OR (table_name = 'merchant_penalties' AND column_name = 'accepted_distance_km' AND numeric_precision < 8)
                  OR (table_name = 'merchant_penalties' AND column_name = 'arrival_distance_m' AND numeric_precision < 10))) THEN
    RAISE EXCEPTION '1338 postcheck: a distance column is narrower than the worst-case haversine estimate, so a far fix can overflow and block arrival or acceptance';
  END IF;
  IF has_table_privilege('authenticated', 'public.merchant_penalties', 'SELECT')
     OR has_table_privilege('authenticated', 'public.merchant_penalties', 'INSERT')
     OR has_table_privilege('authenticated', 'public.merchant_penalties', 'UPDATE') THEN
    RAISE EXCEPTION '1338 postcheck: authenticated holds a direct grant on merchant_penalties';
  END IF;

  -- the merchant cancel is not reachable without an authenticated caller
  IF has_function_privilege('anon', 'public.merchant_cancel_order_after_arrival(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '1338 postcheck: anon can execute merchant_cancel_order_after_arrival';
  END IF;

  -- The fee-aware report exists AND the old one still does the work. The second
  -- half is the assertion that matters: a stub here would pass a check for "the
  -- function exists" while breaking the app that is already installed.
  SELECT (to_regprocedure('public.captain_report_customer_refused(uuid,text,boolean)') IS NOT NULL)
    INTO v_ok;
  IF NOT v_ok THEN
    RAISE EXCEPTION '1338 postcheck: the fee-aware refusal report is missing';
  END IF;
  IF to_regprocedure('public.captain_report_customer_refused(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '1338 postcheck: the 2-arg refusal report the shipped app calls is gone';
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure;
  IF position('APP_UPDATE_REQUIRED' in v_src) > 0 THEN
    RAISE EXCEPTION '1338 postcheck: the 2-arg refusal report is a stub, so the installed app cannot report a refusal';
  END IF;
  IF position('_finalize_order_cancel' in v_src) = 0 THEN
    RAISE EXCEPTION '1338 postcheck: the 2-arg refusal report no longer closes the order';
  END IF;
  IF position('unrecorded' in v_src) = 0 THEN
    RAISE EXCEPTION '1338 postcheck: the 2-arg refusal report does not record fee collection as unrecorded';
  END IF;
  IF position('cancellation_compensation' in v_src) > 0
     OR position('driver_earnings' in v_src) > 0 THEN
    RAISE EXCEPTION '1338 postcheck: the 2-arg refusal report pays the delivery fee, and it cannot know whether it should';
  END IF;
  -- and it is exactly the body this file wrote, which is the body the rollback pins
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len FROM pg_proc
   WHERE oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '5ce33defba6b7e229cd0595197799c09' OR v_len IS DISTINCT FROM 7978 THEN
    RAISE EXCEPTION '1338 postcheck: the installed 2-arg refusal report is md5 % length %, not the body this file wrote (5ce33def / 7978)', v_md5, v_len;
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure;
  IF position('not_collected' in v_src) = 0 OR position('cancellation_compensation' in v_src) = 0 THEN
    RAISE EXCEPTION '1338 postcheck: the 3-arg report does not pay the guaranteed fee on the not_collected path';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'delivery_incidents'
                    AND column_name = 'refusal_fee_collection') THEN
    RAISE EXCEPTION '1338 postcheck: delivery_incidents.refusal_fee_collection is missing';
  END IF;
  IF (SELECT column_default FROM information_schema.columns
       WHERE table_schema = 'public' AND table_name = 'delivery_incidents'
         AND column_name = 'refusal_fee_collection') IS NOT NULL THEN
    RAISE EXCEPTION '1338 postcheck: refusal_fee_collection carries a default (%), so every incident that is not a refusal is stamped with a value that means nothing for it',
      (SELECT column_default FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'delivery_incidents'
          AND column_name = 'refusal_fee_collection');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conname = 'delivery_incidents_refusal_fee_collection_check'
                    AND pg_get_constraintdef(oid) LIKE '%customer_refused%') THEN
    RAISE EXCEPTION '1338 postcheck: the fee-collection check is not tied to the incident kind, so a row that is not a refusal can carry a collection value';
  END IF;
  -- The 3-arg body is pinned here, by this file. Until now its identity was pinned
  -- only one file later, by 1339's pre-image: two files agreeing on a body proves
  -- they agree, not that the body is the one 1338 meant to install.
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len FROM pg_proc
   WHERE oid = 'public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'a5937e2bfa458e31938ee7e3867689a7' OR v_len IS DISTINCT FROM 12312 THEN
    RAISE EXCEPTION '1338 postcheck: the installed 3-arg refusal report is md5 % length %, not the body this file wrote (a5937e2b / 12312)', v_md5, v_len;
  END IF;
END $post$;
