-- 1297 test: `authenticated` cannot write the privileged columns of public.users, and the app's
-- profile-edit path still works afterwards.
--
-- Red before 1297, green after, and the reason is named. Before the revoke, an UPDATE that names a
-- privileged column but leaves its value unchanged passes the guard trigger (it compares OLD to NEW)
-- and succeeds, so the first ASSERT below fires. After the revoke, the column-privilege check refuses
-- the statement with 42501 before any trigger runs.
--
-- The positive control is the real app path, read out of the tree at 7dcf2d14b. The columns a client
-- actually writes are full_name and username (edit_profile_page.dart:82), avatar_url
-- (avatar_picker.dart:74), id_card_url and profile_photo_url (pending_verification_page.dart:149),
-- language (user_repository_impl.dart:118) and is_biometric_enabled (auth_repository_impl.dart:496).
-- None of them is revoked. The urls are shaped the way public._own_asset_ref accepts them,
-- '<uid>/<folder>/<file>', because users_guard_account_fields refuses a url that does not point at
-- the user's own upload, and that refusal would otherwise be mistaken for this revoke.
--
-- No pgTAP: plain ASSERT, the same idiom as 1290's test. One transaction, rolled back at the end, so
-- the database is unchanged afterwards.
--
-- Run: psql -v ON_ERROR_STOP=1 -f supabase/tests/1297_revoke_privileged_user_columns_test.sql

BEGIN;

CREATE TEMP TABLE zz1297 ON COMMIT DROP AS
SELECT gen_random_uuid() AS me, gen_random_uuid() AS other;

INSERT INTO auth.users(id, email)
SELECT me, 'zz1297.me@example.invalid' FROM zz1297
UNION ALL SELECT other, 'zz1297.other@example.invalid' FROM zz1297;

INSERT INTO public.users(id, email, role, user_type, verification_status, username, account_status)
SELECT me, 'zz1297.me@example.invalid', 'customer', 'customer', 'approved', 'zz1297me', 'active' FROM zz1297
UNION ALL
SELECT other, 'zz1297.other@example.invalid', 'customer', 'customer', 'approved', 'zz1297other', 'active' FROM zz1297
ON CONFLICT (id) DO NOTHING;

-- ── Fixture: two ordinary customers, and the ids stashed where a role switch can still read them ──
DO $fx$
DECLARE
  v_n int;
BEGIN
  SELECT count(*) INTO v_n
    FROM public.users u
    JOIN zz1297 z ON u.id IN (z.me, z.other)
   WHERE u.role = 'customer'
     AND u.account_status = 'active';
  IF v_n <> 2 THEN
    RAISE EXCEPTION '1297 fixture: % of 2 fixture rows are active customers; the test would be testing the wrong rows', v_n;
  END IF;

  -- authenticated cannot read a temp table, so the ids travel as transaction-local settings.
  PERFORM set_config('zz1297.me', (SELECT me::text FROM zz1297), true);
  PERFORM set_config('zz1297.other', (SELECT other::text FROM zz1297), true);
END $fx$;

-- ── 1. Every privileged column is refused to a user editing their own row ─────────────────────────
-- Each statement sets the column to the value it already holds. That is the case the trigger
-- tolerates and the grant does not, so this section is also the statement of the behaviour change.
SET LOCAL ROLE authenticated;

DO $claims$
BEGIN
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', current_setting('zz1297.me'), 'role', 'authenticated')::text,
    true);
END $claims$;

DO $refuse$
DECLARE
  v_cols text[] := ARRAY[
    'role', 'role_key', 'user_type', 'account_status', 'status', 'verification_status',
    'verified_badge', 'verified_badge_at', 'verified_badge_by', 'id', 'created_at',
    'refusal_count'
  ];
  v_me uuid := auth.uid();
  v_refused int := 0;
  c text;
BEGIN
  IF v_me IS NULL THEN
    RAISE EXCEPTION '1297: auth.uid() is null; the claims fixture did not take, so nothing below would be a client write';
  END IF;
  IF v_me::text IS DISTINCT FROM current_setting('zz1297.me') THEN
    RAISE EXCEPTION '1297: auth.uid() is % and the fixture row is %', v_me, current_setting('zz1297.me');
  END IF;

  FOREACH c IN ARRAY v_cols LOOP
    BEGIN
      EXECUTE format(
        'UPDATE public.users SET %I = (SELECT %I FROM public.users WHERE id = %L) WHERE id = %L',
        c, c, v_me, v_me);
      RAISE EXCEPTION '1297: authenticated UPDATED public.users.% (to the value it already had); expected 42501', c
        USING ERRCODE = 'assert_failure';
    EXCEPTION
      WHEN insufficient_privilege THEN
        v_refused := v_refused + 1;
      WHEN assert_failure THEN
        RAISE;
      WHEN others THEN
        -- A CHECK violation or a trigger refusal is not this revoke. Say which column and which error
        -- rather than counting it as a pass.
        RAISE EXCEPTION '1297: updating public.users.% failed with % (%) - only a column-privilege refusal counts here',
          c, SQLSTATE, SQLERRM;
    END;
  END LOOP;

  IF v_refused <> array_length(v_cols, 1) THEN
    RAISE EXCEPTION '1297: % of % privileged columns were refused', v_refused, array_length(v_cols, 1);
  END IF;
  RAISE NOTICE '1297: all % privileged columns refused to authenticated', v_refused;
END $refuse$;

-- ── 2. The profile-edit path still works: a user changes their name and avatar ────────────────────
DO $profile$
DECLARE
  v_me uuid := auth.uid();
  v_row public.users;
BEGIN
  UPDATE public.users
     SET full_name           = 'zz1297 Name',
         username            = 'zz1297me2',
         avatar_url          = v_me::text || '/avatars/zz1297.png',
         language            = 'ar',
         is_biometric_enabled = true,
         id_card_url         = v_me::text || '/id/zz1297.png',
         profile_photo_url   = v_me::text || '/photos/zz1297.png'
   WHERE id = v_me;
  IF NOT FOUND THEN
    RAISE EXCEPTION '1297: the profile edit matched no row, so it proves nothing about the app path';
  END IF;

  SELECT * INTO v_row FROM public.users WHERE id = v_me;
  IF v_row.full_name IS DISTINCT FROM 'zz1297 Name' THEN
    RAISE EXCEPTION '1297: full_name did not change; the revoke broke the profile-edit path';
  END IF;
  IF v_row.username IS DISTINCT FROM 'zz1297me2' THEN
    RAISE EXCEPTION '1297: username did not change; the revoke broke the profile-edit path';
  END IF;
  IF v_row.avatar_url IS DISTINCT FROM v_me::text || '/avatars/zz1297.png' THEN
    RAISE EXCEPTION '1297: avatar_url did not change (%); the revoke broke the profile-edit path', v_row.avatar_url;
  END IF;
  IF v_row.language IS DISTINCT FROM 'ar' THEN
    RAISE EXCEPTION '1297: language did not change (%)', v_row.language;
  END IF;
  IF v_row.is_biometric_enabled IS DISTINCT FROM true THEN
    RAISE EXCEPTION '1297: is_biometric_enabled did not change';
  END IF;
  IF v_row.id_card_url IS DISTINCT FROM v_me::text || '/id/zz1297.png'
     OR v_row.profile_photo_url IS DISTINCT FROM v_me::text || '/photos/zz1297.png' THEN
    RAISE EXCEPTION '1297: the document urls did not change';
  END IF;
  RAISE NOTICE '1297: the profile-edit path (name, username, avatar, language, biometrics, documents) still works';
END $profile$;

-- ── 3. A client that posts the whole user object back is refused, and nothing lands ───────────────
DO $whole$
DECLARE
  v_me uuid := auth.uid();
  v_name text;
BEGIN
  BEGIN
    EXECUTE format($sql$UPDATE public.users SET full_name = 'zz1297 SHOULD NOT LAND', role = role WHERE id = %L$sql$, v_me);
    RAISE EXCEPTION '1297: an UPDATE naming role next to full_name was accepted; a client posting a whole user object still writes privileged columns'
      USING ERRCODE = 'assert_failure';
  EXCEPTION
    WHEN insufficient_privilege THEN
      NULL;
    WHEN assert_failure THEN
      RAISE;
  END;

  SELECT full_name INTO v_name FROM public.users WHERE id = v_me;
  IF v_name = 'zz1297 SHOULD NOT LAND' THEN
    RAISE EXCEPTION '1297: the refused statement still changed full_name; it is not atomic';
  END IF;
END $whole$;

-- ── 4. The revoke did not reach the admin path: service_role can still set role ───────────────────
RESET ROLE;

DO $svc$
DECLARE
  v_role text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
    RAISE NOTICE '1297: no service_role here; the admin-path half of this test is skipped';
    RETURN;
  END IF;
  EXECUTE 'SET LOCAL ROLE service_role';
  UPDATE public.users SET role = 'driver'
   WHERE id = current_setting('zz1297.other')::uuid
  RETURNING role INTO v_role;
  EXECUTE 'RESET ROLE';
  IF v_role IS DISTINCT FROM 'driver' THEN
    RAISE EXCEPTION '1297: service_role could not set role (%); the revoke over-reached and would break the admin RPCs', v_role;
  END IF;
  RAISE NOTICE '1297: service_role still sets role on another user''s row';
END $svc$;

RESET ROLE;

ROLLBACK;
