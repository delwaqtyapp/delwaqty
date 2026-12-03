-- 675: an admin counts as an active admin only while their account is active.
--
-- Live hole, proven on prod 2026-12-03 (read-only checks plus one promotion on a
-- demo account, then restored): _is_active_admin_uid answers true for any
-- users.role='admin' that has an active admin_management row. It never looks at
-- users.account_status or at active sanctions. is_admin(), has_permission() and
-- every _admin_write_scope caller inherit that answer, so:
--
--   * Sanctioning an admin as a MEMBER leaves their admin authority intact. A
--     member sanction sets users.account_status through _enforce_member_status
--     and touches nothing else; only the admin lifecycle removes authority
--     (deactivate_admin sets admin_management.is_active = false, 603/610). The
--     /admin-suspended screen in the app is a client-side redirect, so the
--     server kept authorizing a suspended admin on every admin RPC.
--   * Promoting a suspended member through admin_promote_and_configure_member
--     creates a fresh admin_management row with is_active = true, so a
--     sanctioned account became a working admin immediately. Observed live: a
--     suspended demo account was promoted and then held a real SETTINGS_EDIT
--     grant.
--
-- Pre-image, pinned: the live prod body was read by the security reviewer on
-- 2026-12-03 - prosrc md5 fcc1ed7d21b57dd2d3494c9d545b86ee, length 325. That
-- text reproduces byte-for-byte from 000_baseline, so the pre-image here is
-- confirmed identical to production and not merely assumed. The gate below
-- aborts on any drift, so this file can never patch a body it was not written
-- against.
--
-- Fix: the admin branch also requires users.account_status = 'active'. Exactly
-- 'active', so a 'restricted' admin loses admin authority too. Reason: warning
-- and fine sanctions both map to 'restricted' (_sanction_status_for), so a
-- restricted admin is an admin who has been formally warned or fined by another
-- admin - the person under sanction would otherwise keep every admin power and
-- the sanction would be cosmetic. 'restricted' is deliberately soft elsewhere
-- (614 lets restricted accounts keep driver operations, decision 2026-12-02),
-- but admin authority is authority over other people's accounts and platform
-- settings, not a personal capability, so it fails closed. If the owner ever
-- wants a softer rule it is one line: IN ('active', 'restricted').
--
-- The owner branch is deliberately left unconditional. The owner is the single
-- account that must never be locked out of their own platform, and every other
-- owner check (is_owner_uid, the owner short-circuit in has_permission) already
-- treats them as absolute; adding a status gate there would turn one bad status
-- value into a platform-wide lockout with no way back in. Other layers already
-- refuse a suspended account on their own and stay untouched - _cashier_actor
-- refuses a suspended owner (471 pins it) and _approved_app_channels hides a
-- suspended admin (389) - so this immunity is about admin authorization only.
--
-- Divergence kept on purpose: a suspended admin keeps admin_management.is_active
-- = true. The two switches mean different things - is_active is the admin
-- lifecycle (deactivate/reactivate, 603/610, which stores role_before_deactivation
-- and restores from it), account_status is the member/sanction state. Flipping
-- is_active from the sanction path would destroy the lifecycle state and would
-- have to be undone correctly on restore, so the authorization gate consults
-- both instead. No last-admin or admin-count guard keys off is_active alone:
-- there is no such guard anywhere in the migration set (checked by grep over
-- every migration), so the divergence cannot break one.
--
-- Operational note, once this is live: reactivating an admin does not restore
-- their account status. _admin_exec_reactivate sets admin_management.is_active =
-- true and puts users.role back to 'admin', but never touches
-- users.account_status. So an admin who was sanctioned while deactivated comes
-- back as an active admin row on a suspended or restricted account: the roster
-- shows them as active and this gate refuses every call they make. Whoever
-- restores an admin has to restore the account status in the same pass (the
-- member sanction path, or an account_status update through the owner). The
-- admin panel should show account_status beside the lifecycle state for the same
-- reason; until it does, the two switches can disagree with nothing on screen
-- saying so.
--
-- Blast radius: a restricted, suspended, banned or deactivated admin loses admin
-- authority server-side as soon as this applies - is_admin(), has_permission(),
-- _admin_write_scope(), the approval path and every admin RPC refuse them. That
-- is the intent, and it is what the app already tells the user their sanction
-- means. Nothing else moves: no table, policy, grant or ACL changes, and the
-- function keeps its signature, SECURITY DEFINER flag, search_path and EXECUTE
-- grants. The /admin-suspended page makes no RPC calls, so a suspended admin
-- still reaches it and can sign out. Live state when this was written: one
-- active admin and the owner, so no existing account changes behaviour.
--
-- What this does NOT do: it does not make the promote path refuse a suspended
-- member. The promotion still succeeds and still writes its grant; the account
-- simply has no authority until it is active again. That keeps the fix at the
-- one authorization gate instead of duplicating the rule in every writer, and
-- the test pins both halves.
--
-- Rollback: supabase/rollback/675_admin_authority_requires_active_account_rollback.sql
-- restores the unguarded body, gated on the same way back. No top-level
-- BEGIN/COMMIT here (the applier wraps the batch).

DO $apply$
DECLARE
  v_oid oid := 'public._is_active_admin_uid(uuid)'::regprocedure;
  v_src text;
  -- The body installed below, pinned by md5. Computed from this file's own text
  -- with the same extraction that reproduced the live pre-image md5, so a
  -- mismatch means the installed prosrc is not the text reviewed here.
  c_new_md5 constant text := 'f9c2dff0658779ce82ac03816ffd6e0e';
  v_new text := $fn$CREATE OR REPLACE FUNCTION public._is_active_admin_uid(p_uid uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $body$
BEGIN
  RETURN EXISTS (
    SELECT 1 FROM public.users u
    WHERE u.id = p_uid
      AND (
        -- The owner stays absolute on purpose: one bad status value must never
        -- be able to lock the only account that can fix it.
        u.role = 'owner'
        OR (
          u.role = 'admin'
          -- 675: a restricted, sanctioned, banned or deactivated admin is not
          -- an active admin, whatever admin_management says.
          AND u.account_status = 'active'
          AND EXISTS (
            SELECT 1 FROM public.admin_management m
            WHERE m.admin_id = u.id AND m.is_active
          )
        )
      )
  );
END;
$body$;$fn$;
BEGIN
  IF to_regprocedure('public._is_active_admin_uid(uuid)') IS NULL THEN
    RAISE EXCEPTION '675: _is_active_admin_uid is missing';
  END IF;
  v_src := (SELECT prosrc FROM pg_proc WHERE oid = v_oid);

  -- Re-runnable, on the body hash rather than on a string in the text: a body
  -- that merely mentions account_status (a comment, a half-applied edit) still
  -- has to pass the A0 drift gate below.
  IF md5(v_src) = c_new_md5 THEN
    RAISE NOTICE '675: already applied';
    RETURN;
  END IF;

  -- A0: the body is the live pre-image this file was written against.
  IF md5(v_src) <> 'fcc1ed7d21b57dd2d3494c9d545b86ee' OR length(v_src) <> 325 THEN
    RAISE EXCEPTION '675 A0: _is_active_admin_uid drifted from the pinned live body (md5 %, length %; expected fcc1ed7d21b57dd2d3494c9d545b86ee / 325); review by hand',
      md5(v_src), length(v_src);
  END IF;
  IF position('public.admin_management m' in v_src) = 0
     OR position('u.role = ''owner''' in v_src) = 0
     OR position('u.role = ''admin''' in v_src) = 0 THEN
    RAISE EXCEPTION '675 A0: the pinned body lost a branch; review by hand';
  END IF;

  EXECUTE v_new;

  -- Postchecks on the installed body.
  v_src := (SELECT prosrc FROM pg_proc WHERE oid = v_oid);
  IF md5(v_src) <> c_new_md5 THEN
    RAISE EXCEPTION '675 postcheck: installed body md5 % is not the reviewed body %', md5(v_src), c_new_md5;
  END IF;
  IF position('account_status = ''active''' in v_src) = 0 THEN
    RAISE EXCEPTION '675 postcheck: the status gate did not land';
  END IF;
  IF position('u.role = ''owner''' in v_src) = 0 THEN
    RAISE EXCEPTION '675 postcheck: the owner branch is gone';
  END IF;
  IF position('public.admin_management m' in v_src) = 0 THEN
    RAISE EXCEPTION '675 postcheck: the admin_management check is gone';
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = v_oid) THEN
    RAISE EXCEPTION '675 postcheck: _is_active_admin_uid is no longer SECURITY DEFINER';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p
     WHERE p.oid = v_oid
       AND p.proconfig IS NOT NULL
       AND EXISTS (SELECT 1 FROM unnest(p.proconfig) c WHERE c LIKE 'search_path=%public%')
  ) THEN
    RAISE EXCEPTION '675 postcheck: search_path hardening is gone';
  END IF;
  -- The ACL is unchanged by CREATE OR REPLACE; verify it did not move anyway.
  IF NOT has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '675 postcheck: authenticated lost EXECUTE on _is_active_admin_uid';
  END IF;
  IF has_function_privilege('anon', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '675 postcheck: anon can execute _is_active_admin_uid';
  END IF;
END
$apply$;
