-- 1404_merchant_penalty_appeal_and_waiver_rollback.sql
--
-- Puts the database back to the state 1384 leaves: settle without the
-- appeal refusal, the merchant's thirteen-column reader, the admin's
-- twenty-one-column queue, no appeal table, no waive columns and none of
-- the four 1404 doors. The three restored bodies are the exact pre-images
-- 1404's precheck pinned, embedded verbatim.
--
-- WHAT CANNOT BE UNDONE, SAID PLAINLY. Dropping merchant_penalty_appeals
-- destroys the appeals merchants have written, and dropping the waive
-- columns destroys the reason an admin gave for cancelling a debt. A
-- rollback run after either has happened loses the record of what people
-- said, and no backup inside this file can give it back. Run it before
-- any appeal exists, or export both first.
--
-- What a waiver already did to a penalty row is not reversed here: state
-- stays 'waived', because re-opening a debt an admin cancelled is a
-- decision for a person, not for a rollback script. A waived row keeps
-- its executed_at stamp, so the executed-has-stamp constraint is not
-- offended by the columns going away.

DO $r1404_dep$
BEGIN
  IF to_regclass('public.merchant_penalty_appeals') IS NULL
     AND to_regprocedure('public.admin_waive_merchant_penalty(uuid, text)') IS NULL THEN
    RAISE EXCEPTION '1404 rollback: neither the appeals table nor the waiver door exists, so this is not the database this rollback was written against';
  END IF;
END
$r1404_dep$;

-- ─────────────── A. settle goes back to its pinned pre-image ────────────────
CREATE OR REPLACE FUNCTION public.admin_settle_merchant_penalty(p_penalty_id uuid, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_row public.merchant_penalties%ROWTYPE;
  v_region uuid;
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
  -- A party to the penalty does not settle it (security HOLD F1-a on
  -- #1899): the penalty's driver settling his own claim, or the shop's
  -- owner settling his own debt, is self-dealing in the money path. The
  -- check sits under the row lock, before any state answer, so a party
  -- learns nothing about the penalty's progress either. It moves no money
  -- today only because the debit stub refuses; the check must exist
  -- before that stub is replaced.
  IF EXISTS (SELECT 1 FROM public.merchants m
              WHERE m.id = v_row.merchant_id AND m.owner_user_id = v_uid)
     OR (v_row.driver_id IS NOT NULL AND EXISTS (
           SELECT 1 FROM public.drivers d
            WHERE d.id = v_row.driver_id AND d.user_id = v_uid)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PARTY_FORBIDDEN', 'penalty_id', v_row.id);
  END IF;
  -- Authority (owner ruling 2026-12-05, recorded in 1174): is_admin() alone
  -- is not authority to settle a shop's debt. Settling requires the
  -- financial permission scoped to the shop's region, plus the write scope
  -- every other admin money action uses; a scoped admin settles only
  -- inside his region (code-review HOLD H2 on #1899).
  v_region := public._merchant_region(v_row.merchant_id);
  IF NOT (public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', v_region)
          AND public._admin_write_scope(v_region)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN',
                              'permission', 'FINANCIAL_SETTLEMENT_APPROVE');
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

  -- The UPDATE restates the state it read (security HOLD non-blocking
  -- note on #1899): the FOR UPDATE lock already serialises writers, and
  -- the restated guard keeps the collected stamp tied to an outstanding
  -- row even if a future edit loosens the lock.
  UPDATE public.merchant_penalties
     SET state = 'collected',
         collected_at = now(),
         collected_by = v_uid,
         collected_from = 'insurance_wallet',
         settle_note = p_note
   WHERE id = v_row.id AND state = 'outstanding';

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

-- ─────────────── B. the four doors ──────────────────────────────────────────
DROP FUNCTION IF EXISTS public.merchant_appeal_penalty(uuid, text, text);
DROP FUNCTION IF EXISTS public.merchant_withdraw_penalty_appeal(uuid);
DROP FUNCTION IF EXISTS public.admin_waive_merchant_penalty(uuid, text);
DROP FUNCTION IF EXISTS public.admin_uphold_merchant_penalty_appeal(uuid, text);

-- ─────────────── C. the admin list goes back to its 1384 shape ──────────────
DROP FUNCTION IF EXISTS public.admin_list_merchant_penalties(text, integer);

CREATE OR REPLACE FUNCTION public.admin_list_merchant_penalties(p_state text DEFAULT 'disputed'::text, p_limit integer DEFAULT 50)
 RETURNS TABLE(id uuid, merchant_id uuid, merchant_name text, order_id uuid, driver_id uuid, amount numeric, captain_share numeric, platform_share numeric, currency text, state text, reason text, accepted_distance_km numeric, arrival_distance_m numeric, objection_note text, objected_at timestamp with time zone, created_at timestamp with time zone, ack_deadline_at timestamp with time zone, escalated_at timestamp with time zone, escalation_evidence jsonb, owner_user_id uuid, driver_user_id uuid)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RETURN;
  END IF;
  -- Visibility follows 1174's read: any active admin may read the queue,
  -- but a scoped admin sees his own region only - the split and the
  -- objection notes in these rows are not every region's to read (H2).
  -- owner_user_id and driver_user_id ride along so the reviewing admin can
  -- see a circular claim (both sides one user) before deciding it (F1-b).
  RETURN QUERY
    SELECT p.id, p.merchant_id, m.name, p.order_id, p.driver_id, p.amount,
           p.captain_share, p.platform_share, p.currency, p.state, p.reason,
           p.accepted_distance_km, p.arrival_distance_m, p.objection_note,
           p.objected_at, p.created_at, p.ack_deadline_at, p.escalated_at, p.escalation_evidence, m.owner_user_id, d.user_id
      FROM public.merchant_penalties p
      LEFT JOIN public.merchants m ON m.id = p.merchant_id
      LEFT JOIN public.drivers d ON d.id = p.driver_id
     WHERE ((p_state = 'review' AND p.state IN ('disputed', 'escalated')) OR p.state = p_state)
       AND public._region_in_scope(auth.uid(), public._merchant_region(p.merchant_id))
     ORDER BY COALESCE(p.objected_at, p.escalated_at, p.created_at)
     LIMIT greatest(least(coalesce(p_limit, 50), 200), 1);
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_list_merchant_penalties(text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_merchant_penalties(text, integer) TO authenticated, postgres, service_role;

-- ─────────────── D. the merchant's reader goes back to its 1384 shape ───────
DROP FUNCTION IF EXISTS public.merchant_my_penalties(integer);

CREATE OR REPLACE FUNCTION public.merchant_my_penalties(p_limit integer DEFAULT 50)
 RETURNS TABLE(id uuid, order_id uuid, kind text, amount numeric, currency text, state text, reason text, created_at timestamp with time zone, objected_at timestamp with time zone, executed_at timestamp with time zone, decided_at timestamp with time zone, ack_deadline_at timestamp with time zone, escalated_at timestamp with time zone)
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
           p.objected_at, p.executed_at, p.decided_at, p.ack_deadline_at, p.escalated_at
      FROM public.merchant_penalties p
      JOIN public.merchants m ON m.id = p.merchant_id
     WHERE m.owner_user_id = v_uid
     ORDER BY p.created_at DESC
     LIMIT greatest(least(coalesce(p_limit, 50), 200), 1);
END;
$function$;

REVOKE ALL ON FUNCTION public.merchant_my_penalties(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_my_penalties(integer) TO authenticated, postgres, service_role;

-- ─────────────── E. the appeals table, then the waive columns ───────────────
DROP TABLE IF EXISTS public.merchant_penalty_appeals;

ALTER TABLE public.merchant_penalties
  DROP CONSTRAINT IF EXISTS merchant_penalties_waiver_is_attributed,
  DROP COLUMN IF EXISTS waived_at,
  DROP COLUMN IF EXISTS waived_by,
  DROP COLUMN IF EXISTS waive_note;

DO $r1404_post$
DECLARE
  v_def text;
BEGIN
  IF to_regclass('public.merchant_penalty_appeals') IS NOT NULL THEN
    RAISE EXCEPTION '1404 rollback postcheck: merchant_penalty_appeals still exists';
  END IF;
  IF to_regprocedure('public.merchant_appeal_penalty(uuid, text, text)') IS NOT NULL
     OR to_regprocedure('public.merchant_withdraw_penalty_appeal(uuid)') IS NOT NULL
     OR to_regprocedure('public.admin_waive_merchant_penalty(uuid, text)') IS NOT NULL
     OR to_regprocedure('public.admin_uphold_merchant_penalty_appeal(uuid, text)') IS NOT NULL THEN
    RAISE EXCEPTION '1404 rollback postcheck: a 1404 door still exists';
  END IF;
  v_def := pg_get_functiondef('public.admin_settle_merchant_penalty(uuid, text)'::regprocedure);
  IF md5(regexp_replace(v_def, '\s+', ' ', 'g')) <> '827ce8d31ff7b3ce4b0ad6e56d22ba40' THEN
    RAISE EXCEPTION '1404 rollback postcheck: admin_settle_merchant_penalty is not back at its pinned pre-image (stripped md5 %)', md5(regexp_replace(v_def, '\s+', ' ', 'g'));
  END IF;
  IF position('appeal_state' IN pg_get_function_result('public.merchant_my_penalties(integer)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1404 rollback postcheck: merchant_my_penalties still returns appeal_state';
  END IF;
  IF position('ack_deadline_at' IN pg_get_function_result('public.merchant_my_penalties(integer)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1404 rollback postcheck: merchant_my_penalties lost a 1384 column on the way back';
  END IF;
  IF position('appeal_state' IN pg_get_function_result('public.admin_list_merchant_penalties(text, integer)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1404 rollback postcheck: admin_list_merchant_penalties still returns appeal_state';
  END IF;
  IF position('owner_user_id' IN pg_get_function_result('public.admin_list_merchant_penalties(text, integer)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1404 rollback postcheck: admin_list_merchant_penalties lost a queue column on the way back';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'merchant_penalties'
                AND column_name IN ('waived_at', 'waived_by', 'waive_note')) THEN
    RAISE EXCEPTION '1404 rollback postcheck: a waive column still exists on merchant_penalties';
  END IF;
END
$r1404_post$;
