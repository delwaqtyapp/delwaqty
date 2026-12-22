-- Rollback for migration 797: restore the client INSERT policy and grant on
-- public.users, and put users_guard_account_fields back to its pinned
-- BEFORE UPDATE body (md5(prosrc) 9e9cc22894ef2f677e35a43de1dfd6d1,
-- md5(pg_get_functiondef) eb5c1636164ce9f919f20bbb9475fcab).
-- Re-runnable: every step is DROP IF EXISTS / CREATE OR REPLACE.
--
-- Wrapped in one transaction on purpose: a rollback that fails halfway would
-- otherwise leave the trigger body and the INSERT policy disagreeing about
-- which shape the table is in. The file carries no BEGIN or COMMIT of its own: scripts/run_rollback.sh wraps
-- it in one transaction with ON_ERROR_STOP set, and a COMMIT here would commit
-- everything above it and leave whatever follows running outside a transaction.

DROP TRIGGER IF EXISTS users_guard_account_fields ON public.users;

CREATE OR REPLACE FUNCTION public.users_guard_account_fields()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public'
AS $fn$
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
-- search_path sweep: the restore above sets search_path without pg_temp, and a pg_temp
-- that is not listed is searched FIRST, so 'public' alone is the vulnerable form, not the
-- hardened one. Listing it explicitly is what 550/549/840 do; this line keeps the rollback
-- from quietly undoing them.
ALTER FUNCTION public.users_guard_account_fields() SET search_path TO public, pg_temp;

DO $search_path_sweep$
BEGIN
  IF to_regprocedure('public.users_guard_account_fields()') IS NULL THEN
    RAISE EXCEPTION 'search_path sweep: public.users_guard_account_fields() is not in the database after the restore above';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p CROSS JOIN LATERAL unnest(p.proconfig) AS c
     WHERE p.oid = to_regprocedure('public.users_guard_account_fields()')
       AND c ILIKE 'search_path=%pg_temp%'
  ) THEN
    RAISE EXCEPTION 'search_path sweep: public.users_guard_account_fields() restored with search_path that does not list pg_temp';
  END IF;
END
$search_path_sweep$;


CREATE TRIGGER users_guard_account_fields
  BEFORE UPDATE ON public.users
  FOR EACH ROW EXECUTE FUNCTION public.users_guard_account_fields();

GRANT INSERT ON TABLE public.users TO authenticated;

DO $pol$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
     WHERE schemaname = 'public' AND tablename = 'users'
       AND policyname = 'Users can insert own profile'
  ) THEN
    CREATE POLICY "Users can insert own profile" ON public.users
      FOR INSERT TO public WITH CHECK (auth.uid() = id);
  END IF;
END
$pol$;
