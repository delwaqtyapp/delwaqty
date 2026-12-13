-- Rollback 597: restore the pre-597 users_guard_account_fields body (verbatim pg_get_functiondef
-- of the live pinned body, md5(prosrc) fd10c287129e13f4fa9d137301387bb1) and drop the helper.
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

DROP FUNCTION IF EXISTS public._own_asset_ref(text, uuid);
