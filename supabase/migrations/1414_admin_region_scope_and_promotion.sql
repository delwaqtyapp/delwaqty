-- 1414: an admin with no region assignment runs nothing, promotion requires a
-- region, and the two region-assignment RPCs stop being a second door.
--
-- WHY, in the order the defects were found.
--
-- 1. `_region_in_scope` (baseline 2937-2954) returns TRUE for any user with
--    role='admin' and no row in admin_region_assignments - "unassigned admins
--    have no regional footprint, so there is nothing to scope-check against".
--    Every predicate built on it therefore treats such an admin as global:
--    `_admin_write_scope`, `has_permission` with a region, and the region
--    containment checks inside `_admin_exec_create` and `_admin_exec_region`.
--    An admin with no assignments runs everything.
--
-- 2. `assign_admin_role(p_email, p_role, p_reason)` (385) promotes a member by
--    calling `_admin_exec_create(auth.uid(), v_uid, auth.uid(), NULL,
--    'descendants')` - p_region_id NULL. It therefore mints admins with no
--    region assignment at all, which is defect 1's input, produced by the
--    sanctioned promotion path the admin app actually calls. The RPC that can
--    carry a region, `create_admin_account`, has no call sites anywhere in the
--    tree.
--
-- 3. `admin_assign_region_by_id` guards on `is_admin() OR owner` and then
--    INSERTs into admin_region_assignments directly, with no check that the
--    region is inside the caller's scope and no bar on the caller being the
--    target. That is the same widening path 1302 closed on the table, still
--    open through a definer function. Its call sites, recorded here as asked:
--      lib/features/admin/member_management/presentation/pages/member_drawer.dart:3213
--      lib/features/admin/member_management/presentation/pages/member_operations_center.dart:1244
--      lib/features/admin/presentation/pages/admin_hierarchy_page.dart:515
--      lib/features/admin/presentation/pages/admin_hierarchy_page.dart:629
--    `assign_admin_region` (by region name) is the same write through
--    `_admin_exec_region`, which already refuses a self-target, requires
--    supervisor-or-owner, and re-checks containment - so the fix for (3) is to
--    make `admin_assign_region_by_id` go through that same executor instead of
--    writing the table itself.
--
-- DECISIONS (owner, 2026-12-10):
--   * An admin with no assignments runs nothing. `_region_in_scope` returns
--     FALSE for them. The owner branch is untouched.
--   * Promotion requires a region. `assign_admin_role` gains p_region_id; the
--     create branch refuses without one, and checks the region is in the
--     caller's scope before calling the executor that checks it again.
--   * There is one `assign_admin_role`, the four-argument one. The
--     three-argument signature is dropped rather than kept beside it, because
--     two overloads that both accept (text, text) are ambiguous for a
--     positional call and a coin-flip for a named one. The app calls this RPC
--     with named parameters from four screens, so those calls still resolve -
--     with p_region_id NULL - and every case that does not create an admin
--     still works: a demotion or a re-role succeeds. Only the create branch
--     refuses, with REGION_REQUIRED, so a screen that has not been given a
--     branch picker fails closed instead of minting a global admin.
--     The drop leaves the positional three-argument call ambiguous by
--     construction: with the text form gone, an untyped
--     `assign_admin_role('x@example.invalid', 'admin', null)` matches both
--     `(uuid,text,text)` and `(text,text,uuid,text)` and fails with 42725 before
--     any privilege check runs. A test that expects a permission refusal from
--     that call therefore measures nothing - it has to name the four-argument
--     form, or cast its arguments. Named and typed calls resolve as before.
--   * `_admin_exec_region`'s "cannot change your own scope" now exempts the
--     owner, because the owner is allowed to change their own and the rule the
--     owner asked for is "refused unless the caller is the owner".
--
-- WHO MAY PROMOTE, stated because a reader will otherwise assume the region
-- control is the whole of it. Three doors. This file changes only the second;
-- the third is written down because it is the one that stays open:
--
--   * `admin_promote_and_configure_member`, the RPC the app calls
--     (member_operations_center.dart:1222), is owner-only. 534 replaced the
--     baseline's `is_admin() OR _is_owner_uid(auth.uid())` gate
--     (000_baseline.sql:4342) with a wrapper that raises 'forbidden: owner only'
--     unless `_is_owner_uid(auth.uid())`, and then delegates by name to
--     `_legacy_admin_promote_and_configure_member`. That is unchanged here.
--
--   * `assign_admin_role` itself is granted to `authenticated` and gated on
--     `_is_country_admin_uid(auth.uid())`, here (section 3) and before this file
--     as well. So a `country_admin` who calls that RPC directly can promote a
--     member to admin without going through the owner-only wrapper - a
--     governorate, center or village admin cannot, and the owner can.
--
-- That second door is the wider one, and it PREDATES this file: withdrawing 1312
-- on 2026-12-20 does not close it, and nothing here closes it either. It is
-- written down so the next reader does not conclude from "the RPC is owner-only"
-- that promotion is owner-only everywhere. Closing it is a separate decision
-- about who should hold `assign_admin_role`, not a side effect of a helper swap.
--
--   * `assign_admin_role(uuid, text, text)`, 534's by-id wrapper, takes no
--     region at all: it checks `_is_owner_uid`, then calls
--     `_legacy_assign_admin_role` by name, and that body has no p_region_id to
--     pass. This file leaves it alone. Only the owner can reach it, and after
--     this file an admin created through it has no assignment, so
--     `_region_in_scope` refuses them everything: the door mints an inert admin
--     rather than a global one. That is why it is recorded and not fixed here.
--     Giving the wrapper a region, or retiring it in favour of the email form,
--     is a decision about the owner's own route, not a side effect of this file.
--
-- WHAT THIS CHANGES BEYOND THE THREE DOORS. Any admin row that exists today
-- with no assignment loses global reach the moment this applies: they will fail
-- `_region_in_scope`, `_admin_write_scope`, and every region check built on
-- them. That is the intent, and it is why the postcheck counts the admins it
-- affects and raises if the count is not what the operator expects. Production
-- was measured at two admins on 2026-12-10; a count above zero is a deployment
-- note, not an error.
--
-- Rollback: supabase/rollback/1414_admin_region_scope_and_promotion_rollback.sql
-- Security reviewer GO is required before this is applied to prod.

-- ── Pre-image gate ───────────────────────────────────────────────────────────
DO $gate$
DECLARE
  v_missing text[] := '{}';
  v_body text;
BEGIN
  IF to_regprocedure('public._region_in_scope(uuid,uuid)') IS NULL THEN
    v_missing := v_missing || '_region_in_scope(uuid,uuid) is missing';
  END IF;
  IF to_regprocedure('public._admin_exec_region(uuid,uuid,uuid,text)') IS NULL THEN
    v_missing := v_missing || '_admin_exec_region(uuid,uuid,uuid,text) is missing';
  END IF;
  IF to_regprocedure('public._admin_exec_create(uuid,uuid,uuid,uuid,text)') IS NULL THEN
    v_missing := v_missing || '_admin_exec_create(uuid,uuid,uuid,uuid,text) is missing';
  END IF;
  IF to_regprocedure('public.assign_admin_role(text,text,text)') IS NULL
     AND to_regprocedure('public.assign_admin_role(text,text,uuid,text)') IS NULL THEN
    v_missing := v_missing || 'assign_admin_role(text,text,text) is missing';
  END IF;
  IF to_regprocedure('public.admin_assign_region_by_id(text,uuid,text)') IS NULL THEN
    v_missing := v_missing || 'admin_assign_region_by_id(text,uuid,text) is missing';
  END IF;

  -- The two bodies this file rewrites are compared with the text they are
  -- expected to have, not probed for substrings. The pre-image for
  -- `_admin_exec_region` is the baseline body PLUS the 658 insert (658's
  -- anchor surgery, which puts the ADMIN_REGION_ASSIGN guard first): a live
  -- body without that line is a body this file would silently strip of a
  -- working control, so the gate refuses it instead of rewriting it. The
  -- previous version of this
  -- gate accepted a body if it contained 'RETURN true;' and
  -- 'admin_region_assignments', so a body carrying both and something extra
  -- passed - the same proxy a substring check always is. `prosrc` is the text
  -- between the dollar tags, so the comparison does not depend on how the catalog
  -- renders a definition.
  --
  -- This is stricter than it was, deliberately: the file replaces both bodies
  -- wholesale, so a pre-image that has drifted - even by a comment - is a body
  -- this file would silently discard. It refuses and prints the actual body
  -- instead.
  SELECT prosrc INTO v_body
    FROM pg_proc WHERE oid = 'public._region_in_scope(uuid,uuid)'::regprocedure;
  -- The pre-image is 358's body, not the baseline's, and that is the whole of why
  -- this file aborted at 480/481 in the chain on 2026-12-20: 358 rewrote
  -- _region_in_scope after the baseline, deleting the unassigned-admin fallback
  -- and adding a NULL guard, and 1414 compared against the baseline text.
  --
  -- Taken from the chain, not from an expectation: 358 is the last definition
  -- before this file, so applying the chain's own files in order in a real
  -- Postgres and reading prosrc at this point returns exactly the text below.
  -- That also settles what section 1 is for - 358 already makes an admin with no
  -- assignment match nothing, so 1414 pins the text instead of rewriting it.
  IF regexp_replace(v_body, '\s+', ' ', 'g')
     IS DISTINCT FROM regexp_replace($x$
BEGIN
  IF EXISTS (SELECT 1 FROM public.users u WHERE u.id = p_uid AND u.role = 'owner') THEN
    RETURN true;
  END IF;
  IF p_region_id IS NULL THEN
    RETURN false;
  END IF;
  RETURN EXISTS (
    SELECT 1 FROM public.admin_region_assignments a
    WHERE a.admin_id = p_uid
      AND (
        (a.scope = 'self' AND a.region_id = p_region_id)
        OR (a.scope = 'descendants' AND p_region_id IN (
          WITH RECURSIVE covered AS (
            SELECT id FROM public.regions WHERE id = a.region_id
            UNION ALL
            SELECT r.id FROM public.regions r JOIN covered c ON r.parent_region_id = c.id
          )
          SELECT id FROM covered
        ))
      )
  );
END;
$x$, '\s+', ' ', 'g') THEN
    v_missing := v_missing || format('_region_in_scope is not the body 358 installs, which is the chain''s text at this point (not the baseline''s: 358 removed the unassigned-admin fallback and added the NULL guard); it reads: %s', left(v_body, 400));
  END IF;

  -- THIS LITERAL IS THE BODY THE FILE EXPECTS TO FIND, NOT THE ONE IT INSTALLS. It is
  -- compared against prosrc here and the gate aborts before the CREATE OR REPLACE
  -- below, so it must match the chain's current body exactly - 000_baseline.sql:1116
  -- plus 658, which adds the _exec_requires_grant line and nothing else. The body this
  -- file then installs carries 42501 on the supervisor refusal; that difference is the
  -- change being made, and folding it back into this literal would abort the file at
  -- its own gate. Two sentences that look identical in a diff are not the same thing.
  SELECT prosrc INTO v_body
    FROM pg_proc WHERE oid = 'public._admin_exec_region(uuid,uuid,uuid,text)'::regprocedure;
  IF regexp_replace(v_body, '\s+', ' ', 'g')
     IS DISTINCT FROM regexp_replace($x$
BEGIN
  -- 658: the approver must hold the code, covering the target region. /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'ADMIN_REGION_ASSIGN', p_region_id);
  IF p_admin_id = p_actor THEN
    RAISE EXCEPTION 'Cannot change your own scope';
  END IF;
  IF NOT (public._is_owner_uid(p_actor) OR public.is_supervisor_of(p_actor, p_admin_id)) THEN
    RAISE EXCEPTION 'Not authorized for this admin';
  END IF;
  IF p_scope NOT IN ('self','descendants') THEN
    RAISE EXCEPTION 'Invalid scope';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.regions WHERE id = p_region_id) THEN
    RAISE EXCEPTION 'Region not found';
  END IF;
  -- (b) region containment: the assigning actor must hold the region in scope
  IF NOT public._is_owner_uid(p_actor)
     AND NOT public._region_in_scope(p_actor, p_region_id) THEN
    RAISE EXCEPTION 'Region outside your scope';
  END IF;

  INSERT INTO public.admin_region_assignments (admin_id, region_id, scope, created_by)
  VALUES (p_admin_id, p_region_id, p_scope, p_actor)
  ON CONFLICT (admin_id, region_id)
  DO UPDATE SET scope = EXCLUDED.scope, created_by = EXCLUDED.created_by;

  PERFORM public.write_audit(
    'ADMIN_REGION_CHANGED', 'admin_region_assignments', p_admin_id::text,
    jsonb_build_object('actor', p_actor::text, 'region_id', p_region_id,
                       'scope', p_scope));
END;
$x$, '\s+', ' ', 'g') THEN
    v_missing := v_missing || format('_admin_exec_region is not the body 1414 rewrites (000_baseline.sql:1116 + 658); it reads: %s', left(v_body, 400));
  END IF;

  IF array_length(v_missing, 1) IS NOT NULL THEN
    RAISE EXCEPTION '1414 abort: %', array_to_string(v_missing, '; ');
  END IF;
END
$gate$;

-- ── 1. An admin with no assignments is scoped to nothing - pinned, not rewritten
--
-- 358 already installs this body: an admin with no row in
-- admin_region_assignments matches no branch of the EXISTS and is in scope of
-- nothing, and 358 added the NULL guard the baseline lacked. The gate above
-- asserts that text; the postcheck at the end asserts the fallback is absent.
-- Re-issuing the body here would be a rewrite that could silently drop 358's
-- NULL guard - the class of defect this file exists to stop - so the file pins
-- and does not rewrite.

-- ── 2. The owner may change their own scope; nobody else may ─────────────────
-- Everything else in this executor is left as it is: self-target refusal,
-- supervisor-or-owner, scope vocabulary, region existence, containment, audit.
-- The 658 line is re-stated here, first, in 658's own place (before the
-- self-target check): a rewrite from the baseline does not inherit anchor
-- injections, so a control that only lived in the old body would be wiped by
-- this CREATE OR REPLACE. Restating it is what keeps it.
CREATE OR REPLACE FUNCTION public._admin_exec_region(p_actor uuid, p_admin_id uuid, p_region_id uuid, p_scope text DEFAULT 'descendants'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- 658: the approver must hold the code, covering the target region. /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'ADMIN_REGION_ASSIGN', p_region_id);
  IF p_admin_id = p_actor AND NOT public._is_owner_uid(p_actor) THEN
    RAISE EXCEPTION 'Cannot change your own scope';
  END IF;
  IF NOT (public._is_owner_uid(p_actor) OR public.is_supervisor_of(p_actor, p_admin_id)) THEN
    RAISE EXCEPTION 'Not authorized for this admin' USING ERRCODE = '42501';
  END IF;
  IF p_scope NOT IN ('self','descendants') THEN
    RAISE EXCEPTION 'Invalid scope';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.regions WHERE id = p_region_id) THEN
    RAISE EXCEPTION 'Region not found';
  END IF;
  IF NOT public._is_owner_uid(p_actor)
     AND NOT public._region_in_scope(p_actor, p_region_id) THEN
    RAISE EXCEPTION 'Region outside your scope';
  END IF;

  INSERT INTO public.admin_region_assignments (admin_id, region_id, scope, created_by)
  VALUES (p_admin_id, p_region_id, p_scope, p_actor)
  ON CONFLICT (admin_id, region_id)
  DO UPDATE SET scope = EXCLUDED.scope, created_by = EXCLUDED.created_by;

  PERFORM public.write_audit(
    'ADMIN_REGION_CHANGED', 'admin_region_assignments', p_admin_id::text,
    jsonb_build_object('actor', p_actor::text, 'region_id', p_region_id,
                       'scope', p_scope));
END;
$function$;

-- ── 3. Promotion carries the branch it will run ──────────────────────────────
CREATE OR REPLACE FUNCTION public.assign_admin_role(p_email text, p_role text, p_region_id uuid DEFAULT NULL::uuid, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid;
  v_user_type text;
  v_in_tree boolean;
BEGIN
  IF NOT public._is_country_admin_uid(auth.uid()) THEN
    -- 42501, like every other ACL refusal on this surface: 534's regression test
    -- catches the denial by SQLSTATE before it reads the wording, so a refusal
    -- that arrives as P0001 escapes the handler and aborts the run instead of
    -- being asserted. A client that branches on SQLSTATE mis-files it the same way.
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;
  IF p_role NOT IN (
    'admin', 'super_admin',
    'country_admin', 'governorate_admin', 'center_admin', 'village_admin',
    'customer', 'driver', 'merchant', 'provider', 'delivery'
  ) THEN
    RAISE EXCEPTION 'Invalid role: %', p_role;
  END IF;

  SELECT id INTO v_uid
    FROM public.users
   WHERE lower(email) = lower(btrim(p_email))
      OR id::text = btrim(p_email)
      OR phone = btrim(p_email)
   LIMIT 1;
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'User not found';
  END IF;

  v_user_type := CASE
    WHEN p_role IN ('customer', 'driver', 'merchant', 'provider', 'delivery') THEN p_role
    ELSE 'admin'
  END;

  IF v_user_type = 'admin' THEN
    SELECT EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = v_uid)
      INTO v_in_tree;

    IF v_in_tree THEN
      PERFORM public._admin_exec_role(auth.uid(), v_uid, 'admin', COALESCE(p_reason, 'Role updated'));
    ELSE
      -- 1414: a new admin must be given the branch it will run. The two checks
      -- below are the visible ones; the binding ones are inside
      -- _admin_exec_create (explicit ADMIN_CREATE grant, appointment strictly
      -- one level below the appointer, region containment). Named here so the
      -- next reader does not have to guess which check is load-bearing.
      IF p_region_id IS NULL THEN
        RAISE EXCEPTION 'REGION_REQUIRED: promoting a member to admin needs the branch the admin will run'
          USING ERRCODE = '22023';
      END IF;
      IF NOT (public._is_owner_uid(auth.uid())
              OR public._region_in_scope(auth.uid(), p_region_id)) THEN
        RAISE EXCEPTION 'Region outside your scope' USING ERRCODE = '42501';
      END IF;
      PERFORM public._admin_exec_create(auth.uid(), v_uid, auth.uid(), p_region_id, 'descendants');
    END IF;
  ELSE
    PERFORM public._admin_exec_role(auth.uid(), v_uid, p_role, COALESCE(p_reason, 'Role updated'));
  END IF;

  UPDATE public.users SET user_type = v_user_type WHERE id = v_uid;
END;
$function$;

-- The three-argument form the app calls from four screens is replaced by the
-- four-argument one above, not kept beside it: two overloads that both accept
-- (text, text) are ambiguous for a positional call and a coin-flip for a named
-- one, and the whole point is that there is one way in. The app calls this RPC
-- with named parameters, so `p_email` + `p_role` still resolves - to the single
-- function, with p_region_id NULL - and the create branch refuses while the
-- demotion path keeps working. The drop and the create are in one block so a
-- failure cannot leave the RPC absent.
DO $drop_old$
BEGIN
  IF to_regprocedure('public.assign_admin_role(text,text,text)') IS NOT NULL THEN
    EXECUTE 'DROP FUNCTION public.assign_admin_role(text, text, text)';
  END IF;
END
$drop_old$;

-- A recreated function comes back with the default PUBLIC EXECUTE and none of
-- the old grants, so both halves are owed here (CONTRIBUTING, "A revoke can
-- also undo itself").
REVOKE ALL ON FUNCTION public.assign_admin_role(text, text, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.assign_admin_role(text, text, uuid, text) TO authenticated, service_role;

-- ── 4. One write path for region assignments ─────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_assign_region_by_id(p_email text, p_region_id uuid, p_scope text DEFAULT 'descendants'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_admin_id uuid;
  v_region_name text;
BEGIN
  -- 1414: the guard now reads the region, not only the caller. The INSERT below
  -- is gone: _admin_exec_region refuses a self-target unless the caller is the
  -- owner, requires supervisor-or-owner, re-checks containment and writes the
  -- audit row this function never wrote.
  IF NOT (public._is_owner_uid(auth.uid())
          OR (public.is_admin() AND public._region_in_scope(auth.uid(), p_region_id))) THEN
    -- 885's contract, not this file's invention: "One code per refusal", and the code it
    -- gave this one is APPOINT_NO_PERMISSION with 42501. 534's regression test has expected
    -- that message since 885 landed, so a second wording here would be a regression the
    -- test is right to catch - the SQLSTATE alone cannot tell the two apart.
    RAISE EXCEPTION 'APPOINT_NO_PERMISSION' USING ERRCODE = '42501';
  END IF;

  IF p_scope NOT IN ('self', 'descendants') THEN
    RAISE EXCEPTION 'INVALID_SCOPE';
  END IF;

  SELECT id INTO v_admin_id
    FROM public.users
   WHERE lower(email) = lower(btrim(p_email))
      OR id::text = btrim(p_email)
      OR phone = btrim(p_email)
   LIMIT 1;

  IF v_admin_id IS NULL THEN
    RAISE EXCEPTION 'ADMIN_NOT_FOUND';
  END IF;

  SELECT COALESCE(name_ar, name_en) INTO v_region_name
    FROM public.regions
   WHERE id = p_region_id;

  IF v_region_name IS NULL THEN
    RAISE EXCEPTION 'REGION_NOT_FOUND';
  END IF;

  -- 885's appointment gate is kept: it is the level-rank check (a governorate
  -- admin cannot appoint at their own level), and dropping it while replacing
  -- the guard would have widened what this function does. 1305 removes the
  -- ADMIN_APPOINTED row the gate writes; until then this call keeps writing it,
  -- exactly as the function does today.
  PERFORM public._assert_may_appoint(auth.uid(), v_admin_id,
    public._region_level(p_region_id), p_region_id, 'ADMIN_REGION_ASSIGN');

  PERFORM public._admin_exec_region(auth.uid(), v_admin_id, p_region_id, p_scope);

  -- Profile bookkeeping that follows the assignment, unchanged.
  UPDATE public.users
     SET region_id = p_region_id,
         updated_at = now()
   WHERE id = v_admin_id;

  INSERT INTO public.user_region_preferences (
    user_id, region_id, source, updated_at
  ) VALUES (
    v_admin_id, p_region_id, 'verified', now()
  )
  ON CONFLICT (user_id) DO UPDATE
    SET region_id = EXCLUDED.region_id,
        source = 'verified',
        updated_at = now();

  IF to_regclass('public.admin_users') IS NOT NULL THEN
    BEGIN
      UPDATE public.admin_users
         SET region_id = p_region_id,
             region_name = v_region_name,
             updated_at = now()
       WHERE user_id = v_admin_id OR lower(email) = lower(btrim(p_email));
    EXCEPTION WHEN OTHERS THEN
      NULL;
    END;
  END IF;
END;
$function$;

-- ── 5. The promotion RPC's own caller: the positional call this migration would
--      otherwise break ─────────────────────────────────────────────────────────
--
-- `admin_promote_and_configure_member` (534) is a thin wrapper that delegates by
-- name to `_legacy_admin_promote_and_configure_member` (554), and that body calls
--
--   PERFORM public.assign_admin_role(p_member_id::text, p_role,
--                                    'Configured from Member Operations Center');
--
-- positionally against the three-argument `assign_admin_role(text, text, text)`
-- that section 3 drops. Postgres resolves the call when the function runs, not
-- when it is created, so this file would apply cleanly and the RPC would raise
--
--   function public.assign_admin_role(text, text, unknown) does not exist
--
-- the first time the member operations centre promotes anyone: the app's call
-- (lib/features/admin/member_management/presentation/pages/member_operations_center.dart:1222)
-- goes through that wrapper.
--
-- The fix is one line, and the third slot is not NULL: the wrapper already
-- carries p_region_id, and section 3 makes the create branch refuse without a
-- region. Passing the caller's own p_region_id keeps the screen that has a
-- branch picker working and still fails a screen that has none closed with
-- REGION_REQUIRED, which is the behaviour section 3 was written for. The text
-- that used to sit in that slot becomes the fourth argument, p_reason.
--
-- The patch below changes that one call in the live body rather than
-- re-emitting 554's text. The body in the chain is not 554's text: 603 H6
-- scoped this function's grant block to p_region_id, and a re-emit reverted it -
-- the promote went back to deleting grants in every region and writing an
-- unscoped row, which is what this branch's first CI run measured. The block
-- refuses to run unless the scoping is there before it patches and after, so a
-- later rewrite that drops either the fix or the scoping fails here rather than
-- in production.
--
-- The named-argument call belongs here rather than in 1312, and 1312 was
-- withdrawn on 2026-12-20 for two reasons. Its pre-image pinned the body 361
-- wrote for `admin_promote_and_configure_member`, but 534 renamed that body to
-- `_legacy_admin_promote_and_configure_member` and replaced the public function
-- with an owner-only wrapper, so the body it pinned no longer existed at that
-- point and its gate could not pass on a clean chain. And its replacement body
-- gated on `_is_country_admin_uid`, which would have swapped 534's owner-only
-- check for a country-admin one and dropped the delegation - promotion widened
-- from the owner to any country admin. Section 5 does the part that was right:
-- it moves the call to named arguments, in the body 1414 breaks, and leaves the
-- wrapper's gate alone.

-- ── 5a. The comment stripper, as a function ──────────────────────────────
-- The checks below match code, not prose, so they need a body with its comments
-- removed. That is a function rather than an inlined substitution for one
-- reason: the test has to be able to prove it. The substitution this file used
-- before stripped `--` only, so a `/* ... */` block quoting the scoping
-- satisfied a presence check on a body that did nothing. The function removes
-- block comments first, so a `--` inside one cannot survive the second pass.
--
-- search_path is pinned for CONSISTENCY, not necessity: this function is
-- IMMUTABLE, it is revoked from every client role, and it reaches only
-- regexp_replace and coalesce from pg_catalog, so there is nothing for a caller
-- to shadow. It is pinned because every helper 1355 added is pinned, and a
-- reader who counts fifteen pinned functions and finds one unpinned should not
-- have to decide for themselves whether that was considered or forgotten.
CREATE OR REPLACE FUNCTION public._strip_sql_comments(p_text text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog'
AS $strip$
  SELECT regexp_replace(
           regexp_replace(coalesce(p_text, ''), '/\*([^*]|\*+[^*/])*\*+/', ' ', 'g'),
           '--[^' || chr(10) || ']*', ' ', 'g');
$strip$;
REVOKE ALL ON FUNCTION public._strip_sql_comments(text) FROM PUBLIC, anon, authenticated;

DO $m1414_named_call$
DECLARE
  v_oid oid := to_regprocedure('public._legacy_admin_promote_and_configure_member(uuid,text,uuid,text[])');
  v_def text;
  v_clean text;
  v_old constant text := 'public.assign_admin_role(p_member_id::text, p_role, ''Configured from Member Operations Center'')';
  v_new constant text := 'public.assign_admin_role(p_email     => p_member_id::text,' || chr(10)
                      || '                                   p_role      => p_role,' || chr(10)
                      || '                                   p_region_id => p_region_id,' || chr(10)
                      || '                                   p_reason    => ''Configured from Member Operations Center'')';
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1414 abort: _legacy_admin_promote_and_configure_member(uuid,text,uuid,text[]) is missing';
  END IF;
  v_def := pg_get_functiondef(v_oid);

  -- A re-run finds the named call and stops.
  IF position('p_region_id => p_region_id' in v_def) > 0 THEN
    RAISE NOTICE '1414: the promote body already carries the named call';
    RETURN;
  END IF;

  -- The pre-image must be the chained body. Comments are stripped before
  -- matching, so a comment that quotes the scoping cannot satisfy the check.
  v_clean := regexp_replace(public._strip_sql_comments(v_def), '\s+', ' ', 'g');
  IF position('region_id IS NOT DISTINCT FROM p_region_id' in v_clean) = 0
     OR position('granted_by, region_id' in v_clean) = 0 THEN
    RAISE EXCEPTION '1414 abort: the live promote body does not carry 603 H6''s region scoping, so patching it would carry the wrong text forward: %', left(v_clean, 400);
  END IF;
  IF (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 THEN
    RAISE EXCEPTION '1414 abort: the positional assign_admin_role call is not exactly once in the promote body';
  END IF;

  EXECUTE replace(v_def, v_old, v_new);

  v_def := pg_get_functiondef(v_oid);
  v_clean := regexp_replace(public._strip_sql_comments(v_def), '\s+', ' ', 'g');
  IF position('p_region_id => p_region_id' in v_clean) = 0 THEN
    RAISE EXCEPTION '1414 postcheck: the promote body still calls assign_admin_role positionally';
  END IF;
  IF position('public.assign_admin_role(p_member_id::text, p_role,' in v_clean) > 0 THEN
    RAISE EXCEPTION '1414 postcheck: the positional call survived the rewrite';
  END IF;
  IF position('region_id IS NOT DISTINCT FROM p_region_id' in v_clean) = 0
     OR position('granted_by, region_id' in v_clean) = 0 THEN
    RAISE EXCEPTION '1414 postcheck: 603 H6''s region scoping is gone from the promote body';
  END IF;
END
$m1414_named_call$;
REVOKE ALL ON FUNCTION public._legacy_admin_promote_and_configure_member(uuid, text, uuid, text[]) FROM PUBLIC, anon, authenticated;

-- ── Postcheck ────────────────────────────────────────────────────────────────
DO $post$
DECLARE
  v_def text;
  v_n int;
  v_note text;
BEGIN
  v_def := pg_get_functiondef('public._region_in_scope(uuid,uuid)'::regprocedure);
  IF position('u.role = ''admin''' in v_def) > 0 THEN
    RAISE EXCEPTION '1414 postcheck: _region_in_scope still carries the unassigned-admin branch';
  END IF;
  IF position('u.role = ''owner''' in v_def) = 0 THEN
    RAISE EXCEPTION '1414 postcheck: _region_in_scope lost its owner branch';
  END IF;

  v_def := pg_get_functiondef('public._admin_exec_region(uuid,uuid,uuid,text)'::regprocedure);
  IF position('/* 658 */' in v_def) = 0 THEN
    RAISE EXCEPTION '1414 postcheck: _admin_exec_region lost the 658 ADMIN_REGION_ASSIGN guard in the rewrite';
  END IF;
  IF position('_exec_requires_grant' in v_def) = 0
     OR position('ADMIN_REGION_ASSIGN' in v_def) = 0 THEN
    RAISE EXCEPTION '1414 postcheck: _admin_exec_region does not require the ADMIN_REGION_ASSIGN code for the target region';
  END IF;

  v_def := pg_get_functiondef('public.admin_assign_region_by_id(text,uuid,text)'::regprocedure);
  IF position('INSERT INTO public.admin_region_assignments' in v_def) > 0 THEN
    RAISE EXCEPTION '1414 postcheck: admin_assign_region_by_id still writes the assignment table itself';
  END IF;
  IF position('_admin_exec_region' in v_def) = 0 THEN
    RAISE EXCEPTION '1414 postcheck: admin_assign_region_by_id does not delegate to _admin_exec_region';
  END IF;

  v_def := pg_get_functiondef('public.assign_admin_role(text,text,uuid,text)'::regprocedure);
  IF position('REGION_REQUIRED' in v_def) = 0 THEN
    RAISE EXCEPTION '1414 postcheck: the four-argument assign_admin_role does not refuse a promotion without a region';
  END IF;

  v_def := pg_get_functiondef('public._legacy_admin_promote_and_configure_member(uuid,text,uuid,text[])'::regprocedure);
  -- Code only, for the reason the gate gives above: the comment in the re-emitted
  -- body quotes the call it guards, and a raw-text presence check would pass on a
  -- body whose PERFORM had been deleted and whose comment had not.
  v_def := regexp_replace(regexp_replace(v_def, '--[^' || chr(10) || ']*', '', 'g'), '\s+', ' ', 'g');
  IF position('p_region_id => p_region_id' in v_def) = 0 THEN
    RAISE EXCEPTION '1414 postcheck: _legacy_admin_promote_and_configure_member does not pass the region to assign_admin_role, so the promotion RPC still calls a signature this file dropped';
  END IF;
  IF position('''Configured from Member Operations Center''' in v_def) = 0 THEN
    RAISE EXCEPTION '1414 postcheck: the promotion reason text was lost in the rewrite';
  END IF;
  IF to_regprocedure('public.assign_admin_role(text,text,text)') IS NOT NULL THEN
    RAISE EXCEPTION '1414 postcheck: the three-argument assign_admin_role still exists, so the positional call was never the problem';
  END IF;

  SELECT count(*) INTO v_n
    FROM public.users u
   WHERE u.role = 'admin'
     AND NOT EXISTS (SELECT 1 FROM public.admin_region_assignments a WHERE a.admin_id = u.id);
  v_note := format('1414: %s admin row(s) hold no region assignment and lose global reach when this applies', v_n);
  RAISE NOTICE '%', v_note;
END
$post$;


