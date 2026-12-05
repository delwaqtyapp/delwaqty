-- Rollback for 802: a bank reference stops being single-use, expiry goes back to
-- being computed at read time, and 'under_review' becomes a dead end again.
--
-- WARNING - read before running. This reopens all three defects 802 fixes:
--  * a transfer reference can fund a second top-up again once its first request
--    has left 'pending' (783's pending-only scan and partial index are still in
--    place, so the exact double-tap race stays closed, but an approved,
--    rejected, expired or cancelled reference is claimable again, and a deleted
--    request row leaves nothing behind that says the deposit was used);
--  * a request past its window can be credited again (approve stops looking at
--    expiry), and lowering topup_request_expiry_days expires rows
--    retroactively again because the queue and the sweep go back to computing
--    created_at + the current setting;
--  * a row that is in 'under_review' can be neither approved, rejected,
--    cancelled nor swept. Any row already sitting in that status when this runs
--    is stranded, and the only way out is the owner's SQL. 784's rollback has
--    the same shape for 'expired'.
--
-- What it deliberately keeps, and why:
--  * public.topup_transfer_references and public.topup_reference_events stay.
--    They are the record that a given bank deposit was used, by whom, for which
--    request and with what outcome. Dropping them would erase the evidence
--    behind every approval made while 802 was live, and it would silently
--    un-burn every reference - the fastest way to credit the same deposit
--    twice. They are inert once the functions below are gone: nothing writes to
--    them, and the append-only trigger is dropped so an operator can still
--    correct them by hand if a decision must be undone.
--  * topup_requests.expires_at stays, and its NOT NULL is dropped. The stamps
--    already written are the only record of the window each request was
--    approved against, and they are what the owner's override decisions were
--    made on. The column has to become nullable: the restored
--    create_topup_request does not fill it and the stamping trigger is gone, so
--    a NOT NULL here would refuse every new top-up request.
--  * topup_requests.override_by / override_reason / override_at stay. They name
--    the owner who approved an expired request and why; dropping them would
--    erase who made which call.
--
-- What it removes: the two triage RPCs, the override and rebind RPCs, the
-- transition helper, the reference lifecycle functions, the expiry policy
-- reader and all three triggers. The six patched bodies are put back to their
-- pre-802 text, and every reverse anchor must occur exactly once or the
-- rollback aborts without changing anything.
--
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.

-- ─── 1. the triggers, before the functions they call ─────────────────────
DROP TRIGGER IF EXISTS topup_requests_reference_bind ON public.topup_requests;
DROP TRIGGER IF EXISTS topup_requests_expiry_stamp ON public.topup_requests;
DROP TRIGGER IF EXISTS topup_reference_events_append_only ON public.topup_reference_events;

-- ─── 2. the new RPCs ─────────────────────────────────────────────────────
DROP FUNCTION IF EXISTS public.owner_rebind_topup_reference(uuid, numeric, text);
DROP FUNCTION IF EXISTS public.owner_approve_expired_topup_request(uuid, text);
DROP FUNCTION IF EXISTS public.admin_return_topup_to_queue(uuid, text);
DROP FUNCTION IF EXISTS public.admin_mark_topup_under_review(uuid, text);

-- ─── 3. the lifecycle internals ──────────────────────────────────────────
DROP FUNCTION IF EXISTS public._topup_apply_status(uuid, text, text, uuid);
DROP FUNCTION IF EXISTS public._topup_reference_note(uuid, text, uuid, text);
DROP FUNCTION IF EXISTS public._topup_reference_burn(uuid, uuid);
DROP FUNCTION IF EXISTS public._topup_reference_after_insert();
DROP FUNCTION IF EXISTS public._topup_reference_claim(text, text, uuid, numeric);
DROP FUNCTION IF EXISTS public._topup_ref_norm(text);
DROP FUNCTION IF EXISTS public._topup_expiry_days();
DROP FUNCTION IF EXISTS public._topup_expiry_stamp();
DROP FUNCTION IF EXISTS public._topup_reference_events_append_only();

-- ─── 4. the column keeps its history but stops being required ────────────
ALTER TABLE public.topup_requests ALTER COLUMN expires_at DROP NOT NULL;

-- ─── 5. create_topup_request: the claim comes out ────────────────────────
DO $rb_create$
DECLARE
  r      record;
  v_sig  regprocedure;
  v_hits integer := 0;
  v_def  text;
  v_n    integer;
  v_r1 constant text := $q$-- 802: one bank transfer funds one top-up, for good. Claimed and locked before
  -- the request row exists, so a retried or replayed submission stops here.
  -- Self-contained on purpose: the rollback takes this block out by its text.
  DECLARE
    v_802_ref jsonb;
  BEGIN
    v_802_ref := public._topup_reference_claim(p_payment_method, p_transfer_reference, v_uid, p_amount);
    IF NOT COALESCE((v_802_ref ->> 'ok')::boolean, false) THEN
      RETURN v_802_ref;
    END IF;
  END;

  SELECT region_id INTO v_region FROM public.user_region_preferences$q$;
  v_a1 constant text := $q$SELECT region_id INTO v_region FROM public.user_region_preferences$q$;
BEGIN
  FOR r IN
    SELECT p.oid::regprocedure AS sig, pg_get_functiondef(p.oid) AS def
      FROM pg_proc p
     WHERE p.pronamespace = 'public'::regnamespace
       AND p.proname = 'create_topup_request'
  LOOP
    IF position('_topup_reference_claim' in r.def) > 0 THEN
      v_hits := v_hits + 1;
      v_sig  := r.sig;
      v_def  := r.def;
    END IF;
  END LOOP;

  IF v_hits = 0 THEN
    RAISE NOTICE '802 rollback: create_topup_request does not claim a reference';
    RETURN;
  END IF;
  IF v_hits > 1 THEN
    RAISE EXCEPTION '802 rollback aborted: % create_topup_request bodies claim a reference', v_hits;
  END IF;

  v_n := (length(v_def) - length(replace(v_def, v_r1, ''))) / length(v_r1);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '802 rollback aborted: the create_topup_request block is present % times, expected once', v_n;
  END IF;
  v_def := replace(v_def, v_r1, v_a1);

  EXECUTE v_def;
  RAISE NOTICE '802 rollback: create_topup_request restored (%)', v_sig;
END
$rb_create$;

-- ─── 6. approve_topup_request: expiry and the burn come out ──────────────
DO $rb_approve$
DECLARE
  v_def text;
  v_n   integer;
  v_r1 constant text := $q$IF r.status NOT IN ('pending','under_review') THEN$q$;
  v_a1 constant text := $q$IF r.status <> 'pending' THEN$q$;
  v_r2 constant text := $q$-- 802: an expired request cannot be credited without the owner's override,
  -- and a reference funds one top-up in its lifetime.
  IF now() >= r.expires_at AND r.override_at IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REQUEST_EXPIRED', 'expires_at', r.expires_at);
  END IF;
  DECLARE
    v_802_ref jsonb;
  BEGIN
    v_802_ref := public._topup_reference_burn(r.id, auth.uid());
    IF NOT COALESCE((v_802_ref ->> 'ok')::boolean, false) THEN
      RETURN v_802_ref;
    END IF;
  END;

  -- Atomic credit: lock the wallet row, compute, write, ledger.$q$;
  v_a2 constant text := $q$-- Atomic credit: lock the wallet row, compute, write, ledger.$q$;
BEGIN
  v_def := pg_get_functiondef('public.approve_topup_request(uuid)'::regprocedure);

  v_n := (length(v_def) - length(replace(v_def, v_r1, ''))) / length(v_r1);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '802 rollback aborted: the approve_topup_request status line is present % times, expected once', v_n;
  END IF;
  v_def := replace(v_def, v_r1, v_a1);

  v_n := (length(v_def) - length(replace(v_def, v_r2, ''))) / length(v_r2);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '802 rollback aborted: the approve_topup_request block is present % times, expected once', v_n;
  END IF;
  v_def := replace(v_def, v_r2, v_a2);

  EXECUTE v_def;
END
$rb_approve$;

-- ─── 7. reject_topup_request ─────────────────────────────────────────────
DO $rb_reject$
DECLARE
  v_def text;
  v_n   integer;
  v_r1 constant text := $q$IF r.status NOT IN ('pending','under_review') THEN$q$;
  v_a1 constant text := $q$IF r.status <> 'pending' THEN$q$;
  v_r2 constant text := $q$PERFORM public._topup_reference_note(r.id, 'rejected', auth.uid(), p_reason);
  PERFORM public.write_audit('TOPUP_REJECTED', 'topup_requests', r.id::text,$q$;
  v_a2 constant text := $q$PERFORM public.write_audit('TOPUP_REJECTED', 'topup_requests', r.id::text,$q$;
BEGIN
  v_def := pg_get_functiondef('public.reject_topup_request(uuid,text)'::regprocedure);

  v_n := (length(v_def) - length(replace(v_def, v_r1, ''))) / length(v_r1);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '802 rollback aborted: the reject_topup_request status line is present % times, expected once', v_n;
  END IF;
  v_def := replace(v_def, v_r1, v_a1);

  v_n := (length(v_def) - length(replace(v_def, v_r2, ''))) / length(v_r2);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '802 rollback aborted: the reject_topup_request note line is present % times, expected once', v_n;
  END IF;
  v_def := replace(v_def, v_r2, v_a2);

  EXECUTE v_def;
END
$rb_reject$;

-- ─── 8. cancel_my_topup_request ──────────────────────────────────────────
DO $rb_cancel$
DECLARE
  v_def text;
  v_n   integer;
  v_r1 constant text := $q$IF r.status NOT IN ('pending','under_review') THEN$q$;
  v_a1 constant text := $q$IF r.status <> 'pending' THEN$q$;
  v_r2 constant text := $q$PERFORM public._topup_reference_note(r.id, 'cancelled', v_uid, v_reason);
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'cancelled');$q$;
  v_a2 constant text := $q$RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'cancelled');$q$;
BEGIN
  v_def := pg_get_functiondef('public.cancel_my_topup_request(uuid,text)'::regprocedure);

  v_n := (length(v_def) - length(replace(v_def, v_r1, ''))) / length(v_r1);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '802 rollback aborted: the cancel_my_topup_request status line is present % times, expected once', v_n;
  END IF;
  v_def := replace(v_def, v_r1, v_a1);

  v_n := (length(v_def) - length(replace(v_def, v_r2, ''))) / length(v_r2);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '802 rollback aborted: the cancel_my_topup_request note line is present % times, expected once', v_n;
  END IF;
  v_def := replace(v_def, v_r2, v_a2);

  EXECUTE v_def;
END
$rb_cancel$;

-- ─── 9. expire_stale_topup_requests ──────────────────────────────────────
DO $rb_expire$
DECLARE
  v_def text;
  v_n   integer;
  v_r1 constant text := $q$WHERE status IN ('pending','under_review')$q$;
  v_a1 constant text := $q$WHERE status = 'pending'$q$;
  v_r2 constant text := $q$AND expires_at < now()$q$;
  v_a2 constant text := $q$AND created_at < now() - make_interval(days => v_days)$q$;
  v_r3 constant text := $q$v_n := v_n + 1;
      PERFORM public._topup_reference_note(r.id, 'expired', NULL, 'expired without review after ' || v_days || ' days');$q$;
  v_a3 constant text := $q$v_n := v_n + 1;$q$;
BEGIN
  v_def := pg_get_functiondef('public.expire_stale_topup_requests()'::regprocedure);

  v_n := (length(v_def) - length(replace(v_def, v_r1, ''))) / length(v_r1);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '802 rollback aborted: the expire status line is present % times, expected once', v_n;
  END IF;
  v_def := replace(v_def, v_r1, v_a1);

  v_n := (length(v_def) - length(replace(v_def, v_r2, ''))) / length(v_r2);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '802 rollback aborted: the expire age line is present % times, expected once', v_n;
  END IF;
  v_def := replace(v_def, v_r2, v_a2);

  v_n := (length(v_def) - length(replace(v_def, v_r3, ''))) / length(v_r3);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '802 rollback aborted: the expire note line is present % times, expected once', v_n;
  END IF;
  v_def := replace(v_def, v_r3, v_a3);

  EXECUTE v_def;
END
$rb_expire$;

-- ─── 10. list_all_topup_requests ─────────────────────────────────────────
DO $rb_list$
DECLARE
  v_def text;
  v_n   integer;
  v_r1 constant text := $q$'expires_at', t.expires_at,$q$;
  v_a1 constant text := $q$'expires_at', t.created_at + make_interval(days => v_days),$q$;
  v_r2 constant text := $q$'expires_soon', (t.status IN ('pending','under_review')$q$;
  v_a2 constant text := $q$'expires_soon', (t.status = 'pending'$q$;
  v_r3 constant text := $q$AND t.expires_at <= now() + interval '2 days'),$q$;
  v_a3 constant text := $q$AND t.created_at + make_interval(days => v_days) <= now() + interval '2 days'),$q$;
BEGIN
  v_def := pg_get_functiondef('public.list_all_topup_requests(text)'::regprocedure);

  v_n := (length(v_def) - length(replace(v_def, v_r1, ''))) / length(v_r1);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '802 rollback aborted: the list expiry field is present % times, expected once', v_n;
  END IF;
  v_def := replace(v_def, v_r1, v_a1);

  v_n := (length(v_def) - length(replace(v_def, v_r2, ''))) / length(v_r2);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '802 rollback aborted: the list status field is present % times, expected once', v_n;
  END IF;
  v_def := replace(v_def, v_r2, v_a2);

  v_n := (length(v_def) - length(replace(v_def, v_r3, ''))) / length(v_r3);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '802 rollback aborted: the list soon field is present % times, expected once', v_n;
  END IF;
  v_def := replace(v_def, v_r3, v_a3);

  EXECUTE v_def;
END
$rb_list$;

-- ─── 11. final state ─────────────────────────────────────────────────────
DO $rb_final$
DECLARE
  v_def  text;
  r      record;
  v_hits integer := 0;
BEGIN
  IF to_regprocedure('public.owner_approve_expired_topup_request(uuid,text)') IS NOT NULL
     OR to_regprocedure('public.admin_mark_topup_under_review(uuid,text)') IS NOT NULL
     OR to_regprocedure('public.admin_return_topup_to_queue(uuid,text)') IS NOT NULL
     OR to_regprocedure('public.owner_rebind_topup_reference(uuid,numeric,text)') IS NOT NULL THEN
    RAISE EXCEPTION '802 rollback postcheck: an RPC survived';
  END IF;
  IF to_regprocedure('public._topup_apply_status(uuid,text,text,uuid)') IS NOT NULL
     OR to_regprocedure('public._topup_reference_burn(uuid,uuid)') IS NOT NULL
     OR to_regprocedure('public._topup_reference_note(uuid,text,uuid,text)') IS NOT NULL
     OR to_regprocedure('public._topup_reference_after_insert()') IS NOT NULL
     OR to_regprocedure('public._topup_expiry_days()') IS NOT NULL THEN
    RAISE EXCEPTION '802 rollback postcheck: a lifecycle internal survived';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_trigger
              WHERE tgname IN ('topup_requests_reference_bind','topup_requests_expiry_stamp',
                               'topup_reference_events_append_only') AND NOT tgisinternal) THEN
    RAISE EXCEPTION '802 rollback postcheck: a trigger survived';
  END IF;

  v_def := pg_get_functiondef('public.approve_topup_request(uuid)'::regprocedure);
  IF position('REQUEST_EXPIRED' in v_def) > 0 OR position('_topup_reference_burn' in v_def) > 0 THEN
    RAISE EXCEPTION '802 rollback postcheck: approve_topup_request still gates on expiry or burns a reference';
  END IF;
  IF position('under_review' in pg_get_functiondef('public.expire_stale_topup_requests()'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '802 rollback postcheck: the sweep still covers under_review';
  END IF;
  IF position('t.expires_at' in pg_get_functiondef('public.list_all_topup_requests(text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '802 rollback postcheck: the queue still reads the stored stamp';
  END IF;

  FOR r IN
    SELECT pg_get_functiondef(p.oid) AS def
      FROM pg_proc p
     WHERE p.pronamespace = 'public'::regnamespace
       AND p.proname = 'create_topup_request'
  LOOP
    IF position('_topup_reference_claim' in r.def) > 0 THEN
      v_hits := v_hits + 1;
    END IF;
  END LOOP;
  IF v_hits > 0 THEN
    RAISE EXCEPTION '802 rollback postcheck: create_topup_request still claims a reference';
  END IF;

  -- The two tables and the stamps stay on purpose (see the header). Prove they
  -- are still there, so a later drop cannot quietly take the evidence with it.
  IF to_regclass('public.topup_transfer_references') IS NULL
     OR to_regclass('public.topup_reference_events') IS NULL THEN
    RAISE EXCEPTION '802 rollback postcheck: the reference evidence tables are gone';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'topup_requests'
                    AND column_name = 'expires_at' AND is_nullable = 'YES') THEN
    RAISE EXCEPTION '802 rollback postcheck: expires_at is missing or still NOT NULL';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'topup_requests'
                    AND column_name = 'override_at') THEN
    RAISE EXCEPTION '802 rollback postcheck: the override stamps are gone';
  END IF;
END
$rb_final$;
