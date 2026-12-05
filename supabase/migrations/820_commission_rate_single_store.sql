-- 820: one commission-rate store, and a guarantee that it cannot go missing. Needs 749, which
-- creates public.commission_rates and _resolve_commission_rate. Supersedes the plan for a separate
-- consolidation migration: the read moves and the guard installs in this one commit, so there is no
-- state where the money path reads a store with no guarantee on it.
--
-- Standing check this migration exists for: a function that takes a users.id where an entity id
-- belongs does not fail, it silently resolves to the platform rate and the captain is quietly paid
-- the default. get_commission_rate took users.id and read commission_rules; it now translates to
-- drivers.id / merchants.id and resolves through commission_rates. The test proves an individual
-- override for a captain is honoured end to end through get_commission_rate, not only through the
-- resolver, because the platform default is exactly what makes a broken translation invisible.
--
-- What this changes
--  1. get_commission_rate resolves from commission_rates (individual -> governorate -> platform).
--     The one exception is the provider category branch, which stays on commission_rules: a category
--     is not an entity, commission_rates cannot express it, and those rows price real provider
--     bookings (update_service_booking_status, baseline 18442). set_commission_rate keeps writing
--     that one shape there too, so the screen's plumbing row still works. Everything else that reads
--     commission_rules reads it as configuration display or as a precondition (375, 488, 501, 604).
--  2. A deferred constraint trigger on commission_rates: the resolver's fallback is the platform
--     row, so the platform row is what is guarded. A write that would leave an entity type with
--     rows and no platform row is refused, and the table cannot be emptied once it has rows.
--  3. An hourly sweep, because a trigger sees rows change and not the passage of time or a restore
--     that lands without the seed. One owner notification per key per hour.

-- 1. the read
CREATE OR REPLACE FUNCTION public.get_commission_rate(p_account_type text, p_service_category text DEFAULT NULL::text, p_user_id uuid DEFAULT NULL::uuid)
 RETURNS numeric
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_entity_type text := CASE p_account_type WHEN 'provider' THEN 'service' ELSE p_account_type END;
  v_entity_id uuid;
  v_gov uuid;
  v_rate numeric;
BEGIN
  -- 590's precedence, kept: an individual override beats the category. The override now lives in
  -- commission_rates, so it is resolved first, then the category, then the resolver's own tiers.
  IF p_user_id IS NOT NULL AND v_entity_type IN ('driver', 'merchant', 'shop', 'service') THEN
    -- region is resolved here too: the block below is skipped once the entity is known, and a
    -- governorate override must not be lost just because the caller also passed a user.
    IF v_entity_type = 'driver' THEN
      SELECT d.id, public._driver_region(d.id) INTO v_entity_id, v_gov
        FROM public.drivers d WHERE d.user_id = p_user_id ORDER BY d.created_at LIMIT 1;
    ELSIF v_entity_type = 'merchant' THEN
      SELECT m.id, public._merchant_region(m.id) INTO v_entity_id, v_gov
        FROM public.merchants m WHERE m.owner_user_id = p_user_id ORDER BY m.created_at LIMIT 1;
    ELSIF v_entity_type = 'service' THEN
      SELECT sp.id INTO v_entity_id FROM public.service_providers sp WHERE sp.user_id = p_user_id ORDER BY sp.created_at LIMIT 1;
    END IF;
    IF v_entity_id IS NOT NULL THEN
      SELECT r.rate_pct INTO v_rate
        FROM public.commission_rates r
       WHERE r.scope = 'individual' AND r.entity_type = v_entity_type AND r.entity_id = v_entity_id
         AND r.effective_from <= CURRENT_DATE
       ORDER BY r.effective_from DESC LIMIT 1;
      IF v_rate IS NOT NULL THEN
        RETURN v_rate;
      END IF;
    END IF;
  END IF;

  -- provider category rates are the one thing commission_rates cannot express (it keys on an
  -- entity, not a category), so this branch still reads commission_rules. It is the only reader
  -- left, and it prices provider service bookings (update_service_booking_status, baseline 18442).
  IF p_service_category IS NOT NULL AND COALESCE(p_account_type, '') <> 'merchant' THEN
    SELECT c.rate INTO v_rate
      FROM public.commission_rules c
     WHERE c.entity_type = 'service_category'
       AND c.entity_key = p_service_category
       AND c.is_active
       AND c.effective_from <= CURRENT_DATE
       AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE)
     ORDER BY c.effective_from DESC, c.created_at DESC
     LIMIT 1;
    IF v_rate IS NOT NULL THEN
      RETURN v_rate;
    END IF;
  END IF;

  -- commission_rates carries driver, merchant, shop and service. Anything else (customer, admin,
  -- owner) never had a rate here and still returns NULL, so display callers are unchanged.
  IF v_entity_type IS NULL OR v_entity_type NOT IN ('driver', 'merchant', 'shop', 'service') THEN
    RETURN NULL;
  END IF;

  -- No platform row for this entity type: keep the historical NULL contract rather than raising,
  -- because service and shop rates are not seeded and their callers COALESCE to 0 by design.
  IF NOT EXISTS (
    SELECT 1 FROM public.commission_rates r
     WHERE r.scope = 'platform' AND r.entity_type = v_entity_type AND r.entity_id IS NULL
  ) THEN
    RETURN NULL;
  END IF;

  -- The translation: the caller holds a users.id, commission_rates keys on drivers.id and
  -- merchants.id. Getting this wrong resolves to the platform rate instead of failing.
  IF p_user_id IS NOT NULL AND v_entity_id IS NULL THEN
    IF v_entity_type = 'driver' THEN
      SELECT d.id, public._driver_region(d.id) INTO v_entity_id, v_gov
        FROM public.drivers d WHERE d.user_id = p_user_id ORDER BY d.created_at LIMIT 1;
    ELSIF v_entity_type = 'merchant' THEN
      SELECT m.id, public._merchant_region(m.id) INTO v_entity_id, v_gov
        FROM public.merchants m WHERE m.owner_user_id = p_user_id ORDER BY m.created_at LIMIT 1;
    ELSIF v_entity_type = 'service' THEN
      SELECT sp.id INTO v_entity_id
        FROM public.service_providers sp WHERE sp.user_id = p_user_id ORDER BY sp.created_at LIMIT 1;
    END IF;
  END IF;

  RETURN public._resolve_commission_rate(v_entity_type, v_entity_id, v_gov);
END;
$function$;

-- 2. the write guard
CREATE OR REPLACE FUNCTION public._commission_rate_guarantee_check()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_type text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.commission_rates) THEN
    RAISE EXCEPTION 'COMMISSION_RATE_MISSING: commission_rates is empty; the resolver has no platform fallback for any entity type'
      USING ERRCODE = 'check_violation',
            HINT = 'a platform row per entity type must exist before the table can be emptied';
  END IF;

  -- the resolver falls back to the platform row, so the platform row in force today is the thing
  -- that must exist: a scheduled row that has not started yet is not a fallback.
  FOR v_type IN SELECT DISTINCT r.entity_type FROM public.commission_rates r LOOP
    IF NOT EXISTS (
      SELECT 1 FROM public.commission_rates r
       WHERE r.scope = 'platform' AND r.entity_type = v_type AND r.entity_id IS NULL
         AND r.effective_from <= CURRENT_DATE
    ) THEN
      RAISE EXCEPTION 'COMMISSION_RATE_MISSING: no platform commission rate for %', v_type
        USING ERRCODE = 'check_violation',
              HINT = 'insert the platform row in the same transaction before removing it';
    END IF;
  END LOOP;

  -- the two the platform settles on, once the table carries anything at all
  FOREACH v_type IN ARRAY ARRAY['driver', 'merchant'] LOOP
    IF NOT EXISTS (
      SELECT 1 FROM public.commission_rates r
       WHERE r.scope = 'platform' AND r.entity_type = v_type AND r.entity_id IS NULL
         AND r.effective_from <= CURRENT_DATE
    ) THEN
      RAISE EXCEPTION 'COMMISSION_RATE_MISSING: the platform has no % commission rate', v_type
        USING ERRCODE = 'check_violation';
    END IF;
  END LOOP;

  RETURN NULL;
END;
$function$;
REVOKE ALL ON FUNCTION public._commission_rate_guarantee_check() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS commission_rates_guarantee ON public.commission_rates;
CREATE CONSTRAINT TRIGGER commission_rates_guarantee
  AFTER INSERT OR UPDATE OR DELETE ON public.commission_rates
  DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW
  EXECUTE FUNCTION public._commission_rate_guarantee_check();

-- 3. the clock guard
CREATE OR REPLACE FUNCTION public._commission_rate_guarantee_sweep()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_key text;
  v_missing text[] := ARRAY[]::text[];
  v_owner uuid;
  v_notified int := 0;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.commission_rates) THEN
    v_missing := ARRAY['*empty*'];
  ELSE
    FOREACH v_key IN ARRAY ARRAY['driver', 'merchant', 'shop', 'service'] LOOP
      IF EXISTS (SELECT 1 FROM public.commission_rates r WHERE r.entity_type = v_key)
         AND NOT EXISTS (
           SELECT 1 FROM public.commission_rates r
            WHERE r.scope = 'platform' AND r.entity_type = v_key AND r.entity_id IS NULL
              AND r.effective_from <= CURRENT_DATE
         ) THEN
        v_missing := v_missing || v_key;
      END IF;
    END LOOP;
  END IF;

  IF array_length(v_missing, 1) IS NULL THEN
    RETURN jsonb_build_object('ok', true, 'missing', '[]'::jsonb, 'notified', 0);
  END IF;

  FOR v_owner IN SELECT u.id FROM public.users u WHERE u.role = 'owner' LOOP
    FOREACH v_key IN ARRAY v_missing LOOP
      IF NOT EXISTS (
        SELECT 1 FROM public.notifications n
         WHERE n.user_id = v_owner
           AND n.type = 'commission_rate_missing'
           AND n.data->>'entity_key' = v_key
           AND n.created_at > now() - interval '1 hour'
      ) THEN
        INSERT INTO public.notifications (user_id, title, body, type, data, is_read)
        VALUES (
          v_owner,
          'Commission rate missing: ' || v_key,
          CASE WHEN v_key = '*empty*'
               THEN 'No commission rate exists at all, so every commission resolves to nothing. Set the platform rates before any order settles.'
               ELSE 'No platform commission rate for ' || v_key || ' is in force today, so the resolver has no fallback and settlement stops for it. A scheduled row does not cover it until it starts.'
          END,
          'commission_rate_missing',
          jsonb_build_object('entity_key', v_key, 'route', '/admin/commission-rates'),
          false
        );
        v_notified := v_notified + 1;
      END IF;
    END LOOP;
  END LOOP;

  RETURN jsonb_build_object('ok', true, 'missing', to_jsonb(v_missing), 'notified', v_notified);
END;
$function$;
REVOKE ALL ON FUNCTION public._commission_rate_guarantee_sweep() FROM PUBLIC, anon, authenticated;

DO $cron$
BEGIN
  PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'commission-rate-guarantee';
  PERFORM cron.schedule('commission-rate-guarantee', '17 * * * *', $cmd$SELECT public._commission_rate_guarantee_sweep()$cmd$);
END;
$cron$;

-- 1b. the write path moves with the read. A migration that moves the read and leaves the admin
--     edit writing the old store creates a screen that says it saved and changes nothing.
--     The signature keeps its argument list; the return becomes the commission_rates row id, which
--     is a bigint identity rather than the uuid commission_rules used. A caller that only confirms
--     success is unaffected; a caller that stores the id needs the new type.
DROP FUNCTION IF EXISTS public.set_commission_rate(text, text, numeric, date, text);
CREATE FUNCTION public.set_commission_rate(p_entity_type text, p_entity_key text, p_rate numeric, p_effective_from date DEFAULT CURRENT_DATE, p_description text DEFAULT NULL::text)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_scope text;
  v_entity_type text;
  v_entity_id uuid;
  v_region uuid;
  v_user uuid;
  v_new_id bigint;
  v_old numeric;
BEGIN
  IF NOT public.has_permission('PLATFORM_REVENUE', NULL) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_rate IS NULL OR p_rate < 0 OR p_rate > 50 THEN
    RAISE EXCEPTION 'Rate must be between 0 and 50';
  END IF;
  -- commission_rates carries one live rate per scope and entity until effective_from lands on it;
  -- a scheduled edit for a commission_rates row is refused rather than silently applied today.
  IF p_entity_type <> 'service_category' AND p_effective_from IS NOT NULL AND p_effective_from <> CURRENT_DATE THEN
    RAISE EXCEPTION 'Scheduled rate changes are not supported for this entity yet: commission_rates carries one live rate per scope';
  END IF;

  IF p_entity_type = 'account_type' THEN
    IF p_entity_key IN ('driver', 'merchant') THEN
      v_scope := 'platform';
      v_entity_type := p_entity_key;
      v_entity_id := NULL;
    ELSIF p_entity_key = 'provider' THEN
      v_scope := 'platform';
      v_entity_type := 'service';
      v_entity_id := NULL;
    ELSE
      -- customer and admin never had a rate anything read; writing one would recreate the trap
      RAISE EXCEPTION 'No commission rate is stored for account type %', p_entity_key;
    END IF;
  ELSIF p_entity_type = 'account' THEN
    v_user := p_entity_key::uuid;
    SELECT d.id, 'driver' INTO v_entity_id, v_entity_type
      FROM public.drivers d WHERE d.user_id = v_user ORDER BY d.created_at LIMIT 1;
    IF v_entity_id IS NULL THEN
      SELECT m.id, 'merchant' INTO v_entity_id, v_entity_type
        FROM public.merchants m WHERE m.owner_user_id = v_user ORDER BY m.created_at LIMIT 1;
    END IF;
    IF v_entity_id IS NULL THEN
      RAISE EXCEPTION 'No driver or merchant entity exists for account %', p_entity_key;
    END IF;
    v_scope := 'individual';
    v_region := CASE WHEN v_entity_type = 'merchant'
                     THEN public._merchant_region(v_entity_id)
                     ELSE public._driver_region(v_entity_id) END;
    IF NOT public._admin_write_scope(v_region) THEN
      RAISE EXCEPTION 'Outside authorized region';
    END IF;
  ELSIF p_entity_type = 'service_category' THEN
    -- provider category rates stay in commission_rules: commission_rates has no category dimension
    -- and these rows price provider service bookings. Same behaviour as 590, and the return is NULL
    -- because the row id is a commission_rules uuid and this function now returns commission_rates
    -- ids (bigint). The admin screen discards the return.
    IF p_entity_key IS NULL OR btrim(p_entity_key) = '' THEN
      RAISE EXCEPTION 'Entity key is required';
    END IF;
    UPDATE public.commission_rules
       SET is_active = false, updated_at = now()
     WHERE entity_type = 'service_category' AND entity_key = p_entity_key
       AND is_active AND effective_from > CURRENT_DATE;
    UPDATE public.commission_rules
       SET effective_to = COALESCE(p_effective_from, CURRENT_DATE) - 1, updated_at = now()
     WHERE entity_type = 'service_category' AND entity_key = p_entity_key
       AND is_active AND effective_from <= CURRENT_DATE
       AND (effective_to IS NULL OR effective_to >= CURRENT_DATE);
    INSERT INTO public.commission_rules
      (entity_type, entity_key, rate, currency, effective_from, effective_to,
       is_active, description, created_by, approved_by)
    VALUES ('service_category', p_entity_key, p_rate, 'EGP',
            COALESCE(p_effective_from, CURRENT_DATE), NULL, true, p_description, auth.uid(), auth.uid());
    PERFORM public.write_audit(
      'COMMISSION_RATE_CHANGED', 'commission_rules', p_entity_key,
      jsonb_build_object('entity_type', 'service_category', 'entity_key', p_entity_key, 'rate', p_rate));
    RETURN NULL;
  ELSE
    RAISE EXCEPTION 'Invalid entity type: %', p_entity_type;
  END IF;

  SELECT r.rate_pct INTO v_old
    FROM public.commission_rates r
   WHERE r.scope = v_scope
     AND r.entity_type = v_entity_type
     AND COALESCE(r.entity_id, '00000000-0000-0000-0000-000000000000'::uuid)
       = COALESCE(v_entity_id, '00000000-0000-0000-0000-000000000000'::uuid);

  INSERT INTO public.commission_rates (scope, entity_type, entity_id, rate_pct, set_by, reason)
  VALUES (v_scope, v_entity_type, v_entity_id, round(p_rate, 2), auth.uid(), p_description)
  ON CONFLICT (scope, entity_type, (COALESCE(entity_id, '00000000-0000-0000-0000-000000000000'::uuid)))
  DO UPDATE SET rate_pct = EXCLUDED.rate_pct, set_by = EXCLUDED.set_by,
                set_at = now(), reason = EXCLUDED.reason
  RETURNING id INTO v_new_id;

  PERFORM public.write_audit(
    'COMMISSION_RATE_CHANGED', 'commission_rates', v_new_id::text,
    jsonb_build_object('scope', v_scope, 'entity_type', v_entity_type, 'entity_id', v_entity_id,
                       'old_rate', v_old, 'rate', p_rate, 'description', p_description));
  RETURN v_new_id;
END;
$function$;
REVOKE ALL ON FUNCTION public.set_commission_rate(text, text, numeric, date, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_commission_rate(text, text, numeric, date, text) TO authenticated, service_role;

-- =====================================================================================
-- 4. effective dating, so the screen's "Scheduled: N% from date" keeps working.
--    One row per (scope, entity_type, entity, effective_from): a scheduled change coexists with
--    the rate in force, and the resolver picks the newest row that has started.
-- =====================================================================================
ALTER TABLE public.commission_rates
  ADD COLUMN IF NOT EXISTS effective_from date NOT NULL DEFAULT CURRENT_DATE;

DROP INDEX IF EXISTS public.commission_rates_scope_entity_uidx;
CREATE UNIQUE INDEX IF NOT EXISTS commission_rates_scope_entity_from_uidx
  ON public.commission_rates (scope, entity_type,
                              (COALESCE(entity_id, '00000000-0000-0000-0000-000000000000'::uuid)),
                              effective_from);

-- 5. the resolver picks the row in force today, most specific scope first
CREATE OR REPLACE FUNCTION public._resolve_commission_rate(p_entity_type text, p_entity_id uuid, p_governorate_id uuid)
 RETURNS numeric LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_rate numeric;
BEGIN
  IF p_entity_id IS NOT NULL THEN
    SELECT rate_pct INTO v_rate FROM public.commission_rates
     WHERE scope = 'individual' AND entity_type = p_entity_type AND entity_id = p_entity_id
       AND effective_from <= CURRENT_DATE
     ORDER BY effective_from DESC LIMIT 1;
    IF v_rate IS NOT NULL THEN RETURN v_rate; END IF;
  END IF;
  IF p_governorate_id IS NOT NULL THEN
    SELECT rate_pct INTO v_rate FROM public.commission_rates
     WHERE scope = 'governorate' AND entity_type = p_entity_type
       AND entity_id = public._region_governorate_id(p_governorate_id)
       AND effective_from <= CURRENT_DATE
     ORDER BY effective_from DESC LIMIT 1;
    IF v_rate IS NOT NULL THEN RETURN v_rate; END IF;
  END IF;
  SELECT rate_pct INTO v_rate FROM public.commission_rates
   WHERE scope = 'platform' AND entity_type = p_entity_type AND entity_id IS NULL
     AND effective_from <= CURRENT_DATE
   ORDER BY effective_from DESC LIMIT 1;
  IF v_rate IS NULL THEN
    RAISE EXCEPTION '749: no platform commission rate for % (seed missing)', p_entity_type;
  END IF;
  RETURN v_rate;
END;
$function$;
REVOKE ALL ON FUNCTION public._resolve_commission_rate(text, uuid, uuid) FROM PUBLIC, anon, authenticated;

-- 6. 749's owner setter conflicts on the old unique key; with effective dating it must name the
--    date too, or a scheduled platform change would overwrite the rate in force.
CREATE OR REPLACE FUNCTION public.owner_set_commission_rate(p_scope text, p_entity_type text, p_entity_id uuid, p_rate_pct numeric, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_scope NOT IN ('platform', 'governorate', 'individual')
     OR p_entity_type NOT IN ('driver', 'merchant', 'shop', 'service')
     OR p_rate_pct IS NULL OR p_rate_pct NOT BETWEEN 0 AND 50 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID');
  END IF;
  IF p_scope = 'platform' AND p_entity_id IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PLATFORM_ENTITY_MUST_BE_NULL');
  END IF;
  IF p_scope IN ('governorate', 'individual') AND p_entity_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ENTITY_REQUIRED');
  END IF;
  IF p_scope = 'governorate' AND NOT EXISTS (SELECT 1 FROM public.regions WHERE id = p_entity_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_REGION');
  END IF;
  IF p_scope = 'individual' AND p_entity_type = 'driver' AND NOT EXISTS (SELECT 1 FROM public.drivers WHERE id = p_entity_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF p_scope = 'individual' AND p_entity_type = 'merchant' AND NOT EXISTS (SELECT 1 FROM public.merchants WHERE id = p_entity_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  INSERT INTO public.commission_rates (scope, entity_type, entity_id, rate_pct, set_by, reason, effective_from)
  VALUES (p_scope, p_entity_type, p_entity_id, round(p_rate_pct, 2), auth.uid(), public._749_clean_text(p_reason), CURRENT_DATE)
  ON CONFLICT (scope, entity_type, (COALESCE(entity_id, '00000000-0000-0000-0000-000000000000'::uuid)), effective_from)
  DO UPDATE SET rate_pct = EXCLUDED.rate_pct, set_by = auth.uid(), set_at = now(), reason = EXCLUDED.reason;
  PERFORM public.write_audit('COMMISSION_RATE_SET', 'commission_rates', COALESCE(p_entity_id::text, p_entity_type),
    jsonb_build_object('scope', p_scope, 'entity_type', p_entity_type, 'rate_pct', p_rate_pct));
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- 7. the admin screen reads through this, so it moves with the write. Same field set, same
--    vocabulary the write accepts: a platform driver row comes out as account_type/driver, an
--    individual override as account/<the member's users.id>. Governorate rows stay out: the screen
--    has no scope control, so a row it cannot correctly edit is worse than one it does not show.
--    Provider category rows still live in commission_rules and are included, so the screen's
--    plumbing row keeps appearing and keeps saving through the branch set_commission_rate keeps.
CREATE OR REPLACE FUNCTION public.list_commission_rules(p_entity_type text DEFAULT NULL::text, p_only_active boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_rules jsonb;
BEGIN
  IF NOT public.has_permission('PLATFORM_REVENUE', NULL) THEN
    RETURN NULL;
  END IF;
  SELECT COALESCE(jsonb_agg(x ORDER BY x->>'effective_from' DESC, x->>'created_at' DESC), '[]'::jsonb)
    INTO v_rules
    FROM (
      SELECT jsonb_build_object(
               'id', r.id::text,
               'entity_type', CASE WHEN r.scope = 'individual' THEN 'account' ELSE 'account_type' END,
               'entity_key', CASE
                  WHEN r.scope = 'individual' AND r.entity_type = 'driver'
                    THEN (SELECT d.user_id::text FROM public.drivers d WHERE d.id = r.entity_id)
                  WHEN r.scope = 'individual' AND r.entity_type = 'merchant'
                    THEN (SELECT m.owner_user_id::text FROM public.merchants m WHERE m.id = r.entity_id)
                  WHEN r.entity_type = 'service' THEN 'provider'
                  ELSE r.entity_type END,
               'rate', r.rate_pct,
               'currency', 'EGP',
               'effective_from', r.effective_from,
               'effective_to', NULL,
               'is_active', r.effective_from <= CURRENT_DATE,
               'description', r.reason,
               'created_at', r.set_at,
               'updated_at', r.set_at) AS x
        FROM public.commission_rates r
       WHERE r.scope <> 'governorate'
         AND (p_entity_type IS NULL
              OR (p_entity_type = 'account_type' AND r.scope = 'platform')
              OR (p_entity_type = 'account' AND r.scope = 'individual'))
         AND (NOT p_only_active OR r.effective_from <= CURRENT_DATE)
      UNION ALL
      SELECT jsonb_build_object(
               'id', c.id::text,
               'entity_type', c.entity_type,
               'entity_key', c.entity_key,
               'rate', c.rate,
               'currency', c.currency,
               'effective_from', c.effective_from,
               'effective_to', c.effective_to,
               'is_active', c.is_active,
               'description', c.description,
               'created_at', c.created_at,
               'updated_at', c.updated_at)
        FROM public.commission_rules c
       WHERE c.entity_type = 'service_category'
         AND (p_entity_type IS NULL OR p_entity_type = 'service_category')
         AND (NOT p_only_active OR c.is_active)
    ) s;
  RETURN jsonb_build_object('rules', v_rules);
END;
$function$;

-- 8. set_commission_rate: scheduled changes land on commission_rates now that it is dated
DROP FUNCTION IF EXISTS public.set_commission_rate(text, text, numeric, date, text);
CREATE FUNCTION public.set_commission_rate(p_entity_type text, p_entity_key text, p_rate numeric, p_effective_from date DEFAULT CURRENT_DATE, p_description text DEFAULT NULL::text)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_scope text;
  v_entity_type text;
  v_entity_id uuid;
  v_region uuid;
  v_user uuid;
  v_new_id bigint;
  v_old numeric;
  v_from date := COALESCE(p_effective_from, CURRENT_DATE);
BEGIN
  IF NOT public.has_permission('PLATFORM_REVENUE', NULL) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_rate IS NULL OR p_rate < 0 OR p_rate > 50 THEN
    RAISE EXCEPTION 'Rate must be between 0 and 50';
  END IF;
  IF v_from < CURRENT_DATE THEN
    RAISE EXCEPTION 'Effective date cannot be in the past';
  END IF;

  IF p_entity_type = 'account_type' THEN
    IF p_entity_key IN ('driver', 'merchant') THEN
      v_scope := 'platform'; v_entity_type := p_entity_key; v_entity_id := NULL;
    ELSIF p_entity_key = 'provider' THEN
      v_scope := 'platform'; v_entity_type := 'service'; v_entity_id := NULL;
    ELSE
      RAISE EXCEPTION 'No commission rate is stored for account type %', p_entity_key;
    END IF;
  ELSIF p_entity_type = 'account' THEN
    v_user := p_entity_key::uuid;
    SELECT d.id, 'driver' INTO v_entity_id, v_entity_type
      FROM public.drivers d WHERE d.user_id = v_user ORDER BY d.created_at LIMIT 1;
    IF v_entity_id IS NULL THEN
      SELECT m.id, 'merchant' INTO v_entity_id, v_entity_type
        FROM public.merchants m WHERE m.owner_user_id = v_user ORDER BY m.created_at LIMIT 1;
    END IF;
    IF v_entity_id IS NULL THEN
      RAISE EXCEPTION 'No driver or merchant entity exists for account %', p_entity_key;
    END IF;
    v_scope := 'individual';
    v_region := CASE WHEN v_entity_type = 'merchant'
                     THEN public._merchant_region(v_entity_id)
                     ELSE public._driver_region(v_entity_id) END;
    IF NOT public._admin_write_scope(v_region) THEN
      RAISE EXCEPTION 'Outside authorized region';
    END IF;
  ELSIF p_entity_type = 'service_category' THEN
    IF p_entity_key IS NULL OR btrim(p_entity_key) = '' THEN
      RAISE EXCEPTION 'Entity key is required';
    END IF;
    UPDATE public.commission_rules
       SET is_active = false, updated_at = now()
     WHERE entity_type = 'service_category' AND entity_key = p_entity_key
       AND is_active AND effective_from > CURRENT_DATE;
    UPDATE public.commission_rules
       SET effective_to = v_from - 1, updated_at = now()
     WHERE entity_type = 'service_category' AND entity_key = p_entity_key
       AND is_active AND effective_from <= CURRENT_DATE
       AND (effective_to IS NULL OR effective_to >= CURRENT_DATE);
    INSERT INTO public.commission_rules
      (entity_type, entity_key, rate, currency, effective_from, effective_to,
       is_active, description, created_by, approved_by)
    VALUES ('service_category', p_entity_key, p_rate, 'EGP', v_from, NULL, true, p_description, auth.uid(), auth.uid());
    PERFORM public.write_audit('COMMISSION_RATE_CHANGED', 'commission_rules', p_entity_key,
      jsonb_build_object('entity_type', 'service_category', 'entity_key', p_entity_key, 'rate', p_rate));
    RETURN NULL;  -- the row id is a commission_rules uuid; this function returns commission_rates ids
  ELSE
    RAISE EXCEPTION 'Invalid entity type: %', p_entity_type;
  END IF;

  SELECT r.rate_pct INTO v_old
    FROM public.commission_rates r
   WHERE r.scope = v_scope AND r.entity_type = v_entity_type
     AND COALESCE(r.entity_id, '00000000-0000-0000-0000-000000000000'::uuid)
       = COALESCE(v_entity_id, '00000000-0000-0000-0000-000000000000'::uuid)
     AND r.effective_from <= CURRENT_DATE
   ORDER BY r.effective_from DESC LIMIT 1;

  INSERT INTO public.commission_rates (scope, entity_type, entity_id, rate_pct, set_by, reason, effective_from)
  VALUES (v_scope, v_entity_type, v_entity_id, round(p_rate, 2), auth.uid(), p_description, v_from)
  ON CONFLICT (scope, entity_type, (COALESCE(entity_id, '00000000-0000-0000-0000-000000000000'::uuid)), effective_from)
  DO UPDATE SET rate_pct = EXCLUDED.rate_pct, set_by = EXCLUDED.set_by,
                set_at = now(), reason = EXCLUDED.reason
  RETURNING id INTO v_new_id;

  PERFORM public.write_audit('COMMISSION_RATE_CHANGED', 'commission_rates', v_new_id::text,
    jsonb_build_object('scope', v_scope, 'entity_type', v_entity_type, 'entity_id', v_entity_id,
                       'old_rate', v_old, 'rate', p_rate, 'effective_from', v_from, 'description', p_description));
  RETURN v_new_id;
END;
$function$;
REVOKE ALL ON FUNCTION public.set_commission_rate(text, text, numeric, date, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_commission_rate(text, text, numeric, date, text) TO authenticated, service_role;

-- 9. governorate overrides are hidden from the admin rates screen because it has no scope control
--    to edit them with. The apply log carries the count so the owner hears a number, not a promise.
DO $gov$
DECLARE
  v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM public.commission_rates WHERE scope = 'governorate';
  RAISE NOTICE '820: % governorate commission override(s) exist and are not shown on the admin rates screen', v_n;
END $gov$;

-- 10. port what the old store still holds, so nothing silently reverts or disappears.
--     Per-account overrides are keyed by users.id there and by drivers.id / merchants.id here, so
--     each one is translated; one that cannot be translated is named and left alone, never dropped.
--     A row that already exists in commission_rates wins: it was set after 749 and is newer.
DO $port$
DECLARE
  r record;
  v_entity uuid;
  v_type text;
  v_n int := 0;
BEGIN
  FOR r IN
    SELECT c.entity_key AS user_key, c.rate, c.effective_from
      FROM public.commission_rules c
     WHERE c.entity_type = 'account' AND c.is_active
       AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE)
  LOOP
    v_entity := NULL;
    v_type := NULL;
    BEGIN
      SELECT d.id, 'driver' INTO v_entity, v_type
        FROM public.drivers d WHERE d.user_id = r.user_key::uuid ORDER BY d.created_at LIMIT 1;
      IF v_entity IS NULL THEN
        SELECT m.id, 'merchant' INTO v_entity, v_type
          FROM public.merchants m WHERE m.owner_user_id = r.user_key::uuid ORDER BY m.created_at LIMIT 1;
      END IF;
    EXCEPTION WHEN invalid_text_representation THEN
      v_entity := NULL;
    END;
    IF v_entity IS NULL THEN
      RAISE EXCEPTION '820: account override for user % (rate %, effective %) has no driver or merchant entity, so it cannot be ported and would silently stop applying. Fix or remove that row in commission_rules, then re-run.', r.user_key, r.rate, r.effective_from;
    END IF;
    IF EXISTS (SELECT 1 FROM public.commission_rates x
                WHERE x.scope = 'individual' AND x.entity_type = v_type AND x.entity_id = v_entity) THEN
      CONTINUE;
    END IF;
    INSERT INTO public.commission_rates (scope, entity_type, entity_id, rate_pct, set_by, reason, effective_from)
    VALUES ('individual', v_type, v_entity, r.rate, '00000000-0000-0000-0000-000000000000'::uuid,
            '[820] ported from commission_rules', GREATEST(r.effective_from, CURRENT_DATE))
    ON CONFLICT (scope, entity_type, (COALESCE(entity_id, '00000000-0000-0000-0000-000000000000'::uuid)), effective_from)
    DO NOTHING;
    v_n := v_n + 1;
  END LOOP;
  RAISE NOTICE '820: ported % per-account override(s) into commission_rates', v_n;
END $port$;

-- 11. no rate changes silently on the day this applies. 590 set this precedent; the two stores must
--     agree before the read moves, or the consolidation is a rate change disguised as a refactor.
DO $parity$
DECLARE
  v_key text;
  v_old numeric;
  v_new numeric;
BEGIN
  FOREACH v_key IN ARRAY ARRAY['merchant', 'driver'] LOOP
    SELECT c.rate INTO v_old
      FROM public.commission_rules c
     WHERE c.entity_type = 'account_type' AND c.entity_key = v_key AND c.is_active
       AND c.effective_from <= CURRENT_DATE AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE)
     ORDER BY c.effective_from DESC, c.created_at DESC LIMIT 1;
    SELECT r.rate_pct INTO v_new
      FROM public.commission_rates r
     WHERE r.scope = 'platform' AND r.entity_type = v_key AND r.entity_id IS NULL
       AND r.effective_from <= CURRENT_DATE
     ORDER BY r.effective_from DESC LIMIT 1;
    IF v_old IS NOT NULL AND v_new IS NOT NULL AND v_old <> v_new THEN
      RAISE EXCEPTION '820: the % rate differs between the stores: commission_rules %, commission_rates %. Decide which is right before consolidating.', v_key, v_old, v_new;
    END IF;
    RAISE NOTICE '820: % rate is % in both stores', v_key, COALESCE(v_new::text, 'absent');
  END LOOP;
END $parity$;
