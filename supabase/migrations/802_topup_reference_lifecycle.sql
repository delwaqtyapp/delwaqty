-- 802 — a bank reference is single-use for good, a top-up request has an expiry
-- it cannot be credited past, and 'under_review' stops being a status nothing
-- can leave.
--
-- Three defects on the customer top-up path. All three are money.
--
-- A. The transfer reference had no lifecycle. It was deduped by scanning
--    topup_requests, and only while a request was still pending (783 adds that
--    scan and a partial unique index). Nothing recorded that a reference had
--    already funded a wallet, so once the request row moved to approved,
--    rejected, cancelled or expired - or the row was deleted - the same bank
--    deposit could fund a second top-up, and the Owner approving from a bank
--    statement has no way to see that he already approved that line.
--    Now: public.topup_transfer_references holds one row per (payment_method,
--    normalized reference). It is created on the first submission and keeps the
--    first account and the first amount. It becomes 'approved' inside the
--    approval transaction, and 'approved' is a permanent burn: no later
--    submission can claim it and no later approval can credit it, whatever
--    happens to the request rows. Every attempt writes an append-only row in
--    public.topup_reference_events that carries the request id as a plain
--    uuid, so the history survives the request being cancelled or deleted.
--
-- B. Expiry was computed at read time. 784 stamps nothing: the queue and the
--    sweep both compute created_at + the current topup_request_expiry_days, so
--    lowering the setting retroactively expires rows that were created under
--    the old one; the sweep only looks at 'pending'; and approve_topup_request
--    never looks at expiry at all, so an expired request can still be credited.
--    Now: topup_requests.expires_at is stamped per row from the setting in
--    force when the row is created, the queue and the sweep read that column,
--    and approve refuses an expired request with REQUEST_EXPIRED. The one way
--    through is the owner's override, which requires a reason, stamps
--    who/when/why on the row and writes the reference event. It is not
--    available to delegates.
--
-- C. 'under_review' was in the status check and in nothing else. No function
--    ever set it, and approve/reject/cancel/expire all required 'pending', so a
--    row that reached it could be neither approved, rejected, cancelled nor
--    swept: money stranded in a state with no exit.
--    Now: _topup_apply_status is the single place that validates a status
--    change, and two triage RPCs move a request into and out of review.
--
-- Depends on 784: 802 re-shapes list_all_topup_requests, cancel_my_topup_request
-- and expire_stale_topup_requests, and refuses to run without them. It is
-- compatible with 783 in either order (783's duplicate scan and partial index
-- stay as a second line of defence; 802 does not remove them).
--
-- Patched bodies are anchor-replaced, and every anchor must occur exactly once
-- or the migration aborts without changing anything. Each inserted block is
-- self-contained (a nested DECLARE block where it needs a variable), so the
-- rollback can take it back out by its own text without depending on which
-- anchor was used.
--
-- No top-level BEGIN/COMMIT.
--
-- Rollback keeps topup_transfer_references, topup_reference_events and the
-- expires_at / override_* columns on purpose; the reasons are in the rollback
-- file.

-- ─── 0. it builds on 784 ─────────────────────────────────────────────────
DO $dep$
BEGIN
  IF to_regprocedure('public.list_all_topup_requests(text)') IS NULL
     OR to_regprocedure('public.cancel_my_topup_request(uuid,text)') IS NULL
     OR to_regprocedure('public.expire_stale_topup_requests()') IS NULL THEN
    RAISE EXCEPTION '802 requires migration 784 (queue, customer cancel, expiry sweep) to be applied first';
  END IF;
END
$dep$;

-- ─── 1. the expiry policy, read in one place ─────────────────────────────
-- Order-independent on purpose: 784 adds the setting, but a database that has
-- not run it (or an old backup) must still get a sane window instead of a NULL
-- expiry.
CREATE OR REPLACE FUNCTION public._topup_expiry_days()
RETURNS integer
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_days integer;
BEGIN
  IF to_regclass('public.platform_settings') IS NOT NULL
     AND EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'platform_settings'
                    AND column_name = 'topup_request_expiry_days') THEN
    EXECUTE 'SELECT COALESCE(topup_request_expiry_days, 14) FROM public.platform_settings ORDER BY id LIMIT 1'
      INTO v_days;
  END IF;
  RETURN GREATEST(COALESCE(v_days, 14), 1);
END;
$$;

-- ─── 2. the expiry stamp, and the owner's override ───────────────────────
ALTER TABLE public.topup_requests ADD COLUMN IF NOT EXISTS expires_at timestamptz;

UPDATE public.topup_requests
   SET expires_at = created_at + make_interval(days => public._topup_expiry_days())
 WHERE expires_at IS NULL;

ALTER TABLE public.topup_requests ALTER COLUMN expires_at SET NOT NULL;

ALTER TABLE public.topup_requests ADD COLUMN IF NOT EXISTS override_by uuid;
ALTER TABLE public.topup_requests ADD COLUMN IF NOT EXISTS override_reason text;
ALTER TABLE public.topup_requests ADD COLUMN IF NOT EXISTS override_at timestamptz;

CREATE OR REPLACE FUNCTION public._topup_expiry_stamp()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  -- Stamped once, from the setting in force at that moment. Recomputed only if
  -- created_at itself is rewritten (a backfill or a test), so the pair can
  -- never disagree. A change to the setting never moves an existing row.
  IF NEW.expires_at IS NULL
     OR (TG_OP = 'UPDATE' AND NEW.created_at IS DISTINCT FROM OLD.created_at) THEN
    NEW.expires_at := COALESCE(NEW.created_at, now())
                       + make_interval(days => public._topup_expiry_days());
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS topup_requests_expiry_stamp ON public.topup_requests;
CREATE TRIGGER topup_requests_expiry_stamp
  BEFORE INSERT OR UPDATE OF created_at ON public.topup_requests
  FOR EACH ROW EXECUTE FUNCTION public._topup_expiry_stamp();

-- 784 already accepts 'expired'; this keeps 802 self-sufficient and idempotent.
ALTER TABLE public.topup_requests DROP CONSTRAINT IF EXISTS topup_requests_status_check;
ALTER TABLE public.topup_requests ADD CONSTRAINT topup_requests_status_check
  CHECK (status = ANY (ARRAY['pending','under_review','approved','rejected','cancelled','expired']));

-- ─── 3. one row per bank reference, forever ──────────────────────────────
CREATE OR REPLACE FUNCTION public._topup_ref_norm(p_reference text)
RETURNS text
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT upper(regexp_replace(btrim(COALESCE(p_reference, '')), '\s+', '', 'g'))
$$;

CREATE TABLE IF NOT EXISTS public.topup_transfer_references (
  id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  payment_method      text NOT NULL,
  reference_norm      text NOT NULL,
  -- No foreign keys on the account and request columns on purpose: the record
  -- of who first used a reference and which request carried it has to outlive
  -- the account and the request row. A cascade here is how a burned reference
  -- would come back to life.
  first_account_id    uuid NOT NULL,
  first_amount        numeric(12,2) NOT NULL,
  first_seen_at       timestamptz NOT NULL DEFAULT now(),
  last_attempt_at     timestamptz NOT NULL DEFAULT now(),
  state               text NOT NULL DEFAULT 'submitted'
                        CHECK (state IN ('submitted','under_review','approved','rejected','expired','cancelled')),
  attempts            integer NOT NULL DEFAULT 1 CHECK (attempts > 0),
  last_request_id     uuid,
  approved_request_id uuid,
  approved_at         timestamptz,
  CONSTRAINT topup_transfer_references_method_reference_key
    UNIQUE (payment_method, reference_norm)
);

CREATE INDEX IF NOT EXISTS idx_topup_ref_account ON public.topup_transfer_references (first_account_id);
CREATE INDEX IF NOT EXISTS idx_topup_ref_request ON public.topup_transfer_references (last_request_id);

CREATE TABLE IF NOT EXISTS public.topup_reference_events (
  id             bigserial PRIMARY KEY,
  reference_id   uuid NOT NULL REFERENCES public.topup_transfer_references(id) ON DELETE RESTRICT,
  -- Plain uuid, no foreign key: this history is the evidence that a reference
  -- was used, so deleting or cancelling the request must not delete it.
  request_id     uuid,
  account_id     uuid,
  amount         numeric(12,2),
  payment_method text,
  reference_norm text,
  from_state     text,
  to_state       text NOT NULL,
  actor_id       uuid,
  reason         text,
  at             timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_topup_ref_events_ref ON public.topup_reference_events (reference_id, at);
CREATE INDEX IF NOT EXISTS idx_topup_ref_events_req ON public.topup_reference_events (request_id);

ALTER TABLE public.topup_transfer_references ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.topup_reference_events    ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.topup_transfer_references FROM anon, authenticated;
REVOKE ALL ON TABLE public.topup_reference_events    FROM anon, authenticated;

CREATE OR REPLACE FUNCTION public._topup_reference_events_append_only()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'topup_reference_events is append-only: % is refused', TG_OP;
END;
$$;

DROP TRIGGER IF EXISTS topup_reference_events_append_only ON public.topup_reference_events;
CREATE TRIGGER topup_reference_events_append_only
  BEFORE UPDATE OR DELETE ON public.topup_reference_events
  FOR EACH ROW EXECUTE FUNCTION public._topup_reference_events_append_only();

-- ─── 4. the reference lifecycle ──────────────────────────────────────────
-- Claimed on submission. Locks the reference row, so two submissions of one
-- reference serialise here and the second one sees the first one's state.
CREATE OR REPLACE FUNCTION public._topup_reference_claim(
  p_payment_method text,
  p_reference text,
  p_account_id uuid,
  p_amount numeric
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_norm text;
  v_id   uuid;
  v_ref  public.topup_transfer_references;
BEGIN
  IF p_reference IS NULL OR btrim(p_reference) = '' THEN
    RETURN jsonb_build_object('ok', true, 'ref_id', NULL);
  END IF;
  IF p_account_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;

  v_norm := public._topup_ref_norm(p_reference);

  INSERT INTO public.topup_transfer_references
    (payment_method, reference_norm, first_account_id, first_amount, state, attempts, last_attempt_at)
  VALUES
    (p_payment_method, v_norm, p_account_id, p_amount, 'submitted', 1, now())
  ON CONFLICT (payment_method, reference_norm) DO NOTHING
  RETURNING id INTO v_id;

  IF v_id IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'ref_id', v_id, 'first', true);
  END IF;

  SELECT * INTO v_ref FROM public.topup_transfer_references
   WHERE payment_method = p_payment_method AND reference_norm = v_norm
   FOR UPDATE;

  IF v_ref.state = 'approved' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REFERENCE_ALREADY_USED');
  END IF;
  IF v_ref.first_account_id <> p_account_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REFERENCE_OWNED_BY_ANOTHER_USER');
  END IF;
  IF v_ref.first_amount <> p_amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REFERENCE_AMOUNT_MISMATCH',
      'first_amount', v_ref.first_amount);
  END IF;
  -- A retried submission of a transfer that is still waiting for review is the
  -- same deposit twice, not a new attempt.
  IF v_ref.last_request_id IS NOT NULL AND EXISTS (
       SELECT 1 FROM public.topup_requests o
        WHERE o.id = v_ref.last_request_id
          AND o.status IN ('pending','under_review')) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DUPLICATE_TRANSFER_REFERENCE');
  END IF;

  UPDATE public.topup_transfer_references
     SET attempts = attempts + 1, last_attempt_at = now(), state = 'submitted'
   WHERE id = v_ref.id;

  RETURN jsonb_build_object('ok', true, 'ref_id', v_ref.id);
END;
$$;

-- Ties the reference to the request row that was just created and records the
-- attempt. A trigger rather than a second patch inside create_topup_request:
-- it covers every insert path, including the ones that predate this migration
-- and any admin insert, and it cannot drift from the claim above.
CREATE OR REPLACE FUNCTION public._topup_reference_after_insert()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_ref  public.topup_transfer_references;
  v_norm text;
BEGIN
  IF NEW.transfer_reference IS NULL OR btrim(NEW.transfer_reference) = '' THEN
    RETURN NEW;
  END IF;

  v_norm := public._topup_ref_norm(NEW.transfer_reference);

  SELECT * INTO v_ref FROM public.topup_transfer_references
   WHERE payment_method = NEW.payment_method AND reference_norm = v_norm
   FOR UPDATE;

  IF v_ref.id IS NULL OR v_ref.state = 'approved' OR v_ref.last_request_id = NEW.id THEN
    RETURN NEW;
  END IF;

  UPDATE public.topup_transfer_references
     SET last_request_id = NEW.id, last_attempt_at = now()
   WHERE id = v_ref.id;

  INSERT INTO public.topup_reference_events
    (reference_id, request_id, account_id, amount, payment_method, reference_norm,
     from_state, to_state)
  VALUES
    (v_ref.id, NEW.id, NEW.account_id, NEW.amount, NEW.payment_method, v_norm,
     v_ref.state, 'submitted');

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS topup_requests_reference_bind ON public.topup_requests;
CREATE TRIGGER topup_requests_reference_bind
  AFTER INSERT ON public.topup_requests
  FOR EACH ROW EXECUTE FUNCTION public._topup_reference_after_insert();

-- Burns the reference inside the approval transaction. Called before any money
-- moves, so a refusal here leaves the wallet untouched.
CREATE OR REPLACE FUNCTION public._topup_reference_burn(p_request_id uuid, p_actor uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  r      public.topup_requests%ROWTYPE;
  v_ref  public.topup_transfer_references;
  v_norm text;
  v_from text;
BEGIN
  SELECT * INTO r FROM public.topup_requests WHERE id = p_request_id;
  IF r.id IS NULL OR r.transfer_reference IS NULL OR btrim(r.transfer_reference) = '' THEN
    RETURN jsonb_build_object('ok', true, 'burned', NULL);
  END IF;

  v_norm := public._topup_ref_norm(r.transfer_reference);

  SELECT * INTO v_ref FROM public.topup_transfer_references
   WHERE payment_method = r.payment_method AND reference_norm = v_norm
   FOR UPDATE;

  -- A request created before 802 has no reference row yet: open it burned, so
  -- the same deposit can never be credited again.
  IF v_ref.id IS NULL THEN
    INSERT INTO public.topup_transfer_references
      (payment_method, reference_norm, first_account_id, first_amount, state, attempts,
       last_request_id, approved_request_id, approved_at, last_attempt_at)
    VALUES
      (r.payment_method, v_norm, r.account_id, r.amount, 'approved', 1,
       r.id, r.id, now(), now())
    RETURNING * INTO v_ref;
    INSERT INTO public.topup_reference_events
      (reference_id, request_id, account_id, amount, payment_method, reference_norm,
       from_state, to_state, actor_id)
    VALUES
      (v_ref.id, r.id, r.account_id, r.amount, r.payment_method, v_norm,
       NULL, 'approved', p_actor);
    RETURN jsonb_build_object('ok', true, 'burned', v_ref.id);
  END IF;

  IF v_ref.state = 'approved'
     AND COALESCE(v_ref.approved_request_id, v_ref.last_request_id) IS DISTINCT FROM r.id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REFERENCE_ALREADY_USED',
      'approved_request_id', v_ref.approved_request_id);
  END IF;
  IF v_ref.first_account_id <> r.account_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REFERENCE_OWNED_BY_ANOTHER_USER');
  END IF;

  v_from := v_ref.state;
  UPDATE public.topup_transfer_references
     SET state = 'approved', approved_request_id = r.id, approved_at = now(),
         last_request_id = r.id, last_attempt_at = now()
   WHERE id = v_ref.id;

  INSERT INTO public.topup_reference_events
    (reference_id, request_id, account_id, amount, payment_method, reference_norm,
     from_state, to_state, actor_id)
  VALUES
    (v_ref.id, r.id, r.account_id, r.amount, r.payment_method, v_norm,
     v_from, 'approved', p_actor);

  RETURN jsonb_build_object('ok', true, 'burned', v_ref.id);
END;
$$;

-- Records what a status change did to the reference. A burned reference stays
-- burned: a later cancellation or expiry of some other request that happens to
-- carry the same reference must never reopen it.
CREATE OR REPLACE FUNCTION public._topup_reference_note(
  p_request_id uuid,
  p_to_state text,
  p_actor uuid,
  p_reason text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  r      public.topup_requests%ROWTYPE;
  v_ref  public.topup_transfer_references;
  v_norm text;
  v_from text;
BEGIN
  SELECT * INTO r FROM public.topup_requests WHERE id = p_request_id;
  IF r.id IS NULL OR r.transfer_reference IS NULL OR btrim(r.transfer_reference) = '' THEN
    RETURN NULL;
  END IF;

  v_norm := public._topup_ref_norm(r.transfer_reference);

  SELECT * INTO v_ref FROM public.topup_transfer_references
   WHERE payment_method = r.payment_method AND reference_norm = v_norm
   FOR UPDATE;

  IF v_ref.id IS NULL THEN
    INSERT INTO public.topup_transfer_references
      (payment_method, reference_norm, first_account_id, first_amount, state, attempts,
       last_request_id, approved_request_id, approved_at)
    VALUES
      (r.payment_method, v_norm, r.account_id, r.amount, p_to_state, 1, r.id,
       CASE WHEN p_to_state = 'approved' THEN r.id END,
       CASE WHEN p_to_state = 'approved' THEN now() END)
    RETURNING * INTO v_ref;
    v_from := NULL;
  ELSE
    v_from := v_ref.state;
    IF v_ref.state <> 'approved' THEN
      UPDATE public.topup_transfer_references
         SET state = p_to_state,
             last_request_id = r.id,
             last_attempt_at = now(),
             approved_request_id = CASE WHEN p_to_state = 'approved' THEN r.id ELSE approved_request_id END,
             approved_at = CASE WHEN p_to_state = 'approved' THEN now() ELSE approved_at END
       WHERE id = v_ref.id;
    END IF;
  END IF;

  INSERT INTO public.topup_reference_events
    (reference_id, request_id, account_id, amount, payment_method, reference_norm,
     from_state, to_state, actor_id, reason)
  VALUES
    (v_ref.id, r.id, r.account_id, r.amount, r.payment_method, v_norm,
     v_from, p_to_state, p_actor, left(p_reason, 500));

  RETURN v_ref.id;
END;
$$;

-- ─── 5. one place that decides whether a status change is allowed ────────
CREATE OR REPLACE FUNCTION public._topup_apply_status(
  p_request_id uuid,
  p_to text,
  p_reason text DEFAULT NULL,
  p_actor uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  r       public.topup_requests%ROWTYPE;
  v_actor uuid := COALESCE(p_actor, auth.uid());
  v_ok    boolean;
BEGIN
  SELECT * INTO r FROM public.topup_requests WHERE id = p_request_id FOR UPDATE;
  IF r.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;

  v_ok := (r.status = 'pending'      AND p_to IN ('under_review','approved','rejected','cancelled','expired'))
       OR (r.status = 'under_review' AND p_to IN ('pending','approved','rejected','cancelled','expired'));

  IF NOT v_ok THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_TRANSITION',
      'from', r.status, 'to', p_to);
  END IF;

  UPDATE public.topup_requests
     SET status = p_to,
         reviewed_at = now(),
         reviewed_by = v_actor,
         rejection_reason = CASE WHEN p_to IN ('rejected','cancelled','expired')
                                 THEN COALESCE(NULLIF(btrim(COALESCE(p_reason, '')), ''), rejection_reason)
                                 ELSE rejection_reason END
   WHERE id = r.id;

  PERFORM public._topup_reference_note(r.id,
    CASE p_to WHEN 'pending' THEN 'submitted' ELSE p_to END, v_actor, p_reason);

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', p_to);
END;
$$;

-- ─── 6. the triage and override RPCs ─────────────────────────────────────
-- Owner-only, like 410 made the approvals. When 687 opens delegation these are
-- the functions to widen, deliberately and separately.
CREATE OR REPLACE FUNCTION public.admin_mark_topup_under_review(
  p_request_id uuid,
  p_note text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;
  RETURN public._topup_apply_status(p_request_id, 'under_review', p_note, auth.uid());
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_return_topup_to_queue(
  p_request_id uuid,
  p_note text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;
  RETURN public._topup_apply_status(p_request_id, 'pending', p_note, auth.uid());
END;
$$;

-- The only way an expired request can still be credited. Reason required,
-- stamped on the row, written to the audit log and to the reference events.
CREATE OR REPLACE FUNCTION public.owner_approve_expired_topup_request(
  p_request_id uuid,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid    uuid := auth.uid();
  r        public.topup_requests%ROWTYPE;
  v_reason text;
  v_res    jsonb;
BEGIN
  IF v_uid IS NULL OR NOT public._is_owner_uid(v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;

  v_reason := NULLIF(btrim(COALESCE(p_reason, '')), '');
  IF v_reason IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED');
  END IF;

  SELECT * INTO r FROM public.topup_requests WHERE id = p_request_id FOR UPDATE;
  IF r.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF r.status NOT IN ('pending','under_review') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_PROCESSED', 'status', r.status);
  END IF;
  IF r.expires_at IS NULL OR now() < r.expires_at THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_EXPIRED', 'expires_at', r.expires_at);
  END IF;

  UPDATE public.topup_requests
     SET override_by = v_uid, override_reason = v_reason, override_at = now()
   WHERE id = r.id;

  -- Same transaction, so a refusal below rolls the stamp back with it.
  v_res := public.approve_topup_request(r.id);
  IF NOT COALESCE((v_res ->> 'ok')::boolean, false) THEN
    RAISE EXCEPTION '802: the override approval was refused (%) and nothing was credited',
      COALESCE(v_res ->> 'code', 'UNKNOWN');
  END IF;

  PERFORM public.write_audit('TOPUP_EXPIRY_OVERRIDE', 'topup_requests', r.id::text,
    jsonb_build_object('actor', v_uid, 'reason', v_reason, 'account', r.account_id,
      'amount', r.amount, 'expires_at', r.expires_at, 'override_at', now()));

  RETURN v_res || jsonb_build_object('override', true, 'override_reason', v_reason);
END;
$$;

-- A rejected reference whose amount was mistyped is the owner's to re-bind; the
-- customer cannot move the amount of a reference on their own.
CREATE OR REPLACE FUNCTION public.owner_rebind_topup_reference(
  p_reference_id uuid,
  p_amount numeric,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid    uuid := auth.uid();
  v_ref    public.topup_transfer_references;
  v_reason text;
  v_before numeric;
BEGIN
  IF v_uid IS NULL OR NOT public._is_owner_uid(v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;

  v_reason := NULLIF(btrim(COALESCE(p_reason, '')), '');
  IF v_reason IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED');
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;

  SELECT * INTO v_ref FROM public.topup_transfer_references
   WHERE id = p_reference_id FOR UPDATE;
  IF v_ref.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_ref.state = 'approved' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REFERENCE_ALREADY_USED');
  END IF;

  v_before := v_ref.first_amount;
  UPDATE public.topup_transfer_references
     SET first_amount = p_amount, last_attempt_at = now()
   WHERE id = v_ref.id;

  INSERT INTO public.topup_reference_events
    (reference_id, request_id, account_id, amount, payment_method, reference_norm,
     from_state, to_state, actor_id, reason)
  VALUES
    (v_ref.id, v_ref.last_request_id, v_ref.first_account_id, p_amount,
     v_ref.payment_method, v_ref.reference_norm, v_ref.state, v_ref.state, v_uid,
     left('amount rebound from ' || v_before::text || ' to ' || p_amount::text || ': ' || v_reason, 500));

  RETURN jsonb_build_object('ok', true, 'code', 'OK',
    'amount_before', v_before, 'amount_after', p_amount);
END;
$$;

REVOKE ALL ON FUNCTION public._topup_expiry_days() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._topup_ref_norm(text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._topup_reference_claim(text,text,uuid,numeric) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._topup_reference_after_insert() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._topup_reference_burn(uuid,uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._topup_reference_note(uuid,text,uuid,text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._topup_apply_status(uuid,text,text,uuid) FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION public.admin_mark_topup_under_review(uuid,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_return_topup_to_queue(uuid,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.owner_approve_expired_topup_request(uuid,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.owner_rebind_topup_reference(uuid,numeric,text) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.admin_mark_topup_under_review(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_return_topup_to_queue(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.owner_approve_expired_topup_request(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.owner_rebind_topup_reference(uuid,numeric,text) TO authenticated;

-- ─── 7. submit: claim the reference before the request exists ────────────
DO $p802_create$
DECLARE
  r        record;
  v_sig    regprocedure;
  v_hits   integer := 0;
  v_def    text;
  v_n      integer;
  v_a1 constant text := $q$SELECT region_id INTO v_region FROM public.user_region_preferences$q$;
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
BEGIN
  FOR r IN
    SELECT p.oid::regprocedure AS sig, pg_get_functiondef(p.oid) AS def
      FROM pg_proc p
     WHERE p.pronamespace = 'public'::regnamespace
       AND p.proname = 'create_topup_request'
  LOOP
    IF position('p_transfer_reference' in r.def) > 0 THEN
      v_hits := v_hits + 1;
      v_sig  := r.sig;
      v_def  := r.def;
    END IF;
  END LOOP;

  IF v_hits <> 1 THEN
    RAISE EXCEPTION '802: expected exactly one create_topup_request carrying p_transfer_reference, found %', v_hits;
  END IF;
  IF position('_topup_reference_claim' in v_def) > 0 THEN
    RAISE NOTICE '802: create_topup_request already claims the reference';
    RETURN;
  END IF;

  v_n := (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '802: create_topup_request anchor found % times, expected once', v_n;
  END IF;
  v_def := replace(v_def, v_a1, v_r1);

  EXECUTE v_def;
  RAISE NOTICE '802: create_topup_request patched (%)', v_sig;
END
$p802_create$;

-- ─── 8. approve: expiry and the burn, both before the money ──────────────
DO $p802_approve$
DECLARE
  v_def text;
  v_n   integer;
  v_a1 constant text := $q$IF r.status <> 'pending' THEN$q$;
  v_r1 constant text := $q$IF r.status NOT IN ('pending','under_review') THEN$q$;
  v_a2 constant text := $q$-- Atomic credit: lock the wallet row, compute, write, ledger.$q$;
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
BEGIN
  v_def := pg_get_functiondef('public.approve_topup_request(uuid)'::regprocedure);

  v_n := (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '802: approve_topup_request status anchor found % times, expected once', v_n;
  END IF;
  v_def := replace(v_def, v_a1, v_r1);

  v_n := (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '802: approve_topup_request credit anchor found % times, expected once', v_n;
  END IF;
  v_def := replace(v_def, v_a2, v_r2);

  EXECUTE v_def;
END
$p802_approve$;

-- ─── 9. reject: an under_review request can be rejected ──────────────────
DO $p802_reject$
DECLARE
  v_def text;
  v_n   integer;
  v_a1 constant text := $q$IF r.status <> 'pending' THEN$q$;
  v_r1 constant text := $q$IF r.status NOT IN ('pending','under_review') THEN$q$;
  v_a2 constant text := $q$PERFORM public.write_audit('TOPUP_REJECTED', 'topup_requests', r.id::text,$q$;
  v_r2 constant text := $q$PERFORM public._topup_reference_note(r.id, 'rejected', auth.uid(), p_reason);
  PERFORM public.write_audit('TOPUP_REJECTED', 'topup_requests', r.id::text,$q$;
BEGIN
  v_def := pg_get_functiondef('public.reject_topup_request(uuid,text)'::regprocedure);

  v_n := (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '802: reject_topup_request status anchor found % times, expected once', v_n;
  END IF;
  v_def := replace(v_def, v_a1, v_r1);

  v_n := (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '802: reject_topup_request audit anchor found % times, expected once', v_n;
  END IF;
  v_def := replace(v_def, v_a2, v_r2);

  EXECUTE v_def;
END
$p802_reject$;

-- ─── 10. the customer can still withdraw a request that is in review ─────
DO $p802_cancel$
DECLARE
  v_def text;
  v_n   integer;
  v_a1 constant text := $q$IF r.status <> 'pending' THEN$q$;
  v_r1 constant text := $q$IF r.status NOT IN ('pending','under_review') THEN$q$;
  v_a2 constant text := $q$RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'cancelled');$q$;
  v_r2 constant text := $q$PERFORM public._topup_reference_note(r.id, 'cancelled', v_uid, v_reason);
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'cancelled');$q$;
BEGIN
  v_def := pg_get_functiondef('public.cancel_my_topup_request(uuid,text)'::regprocedure);

  v_n := (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '802: cancel_my_topup_request status anchor found % times, expected once', v_n;
  END IF;
  v_def := replace(v_def, v_a1, v_r1);

  v_n := (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '802: cancel_my_topup_request return anchor found % times, expected once', v_n;
  END IF;
  v_def := replace(v_def, v_a2, v_r2);

  EXECUTE v_def;
END
$p802_cancel$;

-- ─── 11. the sweep: review rows too, and the stored stamp ────────────────
DO $p802_expire$
DECLARE
  v_def text;
  v_n   integer;
  v_a1 constant text := $q$WHERE status = 'pending'$q$;
  v_r1 constant text := $q$WHERE status IN ('pending','under_review')$q$;
  v_a2 constant text := $q$AND created_at < now() - make_interval(days => v_days)$q$;
  v_r2 constant text := $q$AND expires_at < now()$q$;
  v_a3 constant text := $q$v_n := v_n + 1;$q$;
  v_r3 constant text := $q$v_n := v_n + 1;
      PERFORM public._topup_reference_note(r.id, 'expired', NULL, 'expired without review after ' || v_days || ' days');$q$;
BEGIN
  v_def := pg_get_functiondef('public.expire_stale_topup_requests()'::regprocedure);

  v_n := (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '802: expire_stale_topup_requests status anchor found % times, expected once', v_n;
  END IF;
  v_def := replace(v_def, v_a1, v_r1);

  v_n := (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '802: expire_stale_topup_requests age anchor found % times, expected once', v_n;
  END IF;
  v_def := replace(v_def, v_a2, v_r2);

  v_n := (length(v_def) - length(replace(v_def, v_a3, ''))) / length(v_a3);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '802: expire_stale_topup_requests counter anchor found % times, expected once', v_n;
  END IF;
  v_def := replace(v_def, v_a3, v_r3);

  EXECUTE v_def;
END
$p802_expire$;

-- ─── 12. the queue reports the stamp, not a recomputation ────────────────
DO $p802_list$
DECLARE
  v_def text;
  v_n   integer;
  v_a1 constant text := $q$'expires_at', t.created_at + make_interval(days => v_days),$q$;
  v_r1 constant text := $q$'expires_at', t.expires_at,$q$;
  v_a2 constant text := $q$'expires_soon', (t.status = 'pending'$q$;
  v_r2 constant text := $q$'expires_soon', (t.status IN ('pending','under_review')$q$;
  v_a3 constant text := $q$AND t.created_at + make_interval(days => v_days) <= now() + interval '2 days'),$q$;
  v_r3 constant text := $q$AND t.expires_at <= now() + interval '2 days'),$q$;
BEGIN
  v_def := pg_get_functiondef('public.list_all_topup_requests(text)'::regprocedure);

  v_n := (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '802: list_all_topup_requests expiry anchor found % times, expected once', v_n;
  END IF;
  v_def := replace(v_def, v_a1, v_r1);

  v_n := (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '802: list_all_topup_requests status anchor found % times, expected once', v_n;
  END IF;
  v_def := replace(v_def, v_a2, v_r2);

  v_n := (length(v_def) - length(replace(v_def, v_a3, ''))) / length(v_a3);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '802: list_all_topup_requests soon anchor found % times, expected once', v_n;
  END IF;
  v_def := replace(v_def, v_a3, v_r3);

  EXECUTE v_def;
END
$p802_list$;

-- ─── 13. postchecks ──────────────────────────────────────────────────────
DO $post$
DECLARE
  v_def  text;
  v_hits integer := 0;
  r      record;
BEGIN
  IF to_regclass('public.topup_transfer_references') IS NULL
     OR to_regclass('public.topup_reference_events') IS NULL THEN
    RAISE EXCEPTION '802 postcheck: a reference table is missing';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'topup_requests'
                    AND column_name = 'expires_at' AND is_nullable = 'NO') THEN
    RAISE EXCEPTION '802 postcheck: topup_requests.expires_at is missing or nullable';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgname = 'topup_requests_reference_bind' AND NOT tgisinternal)
     OR NOT EXISTS (SELECT 1 FROM pg_trigger
                     WHERE tgname = 'topup_requests_expiry_stamp' AND NOT tgisinternal) THEN
    RAISE EXCEPTION '802 postcheck: a topup_requests trigger is missing';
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
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '802 postcheck: % create_topup_request bodies claim the reference, expected one', v_hits;
  END IF;

  v_def := pg_get_functiondef('public.approve_topup_request(uuid)'::regprocedure);
  IF position('REQUEST_EXPIRED' in v_def) = 0 THEN
    RAISE EXCEPTION '802 postcheck: approve_topup_request does not gate on expiry';
  END IF;
  IF position('_topup_reference_burn' in v_def) = 0 THEN
    RAISE EXCEPTION '802 postcheck: approve_topup_request does not burn the reference';
  END IF;

  IF position('under_review' in pg_get_functiondef('public.expire_stale_topup_requests()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '802 postcheck: the sweep still ignores under_review';
  END IF;
  IF position('t.expires_at' in pg_get_functiondef('public.list_all_topup_requests(text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '802 postcheck: the queue still recomputes expiry';
  END IF;
  IF position('INVALID_TRANSITION' in pg_get_functiondef('public._topup_apply_status(uuid,text,text,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '802 postcheck: the transition helper is missing';
  END IF;
END
$post$;
