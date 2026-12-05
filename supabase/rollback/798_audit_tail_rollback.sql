-- Rollback for migration 798: restore the topup_requests INSERT policy,
-- both function bodies (pinned above) and the two EXECUTE grants.
-- Re-runnable: DROP IF EXISTS / CREATE OR REPLACE / GRANT.

DROP POLICY IF EXISTS topup_owner_insert ON public.topup_requests;
CREATE POLICY topup_owner_insert ON public.topup_requests
  FOR INSERT TO authenticated
  WITH CHECK (account_id = auth.uid());

CREATE OR REPLACE FUNCTION public.drivers_guard_sensitive_fields()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF current_user IN ('authenticated', 'anon') AND NOT public.is_admin() THEN
    IF NEW.earnings_balance IS DISTINCT FROM OLD.earnings_balance THEN
      RAISE EXCEPTION 'earnings_balance is managed by the earnings RPCs';
    END IF;
    IF NEW.is_verified IS DISTINCT FROM OLD.is_verified THEN
      RAISE EXCEPTION 'is_verified is managed by the admin verification RPCs';
    END IF;
    IF NEW.verification_status IS DISTINCT FROM OLD.verification_status THEN
      RAISE EXCEPTION 'verification_status is managed by the admin verification RPCs';
    END IF;
    IF NEW.background_check_status IS DISTINCT FROM OLD.background_check_status THEN
      RAISE EXCEPTION 'background_check_status is managed by the admin RPCs';
    END IF;
    IF NEW.rating IS DISTINCT FROM OLD.rating THEN
      RAISE EXCEPTION 'rating is managed by the rating engine';
    END IF;
    IF NEW.total_deliveries IS DISTINCT FROM OLD.total_deliveries THEN
      RAISE EXCEPTION 'total_deliveries is managed by the delivery engine';
    END IF;
    IF NEW.total_trips IS DISTINCT FROM OLD.total_trips THEN
      RAISE EXCEPTION 'total_trips is managed by the trip engine';
    END IF;
    IF NEW.user_id IS DISTINCT FROM OLD.user_id THEN
      RAISE EXCEPTION 'user_id is immutable';
    END IF;
    IF NEW.active_vehicle_id IS DISTINCT FROM OLD.active_vehicle_id THEN
      RAISE EXCEPTION 'active_vehicle_id is managed by the vehicle RPCs';
    END IF;
    IF NEW.national_id_number IS DISTINCT FROM OLD.national_id_number THEN
      RAISE EXCEPTION 'national_id_number is managed by the onboarding RPCs';
    END IF;
    IF NEW.onboarding_completed IS DISTINCT FROM OLD.onboarding_completed THEN
      RAISE EXCEPTION 'onboarding_completed is managed by the onboarding RPCs';
    END IF;
    IF NEW.onboarding_step IS DISTINCT FROM OLD.onboarding_step THEN
      RAISE EXCEPTION 'onboarding_step is managed by the onboarding RPCs';
    END IF;
    IF NEW.is_active IS DISTINCT FROM OLD.is_active THEN
      RAISE EXCEPTION 'is_active is managed by the account lifecycle RPCs';
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_user_role(uid uuid)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT role FROM public.users WHERE id = uid;
$function$;

GRANT EXECUTE ON FUNCTION public._user_verified_badge(uuid) TO anon;
GRANT EXECUTE ON FUNCTION public._sync_product_image_url() TO PUBLIC;

CREATE OR REPLACE VIEW public.service_providers_with_effective_pricing AS
 SELECT sp.id,
    sp.name,
    sp.category_type,
    sp.description,
    sp.profile_image_url,
    sp.rating,
    sp.rating_count,
    public._user_verified_badge(sp.user_id) AS is_verified,
    sp.is_available,
    sp.hourly_rate,
    sp.fixed_price_min,
    sp.fixed_price_max,
    sp.city,
    round(sp.latitude::numeric, 2) AS latitude,
    round(sp.longitude::numeric, 2) AS longitude,
    sp.tags,
    sp.created_at,
    sp.updated_at,
    (eff.p ->> 'hourly_rate'::text)::numeric AS effective_hourly_rate,
    (eff.p ->> 'fixed_price_min'::text)::numeric AS effective_fixed_price_min,
    (eff.p ->> 'fixed_price_max'::text)::numeric AS effective_fixed_price_max,
    eff.p ->> 'hourly_source'::text AS hourly_source,
    eff.p ->> 'fixed_source'::text AS fixed_source,
    eff.p ->> 'currency'::text AS pricing_currency
   FROM public.service_providers sp
     CROSS JOIN LATERAL ( SELECT public.service_provider_effective_pricing(sp.id) AS p) eff
  WHERE sp.is_available = true OR sp.user_id = auth.uid();

-- 798's guest pricing wrapper goes only after the view is back on the resolver
-- call: while the view still names it, a DROP FUNCTION fails on the dependency.
-- No CASCADE - that would take the view with it.
DROP FUNCTION IF EXISTS public.service_provider_public_pricing(uuid);
