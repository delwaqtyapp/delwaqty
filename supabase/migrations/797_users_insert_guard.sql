-- Migration 797: close the client INSERT path into public.users and guard it at INSERT time.
--
-- FINDING (security review 2026-12-05 EET, live prod, read-only probes):
--   public.users carried an INSERT policy "Users can insert own profile"
--   (TO public, WITH CHECK (auth.uid() = id)) plus table-level INSERT for
--   authenticated, while the only column guard on the table,
--   users_guard_account_fields, is BEFORE UPDATE only. A JWT for a uid with no
--   public.users row could therefore insert itself with role='owner',
--   account_status='active' — verified live:
--     BEGIN; SET LOCAL ROLE authenticated; claims sub=<uuid with no row>;
--     INSERT INTO public.users(id, role, full_name, email, account_status,
--                             user_type)
--     VALUES(<uuid>,'owner','x','x@y.z','active','customer');
--     SELECT role||'/'||account_status  ->  owner/active   (no exception)
--   and _is_owner_uid() is only "EXISTS(... role='owner')", so that row is the
--   owner and unlocks every owner-gated RPC.
--   Nothing legitimate uses the path: no Dart/C# call site inserts into
--   public.users, handle_new_user() is SECURITY DEFINER (AFTER INSERT ON
--   auth.users) and writes as the table owner, and every admin/role change goes
--   through _admin_exec_role / create_admin_account.
--
-- LIVE PRE-IMAGE (Management API, 2026-12-05 14:20 EET):
--   policy : "Users can insert own profile" INSERT {public} CHECK (auth.uid() = id)
--   acl    : {postgres=arwdDxtm,anon=r,authenticated=arwdxtm,service_role=arwdDxtm}
--   trigger: CREATE TRIGGER users_guard_account_fields BEFORE UPDATE ON public.users
--   fn     : users_guard_account_fields() len 3917, md5(prosrc)
--            9e9cc22894ef2f677e35a43de1dfd6d1, md5(pg_get_functiondef)
--            eb5c1636164ce9f919f20bbb9475fcab, SECURITY INVOKER,
--            search_path=public
--
-- This migration does both halves, because either alone is fragile:
--   1. removes the INSERT policy and the INSERT grant (the path itself);
--   2. extends the guard to BEFORE INSERT OR UPDATE and forces every
--      authority-bearing column to its signup default for client inserts
--      (the belt that survives a future delete path or a grant regression).
--
-- Rollback: supabase/rollback/797_users_insert_guard_rollback.sql
-- Security reviewer GO is required before this is applied to prod.

-- ── Pre-image gate ───────────────────────────────────────────────────────────
DO $gate$
DECLARE
  v_md5 text;
  v_trg text;
BEGIN
  SELECT md5(p.prosrc) INTO v_md5
    FROM pg_proc p
   WHERE p.oid = 'public.users_guard_account_fields()'::regprocedure;
  -- Already applied: the 797 body is in place. Everything below is
  -- idempotent (DROP IF EXISTS / REVOKE / CREATE OR REPLACE), so a second
  -- apply is a no-op instead of an abort.
  IF v_md5 = '098b86765b44c5b65cde6da2782088b9' THEN
    RETURN;
  END IF;
  IF v_md5 IS DISTINCT FROM '9e9cc22894ef2f677e35a43de1dfd6d1' THEN
    RAISE EXCEPTION '797 abort: users_guard_account_fields drifted from the pinned live body (md5 %); re-pin before applying', coalesce(v_md5, '<missing>');
  END IF;

  SELECT pg_get_triggerdef(t.oid) INTO v_trg
    FROM pg_trigger t
   WHERE t.tgrelid = 'public.users'::regclass
     AND t.tgname = 'users_guard_account_fields';
  IF v_trg IS NULL OR v_trg NOT LIKE '%BEFORE UPDATE ON%' THEN
    RAISE EXCEPTION '797 abort: users_guard_account_fields is not the pinned BEFORE UPDATE trigger (%)', coalesce(v_trg, '<missing>');
  END IF;
END
$gate$;

-- ── 1. Remove the client INSERT path ─────────────────────────────────────────
DROP POLICY IF EXISTS "Users can insert own profile" ON public.users;
REVOKE INSERT ON TABLE public.users FROM authenticated, anon, PUBLIC;

-- ── 2. Guard the INSERT path too ─────────────────────────────────────────────
-- The UPDATE half below is the pre-797 body, unchanged. The INSERT half is new:
-- a client insert may only ever create the same customer row handle_new_user()
-- creates, whatever the client asked for. It runs before the auth.uid() null
-- check, so an unauthenticated insert cannot carry a role either.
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
