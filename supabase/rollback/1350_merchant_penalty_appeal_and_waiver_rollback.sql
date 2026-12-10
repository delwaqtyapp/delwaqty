-- 1350_merchant_penalty_appeal_and_waiver_rollback.sql
--
-- Puts the database back to the state 1339 leaves: the merchant's reader with its
-- eight columns, no appeal table, no waive columns and no second admin door.
--
-- WHAT CANNOT BE UNDONE, SAID PLAINLY. Dropping merchant_penalty_appeals destroys
-- the appeals merchants have written, and dropping the waive columns destroys the
-- reason an admin gave for cancelling a debt. A rollback run after either has
-- happened loses the record of what people said, and no backup inside this file
-- can give it back. Run it before any appeal exists, or export both first.
--
-- What a waiver already did to a penalty row is not reversed here: state stays
-- 'waived', because re-opening a debt an admin cancelled is a decision for a
-- person, not for a rollback script.

DO $r1350_dep$
BEGIN
  IF to_regclass('public.merchant_penalty_appeals') IS NULL
     AND to_regprocedure('public.merchant_my_penalties(integer)') IS NULL THEN
    RAISE EXCEPTION '1350 rollback: neither the appeals table nor the merchant reader exists, so this is not the database this rollback was written against';
  END IF;
END
$r1350_dep$;

-- ─────────────────────── A. the two doors and the list ──────────────────────
DROP FUNCTION IF EXISTS public.merchant_appeal_penalty(uuid, text, text);
DROP FUNCTION IF EXISTS public.admin_waive_merchant_penalty(uuid, text);
DROP FUNCTION IF EXISTS public.admin_list_merchant_penalties(text, integer);

-- ───────────── B. the merchant's reader goes back to its 1338 shape ─────────
DROP FUNCTION IF EXISTS public.merchant_my_penalties(integer);

CREATE FUNCTION public.merchant_my_penalties(p_limit integer DEFAULT 50)
 RETURNS TABLE (id uuid, order_id uuid, kind text, amount numeric, currency text,
                state text, reason text, created_at timestamptz)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_merchant uuid;
BEGIN
  IF v_uid IS NULL THEN
    RETURN;
  END IF;
  SELECT m.id INTO v_merchant FROM public.merchants m WHERE m.owner_user_id = v_uid LIMIT 1;
  IF v_merchant IS NULL THEN
    RETURN;
  END IF;
  RETURN QUERY
    SELECT p.id, p.order_id, p.kind, p.amount, p.currency, p.state, p.reason, p.created_at
      FROM public.merchant_penalties p
     WHERE p.merchant_id = v_merchant
     ORDER BY p.created_at DESC
     LIMIT greatest(least(coalesce(p_limit, 50), 200), 1);
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_my_penalties(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_my_penalties(integer) TO authenticated, postgres, service_role;

-- ──────────────────────── C. the appeals table, last ────────────────────────
DROP TABLE IF EXISTS public.merchant_penalty_appeals;

-- ──────────────────── D. the waive columns on the penalty ───────────────────
ALTER TABLE public.merchant_penalties
  DROP CONSTRAINT IF EXISTS merchant_penalties_waiver_is_attributed,
  DROP COLUMN IF EXISTS waived_at,
  DROP COLUMN IF EXISTS waived_by,
  DROP COLUMN IF EXISTS waive_note;

DO $r1350_post$
BEGIN
  IF to_regclass('public.merchant_penalty_appeals') IS NOT NULL THEN
    RAISE EXCEPTION '1350 rollback postcheck: merchant_penalty_appeals still exists';
  END IF;
  IF position('appeal_state' IN pg_get_function_result('public.merchant_my_penalties(integer)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1350 rollback postcheck: merchant_my_penalties still returns appeal_state';
  END IF;
  IF to_regprocedure('public.admin_waive_merchant_penalty(uuid, text)') IS NOT NULL THEN
    RAISE EXCEPTION '1350 rollback postcheck: admin_waive_merchant_penalty still exists';
  END IF;
END
$r1350_post$;
