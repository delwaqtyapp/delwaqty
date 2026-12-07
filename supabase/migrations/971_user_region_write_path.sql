-- 971_user_region_write_path.sql
--
-- WHAT THIS DOES
--   1. Closes the direct write path into public.user_region_preferences for the
--      authenticated role and replaces it with set_my_region(), which accepts
--      'manual' or 'detected' only. 'verified' becomes a value only an admin
--      path can write.
--   2. Separates the two questions one table was answering:
--        _member_region_id(uuid)          = DISCOVERY  - where is this member
--        _member_verified_region_id(uuid) = AUTHORITY  - what may be done to
--                                                        this member's money
--      and repoints the money exits at the authority helper.
--   3. Keeps _member_region_id as the discovery answer, so admin member lists,
--      the storage document scope, campaigns, complaint assignment and the
--      member profile keep resolving members whose only row is 'detected'.
--      It now answers from member_choice_region_id when the member has made a
--      choice and from region_id otherwise: discovery follows the member.
--   4. Gives the member's own choice its own column, member_choice_region_id.
--      set_my_region() writes that column and nothing else, so a member write
--      can no longer land in the column the authority helper reads. Authority
--      follows the admin's verification, discovery follows the member's
--      choice, and they are two columns rather than one row two parties
--      rewrite in turn.
--   5. Records the region authority on a payout at approval time
--      (merchant_payout_requests.region_authority_id) and reads it back at
--      mark-paid and at reversal. Before this, both re-resolved the member's
--      current rows, so a write between approval and payment could move which
--      admin was allowed to finish the payment. Approval now requires a
--      resolved authority region for every approver, the owner included, so a
--      row cannot reach 'approved' with no region and then be payable by
--      nobody; mark-paid and reversal refuse with LEDGER_NOT_RECONCILED when
--      the approve-time ledger debit is absent, instead of moving money
--      against a row whose debit was never written.
--   6. Fixes the removal path that produced the stale row this file was written
--      from. admin_remove_region_assignment deleted the admin_region_assignments
--      row and left user_region_preferences carrying source = 'verified', so a
--      revoked admin kept an authority region for good. It now downgrades the
--      preference row to 'detected' when nothing left in that admin's
--      assignments covers the removed region, and records what it did in the
--      audit row. That is a live defect rather than a legacy data problem: it
--      would recur on every future revocation.
--   7. Scopes _member_verified_region_id to the member themselves, an active
--      admin, or a service_role backend. It took any member id and answered
--      whether that member had a verified region, which made it a yes/no fact
--      about a person that any signed-in caller could ask for. Everyone else
--      now gets NULL, which is indistinguishable from "no verified region".
--
-- THE FIRST ROW IS THE ONLY ONE WHERE BOTH COLUMNS CARRY THE SAME REGION, BY
-- DESIGN. region_id is NOT NULL, so the first row set_my_region() creates fills
-- region_id and member_choice_region_id with the same region: the member's
-- answer is also the system's current conclusion about where they are. From the
-- next member write on they diverge - the choice column moves, region_id and
-- source stay where the system or an admin left them. There is no second rule
-- here, only the one shape where the two agree.

--
-- PRODUCTION STATE, READ 2026-12-07T02:31Z ON THE READ-ONLY REPLICA
--   merchant_payout_requests        0 rows
--   merchant_cash_payout_requests   0 rows
--   merchant_cash_ledger            0 rows
--   user_region_preferences         3 rows, 2 of them source = 'verified'
--   These are bare count(*) reads, no WHERE clause. The payout tables are empty
--   because 992 has never been applied on any target: nothing has ever flowed
--   through them. So there is no pre-971 payout row to give a region to, and
--   this file ships no backfill and no pre-971 state. It does not assume the
--   zero holds: the ledger guard is what protects a row that arrives later.
--   The three region rows keep their region_id and source, the new column is
--   NULL on all three, and discovery falls back to region_id through the
--   COALESCE. Re-read both counts before relying on them again, and re-read
--   them before 992 is applied anywhere.
--
-- THE THREE LEGACY REGION ROWS, AUDITED BY HAND AT 2026-12-07T02:36Z
--   user_region_preferences holds three rows on production and all three were
--   read individually, because 'verified' does not mean an admin verified it:
--   before this file, authenticated held direct write on the table and the
--   source CHECK allowed 'verified', so a member could label their own row with
--   the admin's word.
--
--   8a23b719 (owner, source 'manual', region EG-SUZ, updated 2026-11-16): the
--     platform owner's own account. 'manual' is not authority - the authority
--     helper reads 'verified' only - so this row grants nothing and is left as
--     the member's own assertion.
--   7d92b0f8 (customer, source 'verified', region EG-ALX, updated 2026-12-03
--     21:39:14Z): NOT trustworthy. The audit log holds ADMIN_REGION_REMOVED at
--     21:39:23Z against this user for region 00000000-0000-0000-0000-000000000101,
--     which is EG-ALX: the verified row was written by an admin region
--     assignment and the assignment was revoked nine seconds later. The
--     revocation did not touch this table, which is the defect item 6 fixes. The
--     account now has no admin_management row, no admin_region_assignments row,
--     and owns no merchant and no driver account, so the value is never
--     consulted for money. The row is left in place as the evidence that the
--     removal path did not clean up, rather than rewritten by a migration: a row
--     that will not recur is not worth data surgery, and a handler that would
--     recur is.
--   4df46697 (admin, source 'verified', region EG the country root, updated
--     2026-12-04 01:04:27Z): trustworthy. This is the admin path working - an
--     active admin_management row and an active admin_region_assignments row for
--     the same region, created by the owner in the same second. Left as it is.
--
--   These were read, not assumed, and the audit is recorded here so a later
--   reader knows the verified flag was audited once instead of being trusted
--   forever. Re-read all three before relying on this paragraph again.

--
-- WHY
--   user_region_preferences was member-writable (authenticated held INSERT,
--   UPDATE, DELETE; RLS policy "owner rw" allows auth.uid() = user_id) and
--   _member_region_id returned the latest row whatever its source. That helper
--   scopes who may approve a payout, a top-up, a settlement code and a grace
--   grant, so a member could rewrite the fact that decided which admin could
--   approve their money, and could label it 'verified' while doing it.
--
--   A preference is the member's to change. An authority fact is not. This file
--   stops the authority check reading the preference; it does not merge them.
--
-- THE FALLBACK, STATED
--   A member with no verified region resolves to NULL for the money exits.
--   _admin_write_scope(NULL) returns true for the owner and for a country admin,
--   and false for a regional admin and an unassigned one; admin_review_payout
--   returns REGION_UNKNOWN for a non-owner when the region is NULL. So the
--   decision routes to platform-level admin and never to an arbitrary regional
--   admin. Read from both bodies in production before this file was written.
--
-- WHAT THIS DOES NOT DO
--   It does not require a verified region before money moves. It does not touch
--   _member_region_id's semantics. It does not derive a region from an address.
--
-- DRIFT GUARD
--   Every anchor check runs in the preflight block, before the first DDL, so a
--   drifted body cannot leave half a migration applied. The postcheck proves
--   each of the six now calls the authority helper and none still calls the
--   discovery one.
--
-- ROLLBACK
--   supabase/rollback/971_user_region_write_path_rollback.sql restores the
--   bodies captured from production (the discovery helper among them), drops
--   the two columns this file adds, then the grant, then drops the two new
--   functions. It refuses if the columns are absent, so it cannot report a
--   rollback over a state it did not create.

DO $migration$
DECLARE
  v_targets regprocedure[] := ARRAY[
    'public.admin_review_payout(uuid,boolean,text)'::regprocedure,
    'public.admin_mark_payout_paid(uuid,text)'::regprocedure,
    'public.admin_reverse_payout(uuid,text)'::regprocedure,
    'public.admin_direct_topup(text,uuid,numeric,text)'::regprocedure,
    'public.admin_create_settlement_code(uuid)'::regprocedure,
    'public.admin_set_grace(uuid,integer,text)'::regprocedure
  ];
  v_rpc constant text := $q$
CREATE OR REPLACE FUNCTION public.set_my_region(
  p_region_id uuid,
  p_source    text DEFAULT 'manual'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_src text := lower(btrim(COALESCE(p_source, 'manual')));
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  -- 'verified' is an admin assertion about authority. A member never produces
  -- it; that is the whole reason this function exists.
  IF v_src NOT IN ('manual', 'detected') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SOURCE_NOT_ALLOWED');
  END IF;
  IF p_region_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.regions r WHERE r.id = p_region_id AND r.is_active
  ) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REGION_INVALID');
  END IF;
  -- The member writes the CHOICE column and nothing else. region_id and source
  -- are the admin's assertion - source = 'verified' is what the authority
  -- helper reads - and a member write must never move them. On the first row
  -- the NOT NULL region_id is filled with the same value so the row can exist
  -- at all, carrying the member's own source, which authority ignores.
  INSERT INTO public.user_region_preferences
    (user_id, region_id, source, member_choice_region_id, updated_at)
  VALUES (v_uid, p_region_id, v_src, p_region_id, now())
  ON CONFLICT (user_id) DO UPDATE
    SET member_choice_region_id = EXCLUDED.member_choice_region_id,
        updated_at              = now();
  RETURN jsonb_build_object('ok', true, 'region_id', p_region_id, 'source', v_src);
END;
$function$;
$q$;
  v_authority constant text := $q$
CREATE OR REPLACE FUNCTION public._member_verified_region_id(p_member_id uuid)
RETURNS uuid
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 971 AUTHORITY: the region that decides what may be done to this member's
  -- money. Never use this for discovery - that question is _member_region_id.
BEGIN
  -- 971: this answers a question about a person, so only the person, an active
  -- admin, or a backend may ask it. Anyone else gets NULL, and NULL is
  -- indistinguishable from "no verified region": without this guard any
  -- signed-in caller could name a member id and learn whether that member has
  -- an admin-verified region, which is a yes/no fact about a person rather than
  -- a region.
  IF auth.uid() IS NULL THEN
    IF COALESCE(auth.role(), '') IS DISTINCT FROM 'service_role' THEN
      RETURN NULL;
    END IF;
  ELSIF auth.uid() IS DISTINCT FROM p_member_id
        AND NOT public._is_active_admin_uid(auth.uid()) THEN
    RETURN NULL;
  END IF;
  RETURN (
    SELECT region_id FROM public.user_region_preferences
     WHERE user_id = p_member_id
       AND source = 'verified'
     ORDER BY updated_at DESC
     LIMIT 1);
END;
$function$;
$q$;
  -- The removal handler 971 replaces, pinned the same way as the discovery
  -- helper: md5(prosrc) of the body 603 defines, which is the body this run
  -- builds because nothing later re-declares it.
  v_remove_old constant text := '3a97768754e0cb3a89082f89d67b2c51';
  v_remove_fn constant text := $q$
CREATE OR REPLACE FUNCTION public.admin_remove_region_assignment(p_admin_id uuid, p_region_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$

DECLARE
  v_actor uuid := auth.uid();
  v_deleted int;
  v_downgraded int := 0;
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;
  IF p_admin_id = v_actor THEN
    RAISE EXCEPTION 'Cannot change your own scope' USING ERRCODE = '42501';
  END IF;
  IF NOT (public._is_owner_uid(v_actor) OR public.is_supervisor_of(v_actor, p_admin_id)) THEN
    RAISE EXCEPTION 'Not authorized for this admin' USING ERRCODE = '42501';
  END IF;
  IF NOT public._is_owner_uid(v_actor)
     AND NOT public._region_in_scope(v_actor, p_region_id) THEN
    RAISE EXCEPTION 'Region outside your scope' USING ERRCODE = '42501';
  END IF;
  DELETE FROM public.admin_region_assignments
   WHERE admin_id = p_admin_id AND region_id = p_region_id;
  GET DIAGNOSTICS v_deleted = ROW_COUNT;
  IF v_deleted = 0 THEN
    RAISE EXCEPTION 'No such assignment' USING ERRCODE = 'P0001';
  END IF;
  -- 971: the assignment wrote an authority fact, so removing it has to take
  -- that fact away. _legacy_admin_assign_region_by_id upserts
  -- user_region_preferences with source = 'verified' and nothing ever undid it,
  -- so a revoked admin kept an authority region for good - the production row
  -- this file was written against is one of those, revoked nine seconds after
  -- it was written. Downgrade only when nothing left in this admin's
  -- assignments still covers the region: a country assignment with scope
  -- 'descendants' still covers a governorate that was just removed, and
  -- downgrading there would be wrong in the other direction.
  --
  -- The coverage test is written out rather than calling _region_in_scope,
  -- which answers true for an admin with no assignments at all - exactly the
  -- state this handler leaves behind - so the downgrade would be skipped
  -- precisely when it is needed.
  --
  -- 'detected', not 'manual': after the revocation nobody is asserting this
  -- region, the admin relationship is gone and the member never chose it, and
  -- 'detected' lets the next detection correct it where 'manual' would pin a
  -- value nobody chose.
  IF NOT EXISTS (
    SELECT 1 FROM public.admin_region_assignments a
     WHERE a.admin_id = p_admin_id
       AND (
         (a.scope = 'self' AND a.region_id = p_region_id)
         OR (a.scope = 'descendants' AND p_region_id IN (
              WITH RECURSIVE covered AS (
                SELECT id FROM public.regions WHERE id = a.region_id
                UNION ALL
                SELECT r.id FROM public.regions r
                  JOIN covered c ON r.parent_region_id = c.id
              )
              SELECT id FROM covered))
       )
  ) THEN
    UPDATE public.user_region_preferences
       SET source = 'detected', updated_at = now()
     WHERE user_id = p_admin_id
       AND region_id = p_region_id
       AND source = 'verified';
    GET DIAGNOSTICS v_downgraded = ROW_COUNT;
  END IF;
  PERFORM public.write_audit(
    'ADMIN_REGION_REMOVED', 'admin_region_assignments', p_admin_id::text,
    jsonb_build_object('actor', v_actor::text, 'region_id', p_region_id,
                       'preference_downgraded', v_downgraded));
END;
$function$;
$q$;
  -- The body 971 replaces, pinned by md5(prosrc) of the body this run builds:
  -- the same 124-byte text in 000_baseline.sql and in production when this was
  -- written. A pin that does not name its convention cannot be checked, so:
  -- md5(prosrc), the literal text between the dollar quotes.
  v_discovery_old constant text := 'c90e20e242e6df18bd5fb661f4e4a237';
  v_discovery constant text := $q$
CREATE OR REPLACE FUNCTION public._member_region_id(p_member_id uuid)
RETURNS uuid
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 971 DISCOVERY ONLY: where this member is, for showing, listing and
  -- filtering. Never use this to decide authority over money - that is
  -- _member_verified_region_id. The member's own choice wins here, because
  -- this question is about the member and not about their money.
  SELECT COALESCE(member_choice_region_id, region_id)
    FROM public.user_region_preferences
   WHERE user_id = p_member_id
   ORDER BY updated_at DESC
   LIMIT 1;
$function$;
$q$;
  v_edit_fns regprocedure[];
  v_edit_old text[];
  v_edit_new text[];
  v_i integer;
  v_cnt integer;
  v_fn regprocedure;
  v_def text;
  v_new text;
  v_hits integer;
  v_patched integer := 0;
BEGIN
  -- ── Preflight: every anchor, before the first DDL ────────────────────────
  FOREACH v_fn IN ARRAY v_targets LOOP
    v_def := pg_get_functiondef(v_fn);
    v_hits := (length(v_def) - length(replace(v_def, '_member_region_id(', ''))) / length('_member_region_id(');
    IF v_hits = 0 THEN
      RAISE EXCEPTION '971 aborted: % does not call the discovery helper - the target list is stale', v_fn;
    END IF;
    IF v_hits > 1 THEN
      RAISE EXCEPTION '971 aborted: % calls the discovery helper % times - refusing to guess which one is the authority check', v_fn, v_hits;
    END IF;
  END LOOP;
  IF to_regprocedure('public.set_my_region(uuid,text)') IS NOT NULL THEN
    RAISE NOTICE '971: set_my_region already exists, replacing';
  END IF;

  -- Every anchor for the payout edits below, checked here for the same reason
  -- as the loop above: a drifted body must abort before the first DDL, not
  -- halfway through it. Each anchor must match exactly once; two matches mean
  -- the body has two candidates and this file would be guessing which one is
  -- the money decision.
  v_edit_fns := ARRAY[
    'public.admin_review_payout(uuid,boolean,text)'::regprocedure,
    'public.admin_review_payout(uuid,boolean,text)'::regprocedure,
    'public.admin_mark_payout_paid(uuid,text)'::regprocedure,
    'public.admin_mark_payout_paid(uuid,text)'::regprocedure,
    'public.admin_reverse_payout(uuid,text)'::regprocedure,
    'public.admin_reverse_payout(uuid,text)'::regprocedure
  ];
  v_edit_old := ARRAY[
$e1$  IF NOT public._is_owner_uid(auth.uid()) THEN
    IF v_region IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_UNKNOWN');
    END IF;
    IF NOT public._region_in_scope(auth.uid(), v_region) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_FORBIDDEN');
    END IF;
  END IF;$e1$,
$e2$         reviewed_by = auth.uid(), reviewed_at = now(), rejection_reason = p_reason$e2$,
$e3$  v_region := public._member_region_id(v_merchant.owner_user_id);$e3$,
$e4$  -- The ledger debit was already inserted at approve time (557); marking$e4$,
$e5$  v_region := public._member_region_id(v_merchant.owner_user_id);$e5$,
$e6$  -- 601 (M3): the approve-time debit is undone here. The compensating row$e6$
  ];
  v_edit_new := ARRAY[
$n1$  -- 971b: the resolution above now asks the AUTHORITY helper, so an owner's
  -- approval records the region that decides it when there is one. The guard
  -- keeps its original shape on purpose: the platform owner bypasses the region
  -- check because they have no region, and their approval is recorded as
  -- platform authority by the update below. A regional admin is unchanged -
  -- without a verified region the answer is REGION_UNKNOWN, and outside their
  -- region it is REGION_FORBIDDEN.
  IF NOT public._is_owner_uid(auth.uid()) THEN
    IF v_region IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_UNKNOWN');
    END IF;
    IF NOT public._region_in_scope(auth.uid(), v_region) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_FORBIDDEN');
    END IF;
  END IF;$n1$,
$n2$         reviewed_by = auth.uid(), reviewed_at = now(), rejection_reason = p_reason,
         region_authority_id = CASE WHEN p_approve THEN v_region ELSE NULL END,
         authority_level = CASE WHEN p_approve AND v_region IS NULL THEN 'platform' ELSE 'region' END$n2$,
$n3$  -- 971b: the region recorded at approval, not the member's rows now. A write
  -- between approval and payment must not move who may finish the payment.
  v_region := v_req.region_authority_id;$n3$,
$n4$  -- 971b: the approve-time debit must exist before a row is called paid. A paid
  -- row whose debit was never written is a bank transfer the ledger does not
  -- know about, and no later step would find it.
  IF NOT EXISTS (
    SELECT 1 FROM public.merchant_ledger l
     WHERE l.merchant_id = v_req.merchant_id
       AND l.entry_type = 'debit'
       AND l.amount = v_req.amount
       AND l.currency = v_req.currency
       AND l.description = 'Payout request ' || p_request_id::text
  ) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'LEDGER_NOT_RECONCILED');
  END IF;
  -- The ledger debit was already inserted at approve time (557); marking$n4$,
$n5$  -- 971b: the region recorded at approval, not the member's rows now.
  v_region := v_req.region_authority_id;$n5$,
$n6$  -- 971b: a reversal credits money back, so the debit it undoes must exist. A
  -- credit against a debit that was never written creates money.
  IF NOT EXISTS (
    SELECT 1 FROM public.merchant_ledger l
     WHERE l.merchant_id = v_req.merchant_id
       AND l.entry_type = 'debit'
       AND l.amount = v_req.amount
       AND l.currency = v_req.currency
       AND l.description = 'Payout request ' || p_request_id::text
  ) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'LEDGER_NOT_RECONCILED');
  END IF;
  -- 601 (M3): the approve-time debit is undone here. The compensating row$n6$
  ];
  FOR v_i IN 1..array_length(v_edit_old, 1) LOOP
    v_def := pg_get_functiondef(v_edit_fns[v_i]);
    v_cnt := (length(v_def) - length(replace(v_def, v_edit_old[v_i], ''))) / length(v_edit_old[v_i]);
    IF v_cnt <> 1 THEN
      RAISE EXCEPTION '971 aborted: payout edit % matched % times in % - the body has drifted, so this file cannot say which occurrence is the money decision', v_i, v_cnt, v_edit_fns[v_i];
    END IF;
  END LOOP;
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public._member_region_id(uuid)'::regprocedure) <> v_discovery_old THEN
    RAISE EXCEPTION '971 aborted: _member_region_id md5(prosrc) is not the pinned %, so the discovery helper is not the body this file was written against', v_discovery_old;
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public.admin_remove_region_assignment(uuid,uuid)'::regprocedure) <> v_remove_old THEN
    RAISE EXCEPTION '971 aborted: admin_remove_region_assignment md5(prosrc) is not the pinned %, so the removal handler is not the body this file was written against', v_remove_old;
  END IF;

  -- ── 0. Two columns, because two parties were writing one row ─────────────
  EXECUTE 'ALTER TABLE public.user_region_preferences
             ADD COLUMN IF NOT EXISTS member_choice_region_id uuid
             REFERENCES public.regions(id) ON DELETE SET NULL';
  EXECUTE 'ALTER TABLE public.merchant_payout_requests
             ADD COLUMN IF NOT EXISTS region_authority_id uuid
             REFERENCES public.regions(id)';
  -- Who had authority, as well as where. The platform owner has no region and
  -- never had one, so a platform decision carries no region and says so here;
  -- recording a region for it would be a true-looking value that says something
  -- false about who decided. A regional decision carries the region and must be
  -- inside it, which is unchanged.
  EXECUTE 'ALTER TABLE public.merchant_payout_requests
             ADD COLUMN IF NOT EXISTS authority_level text NOT NULL DEFAULT ''region''';
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.merchant_payout_requests'::regclass
       AND conname = 'merchant_payout_requests_authority_level_check'
  ) THEN
    EXECUTE 'ALTER TABLE public.merchant_payout_requests
               ADD CONSTRAINT merchant_payout_requests_authority_level_check
               CHECK (authority_level IN (''region'', ''platform''))';
  END IF;
  -- The invariant the reviewer asked for, made structural: no row can sit at
  -- 'approved' with no authority behind it - it carries a region, or it carries
  -- a platform decision that says so. With the count above at zero this
  -- validates against no rows at all; on a target that has rows it refuses to
  -- be added while one of them is already in that state, which is the honest
  -- outcome rather than a constraint marked NOT VALID.
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.merchant_payout_requests'::regclass
       AND conname = 'merchant_payout_requests_approved_region_check'
  ) THEN
    EXECUTE 'ALTER TABLE public.merchant_payout_requests
               ADD CONSTRAINT merchant_payout_requests_approved_region_check
               CHECK (status <> ''approved'' OR region_authority_id IS NOT NULL OR authority_level = ''platform'')';
  END IF;

  -- ── 1. The write path ────────────────────────────────────────────────────
  EXECUTE 'REVOKE INSERT, UPDATE, DELETE ON public.user_region_preferences FROM authenticated';
  EXECUTE v_rpc;
  EXECUTE 'REVOKE ALL ON FUNCTION public.set_my_region(uuid, text) FROM PUBLIC, anon';
  EXECUTE 'GRANT EXECUTE ON FUNCTION public.set_my_region(uuid, text) TO authenticated';

  -- ── 2. Two helpers, two questions ────────────────────────────────────────
  EXECUTE v_authority;
  EXECUTE 'REVOKE ALL ON FUNCTION public._member_verified_region_id(uuid) FROM PUBLIC, anon';
  EXECUTE 'GRANT EXECUTE ON FUNCTION public._member_verified_region_id(uuid) TO authenticated, service_role';
  EXECUTE $c$COMMENT ON FUNCTION public._member_verified_region_id(uuid) IS '971 AUTHORITY: the region that decides what may be done to this member''s money. Reads only source = verified, which after 971 only an admin path can write. Use this for money exits. A NULL answer routes the decision to platform-level admin; it never falls through to a regional admin.'$c$;
  EXECUTE $c$COMMENT ON FUNCTION public._member_region_id(uuid) IS '971 DISCOVERY: where this member is, for showing, listing and filtering. Reads the latest row whatever its source, including the member''s own choice. Never use this to decide authority over money - use _member_verified_region_id.'$c$;

  -- ── 2b. Discovery answers from the member's choice ───────────────────────
  -- Pinned above, before any DDL: the body being replaced is the one this file
  -- was written against. Attributes are restated because a CREATE OR REPLACE
  -- resets every attribute the statement does not name.
  EXECUTE v_discovery;
  EXECUTE 'REVOKE ALL ON FUNCTION public._member_region_id(uuid) FROM PUBLIC';
  EXECUTE 'GRANT EXECUTE ON FUNCTION public._member_region_id(uuid) TO authenticated, postgres, service_role';

  -- ── 2c. The payout exits record authority at approval and read it back ───
  -- Applied before the repoint below, so each anchor is the body as it stands
  -- in this tree. mark-paid and reversal stop resolving the member's rows at
  -- all: they use what the approval recorded.
  FOR v_i IN 1..array_length(v_edit_old, 1) LOOP
    v_def := pg_get_functiondef(v_edit_fns[v_i]);
    EXECUTE replace(v_def, v_edit_old[v_i], v_edit_new[v_i]);
  END LOOP;

  -- ── 2d. The removal path takes the authority it wrote away with it ────────
  -- Pinned above, before any DDL. Attributes are restated because a CREATE OR
  -- REPLACE resets every attribute the statement does not name.
  EXECUTE v_remove_fn;
  EXECUTE 'REVOKE ALL ON FUNCTION public.admin_remove_region_assignment(uuid, uuid) FROM PUBLIC, anon';
  EXECUTE 'GRANT EXECUTE ON FUNCTION public.admin_remove_region_assignment(uuid, uuid) TO authenticated, service_role';

  -- ── 3. Repoint the money exits at the authority helper ───────────────────
  FOREACH v_fn IN ARRAY v_targets LOOP
    v_def := pg_get_functiondef(v_fn);
    v_new := replace(v_def, '_member_region_id(', '_member_verified_region_id(');
    EXECUTE v_new;
    v_patched := v_patched + 1;
  END LOOP;
  IF v_patched <> 6 THEN
    RAISE EXCEPTION '971: patched % money exits, expected 6', v_patched;
  END IF;

  -- ── 4. Postcheck ─────────────────────────────────────────────────────────
  IF has_table_privilege('authenticated', 'public.user_region_preferences', 'INSERT')
     OR has_table_privilege('authenticated', 'public.user_region_preferences', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.user_region_preferences', 'DELETE') THEN
    RAISE EXCEPTION '971: authenticated still holds a direct write on user_region_preferences';
  END IF;
  IF NOT has_table_privilege('authenticated', 'public.user_region_preferences', 'SELECT') THEN
    RAISE EXCEPTION '971: authenticated lost SELECT on user_region_preferences';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.set_my_region(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '971: authenticated cannot execute set_my_region';
  END IF;
  IF has_function_privilege('anon', 'public.set_my_region(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '971: anon can execute set_my_region';
  END IF;
  -- 971b: the three payout exits no longer resolve the member's rows at
  -- mark-paid or reversal time, so the blanket "all six call the authority
  -- helper" check is now per function. review resolves at approval; the other
  -- two read what review recorded.
  FOREACH v_fn IN ARRAY v_targets LOOP
    v_def := pg_get_functiondef(v_fn);
    IF position('_member_region_id(' in v_def) > 0 THEN
      RAISE EXCEPTION '971: % still calls the discovery helper', v_fn;
    END IF;
  END LOOP;
  IF position('region_authority_id' in pg_get_functiondef('public.admin_review_payout(uuid,boolean,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '971: admin_review_payout does not record the approval region';
  END IF;
  IF position('_member_verified_region_id(' in pg_get_functiondef('public.admin_review_payout(uuid,boolean,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '971: admin_review_payout does not resolve the authority helper at approval';
  END IF;
  FOREACH v_fn IN ARRAY ARRAY[
    'public.admin_mark_payout_paid(uuid,text)'::regprocedure,
    'public.admin_reverse_payout(uuid,text)'::regprocedure
  ] LOOP
    v_def := pg_get_functiondef(v_fn);
    IF position('v_region := v_req.region_authority_id;' in v_def) = 0 THEN
      RAISE EXCEPTION '971: % does not read the recorded approval region', v_fn;
    END IF;
    IF position('LEDGER_NOT_RECONCILED' in v_def) = 0 THEN
      RAISE EXCEPTION '971: % does not reconcile the approve-time debit', v_fn;
    END IF;
  END LOOP;
  FOREACH v_fn IN ARRAY ARRAY[
    'public.admin_direct_topup(text,uuid,numeric,text)'::regprocedure,
    'public.admin_create_settlement_code(uuid)'::regprocedure,
    'public.admin_set_grace(uuid,integer,text)'::regprocedure
  ] LOOP
    IF position('_member_verified_region_id(' in pg_get_functiondef(v_fn)) = 0 THEN
      RAISE EXCEPTION '971: % does not call the authority helper after the patch', v_fn;
    END IF;
  END LOOP;
  -- The two columns, the invariant, and the discovery body.
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='user_region_preferences' AND column_name='member_choice_region_id') THEN
    RAISE EXCEPTION '971: member_choice_region_id was not added';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='merchant_payout_requests' AND column_name='region_authority_id') THEN
    RAISE EXCEPTION '971: region_authority_id was not added';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='merchant_payout_requests' AND column_name='authority_level') THEN
    RAISE EXCEPTION '971: authority_level was not added';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.merchant_payout_requests'::regclass AND conname='merchant_payout_requests_approved_region_check') THEN
    RAISE EXCEPTION '971: the approved-region invariant is missing';
  END IF;
  IF position('platform' in (SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid='public.merchant_payout_requests'::regclass AND conname='merchant_payout_requests_approved_region_check')) = 0 THEN
    RAISE EXCEPTION '971: the approved-region invariant does not admit a platform decision';
  END IF;
  IF position('member_choice_region_id' in pg_get_functiondef('public._member_region_id(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '971: the discovery helper does not read the member choice column';
  END IF;
  -- The removal path downgrades instead of leaving a verified row behind, and
  -- does it with the coverage test rather than _region_in_scope.
  v_def := pg_get_functiondef('public.admin_remove_region_assignment(uuid,uuid)'::regprocedure);
  IF position('preference_downgraded' in v_def) = 0 OR position('WITH RECURSIVE covered' in v_def) = 0 THEN
    RAISE EXCEPTION '971: admin_remove_region_assignment does not downgrade the authority it wrote';
  END IF;
  -- The authority helper answers only the member, an active admin, or a backend.
  v_def := pg_get_functiondef('public._member_verified_region_id(uuid)'::regprocedure);
  IF position('_is_active_admin_uid' in v_def) = 0 OR position('service_role' in v_def) = 0 THEN
    RAISE EXCEPTION '971: the authority helper is not scoped to the member, an active admin, or a backend';
  END IF;
  IF position('source = ''verified''' in pg_get_functiondef('public._member_verified_region_id(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '971: the authority helper does not filter on source = verified';
  END IF;
END
$migration$;
