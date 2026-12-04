-- 728: batch schedule-aware open/closed for customer discovery lists.
--
-- Live defect (V3-001): the home/discovery badge reads the raw
-- merchants.is_open flag only (supabase_merchant_data_source.dart), so at
-- 02:00 every restaurant shows "open" although its weekly schedule ended
-- at 23:00. The correct schedule computation already exists server-side
-- (public.working_hours_open_at, migration 398) and is what create_order
-- enforces, but it answers one merchant per call -- too chatty for a list.
--
-- Fix: a batch wrapper with the exact same semantics (NULL = the merchant
-- has no working_hours rows, i.e. unconstrained by any schedule), plus the
-- same optional p_at instant as the single-merchant function so tests can
-- pin time. The client omits p_at (now()).
-- No table, constraint, grant or policy changes; no existing function is
-- redefined, so no preimage pin is needed. Rollback: DROP FUNCTION
-- public.working_hours_open_at_many(uuid[], timestamp with time zone).
--
-- No money path changes: this only reports open/closed; create_order
-- stays authoritative.

CREATE OR REPLACE FUNCTION public.working_hours_open_at_many(p_merchant_ids uuid[], p_at timestamp with time zone DEFAULT now())
 RETURNS TABLE (merchant_id uuid, is_open_now boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT ids.id AS merchant_id,
         public.working_hours_open_at(ids.id, p_at) AS is_open_now
    FROM unnest(COALESCE(p_merchant_ids, ARRAY[]::uuid[])) AS ids(id);
$function$;

REVOKE ALL ON FUNCTION public.working_hours_open_at_many(uuid[], timestamp with time zone) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.working_hours_open_at_many(uuid[], timestamp with time zone) TO authenticated;
GRANT EXECUTE ON FUNCTION public.working_hours_open_at_many(uuid[], timestamp with time zone) TO service_role;

-- Postchecks live in supabase/tests/728_merchant_open_now_batch_test.sql
-- (pgTAP, rolled back): batch vs single-merchant agreement, including the
-- NULL (no schedule) case. Nothing is written by this migration itself.
