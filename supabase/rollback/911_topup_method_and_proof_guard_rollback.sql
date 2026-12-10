-- 911 rollback: put back the method list, the unguarded approval, the policy,
-- the grant, and the two receiving-account RPCs as 000_baseline.sql wrote them.
--
-- What comes back is the defect: a customer can file a cash or 'other' top-up,
-- a client can insert a pending row directly, and the owner can approve a
-- request with no proof and no reference, which credits a wallet with money
-- nobody sent. It is restored because that is the pre-911 state, and the
-- postchecks below prove that state CAME BACK, not that 911's is absent.
--
-- The policy body is 798's, not the baseline's: 798 tightened it to a pending,
-- unreviewed request with no forged receiver, and restoring the looser baseline
-- policy would silently undo 798 as well.
--
-- The data fix in part 5 is NOT reversed. Empty strings were replaced with NULL,
-- and putting them back would restore a defect with no information in it. A
-- rollback restores behaviour; it does not un-clean data.
--
-- No top-level BEGIN/COMMIT: the applier owns the transaction.

DO $g1$
DECLARE
  v_oid oid := 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;
  v_def text := pg_get_functiondef(v_oid);
  v_new text;
  v_narrowed text := $n$  IF p_payment_method NOT IN ('instapay','vodafone_cash','bank_transfer') THEN$n$;
  v_original text := $a$  IF p_payment_method NOT IN ('instapay','vodafone_cash','bank_transfer','cash','other') THEN$a$;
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
  IF position('911: cash and other are not top-up methods' in v_def) = 0 THEN
    RETURN;  -- nothing of 911 to undo here
  END IF;
  IF (length(v_def) - length(replace(v_def, v_ins, ''))) / length(v_ins) <> 1 THEN
    RAISE EXCEPTION '911 rollback: the inserted refusal block is not in the body exactly once; review by hand';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_narrowed, ''))) / length(v_narrowed) <> 1 THEN
    RAISE EXCEPTION '911 rollback: the narrowed method list is not in the body exactly once; review by hand';
  END IF;

  v_new := replace(replace(v_def, v_ins, ''), v_narrowed, v_original);
  EXECUTE v_new;

  v_def := pg_get_functiondef(v_oid);
  IF position('911:' in v_def) > 0 OR position('METHOD_NOT_A_TOPUP' in v_def) > 0 THEN
    RAISE EXCEPTION '911 rollback postcheck: create_topup_request still carries the 911 refusal';
  END IF;
  IF position(v_original in v_def) = 0 THEN
    RAISE EXCEPTION '911 rollback postcheck: the original method list did not come back';
  END IF;
END
$g1$;

DO $g2$
DECLARE
  v_oid oid := 'public.approve_topup_request(uuid)'::regprocedure;
  v_def text := pg_get_functiondef(v_oid);
  v_new text;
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
  IF position('911: a top-up request is evidence of money' in v_def) = 0 THEN
    RETURN;  -- nothing of 911 to undo here
  END IF;
  IF (length(v_def) - length(replace(v_def, v_guard, ''))) / length(v_guard) <> 1 THEN
    RAISE EXCEPTION '911 rollback: the inserted guard block is not in the body exactly once; review by hand';
  END IF;

  v_new := replace(v_def, v_guard, '');
  EXECUTE v_new;

  v_def := pg_get_functiondef(v_oid);
  IF position('NO_PROOF_NO_REFERENCE' in v_def) > 0 OR position('911:' in v_def) > 0 THEN
    RAISE EXCEPTION '911 rollback postcheck: approve_topup_request still carries the 911 guard';
  END IF;
END
$g2$;

ALTER TABLE public.topup_requests
  DROP CONSTRAINT IF EXISTS topup_requests_pending_method_check;

-- 798's policy, restored verbatim (798_audit_tail.sql:78-89).
DROP POLICY IF EXISTS topup_owner_insert ON public.topup_requests;
CREATE POLICY topup_owner_insert ON public.topup_requests
  FOR INSERT TO authenticated
  WITH CHECK (
    account_id = auth.uid()
    AND status = 'pending'
    AND reviewed_at IS NULL
    AND reviewed_by IS NULL
    AND receiver_admin_id IS NULL
    AND receiver_wallet_snapshot IS NULL
    AND rejection_reason IS NULL
  );

GRANT INSERT ON TABLE public.topup_requests TO authenticated, anon;

-- The two receiving-account RPCs, restored to their 000_baseline.sql bodies.
ALTER TABLE public.platform_receiving_accounts
  DROP CONSTRAINT IF EXISTS platform_receiving_accounts_number_not_blank_check;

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
  INSERT INTO public.platform_receiving_accounts
    (method_type, display_name, account_name, account_number, wallet_number, instructions)
  VALUES
    (p_method_type, p_display_name, p_account_name, p_account_number, p_wallet_number, p_instructions)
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
  UPDATE public.platform_receiving_accounts
     SET is_active = COALESCE(p_is_active, is_active),
         display_name = COALESCE(p_display_name, display_name),
         account_name = COALESCE(p_account_name, account_name),
         account_number = COALESCE(p_account_number, account_number),
         wallet_number = COALESCE(p_wallet_number, wallet_number),
         instructions = COALESCE(p_instructions, instructions),
         updated_at = now()
   WHERE id = p_id;
  RETURN found;
END;
$function$;

DO $pc$
DECLARE
  v_pol text;
BEGIN
  SELECT with_check INTO v_pol FROM pg_policies
   WHERE schemaname = 'public' AND tablename = 'topup_requests'
     AND policyname = 'topup_owner_insert';
  IF v_pol IS NULL THEN
    RAISE EXCEPTION '911 rollback postcheck: topup_owner_insert did not come back';
  END IF;
  IF v_pol NOT LIKE '%pending%' OR v_pol NOT LIKE '%receiver_wallet_snapshot%' THEN
    RAISE EXCEPTION '911 rollback postcheck: the restored policy is not 798''s: %', v_pol;
  END IF;
  IF NOT has_table_privilege('authenticated', 'public.topup_requests', 'INSERT') THEN
    RAISE EXCEPTION '911 rollback postcheck: authenticated lost INSERT and did not get it back';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_constraint
              WHERE conrelid = 'public.topup_requests'::regclass
                AND conname = 'topup_requests_pending_method_check') THEN
    RAISE EXCEPTION '911 rollback postcheck: the pending-method CHECK survived';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_constraint
              WHERE conrelid = 'public.platform_receiving_accounts'::regclass
                AND conname = 'platform_receiving_accounts_number_not_blank_check') THEN
    RAISE EXCEPTION '911 rollback postcheck: the receiving-account number CHECK survived';
  END IF;
  IF position('911:' in pg_get_functiondef('public.owner_create_receiving_account(text,text,text,text,text,text)'::regprocedure)) > 0
     OR position('911:' in pg_get_functiondef('public.owner_update_receiving_account(uuid,boolean,text,text,text,text,text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '911 rollback postcheck: a receiving-account RPC still carries the 911 normalisation';
  END IF;
END
$pc$;
