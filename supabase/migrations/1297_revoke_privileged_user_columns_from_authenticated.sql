-- 1297: the privileged columns on public.users stop being writable by `authenticated`.
--
-- NUMBERING RULE (1290's header, main's ruling of 2026-12-09): a migration number is the highest of
-- the tree top and production's applied high-water, plus one, skipping every number already claimed
-- by a pushed file on an open PR. At authoring: origin/master at 30817523f has tree top 1296
-- (1296_sequence_client_privilege_scope), production's high-water is 1290, no open PR carries a 1297
-- path (checked across all 100 open PRs), and 1298, 1299, 1300 and 1301 are already claimed by
-- #1624, #1626, #1648 and #1651. So 1297 is this file, and a rebase must not renumber it.
--
-- WHAT WAS MEASURED (production, read-only, 2026-12-10 09:02:25Z, pid 3029699)
--
--   public.users: relrowsecurity = true, relforcerowsecurity = false.
--   `authenticated` holds table-level UPDATE, and column-level UPDATE on 34 columns, including
--   role, role_key, user_type, account_status, status, verification_status, verified_badge,
--   verified_badge_by, verified_badge_at, id, created_at and refusal_count.
--   The only policy that lets a user write their own row is
--     "Users can update own profile"  PERMISSIVE {public} UPDATE qual=(auth.uid() = id) with_check=NULL
--   so RLS alone permits a user to UPDATE their own row, every column of it.
--
-- WHAT ACTUALLY STOPS THE ESCALATION TODAY
--
-- A BEFORE INSERT OR UPDATE trigger, public.users_guard_account_fields, raises
--   'Role is managed by the admin lifecycle RPCs'
-- when current_user is `authenticated` or `anon` and NEW.role differs from OLD.role, and does the
-- same for account_status, user_type, status, role_key, region_id, verification_status, phone,
-- phone_verified_at, contact_phone, email, refusal_count, rejection_reason and the document urls.
-- users_guard_verified_badge covers the badge columns.
--
-- So the closure is one trigger deep. The grant it guards is unusable by the app: nothing in lib/
-- sends any of these columns. A grant nobody may use is attack surface with no function, and the
-- day the trigger is dropped, renamed, or bypassed by a path running as another role, the escalation
-- is immediate. This file makes the closure two independent things instead of one.
--
-- THIS FINISHES 797, IT DOES NOT START HERE
--
-- 797_users_insert_guard took the INSERT half of this same hole: it dropped "Users can insert own
-- profile" and the INSERT grant, and extended users_guard_account_fields to BEFORE INSERT OR UPDATE,
-- after verifying the live body on 2026-12-05. It left the UPDATE half to the trigger. The reviewer's
-- reading of the escalation rests on that being the body production runs, and it is: on 2026-12-10
-- production's md5(prosrc) for users_guard_account_fields is 098b86765b44c5b65cde6da2782088b9,
-- which is exactly the md5 797 pins for its own post-797 body (and its trigger definition is
-- BEFORE INSERT OR UPDATE ON public.users, the shape 797's gate requires). So the guard is the repo's
-- version, and this revoke is the second half of a job 797 already opened rather than a new theory
-- about the table.
--
-- WHAT THIS DOES
--
-- REVOKE UPDATE (role, role_key, user_type, account_status, status, verification_status,
--                verified_badge, verified_badge_at, verified_badge_by, id, created_at,
--                refusal_count) ON public.users FROM authenticated;
--
-- verified_badge_at is in the list although the instruction named the columns without it: the badge
-- trigger refuses it, so it belongs with the rest. Everything else is exactly the list given.
-- `service_role` and `postgres` keep their grants: the admin RPCs run through them, and a revoke
-- that broke the owner's own console would be a hardening that costs more than it buys.
--
-- WHAT CHANGES FOR A CLIENT (the part that can break an app, stated rather than discovered)
--
-- Column privileges are checked per column NAMED in the statement, not per column CHANGED. An UPDATE
-- that mentions a revoked column now fails with 42501 even when it writes the value it already had.
-- The trigger tolerated that case; this does not. Checked in the tree at 7dcf2d14b, every profile
-- write in lib/ names only full_name, username, avatar_url, id_card_url, profile_photo_url, language
-- or is_biometric_enabled:
--   lib/features/customer/profile/presentation/pages/edit_profile_page.dart:82  full_name, username
--   lib/features/customer/profile/presentation/widgets/avatar_picker.dart:74     avatar_url
--   lib/features/_shared/auth/presentation/pages/pending_verification_page.dart:149
--                                                                              id_card_url,
--                                                                              profile_photo_url
--   lib/data/repositories/user_repository_impl.dart:118                          language
--   lib/data/repositories/auth_repository_impl.dart:496                          is_biometric_enabled
-- None of them is revoked, so the app's own path is unaffected. A client that sends a whole user
-- object back would break, and that is the intended outcome: it was writing columns it may not write.
--
-- DEPENDENCY, ASSERTED RATHER THAN ASSUMED
--
-- This file refuses to narrow the grant if users_guard_account_fields is absent, and refuses if any
-- named column is absent. Narrowing the grant while the guard is missing would leave the table in a
-- state neither layer expected.
--
-- No top-level BEGIN/COMMIT: the applier wraps this file in one transaction with the registry insert.
-- REVERSIBLE: supabase/rollback/1297_revoke_privileged_user_columns_from_authenticated_rollback.sql
-- re-grants the same list, which restores the pre-migration state exactly because no trigger, policy
-- or row is touched here.

DO $1297$
DECLARE
  v_cols text[] := ARRAY[
    'role', 'role_key', 'user_type', 'account_status', 'status', 'verification_status',
    'verified_badge', 'verified_badge_at', 'verified_badge_by', 'id', 'created_at',
    'refusal_count'
  ];
  v_missing text[];
  v_still text[];
BEGIN
  -- The role does not exist on a local stack or on a database that never had Supabase's roles. That
  -- is the normal state off production, not an error: skip with a notice, the way 1260 does.
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    RAISE NOTICE '1297: role authenticated does not exist here; nothing to revoke';
    RETURN;
  END IF;

  SELECT array_agg(c) INTO v_missing
    FROM unnest(v_cols) c
   WHERE NOT EXISTS (
           SELECT 1 FROM pg_attribute a
            WHERE a.attrelid = 'public.users'::regclass
              AND a.attname = c
              AND a.attnum > 0
              AND NOT a.attisdropped);
  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION '1297: public.users has no column(s) %; the grant list is out of date with the table', v_missing;
  END IF;

  IF NOT EXISTS (
       SELECT 1
         FROM pg_trigger t
         JOIN pg_class c ON c.oid = t.tgrelid
        WHERE c.oid = 'public.users'::regclass
          AND t.tgname = 'users_guard_account_fields'
          AND NOT t.tgisinternal) THEN
    RAISE EXCEPTION '1297: users_guard_account_fields is not on public.users; the column revoke is the second layer of this closure and will not be applied while the first is missing';
  END IF;

  EXECUTE format('REVOKE UPDATE (%s) ON public.users FROM authenticated', array_to_string(v_cols, ', '));

  SELECT array_agg(c) INTO v_still
    FROM unnest(v_cols) c
   WHERE has_column_privilege('authenticated', 'public.users', c, 'UPDATE');
  IF v_still IS NOT NULL THEN
    RAISE EXCEPTION '1297: authenticated can still UPDATE column(s) % after the revoke', v_still;
  END IF;

  RAISE NOTICE '1297: revoked UPDATE on % privileged column(s) of public.users from authenticated; the guard trigger is present', array_length(v_cols, 1);
END $1297$;
