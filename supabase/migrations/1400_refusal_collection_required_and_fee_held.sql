-- 1400: a refusal whose fee collection nobody recorded is owed and held, not
-- paid blind, and a reason alone is no longer enough to report one.
--
-- NUMBER: 1400, issued by the acting DB keeper on 2026-12-15 (#1933 comment
-- 7735870210) for the re-cut of PR #1814's surviving delta; this file is its
-- 1351 re-derived on today's ground (1338/1339 as #1899 left them, 1386's
-- fee flags, 1398's hold flag and release door).
--
-- Two things were true at once and could not both stay true.
--
-- 1338's two-argument refusal report pays nothing, because that call cannot
-- say whether the captain already took the delivery fee in cash. The app in
-- people's hands posts exactly that call - order id and note - so a refusal
-- from the installed app records the incident as 'unrecorded' and leaves the
-- captain owed a fee that no row anywhere names. 1386 taught the answer to
-- say held, but the incident itself still carries no hold: nothing on the
-- row says the fee is owed, and nothing can list it.
--
-- So this file takes the path that needs no guess. A refusal recorded
-- without the collection answer has its fee HELD - 1398's own mechanism, the
-- flag and its reason on the incident - and the fee is released later
-- through 1398's existing door, admin_release_held_refusal_fee, once
-- somebody knows who held the cash. The guarantee still holds: he is owed
-- the full fee and the incident says so. It stops being paid blind - and it
-- stops being owed invisibly.
--
-- In one sentence, for the record: a refusal made from the current app is
-- held for release rather than paid automatically, because paying it
-- automatically could pay a captain who is also holding the customer's cash.
--
-- What this file deliberately does NOT do, because 1398 already does it and
-- a second copy would be a second truth:
--   * no payables table. `refusal_fee_held` on the incident is the "owed,
--     not paid" record, and `platform_borne_refusal_costs` already records
--     the other state - a fee that was paid and what it cost the platform.
--   * no second settle. `admin_release_held_refusal_fee` pays through
--     driver_earnings as cancellation_compensation, is idempotent against
--     the existing earning, clears the hold and audits. A second door that
--     only flipped a status row would move no money at all, and would be
--     the worse of the two doors.
--   * nothing to do with `customer_delivery_debts`, which is the customer's
--     debt and the opposite direction; 1399 depends on that table existing.
--
-- The one thing 1398 does not have is a way to FIND a held fee.
-- `refusal_fee_held` is read nowhere except the single-row check inside the
-- release function, so a held fee is visible only to someone who already
-- has the incident id. That is a debt that rots in silence, so this file
-- adds one read for it.
--
-- Depends on 1338 (delivery_incidents.refusal_fee_collection and the
-- two-argument body that writes 'unrecorded'), on 1339 (the 'refusal_fee'
-- earning type the held list must not mistake for an unpaid fee), and on
-- 1398 (refusal_fee_held, refusal_fee_held_reason, and the release door).
-- Declared in DEPENDENCIES.txt.

-- ───────────── the reason route may not guess who holds the cash ─────────────

DO $a0_1400$
DECLARE
  v_md5 text; v_len integer;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'delivery_incidents'
                    AND column_name = 'refusal_fee_held') THEN
    RAISE EXCEPTION '1400 A0: delivery_incidents.refusal_fee_held is missing (1398 not applied)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'delivery_incidents'
                    AND column_name = 'refusal_rejected_at') THEN
    RAISE EXCEPTION '1400 A0: delivery_incidents.refusal_rejected_at is missing (1398 not applied); the backfill reads the marker so a rejected refusal washed to resolved is never re-held';
  END IF;
  IF to_regprocedure('public.admin_release_held_refusal_fee(uuid)') IS NULL THEN
    RAISE EXCEPTION '1400 A0: admin_release_held_refusal_fee is missing (1398 not applied)';
  END IF;
  -- The two routes this file leaves alone must be the bodies 1398 leaves:
  -- the hold trigger keys on what the two-argument route writes, and a
  -- drifted body could write something else under the same name.
  SELECT md5(rtrim(p.prosrc, E'\n')), length(rtrim(p.prosrc, E'\n')) INTO v_md5, v_len
    FROM pg_proc p WHERE p.oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'f67d8ab62a0c1a86d520b931ba199d6e' OR v_len IS DISTINCT FROM 10428 THEN
    RAISE EXCEPTION '1400 A0: the two-argument refusal route is % / %, not the body 1398 leaves (10428/f67d8ab62a0c1a86d520b931ba199d6e)', v_len, v_md5;
  END IF;
  SELECT md5(rtrim(p.prosrc, E'\n')), length(rtrim(p.prosrc, E'\n')) INTO v_md5, v_len
    FROM pg_proc p WHERE p.oid = 'public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '7d4bb7f5fa2750aa0ff1f8be63cae6d7' OR v_len IS DISTINCT FROM 14789 THEN
    RAISE EXCEPTION '1400 A0: the boolean refusal route is % / %, not the body 1398 leaves (14789/7d4bb7f5fa2750aa0ff1f8be63cae6d7)', v_len, v_md5;
  END IF;
END
$a0_1400$;



-- A reason is not a cash position. Before this file, a caller could hand over a
-- reason and the route decided the money from the arrival gate - paying the full fee
-- while the captain might be holding the customer's cash. The message names the
-- argument that is missing, so a client author can fix the call instead of reading a
-- generic failure.
--
-- Note for anyone calling this from SQL rather than PostgREST: the third argument is
-- text here and boolean on 1338's overload, so a bare literal in that position
-- resolves to text and reaches this refusal. PostgREST callers are unaffected - they
-- name their arguments, and `p_fee_collected` exists only on the boolean route.
CREATE OR REPLACE FUNCTION public.captain_report_customer_refused(
  p_order_id uuid,
  p_note text,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- p_reason is accepted so an existing caller's contract still resolves to a
  -- function here rather than failing on an unknown argument. Nothing is written and
  -- nothing is closed: a refusal that cannot say who holds the fee must not be
  -- recorded as if it could.
  RAISE EXCEPTION 'COLLECTION_REQUIRED: captain_report_customer_refused needs p_fee_collected (true when the captain took the delivery fee in cash at the door, false when the customer did not pay it); a reason alone cannot decide who is holding the fee'
    USING ERRCODE = 'P0001';
END;
$function$;

REVOKE ALL ON FUNCTION public.captain_report_customer_refused(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.captain_report_customer_refused(uuid, text, text) TO authenticated, postgres, service_role;

-- ───────── an unrecorded refusal holds its fee, instead of paying or losing it ─────────

-- BEFORE INSERT, not AFTER: the flag is set on the row as it is written, so there is
-- no second statement, no update trigger to fire, and nothing to recurse.
--
-- It fires only for 'unrecorded', which is what the two-argument body writes. 1338's
-- boolean route writes 'collected' or 'not_collected' and pays on its own path, so it
-- never reaches this branch and its money is untouched.
CREATE OR REPLACE FUNCTION public._hold_refusal_fee_when_collection_unrecorded()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.kind = 'customer_refused'
     AND NEW.refusal_fee_collection IS NOT DISTINCT FROM 'unrecorded'
     AND coalesce(NEW.refusal_fee_held, false) = false
     AND NEW.status IS DISTINCT FROM 'rejected'
     AND NEW.refusal_rejected_at IS NULL THEN
    NEW.refusal_fee_held := true;
    NEW.refusal_fee_held_reason := left(
      'collection unrecorded: the report cannot say whether the captain took the delivery fee in cash, so the fee is owed and not paid until someone answers',
      300);
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_hold_refusal_fee_unrecorded ON public.delivery_incidents;
CREATE TRIGGER trg_hold_refusal_fee_unrecorded
  BEFORE INSERT ON public.delivery_incidents
  FOR EACH ROW
  EXECUTE FUNCTION public._hold_refusal_fee_when_collection_unrecorded();

REVOKE ALL ON FUNCTION public._hold_refusal_fee_when_collection_unrecorded() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._hold_refusal_fee_when_collection_unrecorded() TO postgres, service_role;

-- The trigger only sees refusals recorded after this file. The installed app
-- has been recording them through the two-argument route since before the
-- hold existed, and those incidents - 'unrecorded', fee owed, no earning -
-- are exactly the invisible debts this file exists to end. The backfill
-- holds them with the insert path's eligibility: a customer refusal whose
-- collection was never recorded, on an order with a fee, that the ledger has
-- not already paid under either earning type. A rejected incident is
-- excluded by status and by 1398's refusal_rejected_at marker alike: it
-- was judged false, 1398's reject door clears its hold, and holding it
-- again here would resurrect the fee that judgment ended - including
-- after ordinary resolution flipped its status to 'resolved', which is
-- exactly the row the status check alone would wave through. A
-- 'resolved' one that was never rejected is held: at insert it was open
-- and owed, the hold is what says so, and 1398's release door pays a
-- held fee on an open or ordinarily-resolved incident, so the hold this
-- backfill writes is releasable, not stranded.
-- Idempotent by the held=false guard, so a second apply holds nothing twice.
UPDATE public.delivery_incidents i
   SET refusal_fee_held = true,
       refusal_fee_held_reason = left(
         'collection unrecorded: held by 1400''s backfill for a refusal recorded before the hold existed; the fee is owed and not paid until someone answers',
         300)
  FROM public.orders o
 WHERE o.id = i.order_id
   AND i.kind = 'customer_refused'
   AND i.refusal_fee_collection IS NOT DISTINCT FROM 'unrecorded'
   AND coalesce(i.refusal_fee_held, false) = false
   AND i.status <> 'rejected'
   AND i.refusal_rejected_at IS NULL
   AND greatest(coalesce(o.delivery_fee, 0), 0) > 0
   AND NOT EXISTS (
         SELECT 1 FROM public.driver_earnings e
          WHERE e.order_id = i.order_id
            AND e.type IN ('cancellation_compensation', 'refusal_fee'));

-- ─────────────────── finding a held fee, without knowing its id ───────────────────

-- Same permission and same shape as its sibling admin_list_disputed_refusal_fees,
-- because it is the same list family: who is owed a refusal fee, and why it has not
-- been paid.
--
-- A hold that the ledger has already paid is not listed. The release door treats an
-- existing cancellation_compensation earning as a duplicate, so a stale flag would
-- otherwise show a debt that no longer exists and invite a second release.
CREATE OR REPLACE FUNCTION public.admin_list_held_refusal_fees(p_limit integer DEFAULT 50)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_limit integer;
BEGIN
  IF v_uid IS NULL OR NOT public.has_financial_permission(v_uid, 'reverse_captain_compensation') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  v_limit := least(greatest(coalesce(p_limit, 50), 1), 200);

  RETURN jsonb_build_object('ok', true, 'held', COALESCE((
    SELECT jsonb_agg(x ORDER BY ord)
      FROM (
        SELECT row_number() OVER (ORDER BY i.created_at) AS ord,
               jsonb_build_object(
                 'incident_id', i.id,
                 'order_id', i.order_id,
                 'order_ref', upper(left(coalesce(i.order_id::text, ''), 8)),
                 'ride_id', i.ride_id,
                 'driver_id', coalesce(o.driver_id, r.driver_id),
                 'captain_name', d.full_name,
                 'fee', greatest(coalesce(o.delivery_fee, 0), 0),
                 'currency', 'EGP',
                 'collection', i.refusal_fee_collection,
                 'incident_status', i.status,
                 'held_reason', i.refusal_fee_held_reason,
                 'recorded_at', i.created_at,
                 'age_hours', round(EXTRACT(epoch FROM (now() - i.created_at)) / 3600.0, 1)) AS x
          FROM public.delivery_incidents i
          LEFT JOIN public.orders o ON o.id = i.order_id
          LEFT JOIN public.rides r ON r.id = i.ride_id
          LEFT JOIN public.drivers d ON d.id = coalesce(o.driver_id, r.driver_id)
          -- 361's scope, the same one 1398's admin lists apply: the permission says
          -- he may reverse a captain's compensation, the region says for whom. A
          -- holder scoped to one region reads his own queue, not the country's.
          JOIN public.users cu ON cu.id = o.user_id
         WHERE i.kind = 'customer_refused'
           AND public._admin_scope_allows(cu.region_id)
           AND i.refusal_fee_held
           AND greatest(coalesce(o.delivery_fee, 0), 0) > 0
           AND NOT EXISTS (
                 SELECT 1 FROM public.driver_earnings e
                  WHERE e.order_id = i.order_id
                    AND e.type IN ('cancellation_compensation', 'refusal_fee'))
         ORDER BY i.created_at
         LIMIT v_limit
      ) held_rows), '[]'::jsonb));
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_list_held_refusal_fees(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_held_refusal_fees(integer) TO authenticated, postgres, service_role;

-- ─────────────────────────── postchecks ───────────────────────────

DO $post_1400$
DECLARE
  v_src text;
BEGIN
  -- the reason route refuses, and names the missing argument
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.captain_report_customer_refused(uuid,text,text)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1400 postcheck: the reason-only refusal route is missing';
  END IF;
  IF position('COLLECTION_REQUIRED' in v_src) = 0
     OR position('p_fee_collected' in v_src) = 0 THEN
    RAISE EXCEPTION '1400 postcheck: the reason-only refusal route does not refuse and name p_fee_collected';
  END IF;

  -- the two routes that already work are still there and still theirs
  IF to_regprocedure('public.captain_report_customer_refused(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '1400 postcheck: the two-argument refusal route is missing';
  END IF;
  IF to_regprocedure('public.captain_report_customer_refused(uuid,text,boolean)') IS NULL THEN
    RAISE EXCEPTION '1400 postcheck: the boolean refusal route is missing';
  END IF;

  -- the hold is on the incident as it is written
  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
     WHERE tgname = 'trg_hold_refusal_fee_unrecorded'
       AND tgrelid = 'public.delivery_incidents'::regclass
       AND NOT tgisinternal) THEN
    RAISE EXCEPTION '1400 postcheck: the unrecorded-refusal hold trigger is missing';
  END IF;

  -- the held fee can be found without its incident id
  IF to_regprocedure('public.admin_list_held_refusal_fees(integer)') IS NULL THEN
    RAISE EXCEPTION '1400 postcheck: admin_list_held_refusal_fees is missing';
  END IF;
  IF position('_admin_scope_allows' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.admin_list_held_refusal_fees(integer)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1400 postcheck: the held-fee list does not apply the admin region scope';
  END IF;
  IF has_function_privilege('anon', 'public.admin_list_held_refusal_fees(integer)', 'EXECUTE') THEN
    RAISE EXCEPTION '1400 postcheck: anon can list held refusal fees';
  END IF;
  IF has_function_privilege('anon', 'public.captain_report_customer_refused(uuid,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '1400 postcheck: anon can call the reason-only refusal route';
  END IF;

  -- the backfill left no pre-existing unrecorded fee unheld: a row the
  -- trigger would have held at insert, that the ledger has not paid and no
  -- rejection judged false - by status or by the marker a status flip
  -- cannot wash - carries the hold now. The predicate is the backfill's
  -- own, marker included, so drift between the two fails the apply.
  IF EXISTS (
    SELECT 1 FROM public.delivery_incidents i
    JOIN public.orders o ON o.id = i.order_id
     WHERE i.kind = 'customer_refused'
       AND i.refusal_fee_collection IS NOT DISTINCT FROM 'unrecorded'
       AND coalesce(i.refusal_fee_held, false) = false
       AND i.status <> 'rejected'
       AND i.refusal_rejected_at IS NULL
       AND greatest(coalesce(o.delivery_fee, 0), 0) > 0
       AND NOT EXISTS (
             SELECT 1 FROM public.driver_earnings e
              WHERE e.order_id = i.order_id
                AND e.type IN ('cancellation_compensation', 'refusal_fee'))) THEN
    RAISE EXCEPTION '1400 postcheck: a pre-existing unrecorded refusal fee is still unheld and invisible';
  END IF;
END
$post_1400$;
