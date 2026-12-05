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
-- Provenance is the point of the column, so the level is taken from the
-- resolution that priced the money, not looked up again afterwards. A second
-- lookup could answer differently - a rule may have changed between the post
-- and the record - and then the column would describe a resolution that never
-- happened, with the reconciliation query inheriting the lie. Taking it from
-- the posting call also means nothing new can fail inside a settlement: a
-- report must never be able to break a settlement, least of all one that was
-- going to do nothing.
--
-- The writer patches are guarded on the resolver existing, because 888 may not
-- be applied on every environment this migration reaches; without it there is
-- no level to record and the column stays NULL, which is the truth.

ALTER TABLE public.driver_obligations
  ADD COLUMN IF NOT EXISTS resolution_level text;

DO $poster$
DECLARE
  v_def text;
  v_a_decl constant text := $q$DECLARE v_dr numeric; v_mr numeric; v_dc numeric; v_mc numeric; v_base numeric; v_mw numeric;$q$;
  v_r_decl constant text := $q$DECLARE v_dr numeric; v_mr numeric; v_dc numeric; v_mc numeric; v_base numeric; v_mw numeric;
  v_mres jsonb;   -- 895: the resolution the merchant's rate came from$q$;
  v_a_rate constant text := $q$  v_mr := public._resolve_commission_rate('merchant', p_merchant, public._merchant_region(p_merchant));$q$;
  v_r_rate constant text := $q$  -- 895: one resolution, and the level it answered at travels with the rate.
  v_mres := public._commission_rate_resolution('merchant', p_merchant, public._merchant_region(p_merchant));
  v_mr := (v_mres->>'rate')::numeric;$q$;
  v_a_ret constant text := $q$    'merchant_rate', v_mr, 'merchant_commission', v_mc);$q$;
  v_r_ret constant text := $q$    'merchant_rate', v_mr, 'merchant_commission', v_mc,
    'merchant_level', v_mres->>'level');$q$;
BEGIN
  IF to_regprocedure('public._commission_rate_resolution(text,uuid,uuid,uuid,text)') IS NULL THEN
    RAISE NOTICE '895: no resolver on this environment; the level column stays NULL';
    RETURN;
  END IF;
  v_def := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
  IF position('merchant_level' in v_def) > 0 THEN
    RAISE NOTICE '895: the posting function already returns the level';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a_decl, ''))) / length(v_a_decl) <> 1 THEN
    RAISE EXCEPTION '895: post DECLARE anchor not found exactly once';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a_rate, ''))) / length(v_a_rate) <> 1 THEN
    RAISE EXCEPTION '895: post rate anchor not found exactly once';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a_ret, ''))) / length(v_a_ret) <> 1 THEN
    RAISE EXCEPTION '895: post RETURN anchor not found exactly once';
  END IF;
  EXECUTE replace(replace(replace(v_def, v_a_decl, v_r_decl), v_a_rate, v_r_rate), v_a_ret, v_r_ret);
END $poster$;

DO $writer$
DECLARE
  v_def text;
  v_a_decl constant text := $q$DECLARE ob public.driver_obligations%ROWTYPE;$q$;
  v_r_decl constant text := $q$DECLARE ob public.driver_obligations%ROWTYPE; v_post jsonb;   -- 895$q$;
  v_a_post constant text := $q$    PERFORM public._749_post_remittance_commissions(ob.driver_id, ob.merchant_id, ob.order_id, ob.amount);$q$;
  v_r_post constant text := $q$    v_post := public._749_post_remittance_commissions(ob.driver_id, ob.merchant_id, ob.order_id, ob.amount);
    -- 895: the level that answered for the merchant's rate comes back from the
    -- posting call itself, so the column describes the money that was posted.
    UPDATE public.driver_obligations
       SET resolution_level = v_post->>'merchant_level'
     WHERE id = p_obligation_id
       AND v_post ? 'merchant_level';$q$;
BEGIN
  IF to_regprocedure('public._commission_rate_resolution(text,uuid,uuid,uuid,text)') IS NULL THEN
    RAISE NOTICE '895: no resolver on this environment; nothing records a level';
    RETURN;
  END IF;
  v_def := pg_get_functiondef('public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric)'::regprocedure);
  IF position('v_post ?' in v_def) > 0 THEN
    RAISE NOTICE '895: _749_settle_obligation already records the level';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a_decl, ''))) / length(v_a_decl) <> 1 THEN
    RAISE EXCEPTION '895: settle DECLARE anchor not found exactly once';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a_post, ''))) / length(v_a_post) <> 1 THEN
    RAISE EXCEPTION '895: settle post anchor not found exactly once';
  END IF;
  EXECUTE replace(replace(v_def, v_a_decl, v_r_decl), v_a_post, v_r_post);
END $writer$;

DO $check895$
DECLARE
  v_bad text[] := ARRAY[]::text[];
  v_post text;
  v_settle text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'driver_obligations'
                    AND column_name = 'resolution_level') THEN
    v_bad := array_append(v_bad, 'driver_obligations.resolution_level is missing');
  END IF;
  IF to_regprocedure('public._commission_rate_resolution(text,uuid,uuid,uuid,text)') IS NOT NULL THEN
    v_post := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
    v_settle := pg_get_functiondef('public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric)'::regprocedure);
    IF position('public._commission_rate_resolution' in v_post) = 0 THEN
      v_bad := array_append(v_bad, 'the posting function does not resolve through _commission_rate_resolution');
    END IF;
    IF position('merchant_level' in v_post) = 0 THEN
      v_bad := array_append(v_bad, 'the posting function does not return the level it used');
    END IF;
    IF position('resolution_level = v_post->>''merchant_level''' in v_settle) = 0 THEN
      v_bad := array_append(v_bad, 'the settlement does not record the level the posting call used');
    END IF;
    -- the level must not be re-resolved inside the settlement: that is the
    -- second answer this column exists to avoid
    IF position('_commission_rate_resolution' in v_settle) > 0 THEN
      v_bad := array_append(v_bad, 'the settlement re-resolves the level instead of taking it from the post');
    END IF;
  END IF;
  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '895 postcheck: %', array_to_string(v_bad, '; ');
  END IF;
END $check895$;

-- The reconciliation query. A settlement that resolved at default, platform_rule
-- or platform_rate for a merchant who does have a commission_rules row that was
-- inactive or expired AT THE MOMENT IT SETTLED: the row existed then, it just
-- never applied. That is the silent disappearance this query exists to surface.
--
-- Every judgement here is made at ob.settled_at, never at today's date (review on
-- #760). A settlement that fell back before any merchant row existed fell back
-- correctly, and a rule written last week cannot retroactively make an older
-- fallback wrong: judging at CURRENT_DATE reported exactly that, a wrong answer
-- that reads like a right one. So the lateral picks the rule that was in force
-- on the settlement's own date, and a settlement with no rule in force then is
-- not reported at all - there was nothing to configure.
CREATE OR REPLACE FUNCTION public._settlements_without_a_configured_rule()
 RETURNS TABLE(obligation_id uuid, order_id uuid, merchant_id uuid, settled_at timestamptz,
               resolution_level text, rule_state text)
 LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT ob.id, ob.order_id, ob.merchant_id, ob.settled_at, ob.resolution_level,
         CASE WHEN r.is_active IS FALSE THEN 'inactive'
              WHEN r.effective_to IS NOT NULL AND r.effective_to < ob.settled_at::date THEN 'expired'
              ELSE 'unusable' END
    FROM public.driver_obligations ob
    JOIN LATERAL (
      SELECT c.is_active, c.effective_from, c.effective_to
        FROM public.commission_rules c
       WHERE c.entity_type = 'account_type' AND c.entity_key = 'merchant'
         AND c.effective_from <= ob.settled_at::date
       ORDER BY c.effective_from DESC, c.created_at DESC
       LIMIT 1) r ON true
   WHERE ob.kind = 'goods'
     AND ob.status = 'settled'
     AND ob.resolution_level IN ('default', 'platform_rule', 'platform_rate')
     AND (r.is_active IS FALSE
          OR (r.effective_to IS NOT NULL AND r.effective_to < ob.settled_at::date));
$function$;
REVOKE ALL ON FUNCTION public._settlements_without_a_configured_rule() FROM PUBLIC, anon, authenticated;
