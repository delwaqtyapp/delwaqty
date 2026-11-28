-- 475: handle_new_user hardening. Every signup becomes a customer with
-- verification approved and NO merchants row, whatever user_type the signup
-- metadata carries (merchant/provider/driver/delivery/owner/admin/staff).
-- Phone, contact_phone and verified-phone logic is exactly as in 472.
-- Roles beyond customer come only from the admin-approved work_requests flow
-- (474). APPLY TIMING: together with the new build publish (old builds
-- self-register non-customers). NO top-level BEGIN/COMMIT.

-- Pre-image pin (prod, 2026-11-28): handle_new_user md5 2b87666e6199d85143a72724730f17cd.
DO $a0$
BEGIN
  IF md5(pg_get_functiondef('public.handle_new_user()'::regprocedure))
       <> '2b87666e6199d85143a72724730f17cd' THEN
    RAISE EXCEPTION '475 precondition failed: handle_new_user changed since review';
  END IF;
END
$a0$;

CREATE OR REPLACE FUNCTION public.handle_new_user()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_user_type TEXT := 'customer';
  v_full_name TEXT := COALESCE(
    NULLIF(NEW.raw_user_meta_data->>'full_name', ''),
    'User'
  );
  v_phone TEXT := CASE WHEN (
      lower(COALESCE(NEW.email, '')) ~ '^phone_[0-9]+@delwaqty\.app$'
      OR NEW.phone_confirmed_at IS NOT NULL
    ) THEN COALESCE(NULLIF(NEW.phone, ''), NULLIF(NEW.raw_user_meta_data->>'phone', ''))
    ELSE NULL END;
  v_contact TEXT := NULLIF(public._normalize_egypt_phone(COALESCE(NEW.raw_user_meta_data->>'contact_phone', '')), '');
  v_language TEXT := COALESCE(
    NULLIF(NEW.raw_user_meta_data->>'language', ''),
    'ar'
  );
BEGIN
  IF v_contact IS NOT NULL AND v_contact !~ '^\+201[0-9]{9}$' THEN
    v_contact := NULL;
  END IF;

  -- 475: every self-signup is a CUSTOMER, whatever the client metadata says.
  -- Other roles come only from the admin-approved work_requests flow (474) or
  -- owner/admin provisioning. No merchants row is created here.

  INSERT INTO public.users (
    id, email, full_name, phone, phone_verified_at, contact_phone, language, is_onboarded,
    role, user_type, verification_status, created_at, updated_at
  )
  VALUES (
    NEW.id,
    COALESCE(NEW.email, ''),
    v_full_name,
    v_phone,
    CASE WHEN v_phone IS NOT NULL THEN now() END,
    v_contact,
    v_language,
    true,
    v_user_type,
    v_user_type,
    'approved',
    NOW(),
    NOW()
  )
  ON CONFLICT (id) DO UPDATE
    SET phone = COALESCE(EXCLUDED.phone, public.users.phone),
        phone_verified_at = CASE WHEN EXCLUDED.phone IS NOT NULL
                                  AND EXCLUDED.phone IS DISTINCT FROM public.users.phone
                                 THEN now() ELSE public.users.phone_verified_at END,
        full_name = CASE
          WHEN public.users.full_name IS NULL OR public.users.full_name = '' OR public.users.full_name = 'User'
          THEN EXCLUDED.full_name
          ELSE public.users.full_name
        END,
        updated_at = NOW();

  RETURN NEW;
END;
$function$;
