-- 911: a top-up request is not a wallet credit until money arrived.
--
-- Three holes, all reachable in build 26 and none of them in the client alone:
--
--   1. create_topup_request accepts 'cash' and 'other' (000_baseline.sql:7274).
--      The customer top-up screen offers الدفع عند الاستلام as a payment method
--      (lib/features/customer/wallet/presentation/pages/wallet_topup_page.dart:235-240).
--      Selecting it hides the receiving account, the transfer reference and the
--      proof uploader, and still posts the request. Nothing is collected at
--      delivery for a wallet top-up: there is no money in that flow at all.
--   2. approve_topup_request (410_wallet_balance_ledger_guard.sql:146) credits
--      r.amount without ever reading r.payment_method or r.proof_path. The
--      admin card for these requests shows neither the method nor the proof
--      (lib/features/admin/financial/presentation/pages/admin_topup_requests_page.dart),
--      so an owner approving one is doing it by hand without knowing.
--   3. topup_requests is directly writable by clients: GRANT INSERT to
--      authenticated and anon (000_baseline.sql:23234-23235), with policy
--      topup_owner_insert (000_baseline.sql:19975, tightened by 798:77-89).
--      A signed-in customer can insert a pending row with any amount and any
--      method and skip the RPC entirely.
--
-- TREE CHECK FOR THE GRANT REMOVAL (CONTRIBUTING.md:233). Nothing but
-- create_topup_request inserts into topup_requests. The only INSERT into that
-- table in the whole migration set is inside that function
-- (000_baseline.sql:7314); no client code inserts, it calls the RPCs
-- (lib/features/provider/financial/data/datasources/remote/supabase_financial_data_source.dart:54
-- and the admin financial data source). create_topup_request is SECURITY
-- DEFINER, so it needs neither the policy nor the grant. The one place that
-- depended on the policy was 798's own regression test, which asserted that a
-- client could still file a plain pending request; that assertion is updated in
-- this commit to assert the opposite, which is the stronger claim.
--
-- PART 5, the same screen one level down. platform_receiving_accounts holds an
-- empty string in wallet_number on all three live rows. resolve_topup_receivers
-- masks with '****' || right(x,4), so an empty string masks to a bare '****'
-- and the owner sees '****' where the number should be, while a customer (who
-- gets the unmasked branch) sees the empty string, falls through to
-- account_number and is fine. The fix is the data and the writers: a blank
-- number is NULL, and the two owner RPCs stop storing blanks. No masking rule
-- changes, and no client change is needed for this half.
--
-- WHAT THIS DOES NOT DO. It does not touch topup_requests rows. If pending cash
-- or 'other' requests exist they stay visible, the owner can still reject them,
-- and approve_topup_request now refuses them. Clearing them, and settling the
-- two wallet balances with no trail behind them, is the follow-up that waits on
-- the DB keeper's trace.
--
-- Rollback: supabase/rollback/911_topup_method_and_proof_guard_rollback.sql
-- No top-level BEGIN/COMMIT: the applier owns the transaction.

-- ───────────────────────── A0: anchors, before the first write ─────────────
DO $a0$
DECLARE
  v_ctr text;
  v_app text;
  v_ctr_anchor text := $a$  IF p_payment_method NOT IN ('instapay','vodafone_cash','bank_transfer','cash','other') THEN$a$;
  v_app_anchor text := $a$  -- Atomic credit: lock the wallet row, compute, write, ledger.$a$;
BEGIN
  IF to_regprocedure('public.create_topup_request(numeric,text,text,text,text,text)') IS NULL THEN
    RAISE EXCEPTION '911 A0: create_topup_request is missing';
  END IF;
  IF to_regprocedure('public.approve_topup_request(uuid)') IS NULL THEN
    RAISE EXCEPTION '911 A0: approve_topup_request is missing';
  END IF;

  v_ctr := pg_get_functiondef('public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure);
  v_app := pg_get_functiondef('public.approve_topup_request(uuid)'::regprocedure);

  -- Already applied: both markers are in place and both anchors are consumed,
  -- so the checks below would report the patches as drift. Nothing to verify.
  IF position('911: cash and other are not top-up methods' in v_ctr) > 0
     AND position('911: a top-up request is evidence of money' in v_app) > 0 THEN
    RETURN;
  END IF;

  IF (length(v_ctr) - length(replace(v_ctr, v_ctr_anchor, ''))) / length(v_ctr_anchor) <> 1 THEN
    RAISE EXCEPTION '911 A0: create_topup_request method list is not the one this file was written against; review by hand';
  END IF;
  IF (length(v_app) - length(replace(v_app, v_app_anchor, ''))) / length(v_app_anchor) <> 1 THEN
    RAISE EXCEPTION '911 A0: approve_topup_request credit-block anchor does not occur exactly once; review by hand';
  END IF;
END
$a0$;

-- ─────────────── 1. create_topup_request: cash and other are refused ───────
DO $p1$
DECLARE
  v_oid oid := 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;
  v_def text := pg_get_functiondef(v_oid);
  v_new text;
  v_anchor text := $a$  IF p_payment_method NOT IN ('instapay','vodafone_cash','bank_transfer','cash','other') THEN$a$;
  v_narrowed text := $n$  IF p_payment_method NOT IN ('instapay','vodafone_cash','bank_transfer') THEN$n$;
  v_ins text := $i$
  -- 911: cash and other are not top-up methods. Neither can produce a transfer
  -- reference or a proof, and approve_topup_request credits a request that has
  -- neither, so a request filed in either method is a wallet credit for money
  -- nobody sent. Refused here, refused again at approval, and the pending-row
  -- CHECK below stops every other writer from filing one.
  IF p_payment_method IN ('cash','other') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'METHOD_NOT_A_TOPUP');
  END IF;
$i$;
BEGIN
  IF position('911: cash and other are not top-up methods' in v_def) > 0 THEN
    RETURN;
  END IF;

  v_new := replace(v_def, v_anchor, v_ins || v_narrowed);
  IF v_new = v_def THEN
    RAISE EXCEPTION '911: create_topup_request method list did not match; review by hand';
  END IF;

  EXECUTE v_new;

  v_def := pg_get_functiondef(v_oid);
  IF position('911: cash and other are not top-up methods' in v_def) = 0
     OR position('METHOD_NOT_A_TOPUP' in v_def) = 0 THEN
    RAISE EXCEPTION '911 postcheck: create_topup_request does not carry the method refusal';
  END IF;
  IF position(v_narrowed in v_def) = 0
     OR position(v_anchor in v_def) > 0 THEN
    RAISE EXCEPTION '911 postcheck: create_topup_request still lists cash/other as methods';
  END IF;
END
$p1$;

-- ───────── 2. approve_topup_request: no method, no money without evidence ──
DO $p2$
DECLARE
  v_oid oid := 'public.approve_topup_request(uuid)'::regprocedure;
  v_def text := pg_get_functiondef(v_oid);
  v_new text;
  v_anchor text := $a$  -- Atomic credit: lock the wallet row, compute, write, ledger.$a$;
  v_guard text := $g$  -- 911: a top-up request is evidence of money only if it carries a proof
  -- object or a transfer reference, and cash/other are not top-up methods.
  -- Refuse before the balance is touched and leave status untouched: a refusal
  -- is not a rejection. The owner's deliberate credit paths are
  -- admin_direct_topup and wallet_adjust, which are explicit and audited.
  IF r.payment_method IN ('cash','other') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'METHOD_NOT_A_TOPUP');
  END IF;
  IF coalesce(btrim(r.proof_path), '') = ''
     AND coalesce(btrim(r.transfer_reference), '') = '' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_PROOF_NO_REFERENCE');
  END IF;

$g$;
BEGIN
  IF position('911: a top-up request is evidence of money' in v_def) > 0 THEN
    RETURN;
  END IF;

  v_new := replace(v_def, v_anchor, v_guard || v_anchor);
  IF v_new = v_def THEN
    RAISE EXCEPTION '911: approve_topup_request credit block did not match; review by hand';
  END IF;

  EXECUTE v_new;

  v_def := pg_get_functiondef(v_oid);
  IF position('911: a top-up request is evidence of money' in v_def) = 0
     OR position('NO_PROOF_NO_REFERENCE' in v_def) = 0
     OR position('METHOD_NOT_A_TOPUP' in v_def) = 0 THEN
    RAISE EXCEPTION '911 postcheck: approve_topup_request does not carry the refusal';
  END IF;
  -- The guard must sit before the credit, not after it.
  IF position('NO_PROOF_NO_REFERENCE' in v_def) > position(v_anchor in v_def) THEN
    RAISE EXCEPTION '911 postcheck: approve_topup_request guard landed after the credit block';
  END IF;
END
$p2$;

-- ────────── 3. No pending row may carry cash or other, from any writer ─────
-- NOT VALID on purpose: existing pending cash/other rows must still be
-- rejectable, and rejecting one moves status off 'pending', which satisfies the
-- check. New rows are checked from the moment this constraint exists, whoever
-- writes them. A follow-up validates it once the live rows are cleared.
ALTER TABLE public.topup_requests
  DROP CONSTRAINT IF EXISTS topup_requests_pending_method_check;
ALTER TABLE public.topup_requests
  ADD CONSTRAINT topup_requests_pending_method_check
  CHECK (status IS DISTINCT FROM 'pending'
         OR payment_method IS NULL
         OR payment_method NOT IN ('cash','other'))
  NOT VALID;

-- ───────────────── 4. Close the direct-insert door for clients ─────────────
DROP POLICY IF EXISTS topup_owner_insert ON public.topup_requests;
REVOKE INSERT ON TABLE public.topup_requests FROM authenticated, anon;

-- ─────── 5. A receiving-account number is a real number, or NULL ──────────
-- Data first, then the writers, then the constraint. Nothing here changes what
-- resolve_topup_receivers returns for a real number.
UPDATE public.platform_receiving_accounts
   SET wallet_number = NULLIF(btrim(wallet_number), ''),
       account_number = NULLIF(btrim(account_number), ''),
       updated_at = now()
 WHERE (wallet_number IS NOT NULL AND btrim(wallet_number) = '')
    OR (account_number IS NOT NULL AND btrim(account_number) = '');

-- Both RPCs are created by 000_baseline.sql and redefined by nothing since, so
-- replacing the whole body cannot drop another migration's patch. A blank is
-- stored as NULL; on update a blank is "no change", which is what a NULL
-- already meant, and the old '' path that silently cleared a number is gone.
CREATE OR REPLACE FUNCTION public.owner_create_receiving_account(p_method_type text, p_display_name text, p_account_name text DEFAULT NULL::text, p_account_number text DEFAULT NULL::text, p_wallet_number text DEFAULT NULL::text, p_instructions text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_id uuid;
BEGIN
  IF NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'Forbidden';
  END IF;
  -- 911: a blank number is NULL, never an empty string. The masking branch in
  -- resolve_topup_receivers turns '' into a bare '****'.
  INSERT INTO public.platform_receiving_accounts
    (method_type, display_name, account_name, account_number, wallet_number, instructions)
  VALUES
    (p_method_type, p_display_name, p_account_name,
     NULLIF(btrim(p_account_number), ''), NULLIF(btrim(p_wallet_number), ''),
     p_instructions)
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.owner_update_receiving_account(p_id uuid, p_is_active boolean DEFAULT NULL::boolean, p_display_name text DEFAULT NULL::text, p_account_name text DEFAULT NULL::text, p_account_number text DEFAULT NULL::text, p_wallet_number text DEFAULT NULL::text, p_instructions text DEFAULT NULL::text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'Forbidden';
  END IF;
  -- 911: blank means no change, for the number columns only. Storing '' here is
  -- how the empty wallet_number got there, and '' also used to clear a number by
  -- accident when an edit form submitted an untouched field.
  UPDATE public.platform_receiving_accounts
     SET is_active = COALESCE(p_is_active, is_active),
         display_name = COALESCE(p_display_name, display_name),
         account_name = COALESCE(p_account_name, account_name),
         account_number = COALESCE(NULLIF(btrim(p_account_number), ''), account_number),
         wallet_number = COALESCE(NULLIF(btrim(p_wallet_number), ''), wallet_number),
         instructions = COALESCE(p_instructions, instructions),
         updated_at = now()
   WHERE id = p_id;
  RETURN found;
END;
$function$;

ALTER TABLE public.platform_receiving_accounts
  DROP CONSTRAINT IF EXISTS platform_receiving_accounts_number_not_blank_check;
ALTER TABLE public.platform_receiving_accounts
  ADD CONSTRAINT platform_receiving_accounts_number_not_blank_check
  CHECK ((wallet_number IS NULL OR btrim(wallet_number) <> '')
         AND (account_number IS NULL OR btrim(account_number) <> ''))
  NOT VALID;
ALTER TABLE public.platform_receiving_accounts
  VALIDATE CONSTRAINT platform_receiving_accounts_number_not_blank_check;

-- ───────────────────────────── postchecks ─────────────────────────────────
DO $pc$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_policies
              WHERE schemaname = 'public' AND tablename = 'topup_requests'
                AND policyname = 'topup_owner_insert') THEN
    RAISE EXCEPTION '911 postcheck: topup_owner_insert survived';
  END IF;
  IF has_table_privilege('authenticated', 'public.topup_requests', 'INSERT') THEN
    RAISE EXCEPTION '911 postcheck: authenticated still holds INSERT on topup_requests';
  END IF;
  IF has_table_privilege('anon', 'public.topup_requests', 'INSERT') THEN
    RAISE EXCEPTION '911 postcheck: anon still holds INSERT on topup_requests';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.topup_requests'::regclass
                    AND conname = 'topup_requests_pending_method_check'
                    AND contype = 'c') THEN
    RAISE EXCEPTION '911 postcheck: pending-method CHECK is missing';
  END IF;
  IF EXISTS (SELECT 1 FROM public.platform_receiving_accounts
              WHERE (wallet_number IS NOT NULL AND btrim(wallet_number) = '')
                 OR (account_number IS NOT NULL AND btrim(account_number) = '')) THEN
    RAISE EXCEPTION '911 postcheck: a receiving account still holds a blank number';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_constraint
              WHERE conrelid = 'public.platform_receiving_accounts'::regclass
                AND conname = 'platform_receiving_accounts_number_not_blank_check'
                AND convalidated) IS NOT TRUE THEN
    RAISE EXCEPTION '911 postcheck: the receiving-account number CHECK is missing or unvalidated';
  END IF;
  IF position('911: a blank number is NULL' in pg_get_functiondef('public.owner_create_receiving_account(text,text,text,text,text,text)'::regprocedure)) = 0
     OR position('911: blank means no change' in pg_get_functiondef('public.owner_update_receiving_account(uuid,boolean,text,text,text,text,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '911 postcheck: a receiving-account RPC still stores a blank number';
  END IF;
END
$pc$;

-- ───── 6. both ends of the top-up flow read the customer wallet switch ─────
-- Money must never enter a wallet that cannot spend it, and that has to hold at
-- both ends of the flow, in either order of events.
--
-- The switch is platform_settings.feature_flags -> 'customer_wallet_payments',
-- read through feature_enabled() (442), which treats an absent key as off. It is
-- the switch that governs the customer wallet's spend path: 911 removed the
-- customer /wallet routes and the checkout wallet tile is cash-only, so with the
-- key absent or false a customer's wallet balance cannot be spent. The key is
-- new here on purpose - there was no server-side switch before this, the spend
-- path was off only because the client no longer offered it, and a client fact
-- cannot guard a server write. Provider top-ups are not gated: the provider
-- wallet has its own spend path and 911 left it alone.
--
-- Refusing only at creation would leave every request already sitting in the
-- owner's queue able to credit a wallet nobody can spend from, which is the case
-- where the money has already moved and the owner is holding the proof. So both
-- writers read it.
DO $p6$
DECLARE
  v_ctr_oid oid := 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;
  v_app_oid oid := 'public.approve_topup_request(uuid)'::regprocedure;
  v_def text;
  v_new text;
  v_ctr_anchor text := $a$  -- 911: cash and other are not top-up methods.$a$;
  v_app_anchor text := $a$  -- 911: a top-up request is evidence of money only if it carries a proof$a$;
  v_ctr_guard text := $c$
  -- 911 (part 6): no money into a wallet that cannot spend it. The customer
  -- wallet has no spend path while 'customer_wallet_payments' is off, so a
  -- customer's top-up request is refused at the door. Absent means off
  -- (feature_enabled coalesces to false), which is the state this ships in.
  IF NOT public.feature_enabled('customer_wallet_payments')
     AND EXISTS (SELECT 1 FROM public.users u WHERE u.id = v_uid AND u.role = 'customer') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'WALLET_SPEND_DISABLED');
  END IF;
$c$;
  v_app_guard text := $c$
  -- 911 (part 6): the same switch, at the other end. A request filed before the
  -- switch went off must not land after it: the money has already moved and the
  -- owner is the one holding the proof. Refused before the balance is touched,
  -- and the status is left alone - a refusal is not a rejection.
  IF NOT public.feature_enabled('customer_wallet_payments')
     AND EXISTS (SELECT 1 FROM public.users u WHERE u.id = r.account_id AND u.role = 'customer') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'WALLET_SPEND_DISABLED');
  END IF;
$c$;
BEGIN
  v_def := pg_get_functiondef(v_ctr_oid);
  IF position('WALLET_SPEND_DISABLED' in v_def) > 0 THEN
    RETURN;
  END IF;

  IF (length(v_def) - length(replace(v_def, v_ctr_anchor, ''))) / length(v_ctr_anchor) <> 1 THEN
    RAISE EXCEPTION '911 part 6: create_topup_request does not carry part 1''s method refusal; review by hand';
  END IF;
  v_new := replace(v_def, v_ctr_anchor, v_ctr_guard || v_ctr_anchor);
  EXECUTE v_new;

  v_def := pg_get_functiondef(v_app_oid);
  IF position('WALLET_SPEND_DISABLED' in v_def) > 0 THEN
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_app_anchor, ''))) / length(v_app_anchor) <> 1 THEN
    RAISE EXCEPTION '911 part 6: approve_topup_request does not carry part 2''s evidence guard; review by hand';
  END IF;
  v_new := replace(v_def, v_app_anchor, v_app_guard || v_app_anchor);
  EXECUTE v_new;

  v_def := pg_get_functiondef(v_ctr_oid);
  IF position('WALLET_SPEND_DISABLED' in v_def) = 0
     OR position('customer_wallet_payments' in v_def) = 0 THEN
    RAISE EXCEPTION '911 postcheck: create_topup_request does not read the customer wallet switch';
  END IF;
  v_def := pg_get_functiondef(v_app_oid);
  IF position('WALLET_SPEND_DISABLED' in v_def) = 0
     OR position('customer_wallet_payments' in v_def) = 0 THEN
    RAISE EXCEPTION '911 postcheck: approve_topup_request does not read the customer wallet switch';
  END IF;
END
$p6$;
