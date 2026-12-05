-- 895: the level a settlement resolved at, and the query that finds one that
--      fell back while a configured row existed.
--
-- 888 made the fallback safe to compute and impossible to see. A merchant with
-- no usable commission_rules row settles at the owner's stated 3% at level
-- default, which is the right number and leaves no trace that a rule went
-- missing. Until this column exists, a configured row that silently stops
-- applying is invisible: the money is right and the story is wrong.
--
-- Existing rows keep NULL. They were settled before anything recorded a level,
-- and inventing one for them would be a guess wearing a number's clothes. The
-- reconciliation query reports them separately as "no level recorded" rather
-- than pretending they resolved at default.
--
-- The writer patch is guarded on the resolver existing, because 888 may not be
-- applied on every environment this migration reaches; without it there is no
-- level to record and the column stays NULL, which is the truth.

ALTER TABLE public.driver_obligations
  ADD COLUMN IF NOT EXISTS resolution_level text;

DO $writer$
DECLARE
  v_def text;
  v_a constant text := $q$  UPDATE public.driver_obligations SET status = 'settled', settled_at = now(),$q$;
  v_r constant text := $q$  -- 895: record which level answered for this settlement, before the row moves.
  IF to_regprocedure('public._commission_rate_resolution(text,uuid,uuid,uuid,text)') IS NOT NULL THEN
    SELECT public._commission_rate_resolution('merchant', merchant_id, NULL, NULL, NULL)->>'level'
      INTO v_resolution_level
      FROM public.driver_obligations WHERE id = p_obligation_id;
  END IF;
  UPDATE public.driver_obligations SET status = 'settled', settled_at = now(),$q$;
  v_a2 constant text := $q$    settled_via = p_settled_via, actual_amount = p_actual_amount,$q$;
  v_r2 constant text := $q$    settled_via = p_settled_via, actual_amount = p_actual_amount,
    resolution_level = v_resolution_level,$q$;
  v_a3 constant text := $q$DECLARE ob public.driver_obligations%ROWTYPE;$q$;
  v_r3 constant text := $q$DECLARE ob public.driver_obligations%ROWTYPE; v_resolution_level text;$q$;
BEGIN
  v_def := pg_get_functiondef('public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric)'::regprocedure);
  IF position('resolution_level = v_resolution_level' in v_def) > 0 THEN
    RAISE NOTICE '895: _749_settle_obligation already records the level';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a3, ''))) / length(v_a3) <> 1 THEN
    RAISE EXCEPTION '895: settle DECLARE anchor not found exactly once';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1 THEN
    RAISE EXCEPTION '895: settle UPDATE anchor not found exactly once';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 THEN
    RAISE EXCEPTION '895: settle SET anchor not found exactly once';
  END IF;
  EXECUTE replace(replace(replace(v_def, v_a3, v_r3), v_a, v_r), v_a2, v_r2);
END $writer$;

-- The reconciliation query. A settlement that resolved at default, platform_rule
-- or platform_rate for a merchant who does have a commission_rules row that is
-- inactive, expired or dated in the future: the row exists, it just never
-- applied. That is the silent disappearance this query exists to surface.
CREATE OR REPLACE FUNCTION public._settlements_without_a_configured_rule()
 RETURNS TABLE(obligation_id uuid, order_id uuid, merchant_id uuid, settled_at timestamptz,
               resolution_level text, rule_state text)
 LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT ob.id, ob.order_id, ob.merchant_id, ob.settled_at, ob.resolution_level,
         CASE WHEN r.is_active IS FALSE THEN 'inactive'
              WHEN r.effective_to IS NOT NULL AND r.effective_to < CURRENT_DATE THEN 'expired'
              WHEN r.effective_from > CURRENT_DATE THEN 'future'
              ELSE 'unusable' END
    FROM public.driver_obligations ob
    JOIN LATERAL (
      SELECT c.is_active, c.effective_from, c.effective_to
        FROM public.commission_rules c
       WHERE c.entity_type = 'account_type' AND c.entity_key = 'merchant'
       ORDER BY c.effective_from DESC, c.created_at DESC
       LIMIT 1) r ON true
   WHERE ob.kind = 'goods'
     AND ob.status = 'settled'
     AND ob.resolution_level IN ('default', 'platform_rule', 'platform_rate')
     AND (r.is_active IS FALSE
          OR (r.effective_to IS NOT NULL AND r.effective_to < CURRENT_DATE)
          OR r.effective_from > CURRENT_DATE);
$function$;
REVOKE ALL ON FUNCTION public._settlements_without_a_configured_rule() FROM PUBLIC, anon, authenticated;
