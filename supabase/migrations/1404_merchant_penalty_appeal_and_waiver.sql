-- 1404_merchant_penalty_appeal_and_waiver.sql
--
-- WHY. The owner's penalty rule (6 Dec) has four clauses: the penalty is
-- recorded against the merchant with reason and order, the merchant can
-- appeal, an admin can cancel it, and it does not count toward the 12 h
-- wallet lock. 1338/1339/1384 built the recording, the acknowledgement and
-- objection doors, the admin decision on a disputed claim, and collection.
-- The lock clause is true by construction (merchant_penalties is its own
-- table). What is still missing is the second half of the rule after a
-- penalty is executed: once a penalty is outstanding, the merchant has no
-- surface to dispute it (merchant_object_merchant_penalty refuses
-- outstanding rows) and no admin door writes the 'waived' state the state
-- check already allows. This file is the re-cut of #1750 (1350) on today's
-- ground: same two surfaces, rebuilt against the bodies 1384 and #1899
-- leave live.
--
-- WHAT THIS ADDS.
--   * merchant_penalty_appeals: the merchant's written dispute of an
--     executed penalty, one open per penalty. It does not clear the
--     penalty; it puts the row in front of an admin and blocks collection
--     until answered.
--   * merchant_appeal_penalty() / merchant_withdraw_penalty_appeal(): the
--     merchant's doors. Ownership is read off the penalty's own shop, so
--     a multi-shop owner appeals each shop's penalties and nobody else's.
--   * admin_waive_merchant_penalty(): the admin's cancel. It sets waived
--     with its own reason and closes the open appeal as cancelled. Its
--     authority is today's money-door pattern, identical to
--     admin_settle_merchant_penalty: a party to the penalty cannot waive
--     it, and waiving requires FINANCIAL_SETTLEMENT_APPROVE scoped to the
--     shop's region plus the write scope. waive is not settle: nothing is
--     collected and no balance moves, and a collected row cannot be waived.
--   * admin_uphold_merchant_penalty_appeal(): the admin's other answer.
--     The appeal is closed as upheld, the penalty stands, and collection
--     is unblocked. Without it an unanswered appeal would block settle
--     forever, which would turn the appeal into a veto.
--   * admin_settle_merchant_penalty gains one refusal: APPEAL_OPEN while
--     an appeal is open, spliced after its NOT_OUTSTANDING check and
--     before the debit, so collection cannot run over an unread dispute.
--   * merchant_my_penalties and admin_list_merchant_penalties are widened
--     by appending the appeal/waiver columns to the shapes they return
--     today. No current column is dropped or reordered: the reader keeps
--     1384's thirteen columns and its multi-shop join, the list keeps its
--     twenty-one columns, its 'disputed' default, its 'review'
--     pseudo-state and its region-scoped read.
--
-- NOT IN SCOPE: the penalty rule, the amount, the ack deadline, or the
-- pre-execution objection flow. Disputed and escalated claims are still
-- answered by admin_decide_merchant_penalty (reject is their cancel);
-- this file's doors act on outstanding penalties only.
--
-- DEPENDENCIES: 1338 (merchant_penalties, the merchant reader), 1339
-- (admin_settle_merchant_penalty, the outstanding view), 1384 (the
-- thirteen-column reader, the admin list, the ack/escalation columns).
-- Declared in DEPENDENCIES.txt.
--
-- Rollback: supabase/rollback/1404_merchant_penalty_appeal_and_waiver_rollback.sql


-- ─────────────── A. refuse to run against any other ground ─────────────────
DO $c1404_dep$
DECLARE
  v_result text;
  v_def text;
  v_anchor text := '  IF v_row.state <> ''outstanding'' THEN' || chr(10)
    || '    RETURN jsonb_build_object(''ok'', false, ''code'', ''NOT_OUTSTANDING'',' || chr(10)
    || '                              ''penalty_id'', v_row.id, ''state'', v_row.state);' || chr(10)
    || '  END IF;';
BEGIN
  IF to_regclass('public.merchant_penalties') IS NULL THEN
    RAISE EXCEPTION '1404 requires 1338: public.merchant_penalties does not exist';
  END IF;
  IF to_regprocedure('public.admin_settle_merchant_penalty(uuid, text)') IS NULL THEN
    RAISE EXCEPTION '1404 requires 1339: public.admin_settle_merchant_penalty(uuid, text) does not exist';
  END IF;
  IF to_regclass('public.merchant_penalty_appeals') IS NOT NULL THEN
    RAISE EXCEPTION '1404 aborted: merchant_penalty_appeals already exists, so this file has already been applied or another file built the appeal table first';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'merchant_penalties'
                AND column_name IN ('waived_at', 'waived_by', 'waive_note')) THEN
    RAISE EXCEPTION '1404 aborted: a waive column already exists on merchant_penalties, so the waiver half of this rule was built elsewhere';
  END IF;
  -- The state vocabulary must already allow 'waived' (1338/1384 leave it
  -- there); if it does not, the waiver UPDATE would fail at runtime, so
  -- refuse here where the reason is readable.
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.merchant_penalties'::regclass
                    AND conname = 'merchant_penalties_state_check'
                    AND pg_get_constraintdef(oid) LIKE '%''waived''%') THEN
    RAISE EXCEPTION '1404 aborted: merchant_penalties_state_check does not allow ''waived'', so the state vocabulary moved since 1384';
  END IF;

  -- The reader this file widens is 1384's thirteen-column, multi-shop
  -- shape. Pin the names: a widened reader already carrying appeal_state
  -- means someone got here first, and a missing 1384 column means the
  -- replace below would silently drop it.
  v_result := pg_get_function_result('public.merchant_my_penalties(integer)'::regprocedure);
  IF position('appeal_state' IN v_result) > 0 THEN
    RAISE EXCEPTION '1404 aborted: merchant_my_penalties already returns appeal_state';
  END IF;
  IF v_result NOT LIKE '%objected_at%' OR v_result NOT LIKE '%executed_at%'
     OR v_result NOT LIKE '%decided_at%' OR v_result NOT LIKE '%ack_deadline_at%'
     OR v_result NOT LIKE '%escalated_at%' OR v_result NOT LIKE '%order_id%'
     OR v_result NOT LIKE '%created_at%' THEN
    RAISE EXCEPTION '1404 aborted: merchant_my_penalties does not look like the thirteen-column reader 1384 installs: %', v_result;
  END IF;
  v_def := pg_get_functiondef('public.merchant_my_penalties(integer)'::regprocedure);
  IF position('JOIN public.merchants m ON m.id = p.merchant_id' IN v_def) = 0 THEN
    RAISE EXCEPTION '1404 aborted: merchant_my_penalties lost its multi-shop join, so the body this file widens is not the body that is live';
  END IF;

  -- The admin list this file widens is the twenty-one-column,
  -- region-scoped queue. Same discipline: pin the markers, refuse on
  -- anything else.
  v_result := pg_get_function_result('public.admin_list_merchant_penalties(text, integer)'::regprocedure);
  IF position('appeal_state' IN v_result) > 0 THEN
    RAISE EXCEPTION '1404 aborted: admin_list_merchant_penalties already returns appeal_state';
  END IF;
  IF v_result NOT LIKE '%owner_user_id%' OR v_result NOT LIKE '%driver_user_id%'
     OR v_result NOT LIKE '%captain_share%' OR v_result NOT LIKE '%objection_note%' THEN
    RAISE EXCEPTION '1404 aborted: admin_list_merchant_penalties does not look like the queue 1384 installs: %', v_result;
  END IF;
  v_def := pg_get_functiondef('public.admin_list_merchant_penalties(text, integer)'::regprocedure);
  IF position('_region_in_scope' IN v_def) = 0 OR position('''review''' IN v_def) = 0 THEN
    RAISE EXCEPTION '1404 aborted: admin_list_merchant_penalties lost its region scope or its review pseudo-state';
  END IF;

  -- The settle splice anchors in the exact body measured live. The
  -- stripped digest pins the whole body; the anchor count pins the
  -- splice point. Either drifting refuses the file.
  v_def := pg_get_functiondef('public.admin_settle_merchant_penalty(uuid, text)'::regprocedure);
  IF md5(regexp_replace(v_def, '\s+', ' ', 'g')) <> '827ce8d31ff7b3ce4b0ad6e56d22ba40' THEN
    RAISE EXCEPTION '1404 aborted: admin_settle_merchant_penalty body drifted from the measured pre-image (stripped md5 %)', md5(regexp_replace(v_def, '\s+', ' ', 'g'));
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '1404 aborted: the NOT_OUTSTANDING anchor does not appear exactly once in admin_settle_merchant_penalty';
  END IF;
  IF position('APPEAL_OPEN' IN v_def) > 0 THEN
    RAISE EXCEPTION '1404 aborted: admin_settle_merchant_penalty already refuses on an open appeal';
  END IF;
END
$c1404_dep$;

-- ─────────────── B. the waiver is attributed, so the columns exist for it ────
ALTER TABLE public.merchant_penalties
  ADD COLUMN IF NOT EXISTS waived_at timestamptz,
  ADD COLUMN IF NOT EXISTS waived_by uuid,
  ADD COLUMN IF NOT EXISTS waive_note text;

DO $c1404_waive_cols$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.merchant_penalties'::regclass
       AND conname = 'merchant_penalties_waiver_is_attributed'
  ) THEN
    ALTER TABLE public.merchant_penalties
      ADD CONSTRAINT merchant_penalties_waiver_is_attributed
      CHECK (state <> 'waived' OR (waived_at IS NOT NULL AND waived_by IS NOT NULL));
  END IF;
END
$c1404_waive_cols$;

-- ──────────────────────── C. the appeal, as its own record ───────────────────
-- Append-only by state, not by deletion: an appeal is a thing the merchant
-- said, so it is never rewritten. decided_* is the admin's answer: an appeal
-- is open, withdrawn by the merchant, cancelled by the waiver that made it
-- moot, or upheld (the penalty stands).
CREATE TABLE IF NOT EXISTS public.merchant_penalty_appeals (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  -- seq is the ordering key, not created_at: appeals written inside one
  -- transaction share a now(), so "the newest appeal" read off created_at
  -- alone can report a stale state. The identity sequence orders inserts
  -- monotonically in every transaction shape.
  seq bigint GENERATED ALWAYS AS IDENTITY,
  penalty_id uuid NOT NULL REFERENCES public.merchant_penalties(id) ON DELETE CASCADE,
  merchant_id uuid NOT NULL,
  order_id uuid NOT NULL,
  reason text NOT NULL CHECK (length(btrim(reason)) BETWEEN 1 AND 2000),
  photo_path text,
  state text NOT NULL DEFAULT 'open'
    CHECK (state IN ('open', 'withdrawn', 'cancelled', 'upheld')),
  created_at timestamptz NOT NULL DEFAULT now(),
  decided_at timestamptz,
  decided_by uuid,
  decision_note text,
  CONSTRAINT merchant_penalty_appeals_decision_is_attributed
    CHECK (state = 'open' OR state = 'withdrawn' OR (decided_at IS NOT NULL AND decided_by IS NOT NULL))
);

-- One open appeal per penalty. A second one is the same complaint filed
-- twice, and the admin queue would show it twice.
CREATE UNIQUE INDEX IF NOT EXISTS merchant_penalty_appeals_one_open_uidx
  ON public.merchant_penalty_appeals (penalty_id) WHERE state = 'open';
CREATE INDEX IF NOT EXISTS merchant_penalty_appeals_penalty_idx
  ON public.merchant_penalty_appeals (penalty_id, seq DESC);
CREATE INDEX IF NOT EXISTS merchant_penalty_appeals_open_idx
  ON public.merchant_penalty_appeals (created_at) WHERE state = 'open';

-- No client grants at all, same reason as the table it hangs off: the
-- appeal carries the merchant's own words and the admin's, and neither
-- party reads it through a policy. Merchants read their own through
-- merchant_my_penalties(), admins through admin_list_merchant_penalties().
ALTER TABLE public.merchant_penalty_appeals ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.merchant_penalty_appeals FROM PUBLIC, anon, authenticated;

-- ─────────────────── D. the merchant's doors ─────────────────────────────────
CREATE OR REPLACE FUNCTION public.merchant_appeal_penalty(
  p_penalty_id uuid,
  p_reason text,
  p_photo_path text DEFAULT NULL::text
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_row public.merchant_penalties%ROWTYPE;
  v_reason text := btrim(coalesce(p_reason, ''));
  v_appeal_id uuid;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF length(v_reason) = 0 THEN
    -- An appeal with no words is not an appeal; it is a button press.
    RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED');
  END IF;
  IF length(v_reason) > 2000 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REASON_TOO_LONG', 'max_length', 2000);
  END IF;

  SELECT * INTO v_row FROM public.merchant_penalties WHERE id = p_penalty_id FOR UPDATE;
  -- Ownership is read off the penalty's own shop: a multi-shop owner
  -- appeals each of his shops' penalties, and one answer covers "not
  -- yours" and "does not exist" so enumerating ids learns nothing.
  IF NOT FOUND OR NOT EXISTS (SELECT 1 FROM public.merchants m
                               WHERE m.id = v_row.merchant_id AND m.owner_user_id = v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND', 'penalty_id', p_penalty_id);
  END IF;
  IF v_row.state = 'collected' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_COLLECTED',
                              'penalty_id', v_row.id, 'collected_at', v_row.collected_at);
  END IF;
  IF v_row.state <> 'outstanding' THEN
    -- Pre-execution claims have their own dispute door
    -- (merchant_object_merchant_penalty); this one answers the executed
    -- debt only.
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_OUTSTANDING',
                              'penalty_id', v_row.id, 'state', v_row.state);
  END IF;
  IF EXISTS (SELECT 1 FROM public.merchant_penalty_appeals a
              WHERE a.penalty_id = v_row.id AND a.state = 'open') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'APPEAL_ALREADY_OPEN', 'penalty_id', v_row.id);
  END IF;

  BEGIN
    INSERT INTO public.merchant_penalty_appeals (penalty_id, merchant_id, order_id, reason, photo_path)
    VALUES (v_row.id, v_row.merchant_id, v_row.order_id, v_reason, nullif(btrim(coalesce(p_photo_path, '')), ''))
    RETURNING id INTO v_appeal_id;
  EXCEPTION WHEN unique_violation THEN
    -- The row lock serialises appeals on one penalty; the index is the
    -- backstop if that ever loosens.
    RETURN jsonb_build_object('ok', false, 'code', 'APPEAL_ALREADY_OPEN', 'penalty_id', v_row.id);
  END;

  RETURN jsonb_build_object(
    'ok', true,
    'code', 'APPEAL_OPENED',
    'appeal_id', v_appeal_id,
    'penalty_id', v_row.id,
    'state', 'open');
END;
$function$;

COMMENT ON FUNCTION public.merchant_appeal_penalty(uuid, text, text) IS
  '1404: the merchant disputes one outstanding (executed) penalty in his own words. It does not clear the penalty - the row stays outstanding, goes in front of an admin, and blocks collection until answered.';

REVOKE ALL ON FUNCTION public.merchant_appeal_penalty(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_appeal_penalty(uuid, text, text) TO authenticated, postgres, service_role;

CREATE OR REPLACE FUNCTION public.merchant_withdraw_penalty_appeal(
  p_penalty_id uuid
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_row public.merchant_penalties%ROWTYPE;
  v_appeal_id uuid;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;

  SELECT * INTO v_row FROM public.merchant_penalties WHERE id = p_penalty_id FOR UPDATE;
  IF NOT FOUND OR NOT EXISTS (SELECT 1 FROM public.merchants m
                               WHERE m.id = v_row.merchant_id AND m.owner_user_id = v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND', 'penalty_id', p_penalty_id);
  END IF;

  UPDATE public.merchant_penalty_appeals a
     SET state = 'withdrawn'
   WHERE a.penalty_id = v_row.id AND a.state = 'open'
  RETURNING a.id INTO v_appeal_id;
  IF v_appeal_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_OPEN_APPEAL', 'penalty_id', v_row.id);
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'code', 'APPEAL_WITHDRAWN',
    'appeal_id', v_appeal_id,
    'penalty_id', v_row.id);
END;
$function$;

COMMENT ON FUNCTION public.merchant_withdraw_penalty_appeal(uuid) IS
  '1404: the merchant takes back his own open appeal. The penalty stands outstanding and collection is unblocked; the appeal row stays as the record of what was said and unsaid.';

REVOKE ALL ON FUNCTION public.merchant_withdraw_penalty_appeal(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_withdraw_penalty_appeal(uuid) TO authenticated, postgres, service_role;

-- ────────────── E. the admin's doors: waive it, or uphold the appeal ────────
-- Distinct from admin_settle_merchant_penalty on purpose. Settle means the
-- money was collected; waive means it never will be. One function that did
-- both would let a waiver mark a row collected. Authority mirrors settle
-- exactly: party-forbidden first, then the financial permission scoped to
-- the shop's region plus the write scope. Cancelling a debt is a money
-- decision and takes the money permission.
CREATE OR REPLACE FUNCTION public.admin_waive_merchant_penalty(
  p_penalty_id uuid,
  p_reason text
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_row public.merchant_penalties%ROWTYPE;
  v_reason text := btrim(coalesce(p_reason, ''));
  v_region uuid;
  v_appeal_id uuid;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF NOT public.is_admin() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF length(v_reason) = 0 THEN
    -- Cancelling a debt with no reason is the thing that makes the record
    -- useless later, when someone asks why this merchant was let off.
    RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED');
  END IF;
  IF length(v_reason) > 2000 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REASON_TOO_LONG', 'max_length', 2000);
  END IF;

  SELECT * INTO v_row FROM public.merchant_penalties WHERE id = p_penalty_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND', 'penalty_id', p_penalty_id);
  END IF;
  -- A party to the penalty does not waive it: the shop's owner waiving his
  -- own debt, or the penalty's driver waiving the claim he holds, is the
  -- self-dealing settle and decide already refuse (security HOLD F1-a on
  -- #1899). Under the row lock, before any state answer.
  IF EXISTS (SELECT 1 FROM public.merchants m
              WHERE m.id = v_row.merchant_id AND m.owner_user_id = v_uid)
     OR (v_row.driver_id IS NOT NULL AND EXISTS (
           SELECT 1 FROM public.drivers d
            WHERE d.id = v_row.driver_id AND d.user_id = v_uid)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PARTY_FORBIDDEN', 'penalty_id', v_row.id);
  END IF;
  -- Authority (owner ruling 2026-12-05, recorded in 1174): cancelling a
  -- shop's debt requires the financial permission scoped to the shop's
  -- region, plus the write scope; is_admin() alone is not authority.
  v_region := public._merchant_region(v_row.merchant_id);
  IF NOT (public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', v_region)
          AND public._admin_write_scope(v_region)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN',
                              'permission', 'FINANCIAL_SETTLEMENT_APPROVE');
  END IF;
  IF v_row.state = 'collected' THEN
    -- Money already moved. A waiver here would say a collected debt was
    -- never owed, and the collection would have no record left behind it.
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_COLLECTED',
                              'penalty_id', v_row.id, 'collected_at', v_row.collected_at);
  END IF;
  IF v_row.state = 'waived' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_WAIVED',
                              'penalty_id', v_row.id, 'waived_at', v_row.waived_at);
  END IF;
  IF v_row.state <> 'outstanding' THEN
    -- Pre-execution claims are cancelled through admin_decide's reject;
    -- this door cancels the executed debt only.
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_OUTSTANDING',
                              'penalty_id', v_row.id, 'state', v_row.state);
  END IF;

  -- The UPDATE restates the state it read, as settle's does: the lock
  -- serialises writers, and the restated guard keeps the waiver stamp
  -- tied to an outstanding row even if a future edit loosens the lock.
  UPDATE public.merchant_penalties
     SET state = 'waived',
         waived_at = now(),
         waived_by = v_uid,
         waive_note = v_reason
   WHERE id = v_row.id AND state = 'outstanding';

  -- The appeal that prompted this is answered by the waiver itself, so it
  -- is closed rather than left open in a queue for a penalty that no
  -- longer exists.
  UPDATE public.merchant_penalty_appeals a
     SET state = 'cancelled',
         decided_at = now(),
         decided_by = v_uid,
         decision_note = v_reason
   WHERE a.penalty_id = v_row.id
     AND a.state = 'open'
  RETURNING a.id INTO v_appeal_id;

  RETURN jsonb_build_object(
    'ok', true,
    'code', 'WAIVED',
    'penalty_id', v_row.id,
    'merchant_id', v_row.merchant_id,
    'amount', v_row.amount,
    'currency', v_row.currency,
    'waived_by', v_uid,
    'waived_at', now(),
    'appeal_closed', v_appeal_id);
END;
$function$;

COMMENT ON FUNCTION public.admin_waive_merchant_penalty(uuid, text) IS
  '1404: the admin cancels one outstanding merchant penalty with a reason of their own, and closes the appeal that prompted it. waive is not settle: nothing is collected and no balance moves.';

REVOKE ALL ON FUNCTION public.admin_waive_merchant_penalty(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_waive_merchant_penalty(uuid, text) TO authenticated, postgres, service_role;

CREATE OR REPLACE FUNCTION public.admin_uphold_merchant_penalty_appeal(
  p_penalty_id uuid,
  p_note text DEFAULT NULL::text
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_row public.merchant_penalties%ROWTYPE;
  v_region uuid;
  v_appeal_id uuid;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF NOT public.is_admin() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  SELECT * INTO v_row FROM public.merchant_penalties WHERE id = p_penalty_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND', 'penalty_id', p_penalty_id);
  END IF;
  -- A party does not answer the appeal either: upholding is a ruling on
  -- the debt, and the shop's owner or the penalty's driver ruling on his
  -- own claim is the conflict settle and decide refuse.
  IF EXISTS (SELECT 1 FROM public.merchants m
              WHERE m.id = v_row.merchant_id AND m.owner_user_id = v_uid)
     OR (v_row.driver_id IS NOT NULL AND EXISTS (
           SELECT 1 FROM public.drivers d
            WHERE d.id = v_row.driver_id AND d.user_id = v_uid)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PARTY_FORBIDDEN', 'penalty_id', v_row.id);
  END IF;
  v_region := public._merchant_region(v_row.merchant_id);
  IF NOT (public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', v_region)
          AND public._admin_write_scope(v_region)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN',
                              'permission', 'FINANCIAL_SETTLEMENT_APPROVE');
  END IF;

  UPDATE public.merchant_penalty_appeals a
     SET state = 'upheld',
         decided_at = now(),
         decided_by = v_uid,
         decision_note = nullif(btrim(coalesce(p_note, '')), '')
   WHERE a.penalty_id = v_row.id AND a.state = 'open'
  RETURNING a.id INTO v_appeal_id;
  IF v_appeal_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_OPEN_APPEAL', 'penalty_id', v_row.id);
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'code', 'APPEAL_UPHELD',
    'appeal_id', v_appeal_id,
    'penalty_id', v_row.id,
    'state', v_row.state);
END;
$function$;

COMMENT ON FUNCTION public.admin_uphold_merchant_penalty_appeal(uuid, text) IS
  '1404: the admin answers an open appeal by upholding the penalty. The appeal closes as upheld, the penalty stays outstanding, and collection is unblocked.';

REVOKE ALL ON FUNCTION public.admin_uphold_merchant_penalty_appeal(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_uphold_merchant_penalty_appeal(uuid, text) TO authenticated, postgres, service_role;

-- ───────── F. the admin's list: today's queue, plus the appeal ─────────────
-- Same twenty-one columns in the same order, same 'disputed' default, same
-- 'review' pseudo-state, same region-scoped read, same ordering. Appended:
-- the waiver stamps and the newest appeal against each penalty, so the
-- queue an admin decides from shows the dispute it is deciding. Dropped
-- and recreated because a RETURNS TABLE signature cannot be widened in
-- place; the grants are re-issued below.
DROP FUNCTION IF EXISTS public.admin_list_merchant_penalties(text, integer);

CREATE FUNCTION public.admin_list_merchant_penalties(p_state text DEFAULT 'disputed'::text, p_limit integer DEFAULT 50)
 RETURNS TABLE(id uuid, merchant_id uuid, merchant_name text, order_id uuid, driver_id uuid, amount numeric, captain_share numeric, platform_share numeric, currency text, state text, reason text, accepted_distance_km numeric, arrival_distance_m numeric, objection_note text, objected_at timestamp with time zone, created_at timestamp with time zone, ack_deadline_at timestamp with time zone, escalated_at timestamp with time zone, escalation_evidence jsonb, owner_user_id uuid, driver_user_id uuid, waived_at timestamp with time zone, waive_note text, appeal_id uuid, appeal_state text, appeal_reason text, appeal_photo_path text, appeal_created_at timestamp with time zone, appeal_decided_at timestamp with time zone, appeal_decision_note text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RETURN;
  END IF;
  -- Visibility follows 1174's read: any active admin may read the queue,
  -- but a scoped admin sees his own region only - the split and the
  -- objection notes in these rows are not every region's to read (H2).
  -- owner_user_id and driver_user_id ride along so the reviewing admin can
  -- see a circular claim (both sides one user) before deciding it (F1-b).
  -- 1404 appends the waiver stamps and the newest appeal: the dispute an
  -- admin is about to answer is on the row he answers it from.
  RETURN QUERY
    SELECT p.id, p.merchant_id, m.name, p.order_id, p.driver_id, p.amount,
           p.captain_share, p.platform_share, p.currency, p.state, p.reason,
           p.accepted_distance_km, p.arrival_distance_m, p.objection_note,
           p.objected_at, p.created_at, p.ack_deadline_at, p.escalated_at, p.escalation_evidence, m.owner_user_id, d.user_id,
           p.waived_at, p.waive_note,
           a.id, a.state, a.reason, a.photo_path, a.created_at, a.decided_at, a.decision_note
      FROM public.merchant_penalties p
      LEFT JOIN public.merchants m ON m.id = p.merchant_id
      LEFT JOIN public.drivers d ON d.id = p.driver_id
      LEFT JOIN LATERAL (
        SELECT x.* FROM public.merchant_penalty_appeals x
         WHERE x.penalty_id = p.id
         ORDER BY (x.state = 'open') DESC, x.seq DESC
         LIMIT 1
      ) a ON true
     WHERE ((p_state = 'review' AND p.state IN ('disputed', 'escalated')) OR p.state = p_state)
       AND public._region_in_scope(auth.uid(), public._merchant_region(p.merchant_id))
     ORDER BY COALESCE(p.objected_at, p.escalated_at, p.created_at)
     LIMIT greatest(least(coalesce(p_limit, 50), 200), 1);
END;
$function$;

COMMENT ON FUNCTION public.admin_list_merchant_penalties(text, integer) IS
  '1404: the admin queue of merchant penalties - 1384''s twenty-one columns widened with the waiver stamps and the newest appeal against each penalty. Empty for a caller who is not an admin.';

REVOKE ALL ON FUNCTION public.admin_list_merchant_penalties(text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_merchant_penalties(text, integer) TO authenticated, postgres, service_role;

-- ──────────── G. the merchant's reader learns whether anyone is looking ──────
-- 1384's thirteen columns in the same order, the same multi-shop join,
-- plus the appeal state, so the merchant's list can show "under review"
-- instead of a bare outstanding row. Dropped and recreated because a
-- RETURNS TABLE signature cannot be widened in place.
DROP FUNCTION IF EXISTS public.merchant_my_penalties(integer);

CREATE FUNCTION public.merchant_my_penalties(p_limit integer DEFAULT 50)
 RETURNS TABLE(id uuid, order_id uuid, kind text, amount numeric, currency text, state text, reason text, created_at timestamp with time zone, objected_at timestamp with time zone, executed_at timestamp with time zone, decided_at timestamp with time zone, ack_deadline_at timestamp with time zone, escalated_at timestamp with time zone, appeal_state text, appeal_created_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN
    RETURN;
  END IF;
  -- Every shop the caller owns, not one picked by LIMIT 1: this list is the
  -- surface the merchant acknowledges or objects from, and a second shop's
  -- pending penalty hidden by an arbitrary pick is a claim nobody can act on.
  -- 1404 appends the newest appeal's state: the merchant who appealed an
  -- executed penalty sees that someone is looking at it.
  RETURN QUERY
    SELECT p.id, p.order_id, p.kind, p.amount, p.currency, p.state, p.reason, p.created_at,
           p.objected_at, p.executed_at, p.decided_at, p.ack_deadline_at, p.escalated_at,
           a.state, a.created_at
      FROM public.merchant_penalties p
      JOIN public.merchants m ON m.id = p.merchant_id
      LEFT JOIN LATERAL (
        SELECT x.state, x.created_at FROM public.merchant_penalty_appeals x
         WHERE x.penalty_id = p.id
         ORDER BY (x.state = 'open') DESC, x.seq DESC
         LIMIT 1
      ) a ON true
     WHERE m.owner_user_id = v_uid
     ORDER BY p.created_at DESC
     LIMIT greatest(least(coalesce(p_limit, 50), 200), 1);
END;
$function$;

COMMENT ON FUNCTION public.merchant_my_penalties(integer) IS
  '1338/1384, widened by 1404: the merchant reads his own penalties across every shop he owns, without the captain/platform split, now with the state of the newest appeal against each one.';

REVOKE ALL ON FUNCTION public.merchant_my_penalties(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_my_penalties(integer) TO authenticated, postgres, service_role;

-- ──────────── H. collection cannot run over an open appeal ──────────────────
-- Spliced, not rewritten: the live settle body is read, the anchor pinned
-- in section A is extended with the appeal refusal, and the result is
-- executed. Everything else in the body - the party check, the financial
-- permission, the debit, the restated UPDATE - is byte-identical to the
-- pre-image the digest pinned.
DO $c1404_splice$
DECLARE
  v_def text;
  v_anchor text := '  IF v_row.state <> ''outstanding'' THEN' || chr(10)
    || '    RETURN jsonb_build_object(''ok'', false, ''code'', ''NOT_OUTSTANDING'',' || chr(10)
    || '                              ''penalty_id'', v_row.id, ''state'', v_row.state);' || chr(10)
    || '  END IF;';
  v_guard text := chr(10) || chr(10)
    || '  -- 1404: an open appeal blocks collection. The appeal is the dispute' || chr(10)
    || '  -- the owner''s rule promises after execution; collecting over it would' || chr(10)
    || '  -- move the money before anyone read the dispute, and a waiver after' || chr(10)
    || '  -- collection cannot uncollect. The admin answers the appeal first' || chr(10)
    || '  -- (waive, uphold, or the merchant withdraws), then settles.' || chr(10)
    || '  IF EXISTS (SELECT 1 FROM public.merchant_penalty_appeals a' || chr(10)
    || '              WHERE a.penalty_id = v_row.id AND a.state = ''open'') THEN' || chr(10)
    || '    RETURN jsonb_build_object(''ok'', false, ''code'', ''APPEAL_OPEN'',' || chr(10)
    || '                              ''penalty_id'', v_row.id);' || chr(10)
    || '  END IF;';
BEGIN
  v_def := pg_get_functiondef('public.admin_settle_merchant_penalty(uuid, text)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '1404 splice aborted: the NOT_OUTSTANDING anchor moved between the precheck and the splice';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_anchor || v_guard);
END
$c1404_splice$;

-- ───────────────────────────── I. postchecks ────────────────────────────────
DO $c1404_post$
DECLARE
  v_def text;
  v_result text;
BEGIN
  -- The waiver door exists, sets waived, and carries today's authority in
  -- front of the write: party check and financial permission both precede
  -- the UPDATE, so the guard decides the write rather than decorating it.
  v_def := pg_get_functiondef('public.admin_waive_merchant_penalty(uuid, text)'::regprocedure);
  IF position('''waived''' IN v_def) = 0 OR position('waived_at' IN v_def) = 0 THEN
    RAISE EXCEPTION '1404 postcheck: admin_waive_merchant_penalty no longer sets the waived state';
  END IF;
  IF position('PARTY_FORBIDDEN' IN split_part(v_def, 'UPDATE public.merchant_penalties', 1)) = 0 THEN
    RAISE EXCEPTION '1404 postcheck: admin_waive_merchant_penalty reaches its UPDATE without the party check in front of it';
  END IF;
  IF position('FINANCIAL_SETTLEMENT_APPROVE' IN split_part(v_def, 'UPDATE public.merchant_penalties', 1)) = 0 THEN
    RAISE EXCEPTION '1404 postcheck: admin_waive_merchant_penalty reaches its UPDATE without the financial permission in front of it';
  END IF;
  -- And it is not a second collection path: it may read 'collected' to
  -- refuse, but it may not write that state or stamp collected_at.
  IF v_def ~* 'set[^;]*state[[:space:]]*=[[:space:]]*''collected'''
     OR v_def ~* 'set[^;]*collected_at[[:space:]]*=' THEN
    RAISE EXCEPTION '1404 postcheck: admin_waive_merchant_penalty writes the collected state, so waive and collect have been merged';
  END IF;

  -- The uphold door closes appeals as upheld and carries the same party
  -- check; the withdraw door writes withdrawn.
  v_def := pg_get_functiondef('public.admin_uphold_merchant_penalty_appeal(uuid, text)'::regprocedure);
  IF position('''upheld''' IN v_def) = 0 OR position('PARTY_FORBIDDEN' IN v_def) = 0 THEN
    RAISE EXCEPTION '1404 postcheck: admin_uphold_merchant_penalty_appeal does not close appeals as upheld behind the party check';
  END IF;
  v_def := pg_get_functiondef('public.merchant_withdraw_penalty_appeal(uuid)'::regprocedure);
  IF position('''withdrawn''' IN v_def) = 0 THEN
    RAISE EXCEPTION '1404 postcheck: merchant_withdraw_penalty_appeal does not write the withdrawn state';
  END IF;

  -- Settle refuses over an open appeal, and the refusal sits before the
  -- debit it protects.
  v_def := pg_get_functiondef('public.admin_settle_merchant_penalty(uuid, text)'::regprocedure);
  IF position('APPEAL_OPEN' IN v_def) = 0 THEN
    RAISE EXCEPTION '1404 postcheck: admin_settle_merchant_penalty does not refuse over an open appeal';
  END IF;
  IF position('APPEAL_OPEN' IN v_def) > position('_merchant_penalty_debit' IN v_def) THEN
    RAISE EXCEPTION '1404 postcheck: the APPEAL_OPEN refusal sits after the debit, so it decides nothing';
  END IF;
  IF position('NOT_OUTSTANDING' IN v_def) = 0 OR position('PARTY_FORBIDDEN' IN v_def) = 0 THEN
    RAISE EXCEPTION '1404 postcheck: the settle splice dropped a pre-existing guard';
  END IF;

  -- The merchant reads his appeal state, keeps every 1384 column, and
  -- still never sees the split. The body check matters: 1384's body does
  -- not mention appeals, so this only passes if this file replaced it.
  v_def := pg_get_functiondef('public.merchant_my_penalties(integer)'::regprocedure);
  IF position('merchant_penalty_appeals' IN v_def) = 0 THEN
    RAISE EXCEPTION '1404 postcheck: merchant_my_penalties does not read the appeals table';
  END IF;
  v_result := pg_get_function_result('public.merchant_my_penalties(integer)'::regprocedure);
  IF position('appeal_state' IN v_result) = 0 OR position('objected_at' IN v_result) = 0
     OR position('ack_deadline_at' IN v_result) = 0 OR position('escalated_at' IN v_result) = 0 THEN
    RAISE EXCEPTION '1404 postcheck: merchant_my_penalties lost a 1384 column or never gained appeal_state: %', v_result;
  END IF;
  IF position('captain_share' IN v_result) > 0 OR position('platform_share' IN v_result) > 0 THEN
    RAISE EXCEPTION '1404 postcheck: merchant_my_penalties returns the captain/platform split, which the merchant may not read';
  END IF;

  -- The admin list kept its queue shape and gained the appeal columns.
  v_result := pg_get_function_result('public.admin_list_merchant_penalties(text, integer)'::regprocedure);
  IF position('appeal_state' IN v_result) = 0 OR position('owner_user_id' IN v_result) = 0
     OR position('captain_share' IN v_result) = 0 OR position('waived_at' IN v_result) = 0 THEN
    RAISE EXCEPTION '1404 postcheck: admin_list_merchant_penalties lost a queue column or never gained the appeal columns: %', v_result;
  END IF;
  v_def := pg_get_functiondef('public.admin_list_merchant_penalties(text, integer)'::regprocedure);
  IF position('_region_in_scope' IN v_def) = 0 OR position('''review''' IN v_def) = 0 THEN
    RAISE EXCEPTION '1404 postcheck: admin_list_merchant_penalties lost its region scope or its review pseudo-state';
  END IF;

  -- No client can read the appeals table directly, and the new doors are
  -- authenticated-only.
  IF has_table_privilege('authenticated', 'public.merchant_penalty_appeals', 'SELECT')
     OR has_table_privilege('anon', 'public.merchant_penalty_appeals', 'SELECT') THEN
    RAISE EXCEPTION '1404 postcheck: merchant_penalty_appeals is readable by a client role';
  END IF;
  IF has_function_privilege('anon', 'public.merchant_appeal_penalty(uuid, text, text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.admin_waive_merchant_penalty(uuid, text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.admin_uphold_merchant_penalty_appeal(uuid, text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.merchant_withdraw_penalty_appeal(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '1404 postcheck: a 1404 door is executable by anon';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.merchant_appeal_penalty(uuid, text, text)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.admin_waive_merchant_penalty(uuid, text)', 'EXECUTE') THEN
    RAISE EXCEPTION '1404 postcheck: a 1404 door is not executable by authenticated, so the surface it builds is unreachable';
  END IF;

  -- The appeals ordering key is the monotonic seq, not created_at: rows
  -- written in one transaction share a now(), so a created_at ordering
  -- can report a stale appeal state (security HOLD B1 on #1957).
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'merchant_penalty_appeals'
                    AND column_name = 'seq' AND is_identity = 'YES') THEN
    RAISE EXCEPTION '1404 postcheck: merchant_penalty_appeals has no identity seq ordering key';
  END IF;
  v_def := pg_get_functiondef('public.merchant_my_penalties(integer)'::regprocedure);
  IF position('x.seq DESC' IN v_def) = 0 THEN
    RAISE EXCEPTION '1404 postcheck: merchant_my_penalties does not order appeals by seq';
  END IF;
  v_def := pg_get_functiondef('public.admin_list_merchant_penalties(text, integer)'::regprocedure);
  IF position('x.seq DESC' IN v_def) = 0 THEN
    RAISE EXCEPTION '1404 postcheck: admin_list_merchant_penalties does not order appeals by seq';
  END IF;

  -- The attribution constraint stands.
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.merchant_penalties'::regclass
                    AND conname = 'merchant_penalties_waiver_is_attributed') THEN
    RAISE EXCEPTION '1404 postcheck: the waiver attribution constraint is missing';
  END IF;
END
$c1404_post$;
