-- Rollback for migration 1357: put users_guard_account_fields back to the body
-- 797 left, including the `if auth.uid() is null then return NEW` early return
-- that 1357 removes.
--
-- This restores the pre-1357 behaviour exactly, which means it also restores the
-- hole 1357 closes: a subjectless request reaching public.users as authenticated
-- is again unchecked by the trigger. It is here so an apply can be undone, not
-- because the old body is safe.
--
-- Pinned pre-image: md5(prosrc) 74fe1bd1c477456bf1f8466110269bd1, length 5608 (the 1357 body).
-- Pinned post-image: md5(prosrc) 098b86765b44c5b65cde6da2782088b9, length 4811 (the 797 body).

DO $gate$
DECLARE
  v_md5 text;
  v_len int;
BEGIN
  SELECT md5(p.prosrc), length(p.prosrc) INTO v_md5, v_len
    FROM pg_proc p
   WHERE p.oid = 'public.users_guard_account_fields()'::regprocedure;
  -- Already rolled back.
  IF v_md5 = '098b86765b44c5b65cde6da2782088b9' AND v_len = 4811 THEN
    RETURN;
  END IF;
  IF v_md5 IS DISTINCT FROM '74fe1bd1c477456bf1f8466110269bd1' OR v_len IS DISTINCT FROM 5608 THEN
    RAISE EXCEPTION '1357 rollback abort: the installed body is not the one 1357 left (live md5 %, length %)', coalesce(v_md5,'<missing>'), coalesce(v_len::text,'<missing>');
  END IF;
END
$gate$;

CREATE OR REPLACE FUNCTION public.users_guard_account_fields()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public'
AS $fn$
begin
  -- 797: the INSERT path. A client insert may only ever create the same
  -- customer row handle_new_user() creates, whatever the client asked for.
  -- This runs before the auth.uid() null check, so an unauthenticated insert
  -- cannot carry a role either.
  if TG_OP = 'INSERT' then
    if current_user in ('authenticated', 'anon') and not public.is_admin() then
      NEW.role := 'customer';
      NEW.user_type := 'customer';
      NEW.account_status := 'active';
      NEW.status := 'active';
      NEW.verification_status := 'approved';
      NEW.role_key := NULL;
      NEW.region_id := NULL;
      NEW.refusal_count := 0;
      NEW.verified_badge := false;
      NEW.verified_badge_at := NULL;
      NEW.verified_badge_by := NULL;
      NEW.anonymized_at := NULL;
      if auth.uid() is not null then
        NEW.id := auth.uid();
      end if;
    end if;
    return NEW;
  end if;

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

    -- 597: document and photo references must point at the caller's own folder, active_provider_category
    -- changes only through switch_active_provider_profile (definer path, current_user is not authenticated).
    if NEW.active_provider_category is distinct from OLD.active_provider_category then
      raise exception 'Active provider category is managed by switch_active_provider_profile';
    end if;
    if NEW.id_card_url is distinct from OLD.id_card_url
       and not public._own_asset_ref(NEW.id_card_url, auth.uid()) then
      raise exception 'id_card_url must point at your own upload';
    end if;
    if NEW.trade_license_url is distinct from OLD.trade_license_url
       and not public._own_asset_ref(NEW.trade_license_url, auth.uid()) then
      raise exception 'trade_license_url must point at your own upload';
    end if;
    if NEW.driving_license_url is distinct from OLD.driving_license_url
       and not public._own_asset_ref(NEW.driving_license_url, auth.uid()) then
      raise exception 'driving_license_url must point at your own upload';
    end if;
    if NEW.profile_photo_url is distinct from OLD.profile_photo_url
       and not public._own_asset_ref(NEW.profile_photo_url, auth.uid()) then
      raise exception 'profile_photo_url must point at your own upload';
    end if;
    if NEW.avatar_url is distinct from OLD.avatar_url
       and not public._own_asset_ref(NEW.avatar_url, auth.uid()) then
      raise exception 'avatar_url must point at your own upload';
    end if;
  end if;
  return NEW;
end;
$fn$;

DROP TRIGGER IF EXISTS users_guard_account_fields ON public.users;
CREATE TRIGGER users_guard_account_fields
  BEFORE INSERT OR UPDATE ON public.users
  FOR EACH ROW EXECUTE FUNCTION public.users_guard_account_fields();

DO $post$
DECLARE
  v_md5 text;
BEGIN
  SELECT md5(p.prosrc) INTO v_md5
    FROM pg_proc p
   WHERE p.oid = 'public.users_guard_account_fields()'::regprocedure;
  IF v_md5 IS DISTINCT FROM '098b86765b44c5b65cde6da2782088b9' THEN
    RAISE EXCEPTION '1357 rollback postcheck: the 797 body did not land (md5 %)', coalesce(v_md5,'<missing>');
  END IF;
END
$post$;
