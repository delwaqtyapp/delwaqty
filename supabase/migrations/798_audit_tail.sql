-- Migration 798: the security-audit tail (findings 2, 4, 5, 6, 7 of the
-- 2026-12-05 review). Finding 1 (public.users INSERT -> owner) is 797;
-- finding 3 (the delete-user edge function) needed no work: master already
-- replaced it in f97642c4 and the deployed bundle carries the fix.
--
-- 2. public.topup_requests: the INSERT policy only checked
--    account_id = auth.uid(), while authenticated holds INSERT on all 17
--    columns. Live probe as a real customer succeeded with
--    status='approved', reviewed_by=self and a forged
--    receiver_wallet_snapshot. No money moves (approve_topup_request
--    requires status='pending' and refuses self-approval) but the admin
--    money queue could be seeded with approved-looking rows.
-- 4. public.drivers: drivers_guard_sensitive_fields covered the earnings and
--    verification columns but not settlement_suspended_until or status.
--    Live probe: a driver cleared their own settlement suspension and set
--    status='active' with a bare UPDATE.
-- 5. public.get_user_role(uuid): returned any user's role to any
--    authenticated caller (live: a customer read 'owner'). Now self or admin.
-- 6. public._user_verified_badge(uuid): anon-executable, returning any
--    user's verified flag to a guest. Revoked from anon. A view lends its
--    owner's rights to the tables it reads, NOT to the functions it calls, so
--    the revoke alone breaks the guest browse of
--    service_providers_with_effective_pricing (anon projecting is_verified got
--    42501 while count(*) still worked). The view now reads the flag straight
--    from public.users, which it already reads as its owner.
-- 7. public._sync_product_image_url(): a trigger function that carried
--    PUBLIC EXECUTE. Revoked from PUBLIC, anon and authenticated; triggers do
--    not need EXECUTE at fire time.
--
-- LIVE PRE-IMAGE (Management API, 2026-12-05 14:24 EET):
--   policy topup_owner_insert: INSERT {authenticated} CHECK (account_id = auth.uid())
--   drivers_guard_sensitive_fields: md5(prosrc) 50a668edb3b7a4a79cf8695288906c8f,
--     md5(pg_get_functiondef) 6212c1675ed3d9725c99e0ee49c4c61f, len 2107
--   get_user_role(uuid): md5(prosrc) b96cb7b20a452918a43a04158ad94e5e,
--     md5(pg_get_functiondef) e28951f6129f32ffee214f00f55c0474
--   _user_verified_badge(uuid): acl {postgres=X,service_role=X,anon=X,authenticated=X}
--   _sync_product_image_url(): acl {=X/postgres,postgres=X,service_role=X}
--
-- Rollback: supabase/rollback/798_audit_tail_rollback.sql
-- Security reviewer GO is required before this is applied to prod.

-- ── Pre-image gate ───────────────────────────────────────────────────────────
DO $gate$
DECLARE
  v_drv text;
  v_gur text;
  v_pol text;
BEGIN
  SELECT md5(p.prosrc) INTO v_drv FROM pg_proc p
   WHERE p.oid = 'public.drivers_guard_sensitive_fields()'::regprocedure;
  SELECT md5(p.prosrc) INTO v_gur FROM pg_proc p
   WHERE p.oid = 'public.get_user_role(uuid)'::regprocedure;
  SELECT with_check INTO v_pol FROM pg_policies
   WHERE schemaname = 'public' AND tablename = 'topup_requests'
     AND policyname = 'topup_owner_insert';

  -- Already applied: the two bodies are no longer the pinned pre-image and
  -- the policy already carries the pending constraint. Everything below is
  -- idempotent, so a second apply is a no-op.
  IF v_drv IS DISTINCT FROM '50a668edb3b7a4a79cf8695288906c8f'
     AND v_gur IS DISTINCT FROM 'b96cb7b20a452918a43a04158ad94e5e'
     AND v_pol LIKE '%pending%' THEN
    RETURN;
  END IF;
  IF v_drv IS DISTINCT FROM '50a668edb3b7a4a79cf8695288906c8f' THEN
    RAISE EXCEPTION '798 abort: drivers_guard_sensitive_fields drifted (md5 %); re-pin first', coalesce(v_drv, '<missing>');
  END IF;
  IF v_gur IS DISTINCT FROM 'b96cb7b20a452918a43a04158ad94e5e' THEN
    RAISE EXCEPTION '798 abort: get_user_role drifted (md5 %); re-pin first', coalesce(v_gur, '<missing>');
  END IF;
  IF v_pol IS DISTINCT FROM '(account_id = auth.uid())' THEN
    RAISE EXCEPTION '798 abort: topup_owner_insert drifted (%); re-pin first', coalesce(v_pol, '<missing>');
  END IF;
END
$gate$;

-- ── 2. topup_requests: a client may only file a pending, unreviewed request ──
DROP POLICY IF EXISTS topup_owner_insert ON public.topup_requests;
CREATE POLICY topup_owner_insert ON public.topup_requests
  FOR INSERT TO authenticated
  WITH CHECK (
    account_id = auth.uid()
    AND status = 'pending'
    AND reviewed_at IS NULL
    AND reviewed_by IS NULL
    AND receiver_admin_id IS NULL
    AND receiver_wallet_snapshot IS NULL
    AND rejection_reason IS NULL
  );

-- ── 4. drivers: the settlement marker and the status join the guard ─────────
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

    -- 798: the cash-settlement suspension marker and the operational status
    -- are money-adjacent; a driver could otherwise clear their own
    -- suspension or re-activate themselves with a bare UPDATE.
    IF NEW.settlement_suspended_until IS DISTINCT FROM OLD.settlement_suspended_until THEN
      RAISE EXCEPTION 'settlement_suspended_until is managed by the settlement sweep';
    END IF;
    IF NEW.status IS DISTINCT FROM OLD.status THEN
      RAISE EXCEPTION 'driver status is managed by the account lifecycle RPCs';
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;

-- ── 5. get_user_role: self or admin ─────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.get_user_role(uid uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- 798: a caller may read their own role; anyone else's role needs an admin.
  IF auth.uid() IS NOT NULL
     AND auth.uid() IS DISTINCT FROM uid
     AND NOT public.is_admin() THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;
  RETURN (SELECT u.role FROM public.users u WHERE u.id = uid);
END;
$function$;

-- ── 6. the badge helper leaves the anonymous surface ────────────────────────
-- A view lends its owner's rights to the tables it reads, not to the functions
-- it calls: guests project is_verified through this view, so the revoke alone
-- breaks their browse path with 42501. Read the flag from the table the view
-- already reads as its owner, then take the helper off the anonymous surface.
REVOKE EXECUTE ON FUNCTION public._user_verified_badge(uuid) FROM anon;

-- ── 6b. the pricing resolver reaches guests through one narrow wrapper ──────
-- The same rule as above, for the other column. The view calls
-- service_provider_effective_pricing(sp.id), and 588 revoked EXECUTE on it from
-- PUBLIC and anon (correctly: it reads the provider row as its definer). A view
-- lends its owner's rights to the tables it reads, not to the functions it
-- calls, so every anon read that projected the pricing columns raised 42501,
-- and the guest browse path - select() with no column list - failed outright.
-- 588's comment says such views "run as the view owner". That half of the rule
-- is wrong, which is why nobody noticed for weeks.
--
-- This wrapper exists only for that call. It returns the six pricing fields the
-- view exposes and nothing else, so it is not a way to read the provider row and
-- must not grow into one. service_provider_effective_pricing keeps its revoke,
-- and 588's regression test still passes.
CREATE OR REPLACE FUNCTION public.service_provider_public_pricing(p_provider_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT jsonb_build_object(
           'hourly_rate',     p -> 'hourly_rate',
           'fixed_price_min', p -> 'fixed_price_min',
           'fixed_price_max', p -> 'fixed_price_max',
           'hourly_source',   p -> 'hourly_source',
           'fixed_source',    p -> 'fixed_source',
           'currency',        p -> 'currency')
    FROM (SELECT public.service_provider_effective_pricing(p_provider_id) AS p) s
   WHERE s.p IS NOT NULL
     -- The view's visibility rule, applied here too: a provider that is not
     -- available is visible only to its own owner. Without this the wrapper is a
     -- way round the view for any caller holding a provider id.
     AND EXISTS (SELECT 1 FROM public.service_providers sp
                  WHERE sp.id = p_provider_id
                    AND (sp.is_available = true OR sp.user_id = auth.uid()));
$function$;
REVOKE ALL ON FUNCTION public.service_provider_public_pricing(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.service_provider_public_pricing(uuid) TO anon, authenticated, service_role;

CREATE OR REPLACE VIEW public.service_providers_with_effective_pricing AS
 SELECT sp.id,
    sp.name,
    sp.category_type,
    sp.description,
    sp.profile_image_url,
    sp.rating,
    sp.rating_count,
    (EXISTS ( SELECT 1
           FROM public.users u
          WHERE u.id = sp.user_id AND u.verified_badge)) AS is_verified,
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
     CROSS JOIN LATERAL ( SELECT public.service_provider_public_pricing(sp.id) AS p) eff
  WHERE sp.is_available = true OR sp.user_id = auth.uid();

-- ── 7. the image trigger function leaves the client surface ─────────────────
REVOKE EXECUTE ON FUNCTION public._sync_product_image_url() FROM PUBLIC, anon, authenticated;
