-- 472: sign-up collects a mobile number as a CONTACT phone; users.phone stays
-- verified-only, and login by phone resolves verified phones only.
--
-- Context: the owner wants sign-up (email path) to collect the mobile number
-- and login to accept username, email or registered phone. An unverified
-- number must never become a login handle (squatting: someone claims another
-- person's number and the number then resolves to, or blocks, the real owner).
--
--  1) users.contact_phone (text, NO unique index): what the member typed at
--     sign-up. Contact only: never used for reset, OTP login or recovery.
--     Readers of users.phone that may ALSO read contact_phone later (support
--     tools, admin member screens) must treat it as unverified.
--  2) users.phone_verified_at (timestamptz): set ONLY by the three verified
--     paths themselves, in the same statement that sets users.phone:
--     verify_whatsapp_otp, claim_phone_change and handle_new_user's
--     proven-phone path. The BEFORE INSERT/UPDATE trigger never stamps. It is
--     fail-closed: when users.phone changes (or is cleared) and the writer did
--     not stamp phone_verified_at in that same statement, the stamp is
--     cleared. So any other definer write to users.phone (for example
--     admin_update_member_profile) leaves the number UNVERIFIED. Client roles
--     can never write the stamp (guard + trigger).
--  3) users_guard_account_fields also refuses client changes to contact_phone
--     and phone_verified_at. Members change contact_phone only through
--     set_contact_phone(text), which normalizes and validates it and never
--     touches users.phone.
--  4) handle_new_user: metadata 'phone' is trusted ONLY on the phone sign-up
--     path (technical email phone_<digits>@delwaqty.app, already proven by the
--     webhook challenge in the before-user-created hook) or when auth itself
--     confirmed the phone. A Google or email sign-up can no longer drop an
--     unverified number into users.phone. contact_phone comes from metadata
--     key contact_phone, normalized; invalid values are dropped.
--  5) before_user_created_phone_guard: in the email branch a contact_phone,
--     when present, must be a valid Egyptian mobile (+201XXXXXXXXX).
--  6) auth_login_resolve_email: phone branch now matches ONLY a verified phone
--     by exact normalized value. No last-10-digit fuzzy match, no
--     ORDER BY created_at pick: zero or more than one match returns NULL.
--     service_role only (unchanged grants), email and username branches
--     unchanged.
--  7) Backfill: phone_verified_at is set only where provable: a webhook-
--     verified WhatsApp record for that exact normalized number, or
--     auth.users.phone_confirmed_at. Everyone else stays unverified and must
--     verify the number through the existing WhatsApp flow to log in by phone.
--     Prod dry-run 2026-11-28: 12 users have a phone; 8 get verified (all 8
--     synthetic phone_<digits>@delwaqty.app accounts, webhook-verified);
--     4 stay unverified: the owner's own number and 3 bughunt test accounts.
--  8) contact_phone is CONTACT ONLY. No security-relevant path (login,
--     reset, OTP, recovery, role or privilege decisions) may read it. It
--     inherits the users row policies (own row + admin member scope), same as
--     users.phone, and appears in no view. merchants.phone falling back to
--     contact_phone at merchant sign-up is intentional (storefront contact).
--
-- Pre-image pins (prod, 2026-11-28): auth_login_resolve_email md5
--    5bfc09ecef5ca40fe28647fc8f695664; handle_new_user
--    f38bdad4895add1978dd4b32a7cad303; users_guard_account_fields
--    585c812a19c15858662740530c4f22cb; before_user_created_phone_guard
--    f0f5f2e9c155e76bdf41394ea9da7437; verify_whatsapp_otp d56e5ed25bd9b216e1161bfcf03d5388; claim_phone_change
--    5570fa62bd38ded71e89d473dcaba8ee; users has 12 indexes incl.
--    users_normalized_phone_unique (unchanged by this file).
-- NO top-level BEGIN/COMMIT: the applier owns the transaction. Apply with a
-- lock_timeout (the applier sets it).

DO $$
DECLARE
  r record;
  v_idx int;
BEGIN
  -- Pre-image pins: each function must still be the prod version, or already
  -- carry this migration's change (re-run). Anything else means drift.
  FOR r IN
    SELECT * FROM (VALUES
      ('public.auth_login_resolve_email(text)',          '5bfc09ecef5ca40fe28647fc8f695664', 'phone_verified_at'),
      ('public.handle_new_user()',                       'f38bdad4895add1978dd4b32a7cad303', 'contact_phone'),
      ('public.users_guard_account_fields()',            '585c812a19c15858662740530c4f22cb', 'phone_verified_at'),
      ('public.before_user_created_phone_guard(jsonb)',  'f0f5f2e9c155e76bdf41394ea9da7437', 'contact_phone'),
      ('public.verify_whatsapp_otp(text,text)',          'd56e5ed25bd9b216e1161bfcf03d5388', 'phone_verified_at'),
      ('public.claim_phone_change(text,uuid)',           '5570fa62bd38ded71e89d473dcaba8ee', 'phone_verified_at')
    ) AS t(sig, pin, marker)
  LOOP
    IF to_regprocedure(r.sig) IS NULL THEN
      RAISE EXCEPTION '472 pre: % missing', r.sig;
    END IF;
    IF md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.pin
       AND position(r.marker IN pg_get_functiondef(to_regprocedure(r.sig))) = 0 THEN
      RAISE EXCEPTION '472 pre: % drifted from the pinned prod version', r.sig;
    END IF;
  END LOOP;
  IF to_regclass('public.users') IS NULL OR to_regclass('public.whatsapp_otp_verifications') IS NULL THEN
    RAISE EXCEPTION '472 pre: users or whatsapp_otp_verifications missing';
  END IF;
  SELECT count(*) INTO v_idx FROM pg_indexes WHERE schemaname = 'public' AND tablename = 'users';
  IF v_idx <> 12 THEN
    RAISE EXCEPTION '472 pre: users has % indexes, pinned 12', v_idx;
  END IF;
END $$;

ALTER TABLE public.users ADD COLUMN IF NOT EXISTS contact_phone text;
ALTER TABLE public.users ADD COLUMN IF NOT EXISTS phone_verified_at timestamptz;

ALTER TABLE public.users DROP CONSTRAINT IF EXISTS users_contact_phone_shape;
ALTER TABLE public.users ADD CONSTRAINT users_contact_phone_shape
  CHECK (contact_phone IS NULL OR contact_phone ~ '^\+201[0-9]{9}$');

COMMENT ON COLUMN public.users.contact_phone IS
  '472: unverified contact number typed at sign-up. Contact only: never a login handle, never used for reset, OTP or recovery. No unique index by design.';
COMMENT ON COLUMN public.users.phone_verified_at IS
  '472: when users.phone was verified. Server-only; clients cannot write it. Login by phone resolves only rows where this is set.';

-- Backfill: provably verified phones only.
UPDATE public.users u
   SET phone_verified_at = now()
 WHERE u.phone IS NOT NULL AND btrim(u.phone) <> ''
   AND u.phone_verified_at IS NULL
   AND (
     EXISTS (SELECT 1 FROM public.whatsapp_otp_verifications w
              WHERE w.phone = public._normalize_egypt_phone(u.phone)
                AND w.verified = true AND w.verified_via = 'webhook')
     OR EXISTS (SELECT 1 FROM auth.users a
                 WHERE a.id = u.id AND a.phone_confirmed_at IS NOT NULL
                   AND public._normalize_egypt_phone(a.phone) = public._normalize_egypt_phone(u.phone))
   );

-- Protect phone_verified_at. The trigger NEVER stamps; verified paths stamp
-- themselves in the same statement that sets users.phone. Fail closed: a
-- phone change (or clear) by anyone who did not stamp clears the stamp.
CREATE OR REPLACE FUNCTION public.users_stamp_phone_verified()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF current_user IN ('anon', 'authenticated') THEN
    -- Clients never set or move the verification stamp.
    IF TG_OP = 'INSERT' THEN
      NEW.phone_verified_at := NULL;
    ELSE
      NEW.phone_verified_at := OLD.phone_verified_at;
    END IF;
    RETURN NEW;
  END IF;
  IF NEW.phone IS NULL OR btrim(NEW.phone) = '' THEN
    NEW.phone_verified_at := NULL;
  ELSIF TG_OP = 'UPDATE'
        AND OLD.phone IS DISTINCT FROM NEW.phone
        AND NEW.phone_verified_at IS NOT DISTINCT FROM OLD.phone_verified_at THEN
    -- phone changed and the writer did not stamp: unverified.
    NEW.phone_verified_at := NULL;
  ELSIF TG_OP = 'INSERT' AND NEW.phone_verified_at IS NOT NULL THEN
    NEW.phone_verified_at := now();
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public.users_stamp_phone_verified() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS users_stamp_phone_verified ON public.users;
CREATE TRIGGER users_stamp_phone_verified
  BEFORE INSERT OR UPDATE ON public.users
  FOR EACH ROW EXECUTE FUNCTION public.users_stamp_phone_verified();

-- Guard: contact_phone and phone_verified_at are not client-writable.
CREATE OR REPLACE FUNCTION public.users_guard_account_fields()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then
    return NEW;
  end if;
  if current_user in ('authenticated', 'anon') then
    if NEW.role is distinct from OLD.role then
      raise exception 'Role is managed by the admin lifecycle RPCs';
    end if;
    if NEW.account_status is distinct from OLD.account_status then
      raise exception 'Account status is managed by the moderation RPCs';
    end if;
    if NEW.date_of_birth is distinct from OLD.date_of_birth then
      raise exception 'Date of birth must be updated via update_member_dob';
    end if;
    if NEW.anonymized_at is distinct from OLD.anonymized_at then
      raise exception 'Anonymization is managed by the member deletion RPC';
    end if;
    if NEW.verification_status is distinct from OLD.verification_status then
      raise exception 'Verification status is managed by the verification RPCs';
    end if;
    if NEW.user_type is distinct from OLD.user_type then
      raise exception 'User type is managed by the account lifecycle RPCs';
    end if;
    if NEW.phone is distinct from OLD.phone then
      raise exception 'Phone number is managed by the WhatsApp-verified claim_phone_change RPC';
    end if;
    if NEW.phone_verified_at is distinct from OLD.phone_verified_at then
      raise exception 'Phone verification is managed by the WhatsApp verification RPCs';
    end if;
    if NEW.contact_phone is distinct from OLD.contact_phone then
      raise exception 'Contact phone is managed by the set_contact_phone RPC';
    end if;
    if NEW.status is distinct from OLD.status then
      raise exception 'Status flag is managed by the account lifecycle RPCs';
    end if;
    if NEW.role_key is distinct from OLD.role_key then
      raise exception 'Role key is managed by the admin role RPCs';
    end if;
    if NEW.region_id is distinct from OLD.region_id then
      raise exception 'Region assignment is managed by the admin region RPCs';
    end if;
    if NEW.email is distinct from OLD.email then
      raise exception 'Email is managed by the account lifecycle RPCs';
    end if;
    if NEW.refusal_count is distinct from OLD.refusal_count then
      raise exception 'Refusal count is managed by the refusal RPCs';
    end if;
    if NEW.rejection_reason is distinct from OLD.rejection_reason then
      raise exception 'Rejection reason is managed by the verification RPCs';
    end if;
  end if;
  return NEW;
end;
$function$;

-- Members change their contact phone only here. Never touches users.phone.
CREATE OR REPLACE FUNCTION public.set_contact_phone(p_phone text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_norm text;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_AUTHENTICATED');
  END IF;
  IF p_phone IS NULL OR length(p_phone) > 32 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_PHONE');
  END IF;
  v_norm := public._normalize_egypt_phone(p_phone);
  IF v_norm !~ '^\+201[0-9]{9}$' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_PHONE');
  END IF;
  UPDATE public.users SET contact_phone = v_norm, updated_at = now() WHERE id = v_uid;
  RETURN jsonb_build_object('ok', true, 'contact_phone', v_norm);
END;
$function$;
REVOKE ALL ON FUNCTION public.set_contact_phone(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_contact_phone(text) TO authenticated;

-- handle_new_user: metadata phone is trusted only on the proven phone path.
CREATE OR REPLACE FUNCTION public.handle_new_user()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_user_type TEXT := COALESCE(
    NULLIF(NEW.raw_user_meta_data->>'user_type', ''),
    'customer'
  );
  v_require_docs BOOLEAN := false;
  v_verification TEXT;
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

  -- 469/#374: client signup metadata may only pick a public account type.
  IF v_user_type NOT IN ('customer', 'merchant', 'provider', 'driver', 'delivery') THEN
    v_user_type := 'customer';
  END IF;

  SELECT COALESCE(require_provider_documents, false)
    INTO v_require_docs
    FROM public.platform_settings
   WHERE id = 'default';

  -- SECURITY: never trust verification_status from client-supplied signup
  -- metadata (anyone with the public anon key can set it). Derive it here.
  v_verification := CASE
    WHEN v_user_type = 'customer' THEN 'approved'
    WHEN v_user_type IN ('merchant', 'provider') AND NOT COALESCE(v_require_docs, false) THEN 'approved'
    ELSE 'pending'
  END;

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
    v_verification,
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
        verification_status = CASE
          WHEN v_user_type IN ('merchant', 'provider') AND NOT COALESCE(v_require_docs, false)
          THEN 'approved'
          ELSE public.users.verification_status
        END,
        updated_at = NOW();

  -- Merchant signup creates its storefront. Provider targets are created only
  -- by the category-aware business approval/provisioning flow.
  IF v_user_type = 'merchant' THEN
    IF NOT EXISTS (SELECT 1 FROM public.merchants WHERE owner_user_id = NEW.id) THEN
      INSERT INTO public.merchants (
        owner_user_id, name, email, phone, type, status, is_open,
        delivery_fee, min_order, delivery_time_min, rating
      )
      VALUES (
        NEW.id,
        v_full_name,
        COALESCE(NEW.email, ''),
        COALESCE(v_phone, v_contact),
        'restaurant',
        'active',
        true,
        15,
        0,
        30,
        5.0
      );
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;

-- Hook: a contact_phone, when sent on the email path, must be a valid mobile.
CREATE OR REPLACE FUNCTION public.before_user_created_phone_guard(event jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_provider text := nullif(event #>> '{user,app_metadata,provider}', '');
  v_email text := lower(coalesce(event #>> '{user,email}', ''));
  v_meta_phone text := nullif(event #>> '{user,user_metadata,phone}', '');
  v_user_phone text := nullif(event #>> '{user,phone}', '');
  v_contact text := nullif(event #>> '{user,user_metadata,contact_phone}', '');
  v_methods jsonb := public.auth_methods();
  v_recent int;
BEGIN
  IF v_provider = 'facebook' THEN
    IF (v_methods ->> 'facebook')::boolean THEN
      RETURN '{}'::jsonb;
    END IF;
    RETURN jsonb_build_object('error', jsonb_build_object(
      'message', 'SIGNUP_PROVIDER_NOT_ALLOWED: this sign-in method is not available.', 'http_code', 400));
  END IF;

  IF (v_provider IS NULL OR v_provider = 'email')
     AND v_meta_phone IS NULL AND v_user_phone IS NULL
     AND v_email !~ '^phone_[0-9]+@delwaqty\.app$' THEN
    IF NOT (v_methods ->> 'email')::boolean THEN
      RETURN jsonb_build_object('error', jsonb_build_object(
        'message', 'EMAIL_SIGNUP_NOT_ALLOWED: email signup is not open yet.', 'http_code', 400));
    END IF;
    IF v_email !~ '^[a-z0-9._%+-]{1,64}@[a-z0-9.-]{1,190}\.[a-z]{2,24}$'
       OR v_email LIKE '%@delwaqty.app' OR v_email LIKE '%@anonymized.invalid' THEN
      RETURN jsonb_build_object('error', jsonb_build_object(
        'message', 'EMAIL_INVALID: enter a valid email address.', 'http_code', 400));
    END IF;
    IF v_contact IS NOT NULL
       AND (length(v_contact) > 32
            OR public._normalize_egypt_phone(v_contact) !~ '^\+201[0-9]{9}$') THEN
      RETURN jsonb_build_object('error', jsonb_build_object(
        'message', 'PHONE_INVALID: enter a valid Egyptian mobile number.', 'http_code', 400));
    END IF;
    -- #375: count only still-unconfirmed email signups, so Google/Facebook/
    -- phone users and confirmed members never use up the email budget.
    -- (GoTrue's own per-IP sign-up rate limit covers a single noisy IP.)
    SELECT count(*) INTO v_recent FROM auth.users
     WHERE created_at > now() - interval '1 hour'
       AND email_confirmed_at IS NULL
       AND COALESCE(raw_app_meta_data ->> 'provider', 'email') = 'email';
    IF v_recent >= public._email_signup_hourly_cap() THEN
      RETURN jsonb_build_object('error', jsonb_build_object(
        'message', 'SIGNUP_BUSY: too many signups right now, try again later.', 'http_code', 429));
    END IF;
    RETURN '{}'::jsonb;
  END IF;

  RETURN public._legacy_phone_signup_guard(event);
END;
$function$;

-- Login resolver: verified phones only, exact match, ambiguity returns NULL.
CREATE OR REPLACE FUNCTION public.auth_login_resolve_email(p_identifier text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_id text := btrim(coalesce(p_identifier, ''));
  v_email text;
  v_norm text;
  v_digits text;
  v_uname text;
  v_n int;
BEGIN
  IF v_id = '' OR length(v_id) > 254 THEN
    RETURN NULL;
  END IF;

  IF position('@' IN v_id) > 0 THEN
    SELECT email INTO v_email
      FROM public.users
     WHERE lower(email) = lower(v_id)
       AND account_status <> 'deactivated'
       AND email NOT LIKE '%@anonymized.invalid'
       AND email NOT LIKE 'phone\_%@delwaqty.app'
     LIMIT 1;
    RETURN v_email;
  END IF;

  v_digits := regexp_replace(v_id, '[^0-9]', '', 'g');
  IF length(v_digits) >= 9 AND v_id ~ '^[+0-9 ()-]+$' THEN
    v_norm := public._normalize_egypt_phone(v_id);
    IF v_norm !~ '^\+201[0-9]{9}$' THEN
      RETURN NULL;
    END IF;
    SELECT count(*), min(email) INTO v_n, v_email
      FROM public.users
     WHERE phone_verified_at IS NOT NULL
       AND phone IS NOT NULL
       AND public._normalize_egypt_phone(phone) = v_norm
       AND account_status <> 'deactivated'
       AND email IS NOT NULL AND email <> ''
       AND email NOT LIKE '%@anonymized.invalid';
    IF v_n <> 1 THEN
      RETURN NULL;
    END IF;
    RETURN v_email;
  END IF;

  v_uname := lower(v_id);
  SELECT email INTO v_email
    FROM public.users
   WHERE username IS NOT NULL AND lower(username) = v_uname
     AND account_status <> 'deactivated'
     AND email NOT LIKE '%@anonymized.invalid'
   LIMIT 1;
  RETURN v_email;
END;
$function$;
REVOKE ALL ON FUNCTION public.auth_login_resolve_email(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.auth_login_resolve_email(text) TO service_role;

-- The WhatsApp verification paths stamp phone_verified_at themselves, in the
-- same statement that sets users.phone.
CREATE OR REPLACE FUNCTION public.claim_phone_change(p_phone text, p_challenge uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_norm text := public._normalize_egypt_phone(p_phone);
  v_row_id uuid;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'code', 'NOT_AUTHENTICATED');
  end if;
  if v_norm !~ '^\+201[0-9]{9}$' then
    return jsonb_build_object('ok', false, 'code', 'INVALID_PHONE');
  end if;
  if p_challenge is null then
    return jsonb_build_object('ok', false, 'code', 'CHALLENGE_REQUIRED');
  end if;

  -- Atomic one-time consume of a webhook-verified phone_change proof.
  update public.whatsapp_otp_verifications
     set consumed_at = now()
   where challenge = p_challenge
     and phone = v_norm
     and purpose = 'phone_change'
     and verified = true
     and verified_via = 'webhook'
     and consumed_at is null
     and created_at > now() - interval '1 hour'
  returning id into v_row_id;

  if v_row_id is null then
    return jsonb_build_object('ok', false, 'code', 'PHONE_NOT_VERIFIED');
  end if;

  -- One account per normalized phone (first verified wins).
  if exists (
    select 1 from public.users
     where public._normalize_egypt_phone(phone) = v_norm
       and id <> v_uid
  ) then
    return jsonb_build_object('ok', false, 'code', 'PHONE_ALREADY_REGISTERED');
  end if;

  update public.users
     set phone = v_norm,
         phone_verified_at = now(),
         updated_at = now()
   where id = v_uid;

  return jsonb_build_object('ok', true, 'phone', v_norm);
end;
$function$;

CREATE OR REPLACE FUNCTION public.verify_whatsapp_otp(p_phone text, p_otp_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_norm text := public._normalize_egypt_phone(p_phone);
  v_code text := btrim(coalesce(p_otp_code, ''));
  v_row public.whatsapp_otp_verifications%rowtype;
  v_client_role text := coalesce(auth.role(), '');
begin
  if length(v_norm) < 10 or length(v_code) < 4 then
    return jsonb_build_object('ok', false, 'code', 'INVALID_INPUT');
  end if;

  select * into v_row
    from public.whatsapp_otp_verifications
   where phone = v_norm
     and expires_at > now()
     and verified = false
   order by created_at desc
   limit 1
   for update;

  -- Client callers never flip a row to verified. If the latest code is
  -- still unverified, the user must send it from their own WhatsApp.
  if v_client_role in ('anon', 'authenticated') then
    if v_row.id is not null and v_row.locked_until is not null and v_row.locked_until > now() then
      return jsonb_build_object('ok', false, 'code', 'LOCKED');
    end if;

    -- Already webhook-verified (or service-verified) latest code matching?
    if exists (
      select 1 from public.whatsapp_otp_verifications
       where phone = v_norm
         and otp_code = v_code
         and verified = true
         and created_at > now() - interval '24 hours'
    ) then
      if auth.uid() is not null
         and not exists (
           select 1 from public.users
            where public._normalize_egypt_phone(phone) = v_norm
              and id <> auth.uid()
         ) then
        update public.users
           set phone = v_norm,
               phone_verified_at = now(),
               updated_at = now()
         where id = auth.uid();
      end if;
      return jsonb_build_object('ok', true, 'verified', true, 'phone', v_norm);
    end if;

    -- Count the failed guess against the pending row, keep the lockout.
    if v_row.id is not null then
      update public.whatsapp_otp_verifications
         set attempts = attempts + 1,
             locked_until = case when attempts + 1 >= 5 then now() + interval '15 minutes' else locked_until end
       where id = v_row.id;
    end if;
    return jsonb_build_object('ok', false, 'code', 'SEND_CODE_VIA_WHATSAPP');
  end if;

  -- service_role / postgres: legacy behavior for owner/admin test tooling.
  if v_row.id is not null and v_row.locked_until is not null and v_row.locked_until > now() then
    return jsonb_build_object('ok', false, 'code', 'LOCKED');
  end if;

  if v_row.id is null or v_row.otp_code <> v_code then
    if v_row.id is not null then
      update public.whatsapp_otp_verifications
         set attempts = attempts + 1,
             locked_until = case when attempts + 1 >= 5 then now() + interval '15 minutes' else locked_until end
       where id = v_row.id;
    end if;
    return jsonb_build_object('ok', false, 'code', 'INVALID_OR_EXPIRED_OTP');
  end if;

  update public.whatsapp_otp_verifications
     set verified = true,
         verified_via = coalesce(verified_via, 'service')
   where id = v_row.id;

  if auth.uid() is not null
     and not exists (
       select 1 from public.users
        where public._normalize_egypt_phone(phone) = v_norm
          and id <> auth.uid()
     ) then
    update public.users
       set phone = v_norm,
           phone_verified_at = now(),
           updated_at = now()
     where id = auth.uid();
  end if;

  return jsonb_build_object('ok', true, 'verified', true, 'phone', v_norm);
end;
$function$;
