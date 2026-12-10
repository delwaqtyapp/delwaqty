-- 1350_merchant_penalty_appeal_and_waiver.sql
--
-- WHY. 1338 records a merchant-fault refusal against the merchant and 1339 gives
-- that debt one door to be collected through. Neither builds the other half of
-- the rule the owner accepted on 6 Dec 07:26: "recorded against the merchant with
-- reason and order, merchant can appeal, admin can cancel it, and it does not
-- count toward the 12 h wallet lock". The wallet-lock clause is already true by
-- construction - merchant_penalties is its own table and nothing writes it into
-- the commission wallet that merchant_wallet_limits locks - so what is missing is
-- the appeal and the cancel.
--
-- WHAT THIS ADDS, AND WHAT IT DELIBERATELY DOES NOT.
--   * merchant_penalty_appeals: the merchant's written dispute, one open per
--     penalty, with an optional photo path where the rule requires one. It does
--     not clear the penalty; it puts the row in front of an admin.
--   * merchant_appeal_penalty(): the merchant's door onto that table.
--   * admin_waive_merchant_penalty(): the admin's cancel, which sets waived and
--     requires a reason of its own, because a waiver nobody signed is not
--     attributable.
--   * merchant_my_penalties() gains whether an appeal is open, so a merchant is
--     not looking at a penalty with no sign that anyone is reading it.
--   * No second collection path. collected stays 1339's business, through
--     admin_settle_merchant_penalty and the debit that refuses with
--     INSURANCE_NOT_LIVE until there is a balance. waive and collect are two
--     different outcomes and this file keeps them apart: a collected row cannot
--     be waived and a waived row cannot be collected.
--
-- NOT IN SCOPE: the penalty rule, the amount, or the lock length. This file does
-- not decide who owes what; it builds the two surfaces the rule assumes.
--
-- DEPENDENCIES: 1339 (merchant_penalties, admin_settle_merchant_penalty and the
-- outstanding view), which itself requires 1338. Declared in DEPENDENCIES.txt.
--
-- Rollback: supabase/rollback/1350_merchant_penalty_appeal_and_waiver_rollback.sql


-- ─────────────────── A. refuse to run against a database that lacks 1339 ──────
DO $c1350_dep$
BEGIN
  IF to_regclass('public.merchant_penalties') IS NULL THEN
    RAISE EXCEPTION '1350 requires 1339: public.merchant_penalties does not exist, so this file is being applied before the table it disputes';
  END IF;
  IF to_regprocedure('public.admin_settle_merchant_penalty(uuid, text)') IS NULL THEN
    RAISE EXCEPTION '1350 requires 1339: public.admin_settle_merchant_penalty(uuid, text) does not exist, so the collected half of this rule is not installed';
  END IF;
  -- 1338 defines the merchant's reader with eight OUT columns. If a later file
  -- has widened it, this file's replace would silently drop that change, so check
  -- the names rather than the rendered types: a name that is already there means
  -- someone got here first.
  IF position('appeal_state' IN pg_get_function_result('public.merchant_my_penalties(integer)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1350 aborted: merchant_my_penalties already returns appeal_state, so this file has already been applied or another file widened it first';
  END IF;
  IF pg_get_function_result('public.merchant_my_penalties(integer)'::regprocedure) NOT LIKE '%order_id%'
     OR pg_get_function_result('public.merchant_my_penalties(integer)'::regprocedure) NOT LIKE '%created_at%' THEN
    RAISE EXCEPTION '1350 aborted: merchant_my_penalties does not look like the reader 1338 installs: %',
      pg_get_function_result('public.merchant_my_penalties(integer)'::regprocedure);
  END IF;
END
$c1350_dep$;

-- ─────────────── B. the waiver is attributed, so the columns exist for it ────
ALTER TABLE public.merchant_penalties
  ADD COLUMN IF NOT EXISTS waived_at timestamptz,
  ADD COLUMN IF NOT EXISTS waived_by uuid,
  ADD COLUMN IF NOT EXISTS waive_note text;

DO $c1350_waive_cols$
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
$c1350_waive_cols$;

-- ──────────────────────── C. the appeal, as its own record ───────────────────
-- Append-only by state, not by deletion: an appeal is a thing the merchant said,
-- so it is never rewritten. decided_* is the admin's answer, and an appeal is
-- either open, withdrawn by the merchant, cancelled by the waiver that made it
-- moot, or upheld (the penalty stands, which is what a refusal to waive means).
CREATE TABLE IF NOT EXISTS public.merchant_penalty_appeals (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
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

-- One open appeal per penalty. A second one is the same complaint filed twice,
-- and the admin queue would show it twice.
CREATE UNIQUE INDEX IF NOT EXISTS merchant_penalty_appeals_one_open_uidx
  ON public.merchant_penalty_appeals (penalty_id) WHERE state = 'open';
CREATE INDEX IF NOT EXISTS merchant_penalty_appeals_penalty_idx
  ON public.merchant_penalty_appeals (penalty_id, created_at DESC);
CREATE INDEX IF NOT EXISTS merchant_penalty_appeals_open_idx
  ON public.merchant_penalty_appeals (created_at) WHERE state = 'open';

-- No client grants at all, same reason as the table it hangs off: the appeal
-- carries the merchant's own words and the admin's, and neither party reads it
-- through a policy. Merchants read their own through merchant_my_penalties(),
-- admins read every one through admin_list_merchant_penalties().
ALTER TABLE public.merchant_penalty_appeals ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.merchant_penalty_appeals FROM PUBLIC, anon, authenticated;

-- ─────────────────── D. the merchant's door: say what is wrong ───────────────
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
  v_merchant uuid;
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

  SELECT m.id INTO v_merchant FROM public.merchants m WHERE m.owner_user_id = v_uid LIMIT 1;
  IF v_merchant IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_MERCHANT');
  END IF;

  SELECT * INTO v_row FROM public.merchant_penalties WHERE id = p_penalty_id FOR UPDATE;
  IF NOT FOUND OR v_row.merchant_id <> v_merchant THEN
    -- One answer for "not yours" and "does not exist": a merchant enumerating ids
    -- learns nothing about other shops' penalties.
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND', 'penalty_id', p_penalty_id);
  END IF;
  IF v_row.state <> 'outstanding' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_OUTSTANDING',
                              'penalty_id', v_row.id, 'state', v_row.state);
  END IF;
  IF EXISTS (SELECT 1 FROM public.merchant_penalty_appeals a
              WHERE a.penalty_id = v_row.id AND a.state = 'open') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'APPEAL_ALREADY_OPEN', 'penalty_id', v_row.id);
  END IF;

  INSERT INTO public.merchant_penalty_appeals (penalty_id, merchant_id, order_id, reason, photo_path)
  VALUES (v_row.id, v_row.merchant_id, v_row.order_id, v_reason, nullif(btrim(coalesce(p_photo_path, '')), ''))
  RETURNING id INTO v_appeal_id;

  RETURN jsonb_build_object(
    'ok', true,
    'code', 'APPEAL_OPENED',
    'appeal_id', v_appeal_id,
    'penalty_id', v_row.id,
    'state', 'open');
END;
$function$;

COMMENT ON FUNCTION public.merchant_appeal_penalty(uuid, text, text) IS
  '1350: the merchant disputes one outstanding penalty in his own words. It does not clear the penalty - the row stays outstanding and goes in front of an admin.';

REVOKE ALL ON FUNCTION public.merchant_appeal_penalty(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_appeal_penalty(uuid, text, text) TO authenticated, postgres, service_role;

-- ────────────── E. the admin's door: cancel it, with a reason of his own ─────
-- Distinct from admin_settle_merchant_penalty on purpose. Settle means the money
-- was collected; waive means it never will be. One function that did both would
-- let a waiver mark a row collected, which is the failure 1339's postcheck exists
-- to prevent.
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
  v_appeal_id uuid;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF NOT public.is_admin() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF length(v_reason) = 0 THEN
    -- Cancelling a debt with no reason is the thing that makes the record useless
    -- later, when someone asks why this merchant was let off.
    RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED');
  END IF;

  SELECT * INTO v_row FROM public.merchant_penalties WHERE id = p_penalty_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND', 'penalty_id', p_penalty_id);
  END IF;
  -- 361's region scope on the row itself, the same test 1339's settle door and 1344's
  -- five admin functions apply. is_admin() says he may waive a penalty; the region says
  -- whose. Without it a scoped admin cancels another region's debt.
  IF NOT public._admin_scope_allows(public._merchant_region(v_row.merchant_id)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN', 'penalty_id', p_penalty_id);
  END IF;
  IF v_row.state = 'collected' THEN
    -- Money already moved. A waiver here would say a collected debt was never
    -- owed, and the collection would have no record left behind it.
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_COLLECTED',
                              'penalty_id', v_row.id, 'collected_at', v_row.collected_at);
  END IF;
  IF v_row.state = 'waived' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_WAIVED',
                              'penalty_id', v_row.id, 'waived_at', v_row.waived_at);
  END IF;

  UPDATE public.merchant_penalties
     SET state = 'waived',
         waived_at = now(),
         waived_by = v_uid,
         waive_note = v_reason
   WHERE id = v_row.id;

  -- The appeal that prompted this is answered by the waiver itself, so it is
  -- closed rather than left open in a queue for a penalty that no longer exists.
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
  '1350: the admin cancels one outstanding merchant penalty with a reason of their own, and closes the appeal that prompted it. waive is not settle: nothing is collected and no balance moves.';

REVOKE ALL ON FUNCTION public.admin_waive_merchant_penalty(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_waive_merchant_penalty(uuid, text) TO authenticated, postgres, service_role;

-- ───────── F. the admin's list: the penalty, its order, its appeal ───────────
-- A function rather than a view because the split columns (captain_share,
-- platform_share) must not be readable by a merchant, and a view with
-- security_invoker would hand them to anyone the table grants reach. The guard is
-- is_admin(), 361's region scope on each row, and the grants are the door: a scoped admin
-- reads the penalties of the regions he covers and no others.
CREATE OR REPLACE FUNCTION public.admin_list_merchant_penalties(
  p_state text DEFAULT NULL::text,
  p_limit integer DEFAULT 100
)
 RETURNS TABLE (
   penalty_id uuid,
   merchant_id uuid,
   merchant_name text,
   order_id uuid,
   kind text,
   amount numeric,
   currency text,
   state text,
   reason text,
   created_at timestamptz,
   collected_at timestamptz,
   collected_from text,
   waived_at timestamptz,
   waive_note text,
   appeal_id uuid,
   appeal_state text,
   appeal_reason text,
   appeal_photo_path text,
   appeal_created_at timestamptz,
   appeal_decided_at timestamptz,
   appeal_decision_note text
 )
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_state text := nullif(btrim(coalesce(p_state, '')), '');
BEGIN
  IF v_uid IS NULL OR NOT public.is_admin() THEN
    RETURN;
  END IF;
  IF v_state IS NOT NULL AND v_state NOT IN ('outstanding', 'collected', 'waived') THEN
    RETURN;
  END IF;

  RETURN QUERY
    SELECT p.id,
           p.merchant_id,
           m.name,
           p.order_id,
           p.kind,
           p.amount,
           p.currency,
           p.state,
           p.reason,
           p.created_at,
           p.collected_at,
           p.collected_from,
           p.waived_at,
           p.waive_note,
           a.id,
           a.state,
           a.reason,
           a.photo_path,
           a.created_at,
           a.decided_at,
           a.decision_note
      FROM public.merchant_penalties p
      LEFT JOIN public.merchants m ON m.id = p.merchant_id
      LEFT JOIN LATERAL (
        SELECT x.* FROM public.merchant_penalty_appeals x
         WHERE x.penalty_id = p.id
         ORDER BY (x.state = 'open') DESC, x.created_at DESC
         LIMIT 1
      ) a ON true
     WHERE (v_state IS NULL OR p.state = v_state)
       AND public._admin_scope_allows(public._merchant_region(p.merchant_id))
     ORDER BY p.created_at ASC
     LIMIT greatest(least(coalesce(p_limit, 100), 500), 1);
END;
$function$;

COMMENT ON FUNCTION public.admin_list_merchant_penalties(text, integer) IS
  '1350: the admin queue of merchant penalties with the merchant, the order, the reason and the newest appeal against it. Oldest first. Empty for a caller who is not an admin.';

REVOKE ALL ON FUNCTION public.admin_list_merchant_penalties(text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_merchant_penalties(text, integer) TO authenticated, postgres, service_role;

-- ──────────── G. the merchant's reader learns whether anyone is looking ──────
-- Same eight columns 1338 returns, plus the appeal state, so the merchant's list
-- can show "under review" instead of a bare outstanding row. Dropped and recreated
-- because a RETURNS TABLE signature cannot be widened in place; the grants are
-- re-issued below and the precheck at the top refuses to replace a body this file
-- has not read.
DROP FUNCTION IF EXISTS public.merchant_my_penalties(integer);

CREATE FUNCTION public.merchant_my_penalties(p_limit integer DEFAULT 50)
 RETURNS TABLE (id uuid, order_id uuid, kind text, amount numeric, currency text,
                state text, reason text, created_at timestamptz,
                appeal_state text, appeal_created_at timestamptz)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_merchant uuid;
BEGIN
  IF v_uid IS NULL THEN
    RETURN;
  END IF;
  SELECT m.id INTO v_merchant FROM public.merchants m WHERE m.owner_user_id = v_uid LIMIT 1;
  IF v_merchant IS NULL THEN
    RETURN;
  END IF;
  RETURN QUERY
    SELECT p.id, p.order_id, p.kind, p.amount, p.currency, p.state, p.reason, p.created_at,
           a.state, a.created_at
      FROM public.merchant_penalties p
      LEFT JOIN LATERAL (
        SELECT x.state, x.created_at FROM public.merchant_penalty_appeals x
         WHERE x.penalty_id = p.id
         ORDER BY (x.state = 'open') DESC, x.created_at DESC
         LIMIT 1
      ) a ON true
     WHERE p.merchant_id = v_merchant
     ORDER BY p.created_at DESC
     LIMIT greatest(least(coalesce(p_limit, 50), 200), 1);
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_my_penalties(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_my_penalties(integer) TO authenticated, postgres, service_role;

COMMENT ON FUNCTION public.merchant_my_penalties(integer) IS
  '1338, widened by 1350: the merchant reads his own penalties without the captain/platform split, now with the state of the newest appeal against each one.';

-- ───────────────────────────── H. postchecks ────────────────────────────────
DO $c1350_post$
DECLARE
  v_def text;
BEGIN
  -- The waiver door exists and actually sets waived.
  v_def := pg_get_functiondef('public.admin_waive_merchant_penalty(uuid, text)'::regprocedure);
  IF position('''waived''' IN v_def) = 0 OR position('waived_at' IN v_def) = 0 THEN
    RAISE EXCEPTION '1350 postcheck: admin_waive_merchant_penalty no longer sets the waived state, so a cancel would do nothing';
  END IF;

  -- And it is not a second collection path.
  --
  -- This tests the write, not the word. The function has to *read* 'collected'
  -- to refuse waiving a penalty that was already collected, so banning the
  -- literal would ban the refusal this file exists to keep. What it may not do
  -- is write that state or stamp collected_at, and a mutation that adds either
  -- is rejected here.
  IF v_def ~* 'set[^;]*state[[:space:]]*=[[:space:]]*''collected'''
     OR v_def ~* 'set[^;]*collected_at[[:space:]]*=' THEN
    RAISE EXCEPTION '1350 postcheck: admin_waive_merchant_penalty writes the collected state, so waive and collect have been merged';
  END IF;

  -- Both admin doors apply the region scope, and the guard sits where it decides the
  -- write rather than somewhere later in the body. A presence check alone would pass a
  -- later migration that reinstated the unguarded shape beside it, so each of these
  -- asserts the unguarded path is *gone*: for the waiver, the scope test must appear
  -- before the collected check that precedes the UPDATE; for the list, the state filter
  -- must no longer stand alone, or the rows and the scope disagree.
  IF position('_admin_scope_allows' IN split_part(v_def, 'IF v_row.state = ''collected'' THEN', 1)) = 0 THEN
    RAISE EXCEPTION '1350 postcheck: admin_waive_merchant_penalty reaches the collected check without the admin region scope in front of it, so a scoped admin can waive another region''s penalty';
  END IF;
  -- And not a second call after it: a body that checks the scope in front and calls it
  -- again after the collected check would pass an adjacency test and still write.
  IF position('_admin_scope_allows' IN split_part(v_def, 'IF v_row.state = ''collected'' THEN', 2)) > 0 THEN
    RAISE EXCEPTION '1350 postcheck: admin_waive_merchant_penalty calls the admin region scope again after the collected check, so the guard no longer decides the write';
  END IF;
  v_def := pg_get_functiondef('public.admin_list_merchant_penalties(text, integer)'::regprocedure);
  IF position('WHERE v_state IS NULL OR p.state = v_state' IN v_def) > 0 THEN
    RAISE EXCEPTION '1350 postcheck: admin_list_merchant_penalties still selects on the state alone, so a scoped admin reads every region''s penalties';
  END IF;
  IF position('_admin_scope_allows' IN v_def) = 0 THEN
    RAISE EXCEPTION '1350 postcheck: admin_list_merchant_penalties does not apply the admin region scope at all';
  END IF;

  -- The merchant reads his appeal state. This one is read off the body rather
  -- than the result signature on purpose: 1338's reader does not contain the
  -- word, so this assertion can only pass if 1350 replaced that body. A check on
  -- the signature would pass against a body nobody touched.
  v_def := pg_get_functiondef('public.merchant_my_penalties(integer)'::regprocedure);
  IF position('appeal_state' IN v_def) = 0 THEN
    RAISE EXCEPTION '1350 postcheck: merchant_my_penalties does not carry appeal_state, so the merchant cannot see that his appeal is open';
  END IF;

  -- And not the split. This one is a signature check, because the split is a
  -- column that must not be returned: a body that never mentions it would pass a
  -- body check while the signature still handed it out.
  v_def := pg_get_function_result('public.merchant_my_penalties(integer)'::regprocedure);
  IF position('captain_share' IN v_def) > 0 OR position('platform_share' IN v_def) > 0 THEN
    RAISE EXCEPTION '1350 postcheck: merchant_my_penalties returns the captain/platform split, which the merchant may not read';
  END IF;

  -- No client can read the appeals table directly.
  IF has_table_privilege('authenticated', 'public.merchant_penalty_appeals', 'SELECT')
     OR has_table_privilege('anon', 'public.merchant_penalty_appeals', 'SELECT') THEN
    RAISE EXCEPTION '1350 postcheck: merchant_penalty_appeals is readable by a client role';
  END IF;

  -- Nothing here asserts that 1339's debit still refuses with INSURANCE_NOT_LIVE.
  -- This file does not touch that body, so the assertion would be true before the
  -- file ran and would prove nothing about it. 1339's own postcheck owns it,
  -- beside the code that could break it.
END
$c1350_post$;

