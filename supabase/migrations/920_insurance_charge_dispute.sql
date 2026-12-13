-- 920: a captain can dispute an insurance charge, and the owner decides it.
--
-- Why this file exists: 749's _driver_insurance_consume charges a captain's
-- insurance for a guarantee payout, and driver_insurance_ledger_read_own already
-- lets him see that row with the order and the amount. Seeing a charge he cannot
-- answer is not a remedy. The owner ruled on 2026-12-06 that a captain bears the
-- price of an order that is not returned when the merchant refuses it, so the
-- first disputed charge needs somewhere to go: a record of the complaint, a way
-- for the owner to decide it, and a way for the captain to see the outcome.
--
-- What this file does NOT do: it never moves money itself. An upheld dispute
-- posts its refund through 855's owner_adjust_insurance_balance, so the ceiling,
-- the idempotency key, the below-zero and below-reserved refusals and the audit
-- row apply to the refund exactly as they apply to any other correction. A
-- dispute RPC that wrote a balance itself would be a second, unaudited way to
-- move the same money.
--
-- A dispute that is never decided is the same as a charge the captain cannot
-- contest. So the queue reports open disputes oldest first with the hours each
-- has been open, and the captain's own list carries the same age: the remedy has
-- to be visible to the person who is supposed to give it, or it quietly becomes
-- a dead letter.
--
--
-- WHAT THIS REPLACES, AND WHAT WAS FOLDED IN. This file re-emits
-- admin_insurance_queue() whole. On master that function exists only in 853, and
-- no other open change patches it: the money-chain PRs (#812, #811, #827) touch
-- 907, 908, 909 and 913 and none of them edits this function. Checked before
-- writing, because a whole-body replacement silently reverts every patch another
-- migration made to the same function and nothing goes red: 877 re-emitting
-- _driver_insurance_release would have reverted 907, and 921 re-emitting
-- set_platform_feature would have reverted 916.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

-- ─── the prerequisite, checked rather than assumed ────────────────────────
-- An upheld dispute pays through 855's owner correction, and this file's test
-- reads 855's ceiling. On a database without 855 the feature would take
-- complaints it could never pay: the captain files, the owner decides, and the
-- refund fails on a function that does not exist. The deployment order is 855
-- then 920; this makes that order a condition of applying, not a note someone
-- has to remember.
DO $check_855$
BEGIN
  IF to_regprocedure('public.owner_adjust_insurance_balance(text,uuid,numeric,text,text)') IS NULL THEN
    RAISE EXCEPTION '920 requires 855: public.owner_adjust_insurance_balance(text,uuid,numeric,text,text) does not exist. Apply 855 before 920.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'platform_settings'
       AND column_name = 'insurance_adjust_ceiling') THEN
    RAISE EXCEPTION '920 requires 855: platform_settings.insurance_adjust_ceiling does not exist. Apply 855 before 920.';
  END IF;
END $check_855$;

-- ─── the record ───────────────────────────────────────────────────────────
-- One row per complaint. The charge it names is copied onto the row (driver,
-- order, amount, kind) rather than only referenced, because the ledger is 749's
-- table and a dispute must still say what it was about if that row is ever
-- archived. ledger_id stays as the link and as the one-open-dispute key.
CREATE TABLE IF NOT EXISTS public.insurance_charge_disputes (
  -- uuid, not an identity: a rolled-back refile hands an identity's value to the
  -- next complaint, and two different complaints would then share one id in the
  -- audit trail. gen_random_uuid never repeats.
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  ledger_id bigint NOT NULL REFERENCES public.driver_insurance_ledger(id),
  driver_id uuid NOT NULL,
  order_id uuid,
  charge_amount numeric(12,2) NOT NULL CHECK (charge_amount > 0),
  ledger_kind text NOT NULL,
  reason text NOT NULL CHECK (char_length(btrim(reason)) >= 3),
  status text NOT NULL DEFAULT 'open'
    CHECK (status IN ('open', 'upheld', 'rejected', 'withdrawn')),
  opened_by uuid NOT NULL,
  opened_at timestamptz NOT NULL DEFAULT now(),
  -- The order disputes were opened in. opened_at is now(), the START of the
  -- transaction, so two disputes opened in one transaction tie on it, and the
  -- only other key was a random uuid: "the latest dispute" was then a coin flip
  -- (a withdraw and a refile in one transaction showed the withdrawn one about
  -- half the time). An identity is never reused and never ties, so ordering by
  -- it is total. It is the tie-break; opened_at stays the timestamp people read.
  opened_seq bigint GENERATED ALWAYS AS IDENTITY,
  decided_by uuid,
  decided_at timestamptz,
  decision_note text,
  refund_ledger_id bigint,
  -- A decided dispute names who decided it and when; a withdrawn one is the
  -- captain's own act, so it carries a time and not a decider's note.
  CONSTRAINT insurance_charge_disputes_decision_shape CHECK (
    (status = 'open'
       AND decided_by IS NULL AND decided_at IS NULL AND decision_note IS NULL)
    OR (status IN ('upheld', 'rejected')
       AND decided_by IS NOT NULL AND decided_at IS NOT NULL AND decision_note IS NOT NULL)
    OR (status = 'withdrawn'
       AND decided_at IS NOT NULL AND refund_ledger_id IS NULL)),
  -- Upheld means a refund was posted, and the row carries the ledger row that
  -- posted it. A decision that says "upheld" without one is a promise, not a
  -- payment, and the captain would read it as the second.
  CONSTRAINT insurance_charge_disputes_refund_shape CHECK (
    (status = 'upheld' AND refund_ledger_id IS NOT NULL)
    OR (status <> 'upheld' AND refund_ledger_id IS NULL))
);

-- One open dispute per charge. A captain who taps twice gets his first complaint
-- back instead of two rows the owner has to reconcile.
CREATE UNIQUE INDEX IF NOT EXISTS insurance_charge_disputes_one_open_uidx
  ON public.insurance_charge_disputes (ledger_id) WHERE status = 'open';
-- One upheld dispute per charge. The index above stops two complaints at once;
-- this one stops one charge being refunded twice. Resolution refunds the whole
-- charge, so two upheld rows are two full refunds, and the sequence that
-- produces them is a filing racing a decision: the filing reads "no upheld
-- dispute", the decision commits, the filing then reads "no open dispute" and
-- inserts a new complaint on a charge that has just been paid back. The RPCs
-- serialize on the charge to prevent that; this index makes it impossible even
-- for a caller that forgets the lock.
CREATE UNIQUE INDEX IF NOT EXISTS insurance_charge_disputes_one_upheld_uidx
  ON public.insurance_charge_disputes (ledger_id) WHERE status = 'upheld';

-- One row per charge a dispute has ever refunded, and it OUTLIVES the complaint
-- table on purpose. The dispute rows are the argument; this is the money. A
-- rollback drops insurance_charge_disputes, so without this table an uninstall
-- and reinstall would forget which charges were already paid back, and the
-- captain could file the same charge again and collect a second full refund
-- through 855. This table is what stops the next bad thing rather than what
-- restores the original shape, and the rollback deliberately keeps it.
--
-- dispute_id is recorded but not a foreign key: the dispute row is the thing
-- that may not survive, and a reference would take this record with it.
CREATE TABLE IF NOT EXISTS public.insurance_charge_refunds (
  ledger_id bigint PRIMARY KEY,
  dispute_id uuid NOT NULL,
  driver_id uuid NOT NULL,
  charge_amount numeric(12,2) NOT NULL CHECK (charge_amount > 0),
  decided_by uuid,
  decided_at timestamptz NOT NULL DEFAULT now(),
  refund_ledger_id bigint NOT NULL
);
COMMENT ON TABLE public.insurance_charge_refunds IS
  'Charges refunded through an upheld dispute, one row per charge, kept across rollback and reinstall. The dispute table is the complaint; this is the payment record.';
REVOKE ALL ON TABLE public.insurance_charge_refunds FROM PUBLIC, anon, authenticated, service_role;
ALTER TABLE public.insurance_charge_refunds ENABLE ROW LEVEL SECURITY;

-- The queue reads by status and age, oldest first.
CREATE INDEX IF NOT EXISTS insurance_charge_disputes_queue_idx
  ON public.insurance_charge_disputes (status, opened_at);
CREATE INDEX IF NOT EXISTS insurance_charge_disputes_driver_idx
  ON public.insurance_charge_disputes (driver_id, opened_at DESC);

REVOKE ALL ON TABLE public.insurance_charge_disputes FROM PUBLIC, anon, authenticated, service_role;
ALTER TABLE public.insurance_charge_disputes ENABLE ROW LEVEL SECURITY;

-- The captain reads his own complaints; the owner reads all of them. Nobody
-- writes the table directly: every write is one of the RPCs below, which is
-- what makes the decision shape and the audit row unskippable.
DROP POLICY IF EXISTS insurance_charge_disputes_read_own ON public.insurance_charge_disputes;
CREATE POLICY insurance_charge_disputes_read_own ON public.insurance_charge_disputes
  FOR SELECT USING (
    EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = driver_id AND d.user_id = auth.uid())
    OR public._is_owner_uid(auth.uid()));
GRANT SELECT ON TABLE public.insurance_charge_disputes TO authenticated;

-- ─── the guards ───────────────────────────────────────────────────────────
-- A complaint is not editable: the charge it names is fixed at the moment the
-- captain files it, and the only change the row ever takes is the decision,
-- once. Without this, an "open" row could be re-pointed at a different charge
-- and the owner would decide a complaint about money nobody disputed.
CREATE OR REPLACE FUNCTION public._trg_insurance_charge_disputes_guard()
 RETURNS trigger LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'a charge dispute is never deleted: the captain filed it and the owner decided it';
  END IF;
  IF OLD.status <> 'open' THEN
    RAISE EXCEPTION 'a decided dispute is final (status %)', OLD.status;
  END IF;
  IF NEW.status = 'open' THEN
    RAISE EXCEPTION 'a decision must set a final status';
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.ledger_id IS DISTINCT FROM OLD.ledger_id
     OR NEW.driver_id IS DISTINCT FROM OLD.driver_id
     OR NEW.order_id IS DISTINCT FROM OLD.order_id
     OR NEW.charge_amount IS DISTINCT FROM OLD.charge_amount
     OR NEW.ledger_kind IS DISTINCT FROM OLD.ledger_kind
     OR NEW.reason IS DISTINCT FROM OLD.reason
     OR NEW.opened_by IS DISTINCT FROM OLD.opened_by
     OR NEW.opened_at IS DISTINCT FROM OLD.opened_at
     OR NEW.opened_seq IS DISTINCT FROM OLD.opened_seq THEN
    RAISE EXCEPTION 'the charge a dispute names cannot be edited';
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._trg_insurance_charge_disputes_guard() FROM PUBLIC, anon, authenticated, service_role;
DROP TRIGGER IF EXISTS icd_guard ON public.insurance_charge_disputes;
CREATE TRIGGER icd_guard BEFORE UPDATE OR DELETE ON public.insurance_charge_disputes
  FOR EACH ROW EXECUTE FUNCTION public._trg_insurance_charge_disputes_guard();

-- TRUNCATE is not a row event, so the row trigger above never sees it. Same
-- reason 855's tables have one: service_role holds TRUNCATE through the
-- repository's default grants, and one command would erase every complaint.
CREATE OR REPLACE FUNCTION public._trg_insurance_charge_disputes_no_truncate()
 RETURNS trigger LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  RAISE EXCEPTION 'insurance_charge_disputes is append-only: TRUNCATE refused';
END;
$function$;
REVOKE ALL ON FUNCTION public._trg_insurance_charge_disputes_no_truncate() FROM PUBLIC, anon, authenticated, service_role;
DROP TRIGGER IF EXISTS icd_no_truncate ON public.insurance_charge_disputes;
CREATE TRIGGER icd_no_truncate BEFORE TRUNCATE ON public.insurance_charge_disputes
  FOR EACH STATEMENT EXECUTE FUNCTION public._trg_insurance_charge_disputes_no_truncate();

-- ─── the captain files it ─────────────────────────────────────────────────
-- Any debit row on his own ledger can be disputed, whatever its kind: a
-- guarantee payout is the case this was built for, but a withdrawal he does not
-- recognise is his to question too. A row he cannot see is answered exactly like
-- a row that does not exist, so the RPC cannot be used to probe another
-- captain's ledger.
CREATE OR REPLACE FUNCTION public.captain_dispute_insurance_charge(p_ledger_id bigint, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid   uuid := auth.uid();
  v_l     public.driver_insurance_ledger%ROWTYPE;
  v_mine  uuid;
  v_open  uuid;
  v_upheld uuid;
  v_id    uuid;
  v_notify_prev text;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF char_length(btrim(COALESCE(p_reason, ''))) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED');
  END IF;
  SELECT * INTO v_l FROM public.driver_insurance_ledger WHERE id = p_ledger_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  SELECT d.id INTO v_mine FROM public.drivers d
   WHERE d.user_id = v_uid AND d.id = v_l.driver_id;
  IF v_mine IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_l.amount >= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_CHARGE');
  END IF;
  -- Serialize against a decision on the same charge before reading its state.
  -- The two reads below are separate statements, and under READ COMMITTED an
  -- owner's upheld decision can commit between them: the first sees no upheld
  -- dispute, the second sees no open one either, and this filing inserts a
  -- complaint on a charge that has just been refunded. Holding the ledger row
  -- makes the two reads and the insert one decision about the charge;
  -- owner_resolve_insurance_charge_dispute takes the same row before it decides.
  PERFORM 1 FROM public.driver_insurance_ledger WHERE id = p_ledger_id FOR UPDATE;
  -- A charge already refunded through an upheld dispute is done. Filing again
  -- would put a second FULL refund behind a second owner approval: resolution
  -- refunds the whole charge amount, so this refusal is the only thing between
  -- one debit and two credits. A rejected dispute is still refilable, because
  -- the captain may come back with what he did not have the first time.
  SELECT dispute_id INTO v_upheld FROM public.insurance_charge_refunds
   WHERE ledger_id = p_ledger_id;
  IF v_upheld IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_REFUNDED', 'dispute_id', v_upheld);
  END IF;
  SELECT id INTO v_upheld FROM public.insurance_charge_disputes
   WHERE ledger_id = p_ledger_id AND status = 'upheld'
   ORDER BY decided_at DESC NULLS LAST, opened_seq DESC LIMIT 1;
  IF v_upheld IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_REFUNDED', 'dispute_id', v_upheld);
  END IF;
  SELECT id INTO v_open FROM public.insurance_charge_disputes
   WHERE ledger_id = p_ledger_id AND status = 'open';
  IF v_open IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'already', true, 'dispute_id', v_open);
  END IF;
  BEGIN
    INSERT INTO public.insurance_charge_disputes
      (ledger_id, driver_id, order_id, charge_amount, ledger_kind, reason, opened_by)
    VALUES (v_l.id, v_l.driver_id, v_l.order_id, -v_l.amount, v_l.kind,
            left(btrim(p_reason), 500), v_uid)
    RETURNING id INTO v_id;
  EXCEPTION WHEN unique_violation THEN
    -- Two taps at once: the second one is answered from the row the first one
    -- committed, not with a constraint error on the captain's screen.
    SELECT id INTO v_open FROM public.insurance_charge_disputes
     WHERE ledger_id = p_ledger_id AND status = 'open';
    RETURN jsonb_build_object('ok', true, 'already', true, 'dispute_id', v_open);
  END;
  -- The owner is the one who decides, so the owner is the one told. One row per
  -- CHARGE, not per dispute: withdrawing and refiling is the captain's own act,
  -- and it must not page the owner again for a complaint he has already seen.
  -- The notification guard rejects any content change from a signed-in
  -- non-admin, and this function runs as the captain. Without the marker the
  -- refile below raises, the whole filing rolls back, and the captain is left
  -- with his earlier complaint closed and nothing in its place. app.notify_dispatch
  -- is the escape the guard already trusts for SECURITY DEFINER writes; it is set
  -- for these statements and cleared straight after, so nothing else in this
  -- transaction inherits it.
  v_notify_prev := current_setting('app.notify_dispatch', true);
  PERFORM set_config('app.notify_dispatch', 'true', true);
  -- One row per OWNER, and the key carries the owner: a platform with two owners
  -- inserted two rows under one key in a single statement, which Postgres refuses
  -- outright, so filing failed for any merchant whose platform had more than one
  -- owner. Every active owner hears about it once per charge, and a refile
  -- refreshes the row each of them already has.
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push, idempotency_key)
  SELECT u.id, 'اعتراض كابتن على خصم تأمين',
         'الكابتن اعترض على خصم ' || trim(to_char(-v_l.amount,
             'FM999999999.' || repeat('0', GREATEST(2, scale(-v_l.amount))))) || ' جنيه من تأمينه'
         || CASE WHEN v_l.order_id IS NOT NULL THEN ' على الطلب ' || left(v_l.order_id::text, 8) ELSE '' END || '.',
         'insurance_dispute',
         jsonb_build_object('dispute_id', v_id, 'ledger_id', v_l.id, 'driver_id', v_l.driver_id,
                            'order_id', v_l.order_id, 'amount', -v_l.amount),
         'high', true, 'insurance-dispute-charge-' || v_l.id::text || '-' || u.id::text
    FROM public.users u
   WHERE u.role = 'owner' AND u.account_status = 'active'
  -- Still one row per owner per CHARGE, but it follows the live complaint.
  -- DO NOTHING left the only notification pointing at the first dispute id after
  -- a withdrawal and refile, so an owner reading it would act on a dispute that
  -- no longer exists.
  ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL
  DO UPDATE SET data = excluded.data, is_read = false, read_at = NULL;
  -- Put the setting back the way it was found rather than to 'false': this
  -- function can be reached from a dispatcher that already set the marker, and
  -- clearing it there would silently refuse that caller's own notification.
  PERFORM set_config('app.notify_dispatch', COALESCE(v_notify_prev, 'false'), true);
  PERFORM public.write_audit('INSURANCE_CHARGE_DISPUTE', 'insurance_charge_disputes', v_id::text,
    jsonb_build_object('ledger_id', v_l.id, 'driver_id', v_l.driver_id, 'order_id', v_l.order_id,
                       'amount', -v_l.amount, 'kind', v_l.kind, 'reason', left(btrim(p_reason), 500)));
  RETURN jsonb_build_object('ok', true, 'dispute_id', v_id);
END;
$function$;
REVOKE ALL ON FUNCTION public.captain_dispute_insurance_charge(bigint, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.captain_dispute_insurance_charge(bigint, text) TO authenticated;

-- ─── the captain withdraws it ─────────────────────────────────────────────
-- Withdrawing is his own act and needs no decision. It exists so an owner's
-- queue does not hold a complaint the captain no longer stands behind.
CREATE OR REPLACE FUNCTION public.captain_withdraw_insurance_charge_dispute(p_dispute_id uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_d   public.insurance_charge_disputes%ROWTYPE;
  v_status text;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT c.* INTO v_d FROM public.insurance_charge_disputes c WHERE c.id = p_dispute_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = v_d.driver_id AND d.user_id = v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_d.status <> 'open' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_OPEN', 'status', v_d.status);
  END IF;
  -- The status predicate belongs to the update, not only to the check above: an
  -- owner's decision can commit between that check and this statement, and an
  -- unconditional update would write 'withdrawn' over 'upheld' while the refund
  -- stays posted. The captain's own act must not erase a decision that paid him.
  UPDATE public.insurance_charge_disputes
     SET status = 'withdrawn', decided_at = now(),
         decision_note = 'withdrawn by the captain'
   WHERE id = p_dispute_id AND status = 'open';
  IF NOT FOUND THEN
    SELECT c.status INTO v_status FROM public.insurance_charge_disputes c WHERE c.id = p_dispute_id;
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_OPEN', 'status', v_status);
  END IF;
  PERFORM public.write_audit('INSURANCE_CHARGE_DISPUTE_WITHDRAWN', 'insurance_charge_disputes',
    p_dispute_id::text, jsonb_build_object('driver_id', v_d.driver_id, 'ledger_id', v_d.ledger_id));
  RETURN jsonb_build_object('ok', true, 'status', 'withdrawn');
END;
$function$;
REVOKE ALL ON FUNCTION public.captain_withdraw_insurance_charge_dispute(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.captain_withdraw_insurance_charge_dispute(uuid) TO authenticated;

-- ─── the owner decides it ─────────────────────────────────────────────────
-- Upheld posts the refund through 855's owner correction, so the money path is
-- the one that already has a ceiling, an idempotency key and an audit row. If
-- that correction refuses (above the ceiling, below reserved, a reused key), the
-- refusal is returned unchanged and the dispute stays OPEN: a decision that says
-- "upheld" with no refund behind it would tell the captain he was right and pay
-- him nothing.
CREATE OR REPLACE FUNCTION public.owner_resolve_insurance_charge_dispute(
    p_dispute_id uuid, p_upheld boolean, p_note text, p_idempotency_key text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid  uuid := auth.uid();
  v_d    public.insurance_charge_disputes%ROWTYPE;
  v_res  jsonb;
  v_led  bigint;
  v_charge bigint;
  v_st   text := CASE WHEN p_upheld THEN 'upheld' ELSE 'rejected' END;
BEGIN
  IF v_uid IS NULL OR NOT public._is_owner_uid(v_uid) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF p_upheld IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DECISION_REQUIRED');
  END IF;
  IF char_length(btrim(COALESCE(p_note, ''))) < 3 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_REQUIRED');
  END IF;
  -- The charge first, then the dispute row: the same order the captain's filing
  -- takes them, so a filing and a decision on one charge cannot pass each other.
  SELECT c.ledger_id INTO v_charge FROM public.insurance_charge_disputes c WHERE c.id = p_dispute_id;
  IF v_charge IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  PERFORM 1 FROM public.driver_insurance_ledger WHERE id = v_charge FOR UPDATE;
  SELECT c.* INTO v_d FROM public.insurance_charge_disputes c WHERE c.id = p_dispute_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_d.status <> 'open' THEN
    -- A retry of the same decision is answered with the state it already has;
    -- a different decision on a decided dispute is refused.
    IF v_d.status = v_st THEN
      RETURN jsonb_build_object('ok', true, 'already', true, 'status', v_d.status,
                                'refund_ledger_id', v_d.refund_ledger_id);
    END IF;
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_OPEN', 'status', v_d.status);
  END IF;

  IF p_upheld THEN
    IF char_length(btrim(COALESCE(p_idempotency_key, ''))) < 8 THEN
      RETURN jsonb_build_object('ok', false, 'code', 'KEY_REQUIRED');
    END IF;
    -- The charge has already been paid back by another dispute. The unique
    -- index makes a second upheld row impossible, but this is the refusal an
    -- owner should read: a named code with no money moved, rather than a
    -- constraint error raised by the update at the end of this function.
    IF EXISTS (SELECT 1 FROM public.insurance_charge_refunds r WHERE r.ledger_id = v_d.ledger_id)
       OR EXISTS (SELECT 1 FROM public.insurance_charge_disputes c
                   WHERE c.ledger_id = v_d.ledger_id AND c.status = 'upheld' AND c.id <> v_d.id) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_REFUNDED');
    END IF;
    v_res := public.owner_adjust_insurance_balance(
      'driver', v_d.driver_id, v_d.charge_amount,
      'refund of disputed insurance charge (dispute ' || v_d.id::text || '): ' || left(btrim(p_note), 200),
      p_idempotency_key);
    IF NOT COALESCE((v_res->>'ok')::boolean, false) THEN
      -- Nothing is decided. The dispute stays open and the owner sees exactly
      -- why the refund did not post.
      RETURN v_res;
    END IF;
    v_led := (v_res->>'ledger_id')::bigint;
  END IF;

  UPDATE public.insurance_charge_disputes
     SET status = v_st,
         decided_by = v_uid,
         decided_at = now(),
         decision_note = left(btrim(p_note), 500),
         refund_ledger_id = v_led
   WHERE id = p_dispute_id;

  -- The payment record, written where the payment happened. A plain insert on
  -- purpose: the primary key on ledger_id is the race guard. If two owners
  -- resolve two disputes on one charge at the same moment, the second insert
  -- fails and takes its whole decision down with it, so one charge can never
  -- carry two refunds. The named ALREADY_REFUNDED refusal above is what a
  -- single-threaded caller reads; this is the backstop underneath it.
  IF v_st = 'upheld' THEN
    INSERT INTO public.insurance_charge_refunds
      (ledger_id, dispute_id, driver_id, charge_amount, decided_by, decided_at, refund_ledger_id)
    VALUES (v_d.ledger_id, v_d.id, v_d.driver_id, v_d.charge_amount, v_uid, now(), v_led);
  END IF;

  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push, idempotency_key)
  SELECT d.user_id,
         CASE WHEN p_upheld THEN 'تم قبول اعتراضك على خصم التأمين' ELSE 'تم رفض اعتراضك على خصم التأمين' END,
         CASE WHEN p_upheld
              THEN 'اترد لك ' || trim(to_char(v_d.charge_amount,
                   'FM999999999.' || repeat('0', GREATEST(2, scale(v_d.charge_amount))))) || ' جنيه على تأمينك.'
              ELSE 'الخصم اتأكد. ' || left(btrim(p_note), 200) END,
         'insurance_dispute',
         jsonb_build_object('dispute_id', v_d.id, 'status', v_st, 'amount', v_d.charge_amount,
                            'refund_ledger_id', v_led),
         'high', true, 'insurance-dispute-decision-' || v_d.id::text
    FROM public.drivers d WHERE d.id = v_d.driver_id
  ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;

  PERFORM public.write_audit('INSURANCE_CHARGE_DISPUTE_DECIDED', 'insurance_charge_disputes',
    p_dispute_id::text,
    jsonb_build_object('status', v_st, 'driver_id', v_d.driver_id, 'ledger_id', v_d.ledger_id,
                       'amount', v_d.charge_amount, 'refund_ledger_id', v_led,
                       'note', left(btrim(p_note), 500)));
  RETURN jsonb_build_object('ok', true, 'status', v_st, 'refund_ledger_id', v_led);
END;
$function$;
REVOKE ALL ON FUNCTION public.owner_resolve_insurance_charge_dispute(uuid, boolean, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.owner_resolve_insurance_charge_dispute(uuid, boolean, text, text) TO authenticated;

-- ─── what the captain reads ───────────────────────────────────────────────
-- His charges, newest first, each with its dispute and the age of an open one.
-- The ledger row is the charge; the join is what tells him whether he already
-- answered it.
CREATE OR REPLACE FUNCTION public.captain_insurance_charges(p_limit integer DEFAULT 50)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_drv uuid;
  v_rows jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT d.id INTO v_drv FROM public.drivers d WHERE d.user_id = v_uid ORDER BY d.created_at LIMIT 1;
  IF v_drv IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_CAPTAIN');
  END IF;
  -- now() is the transaction's time, so two charges written in one settlement
  -- share a created_at exactly. The ledger id breaks that tie the way the table
  -- grew: newest last inserted, newest first in the list.
  SELECT COALESCE(jsonb_agg(x ORDER BY x->>'created_at' DESC, (x->>'ledger_id')::bigint DESC), '[]'::jsonb)
    INTO v_rows FROM (
    SELECT jsonb_build_object(
             'ledger_id', l.id, 'kind', l.kind, 'order_id', l.order_id,
             'amount', -l.amount, 'balance_after', l.balance_after, 'reason', l.reason,
             'created_at', l.created_at,
             'dispute', CASE WHEN c.id IS NULL THEN NULL ELSE jsonb_build_object(
               'id', c.id, 'status', c.status, 'opened_at', c.opened_at,
               'decided_at', c.decided_at, 'decision_note', c.decision_note,
               'age_hours', CASE WHEN c.status = 'open'
                                 THEN round(extract(epoch FROM (now() - c.opened_at)) / 3600.0, 1)
                                 ELSE NULL END) END) AS x
      FROM public.driver_insurance_ledger l
      LEFT JOIN LATERAL (
        SELECT c2.* FROM public.insurance_charge_disputes c2
         WHERE c2.ledger_id = l.id
         ORDER BY c2.opened_seq DESC LIMIT 1) c ON true
     WHERE l.driver_id = v_drv AND l.amount < 0
     ORDER BY l.created_at DESC, l.id DESC
     LIMIT LEAST(GREATEST(COALESCE(p_limit, 50), 1), 200)) s;
  RETURN jsonb_build_object('ok', true, 'charges', v_rows);
END;
$function$;
REVOKE ALL ON FUNCTION public.captain_insurance_charges(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.captain_insurance_charges(integer) TO authenticated;

-- ─── the queue the owner works from ───────────────────────────────────────
-- 853's queue with the disputes added: open ones only, oldest first, each with
-- the hours it has been open, plus the count and the age of the oldest. The age
-- is the point. A queue that lists complaints without saying how long they have
-- waited lets the oldest one sit at the bottom of a list nobody reaches.
CREATE OR REPLACE FUNCTION public.admin_insurance_queue()
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_top jsonb; v_set jsonb; v_wd jsonb; v_short jsonb; v_tot jsonb; v_dis jsonb; v_old numeric;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  SELECT COALESCE(jsonb_agg(x ORDER BY x->>'created_at'), '[]'::jsonb) INTO v_top FROM (
    SELECT jsonb_build_object('id', t.id, 'party', 'driver', 'name', d.full_name, 'amount', t.amount,
      'reference', t.reference, 'proof_path', t.proof_path, 'created_at', t.created_at) AS x
      FROM public.driver_insurance_topups t JOIN public.drivers d ON d.id = t.driver_id WHERE t.status = 'pending'
    UNION ALL
    SELECT jsonb_build_object('id', t.id, 'party', 'merchant', 'name', m.name, 'amount', t.amount,
      'reference', t.reference, 'proof_path', t.proof_path, 'created_at', t.created_at)
      FROM public.merchant_insurance_topups t JOIN public.merchants m ON m.id = t.merchant_id WHERE t.status = 'pending') s;
  SELECT COALESCE(jsonb_agg(x ORDER BY x->>'created_at'), '[]'::jsonb) INTO v_set FROM (
    SELECT jsonb_build_object('id', r.id, 'party', r.requester_type,
      'name', CASE WHEN r.requester_type = 'driver' THEN (SELECT full_name FROM public.drivers WHERE id = r.requester_id)
                   ELSE (SELECT name FROM public.merchants WHERE id = r.requester_id) END,
      'amount', r.amount, 'requested_at', r.requested_at, 'requested_time', r.requested_time,
      'payout_account_number', r.payout_account_number, 'created_at', r.created_at) AS x
      FROM public.settlement_requests r WHERE r.status = 'pending') s;
  SELECT COALESCE(jsonb_agg(x ORDER BY x->>'created_at'), '[]'::jsonb) INTO v_wd FROM (
    SELECT jsonb_build_object('id', w.id, 'party', 'driver', 'name', d.full_name, 'amount', w.amount,
      'promised', sr.promised_transfer_window, 'payout_account_number', sr.payout_account_number,
      'created_at', w.created_at) AS x
      FROM public.driver_insurance_withdrawals w JOIN public.drivers d ON d.id = w.driver_id
      LEFT JOIN public.settlement_requests sr ON sr.id = w.settlement_request_id WHERE w.status = 'pending'
    UNION ALL
    SELECT jsonb_build_object('id', w.id, 'party', 'merchant', 'name', m.name, 'amount', w.amount,
      'promised', sr.promised_transfer_window, 'payout_account_number', sr.payout_account_number,
      'created_at', w.created_at)
      FROM public.merchant_insurance_withdrawals w JOIN public.merchants m ON m.id = w.merchant_id
      LEFT JOIN public.settlement_requests sr ON sr.id = w.settlement_request_id WHERE w.status = 'pending') s;
  SELECT COALESCE(jsonb_agg(x ORDER BY x->>'day' DESC), '[]'::jsonb) INTO v_short FROM (
    SELECT jsonb_build_object('day', day, 'assignments', sum(assignments), 'uncovered_amount', sum(uncovered_amount)) AS x
      FROM public.driver_insurance_shortfall_daily WHERE day >= now() - interval '14 days' GROUP BY day) s;
  SELECT COALESCE(jsonb_agg(x ORDER BY s.opened_at, s.opened_seq), '[]'::jsonb),
         COALESCE(max(round(extract(epoch FROM (now() - s.opened_at)) / 3600.0, 1)), 0)
    INTO v_dis, v_old
    FROM (SELECT jsonb_build_object(
            'id', c.id, 'ledger_id', c.ledger_id, 'driver_id', c.driver_id, 'name', d.full_name,
            'order_id', c.order_id, 'amount', c.charge_amount, 'kind', c.ledger_kind,
            'reason', c.reason, 'opened_at', c.opened_at,
            'age_hours', round(extract(epoch FROM (now() - c.opened_at)) / 3600.0, 1)) AS x,
            c.opened_at, c.opened_seq
            FROM public.insurance_charge_disputes c JOIN public.drivers d ON d.id = c.driver_id
           WHERE c.status = 'open') s;
  v_tot := public._platform_feature_holdings('insurance');
  RETURN jsonb_build_object('ok', true, 'enabled', public._insurance_enabled(),
    'is_owner', public._is_owner_uid(auth.uid()),
    'topups', v_top, 'settlement_requests', v_set, 'withdrawals', v_wd,
    'uncovered_daily', v_short, 'holdings', v_tot,
    'charge_disputes', v_dis,
    'charge_disputes_open', jsonb_array_length(v_dis),
    'charge_disputes_oldest_hours', v_old);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_insurance_queue() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_insurance_queue() TO authenticated;

-- ── postcheck: the captain's money is printed as money ────────────────────
-- Both notices format a debt. The old template's hash characters are not
-- numeric placeholders - they print literally - and the format had no decimal
-- positions, so a debt of 12.50 reached a captain as a hash and a rounded 13.
-- The scale now comes from the amount itself, never below the currency's two
-- decimals.
DO $check_amount_format$
DECLARE
  v_fn text;
  v_src text;
BEGIN
  FOREACH v_fn IN ARRAY ARRAY[
      'public.captain_dispute_insurance_charge(bigint,text)',
      'public.owner_resolve_insurance_charge_dispute(uuid,boolean,text,text)'] LOOP
    v_src := pg_get_functiondef(v_fn::regprocedure);
    IF position('FM999990.##' IN v_src) > 0 THEN
      RAISE EXCEPTION '920 postcheck: % still carries the old amount template, which prints a literal hash and rounds the debt away', v_fn;
    END IF;
    IF position('repeat(''0'', GREATEST(2, scale(' IN v_src) = 0 THEN
      RAISE EXCEPTION '920 postcheck: % does not format the amount at the currency''s scale', v_fn;
    END IF;
  END LOOP;
END $check_amount_format$;
