-- Migration 1357: the client branch of users_guard_account_fields is decided by
-- current_user alone, not by whether a JWT subject is present.
--
-- FINDING (security review 2026-12-10 EET, read-only, tree ef66b535a):
--   users_guard_account_fields() is the only thing standing between a client and
--   public.users.role on the UPDATE path. It opens its UPDATE half with
--
--       if auth.uid() is null then
--         return NEW;
--       end if;
--
--   and only then asks whether current_user is authenticated or anon. A request
--   that reaches this table as `authenticated` with no subject therefore skips
--   every check in the function. What stops it today is not the trigger but the
--   shape of the policies on public.users: the two UPDATE policies are
--   "Users can update own profile" USING (auth.uid() = id) (baseline:19992) and
--   users_update_admin USING (is_admin()) (362:71), and is_admin() is itself
--   auth.uid()-based (is_admin() = _is_active_admin_uid(auth.uid())), so a
--   subjectless UPDATE matches no row and the trigger never fires.
--
--   That is an accident of policy shape, not a guard. role='owner' is what
--   _is_owner_uid() reads - `EXISTS (SELECT 1 FROM public.users WHERE id = p_uid
--   AND role = 'owner')` - and every owner gate in the schema sits on it, so the
--   first policy on this table that stops keying on auth.uid() (a service-account
--   row, a USING (true) debug policy, a policy keyed on a session GUC) turns that
--   early return into the whole escalation.
--
-- WHAT CHANGES: the UPDATE half asks current_user alone. authenticated and anon
--   raise on a protected column whether or not a subject is present. Definer
--   paths are untouched: a SECURITY DEFINER function runs as its owner, so
--   current_user is postgres and the branch is skipped exactly as before, which
--   is what keeps the admin lifecycle RPCs (_admin_exec_role and friends) working.
--   The INSERT half already decided on current_user and is unchanged.
--
-- NUMBER: 1357, not 1345. The keeper's ledger has 1345 reserved to the money
--   chain (reserved 17:46, corrected 18:45) and origin/lane/1344-refusal-reason-model
--   already carries 1345_pay_my_delivery_debt.sql.
--
-- Rollback: supabase/rollback/1357_users_guard_client_branch_rollback.sql
-- Security reviewer GO is required before this is applied to prod.

-- ── Pre-image gate ───────────────────────────────────────────────────────────
DO $gate$
DECLARE
  v_md5 text;
  v_len int;
  v_trg text;
BEGIN
  SELECT md5(p.prosrc), length(p.prosrc) INTO v_md5, v_len
    FROM pg_proc p
   WHERE p.oid = 'public.users_guard_account_fields()'::regprocedure;
  -- Already applied: the 1357 body is in place. Everything below is idempotent,
  -- so a second apply is a no-op instead of an abort.
  IF v_md5 = '74fe1bd1c477456bf1f8466110269bd1' THEN
    RETURN;
  END IF;
  IF v_md5 IS DISTINCT FROM '098b86765b44c5b65cde6da2782088b9' OR v_len IS DISTINCT FROM 4811 THEN
    RAISE EXCEPTION '1357 abort: users_guard_account_fields drifted from the pinned 797 body (live md5 %, length %); re-pin before applying', coalesce(v_md5,'<missing>'), coalesce(v_len::text,'<missing>');
  END IF;
  SELECT pg_get_triggerdef(t.oid) INTO v_trg
    FROM pg_trigger t
   WHERE t.tgrelid = 'public.users'::regclass
     AND t.tgname = 'users_guard_account_fields';
  IF v_trg IS NULL OR v_trg NOT LIKE '%BEFORE INSERT OR UPDATE ON%' THEN
    RAISE EXCEPTION '1357 abort: users_guard_account_fields is not the pinned BEFORE INSERT OR UPDATE trigger (%)', coalesce(v_trg,'<missing>');
  END IF;
END
$gate$;

-- ── The body ─────────────────────────────────────────────────────────────────
-- Identical to 797's body except for the UPDATE half's opening, so the diff this
-- migration makes to a live database is one branch, not a rewrite.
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

  -- 1357: the client branch is decided by current_user alone. It used to sit
  -- behind `if auth.uid() is null then return NEW`, so a request that reached
  -- this table as `authenticated` with no subject skipped every check below,
  -- and only RLS stood between it and users.role. RLS covers that today because
  -- every policy on public.users keys on auth.uid() (own row) or is_admin()
  -- (which is auth.uid()-based), so a subjectless request matches no row. The
  -- guard must not depend on every future policy on this table remembering to
  -- key on auth.uid(): the moment one does not, the column that decides every
  -- owner gate in the schema is writable by whoever sends that request.
  -- Definer paths are unaffected: they run as the function owner, not as
  -- authenticated or anon, so they take the same branch they took before.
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

-- ── Postcheck ────────────────────────────────────────────────────────────────
DO $post$
DECLARE
  v_def text;
  v_exec text;
  v_md5 text;
BEGIN
  SELECT pg_get_functiondef(p.oid), md5(p.prosrc) INTO v_def, v_md5
    FROM pg_proc p
   WHERE p.oid = 'public.users_guard_account_fields()'::regprocedure;
  IF v_md5 IS DISTINCT FROM '74fe1bd1c477456bf1f8466110269bd1' THEN
    RAISE EXCEPTION '1357 postcheck: the body did not land (md5 %)', coalesce(v_md5,'<missing>');
  END IF;
  -- The early return is what this migration exists to remove, and a later
  -- redefinition that puts it back must not pass silently. Comments are stripped
  -- first: this body's own comment quotes the construct it replaced, so a
  -- postcheck that greps the raw definition fails on the very body it installed.
  v_exec := regexp_replace(v_def, '--[^' || chr(10) || ']*', '', 'g');
  IF position('if auth.uid() is null then' in v_exec) > 0 THEN
    RAISE EXCEPTION '1357 postcheck: the auth.uid() early return is still in the executable body';
  END IF;
  IF position('if current_user in (''authenticated'', ''anon'') then' in v_def) = 0 THEN
    RAISE EXCEPTION '1357 postcheck: the client branch is missing from the body';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger t
     WHERE t.tgrelid = 'public.users'::regclass
       AND t.tgname = 'users_guard_account_fields'
       AND t.tgenabled <> 'D'
  ) THEN
    RAISE EXCEPTION '1357 postcheck: users_guard_account_fields is not an enabled trigger on public.users';
  END IF;
END
$post$;
