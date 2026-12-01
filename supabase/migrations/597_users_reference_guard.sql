-- 597: users columns the owner can still write directly were not guarded (security live check, prod 592):
--   id_card_url, trade_license_url, driving_license_url, profile_photo_url, avatar_url  (a user could point
--   them at another user's file or at any external URL that every viewer's app then fetches), and
--   active_provider_category (bypassed the switch_active_provider_profile approval gate).
-- Rule: the five reference columns may only be set to NULL/empty, to a path that starts with the caller's own
-- uid folder, or to a storage URL on this project's host (bttnlkmwhorjamzemwda.supabase.co, the only host the
-- client is configured with) whose bucket folder is the caller's uid. Traversal/separator tricks ('..', '//',
-- backslash) are refused in both shapes. Unchanged values (legacy http URLs) always pass because the check
-- runs only when the value changes.
-- active_provider_category: direct writes by authenticated/anon are refused. Definer RPCs run as the function
-- owner (current_user not authenticated), same as every other guard in this function, so they keep working.
-- Client check (grep of lib/): no client writes active_provider_category; id_card_url/profile_photo_url are
-- written at signup/pending verification with '<uid>/<folder>/<file>' paths or public URLs of the uid folder;
-- avatar_url is written by avatar_picker with .../object/public/profiles/avatars/<uid>/<file>.
-- Precondition pins the live body (md5 of prosrc), so a drifted function aborts the migration.
-- Re-runnable. No top-level BEGIN/COMMIT.
DO $a0$
BEGIN
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.users_guard_account_fields()'::regprocedure))
       <> 'fd10c287129e13f4fa9d137301387bb1'
     AND position('597:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.users_guard_account_fields()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '597 A0: users_guard_account_fields changed since review';
  END IF;
END $a0$;

CREATE OR REPLACE FUNCTION public._own_asset_ref(p_ref text, p_uid uuid)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $f$
  -- NULL/empty always pass (clearing a reference is fine). Two accepted shapes, both
  -- refused when they carry traversal or separator tricks ('..', '//', backslash):
  --  * a storage path '<uid>/<folder>/<file>' (private buckets store the path);
  --  * THIS project's storage URL (public or sign) whose bucket folder is the uid.
  --    The host is pinned: a URL on any other host is not our storage. End-anchored,
  --    so signed-URL query strings (?token=...) are refused - clients store paths or
  --    public URLs and sign on demand for viewing, never store signed URLs.
  SELECT p_uid IS NOT NULL AND (
    p_ref IS NULL
    OR btrim(p_ref) = ''
    OR (
      position('..' in p_ref) = 0 AND position('//' in p_ref) = 0 AND position(chr(92) in p_ref) = 0
      AND p_ref LIKE p_uid::text || '/%'
    )
    OR (
      position('..' in p_ref) = 0 AND position(chr(92) in p_ref) = 0
      AND position('//' in substr(p_ref, 9)) = 0
      AND p_ref ~ ('^https://bttnlkmwhorjamzemwda\.supabase\.co/storage/v1/object/(public|sign)/[A-Za-z0-9_-]+/(avatars/)?' || p_uid::text || '/[^?#]+$')
    )
  );
$f$;
REVOKE ALL ON FUNCTION public._own_asset_ref(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._own_asset_ref(text, uuid) TO authenticated, service_role;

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
$function$;
