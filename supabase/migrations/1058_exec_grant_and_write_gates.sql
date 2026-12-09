-- 1058 is 803, renumbered. Production's registry high-water is 1023 and 803 has no
-- row there, so 803 can never run: the applier refuses at or below the mark and
-- writes nothing. This file is 803's body unchanged, so the work lands above the
-- mark instead of being rescued below it. The old file stays in the tree as the
-- record of what was written; it is never applied.
--
-- Order: 1 of 18 in the renumber block; see the plan.
-- Migration 803: has_permission NULL-region resolution and the write gates
-- that rode on the default admin matrix (2026-12-05 audit sweep).
--
-- Review round (PR #666, CodeRabbit, six majors), all fixed here:
--   * _has_explicit_grant now enforces the actor's own region assignments, so an
--     unscoped grant cannot reach a region the admin is not assigned to (the
--     verification, live-share start/stop and restore_user paths).
--   * has_permission with no region and several assignments answers only on an
--     explicit platform-wide grant (region_id IS NULL); the default matrix never
--     answers a region-less call. That keeps set_commission_rate and
--     admin_backfill_missing_commissions working for explicit PLATFORM_REVENUE
--     holders and still refuses the default-matrix widening 803 exists to close.
--   * the replay guard checks all ten bodies plus the helper against their 803
--     pins, so re-running 803 after a later patch aborts instead of overwriting it.
--   * the test creates its own owner row and 648's region-less assertion moves to
--     the new contract.
--
-- The hole class: _default_admin_permissions() answers has_permission true for
-- every active admin with a region assignment, so a right on that matrix is
-- held by every region admin whether or not anyone granted it. Live probe with
-- a synthetic admin holding zero rows in admin_permission_grants: he changed a
-- member's date of birth and approved a member's identity verification, while
-- wallet_adjust and admin_set_grace refused him. Those two refusals are the
-- control that proves the two writes came from the default matrix.
--
-- What changes:
-- 0. has_permission is deliberately NOT touched. An earlier draft redefined what
--    a NULL region means there. That redefinition would have been inherited by
--    every future caller, and it widened five exec callers the moment it landed,
--    so it is out. has_permission keeps today's contract exactly, NULL included;
--    the exec path is fixed in _exec_requires_grant (item 10) and in the five
--    callers (item 11).
-- 2. update_member_dob: MEMBER_VIEW (a read right) no longer authorises the
--    write; it takes MEMBER_MODERATE and records old and new value, actor and
--    region. Follow-up: MEMBER_MODERATE is in the default matrix, so the
--    has_permission form gated nothing and an ungranted admin still changed a
--    DOB in the probe. The write now needs an explicit grant on the member's
--    resolved region.
-- 3. decide_user_verification: explicit grant only (it gates payout
--    eligibility).
-- 4. update_service_booking_status: explicit grant only, plus an audit row with
--    old and new status and price. The owner now reaches the function at all:
--    the old is_admin() guard refused him, because the owner is not an
--    admin_management row.
-- 5. start_live_share / stop_live_share: explicit grant only. Tracking a
--    member is not a view right.
-- 6. admin_update_member_profile, add_admin_note and get_or_create_grace keep
--    their default right, which is plausible ops work, and now record an audit
--    row. assign_complaint and escalate_complaint already audited.
-- 7. restore_user: the empty-sanction path still ran _enforce_member_status, so
--    an actor who never passed the grant check could recompute account_status.
--    It now requires an explicit grant (or the owner) up front.
-- 8. New helper public._has_explicit_grant(actor, permission, region): the
--    boolean twin of _exec_requires_grant, for callers that return jsonb
--    instead of raising. The default matrix does not count there either.
-- 10. _exec_requires_grant: the grant is not a licence to leave the actor's own
--    assignments. Two holes measured on prod (PR 667 review): an admin whose
--    region assignments had all been removed still passed on an unscoped grant,
--    and an admin assigned to one region passed with a grant scoped to another.
--    The target region now resolves the way has_permission resolves it.
-- 12. Both new helpers are granted to service_role only: _account_region_id and
--    _has_explicit_grant. They were written with an authenticated grant; a
--    resolver that answers "which region is this member in", and a predicate
--    that answers "does this admin hold this grant", are internal tools, and any
--    signed-in caller could have read another member's region or another
--    admin's grants through them. No client path needs either: no Dart, POS or
--    edge function names them, and every caller is a SECURITY DEFINER function
--    running as the owner.
-- 11. Five exec callers passed a region that can be NULL, and 803 changes what
--    NULL means for _exec_requires_grant (it resolves to the actor's own
--    assignment). Unplaced is the normal state here: 34 of 37 prod users have
--    neither users.region_id nor a preference row. So each caller now resolves
--    its target itself and never passes NULL:
--      _member_exec_delete, _member_exec_sanction, _member_exec_revoke_sanction
--        use _account_region_id(target), which falls back to the root region;
--      _offer_exec_approve, _offer_exec_publish use
--        coalesce(_merchant_region_id(merchant), _ops_scope_region(NULL)), so a
--        merchant with no coordinates needs a root-scoped grant, which is what
--        their own comment already claimed.
-- 9. New helper public._account_region_id(user): the ONE region resolver every
--    gate in this file calls. users.region_id first, then the member's newest
--    user_region_preferences row, then the root region. The root means country
--    scope, so a root-scoped grant satisfies it and a governorate-scoped grant
--    does not. Before this, the gates disagreed: five used _ops_scope_region on
--    a preference row, one used users.region_id raw, and one used the
--    preference row raw, so the same admin got different answers on the same
--    member. Prod has users.region_id NULL on 35 of 37 users and 3 preference
--    rows, so those differences were live, not theoretical.
--
-- LIVE PRE-IMAGE (Management API, 2026-12-05 15:00 EET), md5(prosrc):
--   public.update_member_dob(date,uuid)                        c99c175695ab62e679b55b2034f820aa
--   public.decide_user_verification(uuid,text,text)            6b8e7000b37f3e31bb91dd04bba7dda0
--   public.update_service_booking_status(uuid,text,numeric)    908408974ab06ce09ab41d658b6773d4
--   public.start_live_share(uuid,integer)                      227cb7d8687b246ec740448ff7f8163d
--   public.stop_live_share(uuid)                               964071328dbe02be7a7a1dc5e08b5e54
--   public.admin_update_member_profile(uuid,text,text)         82e4e68c5128bc82ac76430deb81a7b5
--   public.get_or_create_grace(uuid)                           0e7b59811cc2798d00a174d9eeba16c3
--   public.add_admin_note(uuid,text)                           532a9759abe1e6258fcab35252e7c738
--   public.restore_user(uuid,text)                             67e5164e22c451009cd1caeb00b76895
--   public._member_exec_delete(uuid,uuid,text)         71e48f14d6ebd1c7444e4167ff4fa48b
--   public._member_exec_sanction(uuid,uuid,text,text,integer,numeric,text,boolean)7c188273bd820c01f0a29a90c6c341d2
--   public._member_exec_revoke_sanction(uuid,uuid,text)39dc430976de156c191ae5bbd6c8e282
--   public._offer_exec_approve(uuid,uuid,text)         16e04883a450744e77f551c13f711d7f
--   public._offer_exec_publish(uuid,uuid,text)         6db8fcfa18477aba1b21892be1696c9c
--
-- Apply after 797 and 798. 804 depends on this migration for the helper.

DO $gate$
DECLARE
  v_sig text;
  v_md5 text;
  v_bad text := '';
  v_applied boolean;
BEGIN
  -- A replay is only a no-op when every one of these bodies is still the 803
  -- body. If a later migration patched one of them and this file ran again, the
  -- CREATE OR REPLACE statements below would quietly put the 803 body back over
  -- the newer one, so a mixed or later state aborts here instead. (803 review:
  -- the old guard returned on has_permission alone and skipped this check.)
  v_applied := to_regprocedure('public._has_explicit_grant(uuid,text,uuid)') IS NOT NULL;

  FOREACH v_sig IN ARRAY ARRAY[
    'public.update_member_dob(date,uuid)',
    'public.decide_user_verification(uuid,text,text)',
    'public.update_service_booking_status(uuid,text,numeric)',
    'public.start_live_share(uuid,integer)',
    'public.stop_live_share(uuid)',
    'public.admin_update_member_profile(uuid,text,text)',
    'public.get_or_create_grace(uuid)',
    'public.add_admin_note(uuid,text)',
    'public.restore_user(uuid,text)',
    'public._exec_requires_grant(uuid,text,uuid)',
    'public._member_exec_delete(uuid,uuid,text)',
    'public._member_exec_sanction(uuid,uuid,text,text,integer,numeric,text,boolean)',
    'public._member_exec_revoke_sanction(uuid,uuid,text)',
    'public._offer_exec_approve(uuid,uuid,text)',
    'public._offer_exec_publish(uuid,uuid,text)'
  ] LOOP
    SELECT md5(p.prosrc) INTO v_md5 FROM pg_proc p WHERE p.oid = to_regprocedure(v_sig);
    IF v_md5 IS NULL THEN
      v_bad := v_bad || v_sig || ' MISSING; ';
    ELSIF v_applied THEN
      IF v_md5 <> (CASE v_sig
        WHEN 'public.update_member_dob(date,uuid)' THEN '3cb8cf0de90f380e6036aaac76f5035d'
        WHEN 'public.decide_user_verification(uuid,text,text)' THEN '7066e4c2648c785fc2084cb7c124c83c'
        WHEN 'public.update_service_booking_status(uuid,text,numeric)' THEN '50b9d2177c9a6bea46c409a81f3d65e2'
        WHEN 'public.start_live_share(uuid,integer)' THEN '25556182a221e3272fcce81a688995af'
        WHEN 'public.stop_live_share(uuid)' THEN 'a2a1032ad8a6ec6c287f0d60fdb8fe7f'
        WHEN 'public.admin_update_member_profile(uuid,text,text)' THEN 'ea62fbbee4d75812b6dd2fbc3f3aeb0c'
        WHEN 'public.get_or_create_grace(uuid)' THEN '13a464323a994152ef9f2a432a47eaa4'
        WHEN 'public.add_admin_note(uuid,text)' THEN 'ffd9c3c02001a0b2b39ae12bd8fb7d33'
        WHEN 'public.restore_user(uuid,text)' THEN 'a2204c295da67055a74f8dca6c755151'
        WHEN 'public._exec_requires_grant(uuid,text,uuid)' THEN '8ff3d10f6ebfbc18ce82d286beeb7a49'
        WHEN 'public._member_exec_delete(uuid,uuid,text)' THEN 'd61c40f3c01495dc8568d1b52dc76b2c'
        WHEN 'public._member_exec_sanction(uuid,uuid,text,text,integer,numeric,text,boolean)' THEN 'fd77030a23c48b5fdaa271693a6ff49f'
        WHEN 'public._member_exec_revoke_sanction(uuid,uuid,text)' THEN '2549973d4cf2de76539f86c3b4cf1544'
        WHEN 'public._offer_exec_approve(uuid,uuid,text)' THEN '1aab658807a199381e85dd4afd85d96f'
        WHEN 'public._offer_exec_publish(uuid,uuid,text)' THEN '47fc0674c56dba8b5e0a3b726fb306f6'
      END) THEN
        v_bad := v_bad || v_sig || ' replay md5 ' || v_md5 || '; ';
      END IF;
    ELSE
      IF v_md5 <> (CASE v_sig
      WHEN 'public.update_member_dob(date,uuid)' THEN 'c99c175695ab62e679b55b2034f820aa'
      WHEN 'public.decide_user_verification(uuid,text,text)' THEN '6b8e7000b37f3e31bb91dd04bba7dda0'
      WHEN 'public.update_service_booking_status(uuid,text,numeric)' THEN '908408974ab06ce09ab41d658b6773d4'
      WHEN 'public.start_live_share(uuid,integer)' THEN '227cb7d8687b246ec740448ff7f8163d'
      WHEN 'public.stop_live_share(uuid)' THEN '964071328dbe02be7a7a1dc5e08b5e54'
      WHEN 'public.admin_update_member_profile(uuid,text,text)' THEN '82e4e68c5128bc82ac76430deb81a7b5'
      WHEN 'public.get_or_create_grace(uuid)' THEN '0e7b59811cc2798d00a174d9eeba16c3'
      WHEN 'public.add_admin_note(uuid,text)' THEN '532a9759abe1e6258fcab35252e7c738'
      WHEN 'public.restore_user(uuid,text)' THEN '67e5164e22c451009cd1caeb00b76895'
      WHEN 'public._exec_requires_grant(uuid,text,uuid)' THEN '2614dd64f44d57311e9d8a66f3e04d26'
      WHEN 'public._member_exec_delete(uuid,uuid,text)' THEN '71e48f14d6ebd1c7444e4167ff4fa48b'
      WHEN 'public._member_exec_sanction(uuid,uuid,text,text,integer,numeric,text,boolean)' THEN '7c188273bd820c01f0a29a90c6c341d2'
      WHEN 'public._member_exec_revoke_sanction(uuid,uuid,text)' THEN '39dc430976de156c191ae5bbd6c8e282'
      WHEN 'public._offer_exec_approve(uuid,uuid,text)' THEN '16e04883a450744e77f551c13f711d7f'
      WHEN 'public._offer_exec_publish(uuid,uuid,text)' THEN '6db8fcfa18477aba1b21892be1696c9c'
      END) THEN
        v_bad := v_bad || v_sig || ' md5 ' || v_md5 || '; ';
      END IF;
    END IF;
  END LOOP;

  -- The second helper is new in 803: absent before the first apply, pinned on
  -- replay, refused if it exists with a foreign body.
  SELECT md5(p.prosrc) INTO v_md5
    FROM pg_proc p
   WHERE p.oid = to_regprocedure('public._account_region_id(uuid)');
  IF v_applied THEN
    IF v_md5 IS DISTINCT FROM '3b2734957d0d961bc4994e05ff7af4db' THEN
      v_bad := v_bad || 'public._account_region_id replay md5 ' || coalesce(v_md5, 'MISSING') || '; ';
    END IF;
  ELSIF v_md5 IS NOT NULL THEN
    v_bad := v_bad || 'public._account_region_id already exists with a foreign body; ';
  END IF;

  -- The helper is new in 803: absent before the first apply, pinned on replay.
  SELECT md5(p.prosrc) INTO v_md5
    FROM pg_proc p
   WHERE p.oid = to_regprocedure('public._has_explicit_grant(uuid,text,uuid)');
  IF v_applied THEN
    IF v_md5 IS DISTINCT FROM 'f4bc638b8c1b5a016ac94e42e190f0a4' THEN
      v_bad := v_bad || 'public._has_explicit_grant replay md5 ' || coalesce(v_md5, 'MISSING') || '; ';
    END IF;
  ELSIF v_md5 IS NOT NULL THEN
    v_bad := v_bad || 'public._has_explicit_grant already exists with a foreign body; ';
  END IF;

  IF v_bad <> '' THEN
    RAISE EXCEPTION '803 abort: %, re-pin before applying', v_bad;
  END IF;
  IF v_applied THEN
    RETURN;
  END IF;
END
$gate$;

-- ── 8. the boolean twin of _exec_requires_grant ────────────────────────────
CREATE OR REPLACE FUNCTION public._has_explicit_grant(
  p_actor uuid, p_permission text, p_region_id uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_regions uuid[];
  v_region uuid;
BEGIN
  IF p_actor IS NULL OR p_permission IS NULL THEN
    RETURN false;
  END IF;
  IF public._is_owner_uid(p_actor) THEN
    RETURN true;
  END IF;
  IF NOT public._is_active_admin_uid(p_actor) THEN
    RETURN false;
  END IF;
  IF NOT public._valid_permission(p_permission) THEN
    RETURN false;
  END IF;

  -- 803 review: an explicit grant is not a licence to leave the actor's own
  -- assignments. An unscoped grant (region_id IS NULL) used to satisfy any
  -- target region, so an admin assigned only to region A could act on a member
  -- in region B through the verification, live-share and restore_user paths.
  -- The target region now has to be in the actor's own scope as well. A NULL
  -- target region resolves to the actor's only assignment and refuses when he
  -- holds several or none, the same rule has_permission applies.
  IF p_region_id IS NULL THEN
    SELECT array_agg(a.region_id) INTO v_regions
      FROM public.admin_region_assignments a WHERE a.admin_id = p_actor;
    IF coalesce(array_length(v_regions, 1), 0) <> 1 THEN
      RETURN false;
    END IF;
    v_region := v_regions[1];
  ELSE
    v_region := p_region_id;
  END IF;
  IF NOT public._region_in_scope(p_actor, v_region) THEN
    RETURN false;
  END IF;

  RETURN EXISTS (
    SELECT 1 FROM public.admin_permission_grants g
     WHERE g.admin_id = p_actor
       AND g.permission = p_permission
       AND (g.region_id IS NULL
            OR public._region_within(g.region_id, v_region))
  );
END;
$function$;

-- Internal tool, same rule as _account_region_id: no client grant. Every caller
-- is a SECURITY DEFINER function running as the owner, and no Dart, POS or edge
-- function path names it.
REVOKE ALL ON FUNCTION public._has_explicit_grant(uuid,text,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._has_explicit_grant(uuid,text,uuid) TO service_role;

-- ── 9. the one region resolver every gate in this file calls ───────────────
-- users.region_id first, then the member's newest region preference, then the
-- root region. The root is country scope: a grant scoped to the root covers it,
-- a grant scoped to one governorate does not, and _region_in_scope refuses an
-- admin assigned to a governorate. That is the same rule 749's money resolvers
-- apply through _ops_scope_region, so an unknown region is country-level
-- business rather than a silent pass.
-- plpgsql rather than sql: the body reads three tables and a sql body would
-- resolve them at CREATE time.
CREATE OR REPLACE FUNCTION public._account_region_id(p_user_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_region uuid;
BEGIN
  IF p_user_id IS NULL THEN
    RETURN public._ops_scope_region(NULL);
  END IF;
  SELECT u.region_id INTO v_region FROM public.users u WHERE u.id = p_user_id;
  IF v_region IS NULL THEN
    SELECT p.region_id INTO v_region
      FROM public.user_region_preferences p
     WHERE p.user_id = p_user_id
     ORDER BY p.updated_at DESC
     LIMIT 1;
  END IF;
  RETURN public._ops_scope_region(v_region);
END;
$function$;

-- The resolver is an internal tool, not an information surface: a client that
-- can execute it can read any member's authoritative region. Only the definer
-- functions above call it, and they run as the owner, so no client grant.
REVOKE ALL ON FUNCTION public._account_region_id(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._account_region_id(uuid) TO service_role;

-- ── 10. _exec_requires_grant: scope before grant ───────────────────────────
CREATE OR REPLACE FUNCTION public._exec_requires_grant(p_actor uuid, p_permission text, p_region_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_regions uuid[];
  v_region uuid;
BEGIN
  IF p_actor IS NULL THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;
  -- the owner holds every permission
  IF public._is_owner_uid(p_actor) THEN
    RETURN;
  END IF;
  -- operational paths reach the execs with a non-admin actor and keep their
  -- own authorization; an inactive admin account is refused outright
  IF NOT public._is_active_admin_uid(p_actor) THEN
    IF EXISTS (
      SELECT 1 FROM public.users u
       WHERE u.id = p_actor AND u.role IN ('admin','owner')
    ) THEN
      RAISE EXCEPTION 'Not authorized: admin account is not active'
        USING ERRCODE = '42501';
    END IF;
    RETURN;
  END IF;
  IF p_permission IS NULL OR NOT public._valid_permission(p_permission) THEN
    RAISE EXCEPTION 'Unknown permission' USING ERRCODE = '42501';
  END IF;

  -- 803 follow-up (PR 667 review): the grant is not a licence to leave the
  -- actor's own assignments. Before this, the check read only the grant row, so
  -- an admin whose assignments had all been removed still passed on an unscoped
  -- grant, and an admin assigned to region A passed with a grant scoped to
  -- region B. The target region now resolves the way has_permission resolves
  -- it: a NULL target takes the actor's only assignment, refuses when he holds
  -- none, and answers only on an unscoped grant when he holds several.
  IF p_region_id IS NULL THEN
    SELECT array_agg(a.region_id) INTO v_regions
      FROM public.admin_region_assignments a WHERE a.admin_id = p_actor;
    IF coalesce(array_length(v_regions, 1), 0) = 0 THEN
      RAISE EXCEPTION 'Not authorized: no region is assigned to you' USING ERRCODE = '42501';
    ELSIF coalesce(array_length(v_regions, 1), 0) = 1 THEN
      v_region := v_regions[1];
    ELSE
      v_region := NULL;
    END IF;
  ELSE
    v_region := p_region_id;
    IF NOT public._region_in_scope(p_actor, v_region) THEN
      RAISE EXCEPTION 'Not authorized: region is outside your scope' USING ERRCODE = '42501';
    END IF;
  END IF;

  -- the explicit grant is the only source; the default matrix does not count
  IF NOT EXISTS (
    SELECT 1 FROM public.admin_permission_grants g
     WHERE g.admin_id = p_actor
       AND g.permission = p_permission
       AND (g.region_id IS NULL
            OR (v_region IS NOT NULL
                AND public._region_within(g.region_id, v_region)))
  ) THEN
    RAISE EXCEPTION 'Not authorized: % has not been granted to you', p_permission
      USING ERRCODE = '42501';
  END IF;
END;
$function$;

REVOKE ALL ON FUNCTION public._exec_requires_grant(uuid,text,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._exec_requires_grant(uuid,text,uuid) TO service_role;

-- ── 2. update_member_dob: MEMBER_MODERATE plus an audit row
CREATE OR REPLACE FUNCTION public.update_member_dob(p_date_of_birth date, p_member_id uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_target uuid;
  v_before date;
BEGIN
  v_target := COALESCE(p_member_id, auth.uid());
  IF v_target IS NULL THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_date_of_birth IS NOT NULL THEN
    IF p_date_of_birth > now()::date THEN
      RAISE EXCEPTION 'Date of birth cannot be in the future';
    END IF;
    IF p_date_of_birth < '1900-01-01'::date THEN
      RAISE EXCEPTION 'Date of birth is invalid';
    END IF;
  END IF;
  -- 803: a write may not ride on a VIEW right, and (follow-up) it may not ride
  -- on the default matrix either. MEMBER_MODERATE sits in that matrix, so the
  -- has_permission form of this check still let an ungranted admin change a
  -- date of birth. A DOB is identity data and age gates other things, so the
  -- write now needs an explicit grant on the member's resolved region.
  IF p_member_id IS NOT NULL
     AND p_member_id <> auth.uid()
     AND NOT public._has_explicit_grant(auth.uid(), 'MEMBER_MODERATE',
               public._account_region_id(p_member_id)) THEN
    RAISE EXCEPTION 'Not authorized for this member' USING ERRCODE = '42501';
  END IF;
  IF v_target <> auth.uid() THEN
    SELECT date_of_birth INTO v_before FROM public.users WHERE id = v_target;
  END IF;
  UPDATE public.users SET date_of_birth = p_date_of_birth WHERE id = v_target;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Member not found';
  END IF;
  -- 803: an admin write leaves a trace.
  IF v_target <> auth.uid() THEN
    PERFORM public.write_audit('MEMBER_DOB_CHANGED', 'users', v_target::text,
      jsonb_build_object('old', v_before, 'new', p_date_of_birth,
                         'actor', auth.uid(),
                         'region', public._account_region_id(v_target)));
  END IF;
END;
$function$;

-- ── 3. decide_user_verification: explicit grant only
CREATE OR REPLACE FUNCTION public.decide_user_verification(p_user_id uuid, p_decision text, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_current text;
  v_new text;
  v_has_docs boolean;
BEGIN
  -- 803: the owner is not an admin_management row, so admit him explicitly.
  IF NOT (public.is_admin() OR public._is_owner_uid(auth.uid())) THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;
  IF p_decision NOT IN ('approve', 'reject') THEN
    RAISE EXCEPTION 'Invalid decision';
  END IF;
  IF p_decision = 'reject'
     AND btrim(COALESCE(p_reason, '')) = '' THEN
    RAISE EXCEPTION 'Rejection requires a reason';
  END IF;

  -- 803: verification decides payout eligibility, so only an explicit grant
  -- counts; the default MEMBER_MODERATE matrix does not. The region comes from
  -- the one resolver, so a member with no region on file is country scope
  -- instead of being refused for having no region.
  IF NOT (public._is_owner_uid(auth.uid())
          OR public._has_explicit_grant(auth.uid(), 'MEMBER_MODERATE',
               public._account_region_id(p_user_id))) THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;

  SELECT verification_status,
         id_card_url IS NOT NULL AND profile_photo_url IS NOT NULL
    INTO v_current, v_has_docs
    FROM public.users WHERE id = p_user_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Member not found';
  END IF;

  IF v_current NOT IN ('pending', 'rejected') THEN
    RAISE EXCEPTION 'Verification already decided';
  END IF;

  v_new := CASE WHEN p_decision = 'approve' THEN 'approved' ELSE 'rejected' END;

  UPDATE public.users
    SET verification_status = v_new,
        rejection_reason = CASE
          WHEN p_decision = 'reject' THEN btrim(p_reason)
          ELSE NULL
        END,
        rejection_reason_at = CASE
          WHEN p_decision = 'reject' THEN now()
          ELSE NULL
        END,
        updated_at = now()
    WHERE id = p_user_id;

  INSERT INTO public.notifications
    (user_id, title, body, type, data, deep_link, idempotency_key)
  VALUES (
    p_user_id,
    CASE WHEN p_decision = 'approve' THEN 'Verification approved'
         ELSE 'Verification rejected' END,
    CASE WHEN p_decision = 'approve'
         THEN 'You can now use the platform.'
         ELSE COALESCE(btrim(p_reason), 'Please review your documents.') END,
    'verification',
    jsonb_build_object(
      'status', v_new,
      'reason', p_reason
    ),
    CASE WHEN p_decision = 'approve' THEN '/profile' ELSE '/pending-verification' END,
    'verification-decide-' || p_user_id::text || '-' || gen_random_uuid()::text
  );

  PERFORM public.write_audit(
    'VERIFICATION_DECIDED',
    'users',
    p_user_id::text,
    jsonb_build_object(
      'decision', p_decision,
      'reason', p_reason,
      'had_documents', v_has_docs
    )
  );
END;
$function$;

-- ── 4. update_service_booking_status: explicit grant plus an audit row
CREATE OR REPLACE FUNCTION public.update_service_booking_status(p_booking_id uuid, p_status text, p_final_price numeric DEFAULT NULL::numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_book service_bookings%ROWTYPE;
  v_is_customer boolean;
  v_is_provider boolean;
  v_is_admin boolean := false;
  v_region uuid;
  v_allowed boolean := false;
  v_cur_status text;
  v_provider_uid uuid;
  v_gross numeric;
  v_rate numeric;
  v_commission numeric;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'UNAUTHENTICATED');
  END IF;
  IF p_status NOT IN ('confirmed','inProgress','completed','cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_STATUS');
  END IF;
  IF p_final_price IS NOT NULL AND p_final_price <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_PRICE');
  END IF;

  SELECT * INTO v_book
    FROM public.service_bookings
   WHERE id = p_booking_id
   FOR UPDATE;
  IF v_book.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NOT_FOUND');
  END IF;

  v_is_customer := v_book.user_id = v_uid;
  v_is_provider := public.is_service_provider_owner(v_book.provider_id);

  -- Admin branch is region-scoped (195/196): the booking's region is the
  -- booking customer's users.region_id; NULL-region customers fall back to
  -- owner/global admins only (_admin_scope_allows), matching the 194
  -- incident pattern and the 190 appeals precedent.
  IF NOT (v_is_customer OR v_is_provider) THEN
    IF public._is_owner_uid(v_uid) THEN
      v_is_admin := true;
    ELSE
      -- 803: cancelling a booking moves booking state and its money, so an
      -- explicit grant is required; the default matrix does not count. The
      -- region comes from the one resolver, so an account with no region on
      -- file is country scope instead of silently region-less (users.region_id
      -- is NULL on 35 of 37 prod users). SERVICE_MANAGE is not in the
      -- permission vocabulary (523), so that OR branch could never fire.
      v_region := public._account_region_id(v_book.user_id);
      v_is_admin := public._has_explicit_grant(v_uid, 'MEMBER_MODERATE', v_region)
                AND public._admin_scope_allows(v_region);
    END IF;
  END IF;

  IF NOT (v_is_customer OR v_is_provider OR v_is_admin) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NOT_YOUR_BOOKING');
  END IF;

  v_cur_status := v_book.status;
  IF v_cur_status IN ('completed','cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'TERMINAL_STATE', 'status', v_cur_status);
  END IF;

  -- Role transition matrix.
  IF v_is_customer THEN
    v_allowed := p_status = 'cancelled' AND v_cur_status IN ('pending','confirmed');
  ELSIF v_is_provider THEN
    v_allowed := (v_cur_status = 'pending'    AND p_status = 'confirmed')
              OR (v_cur_status = 'confirmed'  AND p_status = 'inProgress')
              OR (v_cur_status = 'inProgress' AND p_status = 'completed');
  ELSE -- region-scoped admin: support cancellation only
    v_allowed := p_status = 'cancelled';
  END IF;

  IF NOT v_allowed THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_TRANSITION',
      'from', v_cur_status, 'to', p_status);
  END IF;

  -- Only the provider may quote the final price, and only while the booking
  -- is live (196: commission base = provider final_price, else estimate).
  IF p_final_price IS NOT NULL AND NOT v_is_provider THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'PRICE_PROVIDER_ONLY');
  END IF;

  -- 199: completion needs a real price. A quote-less completion (NULL
  -- estimate, no stored final, no completion-time quote) would price the
  -- platform commission at zero.
  IF p_status = 'completed'
     AND COALESCE(p_final_price, v_book.final_price, v_book.estimated_price, 0) <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'PRICE_REQUIRED');
  END IF;

  UPDATE public.service_bookings
     SET status = p_status,
         final_price = CASE WHEN p_final_price IS NOT NULL THEN p_final_price ELSE final_price END,
         completed_at = CASE WHEN p_status = 'completed' THEN now() ELSE completed_at END,
         updated_at = now()
   WHERE id = p_booking_id;

  -- 803: an admin status change leaves a trace with the price it carried.
  IF v_is_admin THEN
    PERFORM public.write_audit('SERVICE_BOOKING_STATUS_CHANGED', 'service_bookings', p_booking_id::text,
      jsonb_build_object('old_status', v_cur_status, 'new_status', p_status,
                         'old_final_price', v_book.final_price,
                         'new_final_price', p_final_price,
                         'actor', v_uid, 'region', v_region));
  END IF;

  -- Completion records the platform's commission on the provider: the agreed
  -- price (final when set, else the estimate) at the provider rate, once.
  -- 197: price from the POST-update values - p_final_price lands in the same
  -- statement, so the pre-update v_book copy is stale here.
  IF p_status = 'completed' THEN
    SELECT user_id INTO v_provider_uid
      FROM public.service_providers WHERE id = v_book.provider_id;
    IF v_provider_uid IS NOT NULL THEN
      v_gross := COALESCE(p_final_price, v_book.final_price, v_book.estimated_price, 0);
      v_rate := public.get_commission_rate('provider', v_book.category_type, v_provider_uid);
      IF v_rate IS NULL THEN
        RAISE EXCEPTION 'COMMISSION_RATE_MISSING provider' USING ERRCODE = 'P0001';
      END IF;
      v_commission := public.calculate_commission(v_gross, v_rate);
      INSERT INTO public.platform_commissions
        (member_id, reference_type, reference_id, gross_amount, commission_rate,
         commission_amount, net_amount, currency, status)
      VALUES (v_provider_uid, 'service_booking', p_booking_id, v_gross, v_rate,
              v_commission, v_gross - v_commission, 'EGP', 'computed')
      ON CONFLICT (reference_type, reference_id) DO NOTHING;
    END IF;
  END IF;

  RETURN jsonb_build_object('ok', true, 'status', p_status);
END;
$function$;

-- ── 5a. start_live_share: explicit grant only
CREATE OR REPLACE FUNCTION public.start_live_share(p_ride_id uuid, p_duration_minutes integer DEFAULT 60)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_ride RECORD;
  v_token uuid;
  v_expires timestamptz;
BEGIN
  SELECT * INTO v_ride FROM rides WHERE id = p_ride_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'reason', 'ride_not_found');
  END IF;

  IF NOT (
    v_ride.rider_id = auth.uid()
    OR EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = v_ride.driver_id AND d.user_id = auth.uid())
    OR public._is_owner_uid(auth.uid())
    OR public._has_explicit_grant(auth.uid(), 'MEMBER_VIEW_LOCATION', public._account_region_id(v_ride.rider_id))
  ) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'FORBIDDEN');
  END IF;

  v_token := gen_random_uuid();
  v_expires := NOW() + (p_duration_minutes || ' minutes')::interval;

  INSERT INTO live_share_sessions (ride_id, user_id, share_token, expires_at, is_active)
  VALUES (p_ride_id, auth.uid(), v_token, v_expires, true);

  RETURN jsonb_build_object('success', true, 'share_token', v_token, 'expires_at', v_expires);
END;
$function$;

-- ── 5b. stop_live_share: explicit grant only
CREATE OR REPLACE FUNCTION public.stop_live_share(p_session_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_session RECORD;
BEGIN
  SELECT * INTO v_session FROM live_share_sessions WHERE id = p_session_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'reason', 'session_not_found');
  END IF;

  IF NOT (
    v_session.user_id = auth.uid()
    OR public._is_owner_uid(auth.uid())
    OR public._has_explicit_grant(auth.uid(), 'MEMBER_VIEW_LOCATION', public._account_region_id(v_session.user_id))
  ) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'FORBIDDEN');
  END IF;

  UPDATE live_share_sessions SET is_active = false WHERE id = p_session_id;
  RETURN jsonb_build_object('success', true);
END;
$function$;

-- ── 6a. admin_update_member_profile: default right, audit row
CREATE OR REPLACE FUNCTION public.admin_update_member_profile(p_member_id uuid, p_full_name text DEFAULT NULL::text, p_phone text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_target_role text;
  v_old_name text;
  v_old_phone text;
BEGIN
  IF NOT (public.is_admin() OR public._is_owner_uid(auth.uid())) THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;
  SELECT role INTO v_target_role FROM public.users WHERE id = p_member_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Member not found';
  END IF;
  IF public._is_active_admin_uid(p_member_id) THEN
    RAISE EXCEPTION 'Admins are managed through the admin lifecycle';
  END IF;
  IF NOT public.has_permission('MEMBER_MODERATE', public._account_region_id(p_member_id)) THEN
    RAISE EXCEPTION 'Not authorized for this member';
  END IF;
  IF p_full_name IS NULL AND p_phone IS NULL THEN
    RAISE EXCEPTION 'Nothing to update';
  END IF;

  SELECT full_name, phone INTO v_old_name, v_old_phone
    FROM public.users WHERE id = p_member_id;
  UPDATE public.users
     SET full_name = COALESCE(NULLIF(btrim(p_full_name), ''), full_name),
         phone = COALESCE(NULLIF(btrim(p_phone), ''), phone),
         updated_at = now()
   WHERE id = p_member_id;

  -- 803: an admin identity write leaves a trace.
  PERFORM public.write_audit('MEMBER_PROFILE_UPDATED_BY_ADMIN', 'users', p_member_id::text,
    jsonb_build_object('old_full_name', v_old_name, 'new_full_name', p_full_name,
                       'old_phone', v_old_phone, 'new_phone', p_phone,
                       'actor', auth.uid(),
                       'region', public._account_region_id(p_member_id)));

  PERFORM public.write_audit(
    'MEMBER_PROFILE_UPDATED',
    'users',
    p_member_id::text,
    jsonb_build_object(
      'full_name', p_full_name,
      'phone', p_phone
    )
  );
END;
$function$;

-- ── 6b. get_or_create_grace: default right, audit row
CREATE OR REPLACE FUNCTION public.get_or_create_grace(p_user_id uuid)
 RETURNS grace_accounts
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_row public.grace_accounts;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN NULL;
  END IF;
  IF auth.uid() <> p_user_id
     AND NOT public.has_permission('MEMBER_MODERATE', public._account_region_id(p_user_id)) THEN
    RETURN NULL;
  END IF;
  SELECT * INTO v_row FROM public.grace_accounts WHERE user_id = p_user_id;
  IF v_row IS NULL THEN
    INSERT INTO public.grace_accounts (user_id) VALUES (p_user_id)
    ON CONFLICT (user_id) DO NOTHING;
    SELECT * INTO v_row FROM public.grace_accounts WHERE user_id = p_user_id;
    -- 803: creating another member's grace account leaves a trace.
    IF p_user_id <> auth.uid() THEN
      PERFORM public.write_audit('GRACE_ACCOUNT_CREATED', 'grace_accounts', p_user_id::text,
        jsonb_build_object('actor', auth.uid(),
                           'region', public._account_region_id(p_user_id)));
    END IF;
  END IF;
  RETURN v_row;
END;
$function$;

-- ── 6c. add_admin_note: default right, audit row
CREATE OR REPLACE FUNCTION public.add_admin_note(p_complaint_id uuid, p_note text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_admin       uuid := auth.uid();
  v_complainant uuid;
BEGIN
  IF NOT (public.is_admin() OR public._is_owner_uid(auth.uid())) THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;

  SELECT complainant_id INTO v_complainant
    FROM public.complaints
   WHERE id = p_complaint_id;

  IF NOT public.has_permission('MEMBER_VIEW_COMPLAINTS', public._account_region_id(v_complainant)) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  UPDATE complaints
  SET admin_notes = array_append(COALESCE(admin_notes, '{}'), p_note),
      updated_at = NOW()
  WHERE id = p_complaint_id;

  -- 803: a complaint write leaves a trace.
  PERFORM public.write_audit('COMPLAINT_ADMIN_NOTE', 'complaints', p_complaint_id::text,
    jsonb_build_object('actor', auth.uid(), 'note', p_note,
                       'region', public._account_region_id(v_complainant)));

  IF v_complainant IS NOT NULL THEN
    INSERT INTO public.notifications
      (user_id, title, body, type, data, deep_link, idempotency_key,
       sender_id, priority, send_push)
    VALUES
      (v_complainant,
       'Admin Note Added',
       'An administrator has added a note to your complaint.',
       'complaint_note',
       jsonb_build_object('entity_type', 'complaint', 'entity_id', p_complaint_id::text, 'action', 'admin_note'),
       '/my-complaints',
       'complaint-note-' || p_complaint_id::text || '-' || now()::text,
       v_admin, 'normal', true)
    ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;

    INSERT INTO public.member_events (user_id, event_type, payload)
    VALUES (v_complainant, 'complaint_created',
            jsonb_build_object('complaint_id', p_complaint_id::text, 'action', 'admin_note'))
    ON CONFLICT DO NOTHING;
  END IF;
END;
$function$;

-- ── 7. restore_user: explicit grant before _enforce_member_status
CREATE OR REPLACE FUNCTION public.restore_user(p_user_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_status text;
  v_sanction record;
  v_revoked int := 0;
BEGIN
  SELECT account_status INTO v_status
  FROM public.users
  WHERE id = p_user_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Member not found';
  END IF;

  IF public._is_active_admin_uid(p_user_id) THEN
    RAISE EXCEPTION 'Admins are managed through the admin lifecycle';
  END IF;

  IF v_status IS DISTINCT FROM 'restricted' AND v_status IS DISTINCT FROM 'suspended' THEN
    RAISE EXCEPTION 'Member account is not restricted or suspended';
  END IF;

  -- 803: the empty-sanction path still runs _enforce_member_status, so the
  -- actor must pass an explicit grant check before anything is recomputed.
  IF NOT (public._is_owner_uid(auth.uid())
          OR public._has_explicit_grant(auth.uid(), 'MEMBER_MODERATE',
               public._account_region_id(p_user_id))) THEN
    RAISE EXCEPTION 'Not authorized for this member' USING ERRCODE = '42501';
  END IF;

  IF p_reason IS NULL OR btrim(p_reason) = '' THEN
    RAISE EXCEPTION 'Reason is required';
  END IF;

  FOR v_sanction IN
    SELECT s.id
    FROM public.sanctions s
    WHERE s.target_user_id = p_user_id
      AND s.is_active
      AND s.action_status = 'active'
  LOOP
    PERFORM public._member_exec_revoke_sanction(
      auth.uid(), v_sanction.id, p_reason
    );
    v_revoked := v_revoked + 1;
  END LOOP;

  PERFORM public._enforce_member_status(p_user_id);

  SELECT account_status INTO v_status
  FROM public.users
  WHERE id = p_user_id;

  RETURN jsonb_build_object(
    'success', true,
    'revoked_sanctions', v_revoked,
    'account_status', v_status
  );
END;
$function$;


-- ── 11. the five exec callers resolve their own target region ───────────────
-- 803 changes what a NULL region means for _exec_requires_grant: it resolves to
-- the actor's own assignment. These five passed a value that is NULL for almost
-- every row in prod (34 of 37 users have no region anywhere), so a governorate
-- admin with a scoped grant could reach any unplaced member or merchant. Each
-- caller now resolves the target itself and never passes NULL.

CREATE OR REPLACE FUNCTION public._member_exec_delete(p_actor uuid, p_member_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_status text;
BEGIN
  -- 658: the approver must hold the code. /* 658 */
  PERFORM public._exec_requires_grant(p_actor, 'MEMBER_DELETE', public._account_region_id(p_member_id));
  IF p_reason IS NULL OR btrim(p_reason) = '' THEN
    RAISE EXCEPTION 'Reason is required';
  END IF;
  SELECT account_status INTO v_status FROM public.users WHERE id = p_member_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Member not found';
  END IF;
  IF public._is_active_admin_uid(p_member_id) THEN
    RAISE EXCEPTION 'Admins are managed through the admin lifecycle';
  END IF;
  IF v_status = 'deactivated' THEN
    RAISE EXCEPTION 'Member account is already deactivated';
  END IF;

  -- 1. Soft-delete and anonymize user record
  UPDATE public.users SET
    account_status = 'deactivated',
    anonymized_at = now(),
    email = 'deleted-' || p_member_id::text || '@anonymized.invalid',
    full_name = NULL,
    phone = NULL,
    username = NULL,
    avatar_url = NULL,
    id_card_url = NULL,
    profile_photo_url = NULL,
    trade_license_url = NULL,
    driving_license_url = NULL
  WHERE id = p_member_id;

  -- 2. Cascade driver deactivation (if driver profile exists)
  IF EXISTS (SELECT 1 FROM public.drivers WHERE user_id = p_member_id) THEN
    UPDATE public.drivers SET
      is_online = false,
      is_active = false,
      status = 'suspended',
      updated_at = now()
    WHERE user_id = p_member_id;
  END IF;

  -- 3. Cascade merchant deactivation (if merchant profile exists)
  IF EXISTS (SELECT 1 FROM public.merchants WHERE owner_user_id = p_member_id) THEN
    UPDATE public.merchants SET
      is_open = false,
      status = 'suspended',
      updated_at = now()
    WHERE owner_user_id = p_member_id;
  END IF;

  -- 4. Deactivate all notification tokens for this user
  IF to_regclass('public.notification_tokens') IS NOT NULL THEN
    UPDATE public.notification_tokens SET
      is_active = false,
      updated_at = now()
    WHERE user_id = p_member_id;
  END IF;

  -- 5. Record timeline event & audit log
  INSERT INTO public.member_events (user_id, event_type, title, payload)
  VALUES (p_member_id, 'account_deactivated', 'Account deleted',
          jsonb_build_object('reason', p_reason));

  PERFORM public.write_audit(
    'MEMBER_DELETED', 'users', p_member_id::text,
    jsonb_build_object('actor', p_actor::text, 'reason', p_reason));
END;
$function$;


CREATE OR REPLACE FUNCTION public._member_exec_sanction(p_actor uuid, p_member_id uuid, p_sanction_type text, p_reason text, p_duration_days integer DEFAULT 0, p_amount numeric DEFAULT 0, p_evidence_url text DEFAULT NULL::text, p_via_approval boolean DEFAULT false)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_role text;
  v_status text;
  v_sanction_id uuid;
  v_event_type text;
  v_title text;
  v_body text;
BEGIN
  IF NOT public._valid_member_sanction_type(p_sanction_type) THEN
    RAISE EXCEPTION 'Invalid sanction type';
  END IF;
  -- 658: the approver must hold the code for this sanction type. /* 658 */
  PERFORM public._exec_requires_grant(
    p_actor,
    CASE p_sanction_type
      WHEN 'warning' THEN 'MEMBER_WARN'
      WHEN 'fine' THEN 'MEMBER_RESTRICT'
      WHEN 'suspension' THEN 'MEMBER_SUSPEND'
      ELSE 'MEMBER_BAN'
    END,
    public._account_region_id(p_member_id));
  IF p_reason IS NULL OR btrim(p_reason) = '' THEN
    RAISE EXCEPTION 'Reason is required';
  END IF;
  SELECT role, account_status INTO v_role, v_status
  FROM public.users WHERE id = p_member_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Member not found';
  END IF;
  IF public._is_active_admin_uid(p_member_id) THEN
    RAISE EXCEPTION 'Admins are managed through the admin lifecycle';
  END IF;
  IF v_status = 'deactivated' THEN
    RAISE EXCEPTION 'Member account is deactivated';
  END IF;
  IF p_sanction_type = 'permanent_ban'
     AND EXISTS (
       SELECT 1 FROM public.sanctions
       WHERE target_user_id = p_member_id
         AND sanction_type = 'permanent_ban'
         AND is_active
         AND action_status = 'active'
     ) THEN
    RAISE EXCEPTION 'Member already has an active permanent ban';
  END IF;

  INSERT INTO public.sanctions
    (target_user_id, target_role, sanction_type, reason, amount, duration_days,
     end_date, evidence_url, approving_admin_id, issued_by)
  VALUES (
    p_member_id, v_role, p_sanction_type, p_reason, p_amount, p_duration_days,
    CASE WHEN p_duration_days > 0
         THEN now() + (p_duration_days || ' days')::interval
         ELSE NULL END,
    p_evidence_url,
    CASE WHEN p_via_approval THEN p_actor ELSE NULL END,
    p_actor
  )
  RETURNING id INTO v_sanction_id;

  PERFORM public._enforce_member_status(p_member_id);

  v_event_type := CASE p_sanction_type
    WHEN 'suspension' THEN 'suspension'
    WHEN 'temporary_ban' THEN 'ban'
    WHEN 'permanent_ban' THEN 'ban'
    ELSE 'moderation_action'
  END;
  v_title := CASE p_sanction_type
    WHEN 'permanent_ban' THEN 'Account permanently banned'
    WHEN 'temporary_ban' THEN 'Account temporarily banned'
    WHEN 'suspension' THEN 'Account suspended'
    WHEN 'fine' THEN 'Account fined'
    ELSE 'Account restricted'
  END;
  v_body := CASE p_sanction_type
    WHEN 'permanent_ban' THEN 'Your account has been permanently banned.'
    WHEN 'temporary_ban' THEN 'Your account has been temporarily banned.'
    WHEN 'suspension' THEN 'Your account has been suspended.'
    WHEN 'fine' THEN 'A fine has been applied to your account.'
    ELSE 'Your account has been restricted.'
  END;

  INSERT INTO public.member_events (user_id, event_type, title, payload)
  VALUES (p_member_id, v_event_type, v_title,
          jsonb_build_object('sanction_id', v_sanction_id::text,
                             'sanction_type', p_sanction_type,
                             'reason', p_reason));

  PERFORM public.write_audit(
    'SANCTION_ISSUED', 'sanctions', v_sanction_id::text,
    jsonb_build_object('actor', p_actor::text, 'member_id', p_member_id::text,
                       'sanction_type', p_sanction_type, 'reason', p_reason,
                       'via_approval', p_via_approval));

  -- Member-facing notification carries NO admin identity (title is neutral).
  INSERT INTO public.notifications (user_id, title, body, type, data, deep_link, idempotency_key)
  VALUES (
    p_member_id, 'Moderation', v_body, 'moderation',
    jsonb_build_object('sanction_id', v_sanction_id::text,
                       'sanction_type', p_sanction_type),
    '/profile',
    'sanction-' || v_sanction_id::text
  )
  ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;

  RETURN v_sanction_id;
END;
$function$;


CREATE OR REPLACE FUNCTION public._member_exec_revoke_sanction(p_actor uuid, p_sanction_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_member_id uuid;
BEGIN
  SELECT target_user_id INTO v_member_id FROM public.sanctions WHERE id = p_sanction_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Sanction not found';
  END IF;
  -- 661: lifting a sanction needs the code imposing it needs. /* 661 */
  PERFORM public._exec_requires_grant(
    p_actor,
    CASE (SELECT s.sanction_type FROM public.sanctions s WHERE s.id = p_sanction_id)
      WHEN 'warning' THEN 'MEMBER_WARN'
      WHEN 'fine' THEN 'MEMBER_RESTRICT'
      WHEN 'suspension' THEN 'MEMBER_SUSPEND'
      ELSE 'MEMBER_BAN'
    END,
    public._account_region_id(v_member_id));
  IF NOT EXISTS (
    SELECT 1 FROM public.sanctions WHERE id = p_sanction_id AND action_status = 'active'
  ) THEN
    RAISE EXCEPTION 'Sanction is not active';
  END IF;
  IF p_reason IS NULL OR btrim(p_reason) = '' THEN
    RAISE EXCEPTION 'Reason is required';
  END IF;

  UPDATE public.sanctions
    SET action_status = 'revoked', is_active = false, updated_at = now()
    WHERE id = p_sanction_id;

  PERFORM public._enforce_member_status(v_member_id);

  INSERT INTO public.member_events (user_id, event_type, title, payload)
  VALUES (v_member_id, 'moderation_action', 'Sanction lifted',
          jsonb_build_object('sanction_id', p_sanction_id::text, 'reason', p_reason));

  PERFORM public.write_audit(
    'SANCTION_REVOKED', 'sanctions', p_sanction_id::text,
    jsonb_build_object('actor', p_actor::text, 'member_id', v_member_id::text,
                       'reason', p_reason));

  INSERT INTO public.notifications (user_id, title, body, type, data, deep_link, idempotency_key)
  VALUES (
    v_member_id, 'Moderation', 'Your account status has been restored.', 'moderation',
    jsonb_build_object('sanction_id', p_sanction_id::text),
    '/profile',
    'sanction-revoke-' || p_sanction_id::text || '-' || gen_random_uuid()::text
  )
  ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
END;
$function$;


CREATE OR REPLACE FUNCTION public._offer_exec_approve(p_actor uuid, p_offer_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant_id uuid;
  v_region_id uuid;
BEGIN
  IF p_actor IS NULL THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;
  SELECT merchant_id INTO v_merchant_id
    FROM public.offers WHERE id = p_offer_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Offer not found';
  END IF;
  -- 676: the approver must hold OFFER_APPROVE (owner passes outright;
  -- a region-less merchant needs an unscoped grant, per 658/655).
  v_region_id := coalesce(public._merchant_region_id(v_merchant_id), public._ops_scope_region(NULL));
  PERFORM public._exec_requires_grant(p_actor, 'OFFER_APPROVE', v_region_id);
  UPDATE public.offers SET is_active = true WHERE id = p_offer_id;
  PERFORM public.write_audit(
    'OFFER_APPROVED', 'offers', p_offer_id::text,
    jsonb_build_object('merchant_id', v_merchant_id::text,
                       'reason', p_reason, 'actor', p_actor::text));
END;
$function$;


CREATE OR REPLACE FUNCTION public._offer_exec_publish(p_actor uuid, p_offer_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant_id uuid;
  v_region_id uuid;
BEGIN
  IF p_actor IS NULL THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;
  SELECT merchant_id INTO v_merchant_id
    FROM public.offers WHERE id = p_offer_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Offer not found';
  END IF;
  -- 676: the publisher must hold OFFER_PUBLISH (owner passes outright).
  v_region_id := coalesce(public._merchant_region_id(v_merchant_id), public._ops_scope_region(NULL));
  PERFORM public._exec_requires_grant(p_actor, 'OFFER_PUBLISH', v_region_id);
  UPDATE public.offers
     SET is_active = true,
         starts_at = COALESCE(starts_at, now())
   WHERE id = p_offer_id;
  PERFORM public.write_audit(
    'OFFER_PUBLISHED', 'offers', p_offer_id::text,
    jsonb_build_object('merchant_id', v_merchant_id::text,
                       'reason', p_reason, 'actor', p_actor::text));
END;
$function$;

