-- 902: the level a settlement resolved at, and the query that finds one that
--      fell back while a configured row existed.
--
-- 901 made the fallback safe to compute and impossible to see. A merchant with
-- no usable commission_rules row settles at the owner's stated 3% at level
-- default, which is the right number and leaves no trace that a rule went
-- missing. Until this column exists, a configured row that silently stops
-- applying is invisible: the money is right and the story is wrong.
--
-- Existing rows keep NULL. They were settled before anything recorded a level,
-- and inventing one for them would be a guess wearing a number's clothes. The
-- reconciliation query returns them with rule_state 'no_level_recorded' rather
-- than pretending they resolved at default, so a reader can tell a settlement
-- that recorded a fallback from one that recorded nothing.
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
-- The writer patches are guarded on the resolver existing, because 901 may not
-- be applied on every environment this migration reaches; without it there is
-- no level to record and the column stays NULL, which is the truth.

ALTER TABLE public.driver_obligations
  ADD COLUMN IF NOT EXISTS resolution_level text;

DO $poster$
DECLARE
  v_def text;
  v_n_rate int;
  v_n_rate_901 int;
  v_a_decl constant text := $q$DECLARE v_dr numeric; v_mr numeric; v_dc numeric; v_mc numeric; v_base numeric; v_mw numeric;$q$;
  v_r_decl constant text := $q$DECLARE v_dr numeric; v_mr numeric; v_dc numeric; v_mc numeric; v_base numeric; v_mw numeric;
  v_mres jsonb;   -- 902: the resolution the merchant's rate came from$q$;
  -- Two forms answer the same question, and which one is installed depends on
  -- whether 901 ran: a database that never ran 901 has the plain resolved line,
  -- and every database that reaches 902 has 901's refusing form. The first run
  -- of this migration on a real build proved the second case: the anchor matched
  -- nothing and the migration refused to apply. So both are anchored, whichever
  -- is there is patched, and neither existing is a loud failure rather than a
  -- silent half-patch.
  v_a_rate constant text := $q$  v_mr := public._resolve_commission_rate('merchant', p_merchant, public._merchant_region(p_merchant));$q$;
  v_a_rate_901 constant text := $q$  v_mr := public._require_commission_rate('merchant', p_merchant, public._merchant_region(p_merchant));$q$;
  -- The refusal travels with the level: one resolution answers both, so the
  -- column cannot describe a resolution other than the one that priced the
  -- money. The message is _require_commission_rate's, byte for byte, because a
  -- reword breaks whatever matches on it silently; the postcheck below extracts
  -- the string from that function and requires it here rather than trusting a
  -- copy-paste.
  v_r_rate constant text := $q$  -- 902: one resolution, and the level it answered at travels with the rate.
  v_mres := public._commission_rate_resolution('merchant', p_merchant, public._merchant_region(p_merchant));
  IF (v_mres->>'rate') IS NULL THEN
    RAISE EXCEPTION '749: no platform commission rate for % (seed missing): no active commission_rules row and no commission_rates row answered for it', 'merchant';
  END IF;
  v_mr := (v_mres->>'rate')::numeric;$q$;
  v_a_ret constant text := $q$    'merchant_rate', v_mr, 'merchant_commission', v_mc);$q$;
  -- The level travels with the debit, not with the call. The poster's wallet
  -- post is idempotent per (order, kind), so a replay prices nothing and takes
  -- nothing; recording a level for it would label the original charge with a
  -- resolution that never produced it (review on #760, the preserved-row case).
  v_r_ret constant text := $q$    'merchant_rate', v_mr, 'merchant_commission', v_mc,
    'merchant_level', CASE WHEN v_mw IS NOT NULL THEN v_mres->>'level' END);$q$;
BEGIN
  IF to_regprocedure('public._commission_rate_resolution(text,uuid,uuid,uuid,text)') IS NULL THEN
    RAISE NOTICE '902: no resolver on this environment; the level column stays NULL';
    RETURN;
  END IF;
  v_def := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
  IF position('merchant_level' in v_def) > 0 THEN
    RAISE NOTICE '902: the posting function already returns the level';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a_decl, ''))) / length(v_a_decl) <> 1 THEN
    RAISE EXCEPTION '902: post DECLARE anchor not found exactly once';
  END IF;
  v_n_rate := (length(v_def) - length(replace(v_def, v_a_rate, ''))) / length(v_a_rate);
  v_n_rate_901 := (length(v_def) - length(replace(v_def, v_a_rate_901, ''))) / length(v_a_rate_901);
  IF v_n_rate + v_n_rate_901 <> 1 THEN
    RAISE EXCEPTION '902: the poster rate line is neither the resolved form (% found) nor the refusing form 901 installs (% found), so there is nothing to patch', v_n_rate, v_n_rate_901;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a_ret, ''))) / length(v_a_ret) <> 1 THEN
    RAISE EXCEPTION '902: post RETURN anchor not found exactly once';
  END IF;
  EXECUTE replace(replace(replace(v_def, v_a_decl, v_r_decl),
                          CASE WHEN v_n_rate = 1 THEN v_a_rate ELSE v_a_rate_901 END,
                          v_r_rate), v_a_ret, v_r_ret);
END $poster$;

DO $writer$
DECLARE
  v_def text;
  v_a_decl constant text := $q$DECLARE ob public.driver_obligations%ROWTYPE;$q$;
  v_r_decl constant text := $q$DECLARE ob public.driver_obligations%ROWTYPE; v_post jsonb;   -- 902$q$;
  v_a_post constant text := $q$    PERFORM public._749_post_remittance_commissions(ob.driver_id, ob.merchant_id, ob.order_id, ob.amount);$q$;
  v_r_post constant text := $q$    v_post := public._749_post_remittance_commissions(ob.driver_id, ob.merchant_id, ob.order_id, ob.amount);
    -- 902: the level that answered for the merchant's rate comes back from the
    -- posting call itself, so the column describes the money that was posted.
    -- COALESCE, because the debit may already carry the level the path that
    -- created it recorded: a direct order is charged at delivery or at payment
    -- confirmation by _direct_commission_post, and the settlement then prices
    -- nothing. Overwriting there would replace the level that priced the money
    -- with one from a call that took nothing.
    UPDATE public.driver_obligations
       SET resolution_level = COALESCE(v_post->>'merchant_level', resolution_level)
     WHERE id = p_obligation_id
       AND v_post ? 'merchant_level';$q$;
BEGIN
  IF to_regprocedure('public._commission_rate_resolution(text,uuid,uuid,uuid,text)') IS NULL THEN
    RAISE NOTICE '902: no resolver on this environment; nothing records a level';
    RETURN;
  END IF;
  v_def := pg_get_functiondef('public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric)'::regprocedure);
  IF position('v_post ?' in v_def) > 0 THEN
    RAISE NOTICE '902: _749_settle_obligation already records the level';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a_decl, ''))) / length(v_a_decl) <> 1 THEN
    RAISE EXCEPTION '902: settle DECLARE anchor not found exactly once';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a_post, ''))) / length(v_a_post) <> 1 THEN
    RAISE EXCEPTION '902: settle post anchor not found exactly once';
  END IF;
  EXECUTE replace(replace(v_def, v_a_decl, v_r_decl), v_a_post, v_r_post);
END $writer$;

-- The direct-payment path is the other place a merchant commission debit is
-- created: a direct order is charged at delivery and at payment confirmation by
-- _direct_commission_post, which posts the wallet debit itself. The poster then
-- finds that debit already there, _mwallet_post returns NULL on conflict, and the
-- settlement correctly records no level for a call that took nothing - so if this
-- path does not record one, the obligation is settled with no provenance and no
-- other call can supply it.
--
-- It resolves the same inputs the poster's merchant leg resolves (the shop row
-- and its region), so the level it records is the level that priced the debit.
-- The record is conditional on the debit being created by this call: a replay
-- returns NULL from _mwallet_post and records nothing, and the obligation keeps
-- the level the original charge wrote.
DO $direct$
DECLARE
  v_def text;
  v_n_req int;
  v_n_res int;
  v_a_decl constant text := $q$  v_merchant_owner uuid; v_driver_uid uuid;$q$;
  v_r_decl constant text := $q$  v_merchant_owner uuid; v_driver_uid uuid;
  v_mres jsonb;   -- 902: the resolution the merchant rate came from$q$;
  v_a_req constant text := $q$  v_m_rate := public._require_commission_rate('merchant', o.merchant_id, public._merchant_region(o.merchant_id));$q$;
  v_a_res constant text := $q$  v_m_rate := public._resolve_commission_rate('merchant', o.merchant_id, public._merchant_region(o.merchant_id));$q$;
  v_r_rate constant text := $q$  -- 902: the level comes from the resolution that prices the debit, so this
  -- path records the provenance of the money it charges.
  v_mres := public._commission_rate_resolution('merchant', o.merchant_id, public._merchant_region(o.merchant_id));
  IF (v_mres->>'rate') IS NULL THEN
    RAISE EXCEPTION '749: no platform commission rate for % (seed missing)', 'merchant';
  END IF;
  v_m_rate := (v_mres->>'rate')::numeric;$q$;
  v_a_post constant text := $q$  PERFORM public._mwallet_post(o.merchant_id, 'commission', -v_m, p_order_id, 'order delivered', NULL);$q$;
  v_r_post constant text := $q$  -- 902: the debit and its level are written by the same call. A replay returns
  -- NULL here and records nothing, leaving the level the original charge wrote.
  IF public._mwallet_post(o.merchant_id, 'commission', -v_m, p_order_id, 'order delivered', NULL) IS NOT NULL THEN
    UPDATE public.driver_obligations
       SET resolution_level = v_mres->>'level'
     WHERE order_id = p_order_id AND kind = 'goods'
       AND resolution_level IS NULL;
  END IF;$q$;
BEGIN
  IF to_regprocedure('public._commission_rate_resolution(text,uuid,uuid,uuid,text)') IS NULL THEN
    RAISE NOTICE '902: no resolver on this environment; the direct post records no level';
    RETURN;
  END IF;
  v_def := pg_get_functiondef('public._direct_commission_post(uuid)'::regprocedure);
  IF position('resolution_level = v_mres->>''level''' in v_def) > 0 THEN
    RAISE NOTICE '902: the direct post already records the level it charged at';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a_decl, ''))) / length(v_a_decl) <> 1 THEN
    RAISE EXCEPTION '902: direct post DECLARE anchor not found exactly once';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a_post, ''))) / length(v_a_post) <> 1 THEN
    RAISE EXCEPTION '902: direct post wallet anchor not found exactly once';
  END IF;
  v_n_req := (length(v_def) - length(replace(v_def, v_a_req, ''))) / length(v_a_req);
  v_n_res := (length(v_def) - length(replace(v_def, v_a_res, ''))) / length(v_a_res);
  IF v_n_req + v_n_res <> 1 THEN
    RAISE EXCEPTION '902: the direct post rate line is neither the refusing form 901 installs (% found) nor the resolved form 749 leaves (% found)', v_n_req, v_n_res;
  END IF;
  EXECUTE replace(replace(replace(v_def, v_a_decl, v_r_decl),
                          CASE WHEN v_n_req = 1 THEN v_a_req ELSE v_a_res END,
                          v_r_rate), v_a_post, v_r_post);
END $direct$;

DO $check902$
DECLARE
  v_bad text[] := ARRAY[]::text[];
  v_post text;
  v_settle text;
  v_direct text;
  v_req text;
  v_msg_req text;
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
    -- the patch must not have removed the refusal it found: a merchant with no
    -- rate anyone set still has to stop the post. The string is read out of
    -- _require_commission_rate and required in the poster, so the two cannot
    -- drift into "the same refusal, reworded" without this failing.
    v_req := pg_get_functiondef('public._require_commission_rate(text,uuid,uuid,uuid,text)'::regprocedure);
    v_msg_req := substring(v_req from '749: no platform commission rate for[^'']*');
    IF v_msg_req IS NULL THEN
      v_bad := array_append(v_bad, 'the refusing entry point no longer carries the 749 message');
    ELSIF position(v_msg_req in v_post) = 0 THEN
      v_bad := array_append(v_bad, 'the posting function refuses a missing merchant rate with a different message than _require_commission_rate');
    END IF;
    IF position('CASE WHEN v_mw IS NOT NULL THEN v_mres->>''level'' END' in v_post) = 0 THEN
      v_bad := array_append(v_bad, 'the posting function reports a level even when it priced nothing');
    END IF;
    IF position('resolution_level = COALESCE(v_post->>''merchant_level'', resolution_level)' in v_settle) = 0 THEN
      v_bad := array_append(v_bad, 'the settlement does not record the level the posting call used, or would overwrite the level the charge recorded');
    END IF;
    -- the direct-payment path creates the merchant debit for a direct order, so
    -- it is the path that knows the level: if it does not record one, the
    -- obligation is settled with no provenance and no other call can supply it.
    v_direct := pg_get_functiondef('public._direct_commission_post(uuid)'::regprocedure);
    IF position('_commission_rate_resolution' in v_direct) = 0 THEN
      v_bad := array_append(v_bad, 'the direct-payment post resolves no level');
    END IF;
    IF position('resolution_level = v_mres->>''level''' in v_direct) = 0 THEN
      v_bad := array_append(v_bad, 'the direct-payment post does not record the level it charged at');
    END IF;
    -- the level must not be re-resolved inside the settlement: that is the
    -- second answer this column exists to avoid
    IF position('_commission_rate_resolution' in v_settle) > 0 THEN
      v_bad := array_append(v_bad, 'the settlement re-resolves the level instead of taking it from the post');
    END IF;
  END IF;
  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '902 postcheck: %', array_to_string(v_bad, '; ');
  END IF;
END $check902$;

-- The reconciliation query. It answers two different questions with the same
-- rows, and rule_state says which one a row is answering.
--
--   'inactive' / 'expired' / 'unusable' - a settlement that resolved at default,
--   platform_rule or platform_rate for a merchant who does have a commission_rules
--   row that was inactive or expired AT THE MOMENT IT SETTLED: the row existed
--   then, it just never applied. That is the silent disappearance this query
--   exists to surface.
--
--   'no_level_recorded' - a settled goods obligation with a NULL level, which
--   means nothing recorded how its commission was priced. Two kinds of row land
--   here, and they are not distinguishable from the row itself: every settlement
--   that predates this column, and a settlement charged by the delivery trigger
--   for an order whose driver_obligations row did not exist yet, where the
--   charging path had no row to write the level onto. Counted separately rather
--   than reported as a fallback, because the level is unknown, not default.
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
         CASE WHEN ob.resolution_level IS NULL THEN 'no_level_recorded'
              WHEN r.is_active IS FALSE THEN 'inactive'
              WHEN r.effective_to IS NOT NULL AND r.effective_to < ob.settled_at::date THEN 'expired'
              ELSE 'unusable' END
    FROM public.driver_obligations ob
    LEFT JOIN LATERAL (
      SELECT c.is_active, c.effective_from, c.effective_to
        FROM public.commission_rules c
       WHERE c.entity_type = 'account_type' AND c.entity_key = 'merchant'
         AND c.effective_from <= ob.settled_at::date
         AND c.created_at <= ob.settled_at
       ORDER BY c.effective_from DESC, c.created_at DESC
       LIMIT 1) r ON true
   WHERE ob.kind = 'goods'
     AND ob.status = 'settled'
     AND (ob.resolution_level IS NULL
          OR (ob.resolution_level IN ('platform_rule', 'platform_rate')
              AND (r.is_active IS FALSE
                   OR (r.effective_to IS NOT NULL AND r.effective_to < ob.settled_at::date))));
$function$;
REVOKE ALL ON FUNCTION public._settlements_without_a_configured_rule() FROM PUBLIC, anon, authenticated;
