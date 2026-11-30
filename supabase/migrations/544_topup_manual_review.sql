-- 544: manual top-up review (owner-settled flow, 2026-11-30). No OCR or matching.
-- The merchant submits a requested amount plus transfer proof; the owner checks the
-- actual InstaPay/wallet receipt and approves an explicit amount (at most the
-- requested one; a lower actually-received amount is allowed with a short reason)
-- or rejects with a reason, optionally attaching a private reply screenshot.
--  * merchant_commission_topups: approved_amount + review_proof_path columns.
--    approved_amount is set only on approval and can never exceed the requested
--    amount. Request fields are immutable after insert; a reviewed row never
--    changes again (trigger).
--  * admin_review_commission_topup: explicit p_approved_amount on approve. The
--    credit posts exactly that value, keyed by the top-up id through the ledger
--    (order_id, kind) unique index, so a double tap, retry or second owner
--    session can never credit twice. A repeat call returns the stored result.
--  * storage: a merchant can read the owner reply object of their own top-up only.
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.
DO $a0$
BEGIN
  IF to_regclass('public.merchant_commission_topups') IS NULL
     OR to_regclass('public.merchant_commission_ledger') IS NULL
     OR to_regprocedure('public._mwallet_post(uuid,text,numeric,uuid,text,uuid)') IS NULL
     OR to_regprocedure('public._is_owner_uid(uuid)') IS NULL THEN
    RAISE EXCEPTION '544 requires the 533 wallet lineage';
  END IF;
END $a0$;

ALTER TABLE public.merchant_commission_topups
  ADD COLUMN IF NOT EXISTS approved_amount numeric,
  ADD COLUMN IF NOT EXISTS review_proof_path text;
ALTER TABLE public.merchant_commission_topups
  DROP CONSTRAINT IF EXISTS merchant_commission_topups_approved_amount_check,
  DROP CONSTRAINT IF EXISTS merchant_commission_topups_approved_only_check,
  DROP CONSTRAINT IF EXISTS merchant_commission_topups_review_proof_path_check;
ALTER TABLE public.merchant_commission_topups
  ADD CONSTRAINT merchant_commission_topups_approved_amount_check
  CHECK (approved_amount IS NULL OR (approved_amount > 0 AND approved_amount <= amount AND round(approved_amount, 2) = approved_amount)),
  ADD CONSTRAINT merchant_commission_topups_approved_only_check
  CHECK (approved_amount IS NULL OR status = 'approved'),
  ADD CONSTRAINT merchant_commission_topups_review_proof_path_check
  CHECK (review_proof_path IS NULL OR (length(review_proof_path) <= 300 AND status <> 'pending'));

-- request fields immutable after insert; reviewed rows never change again
CREATE OR REPLACE FUNCTION public._topups_guard_immutable()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF OLD.status <> 'pending' THEN RAISE EXCEPTION 'INVALID_STATE'; END IF;
  IF NEW.merchant_id IS DISTINCT FROM OLD.merchant_id
     OR NEW.amount IS DISTINCT FROM OLD.amount
     OR NEW.reference IS DISTINCT FROM OLD.reference
     OR NEW.proof_path IS DISTINCT FROM OLD.proof_path
     OR NEW.requested_by IS DISTINCT FROM OLD.requested_by
     OR NEW.idempotency_key IS DISTINCT FROM OLD.idempotency_key THEN
    RAISE EXCEPTION 'IMMUTABLE_REQUEST';
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._topups_guard_immutable() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS topups_guard_immutable ON public.merchant_commission_topups;
CREATE TRIGGER topups_guard_immutable BEFORE UPDATE ON public.merchant_commission_topups
  FOR EACH ROW EXECUTE FUNCTION public._topups_guard_immutable();

-- the 3-arg original is replaced by the 5-arg review; the DROP runs inside the
-- same migration transaction and the ACL is reasserted right after.
DROP FUNCTION IF EXISTS public.admin_review_commission_topup(uuid, boolean, text);
DROP FUNCTION IF EXISTS public.admin_review_commission_topup(uuid, boolean, text, numeric, text);
CREATE OR REPLACE FUNCTION public.admin_review_commission_topup(
  p_topup_id uuid, p_approve boolean, p_reason text DEFAULT NULL::text,
  p_approved_amount numeric DEFAULT NULL::numeric, p_review_proof_path text DEFAULT NULL::text,
  p_confirm_duplicate boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE t public.merchant_commission_topups%ROWTYPE; v_new numeric; v_owner uuid;
        v_reason text := NULLIF(btrim(COALESCE(p_reason, '')), '');
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  SELECT * INTO t FROM public.merchant_commission_topups WHERE id = p_topup_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  SELECT owner_user_id INTO v_owner FROM public.merchants WHERE id = t.merchant_id;
  IF v_owner = auth.uid() THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF t.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', true, 'duplicate', true, 'status', t.status, 'approved_amount', t.approved_amount);
  END IF;
  IF p_review_proof_path IS NOT NULL AND p_review_proof_path <> ''
     AND (split_part(p_review_proof_path, '/', 1) IS DISTINCT FROM auth.uid()::text
          OR NOT EXISTS (SELECT 1 FROM storage.objects WHERE bucket_id = 'topup-proofs' AND name = p_review_proof_path)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_PROOF');
  END IF;
  IF p_approve THEN
    -- Once per top-up ID is not once per real incoming transfer: the same rail
    -- reference can be claimed twice. Reference semantics are unknown, so this is
    -- an EXACT-match warning only: no unique constraint, no normalization, no
    -- auto-reject, no OCR. The owner sees the prior approved claims and must
    -- explicitly confirm to credit anyway (manual receipt verification stands).
    IF NULLIF(t.reference, '') IS NOT NULL AND NOT COALESCE(p_confirm_duplicate, false)
       AND EXISTS (SELECT 1 FROM public.merchant_commission_topups p
                   WHERE p.id <> t.id AND p.status = 'approved' AND p.reference = t.reference) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'DUPLICATE_REFERENCE', 'prior_claims',
        (SELECT COALESCE(jsonb_agg(jsonb_build_object('id', p.id, 'merchant_id', p.merchant_id,
            'amount', p.amount, 'approved_amount', p.approved_amount, 'reference', p.reference,
            'reviewed_at', p.reviewed_at) ORDER BY p.reviewed_at), '[]'::jsonb)
         FROM public.merchant_commission_topups p
         WHERE p.id <> t.id AND p.status = 'approved' AND p.reference = t.reference));
    END IF;
    IF p_approved_amount IS NULL OR p_approved_amount <= 0 OR p_approved_amount > t.amount
       OR round(p_approved_amount, 2) <> p_approved_amount THEN
      RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
    END IF;
    IF p_approved_amount < t.amount AND (v_reason IS NULL OR char_length(v_reason) NOT BETWEEN 3 AND 300) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED');
    END IF;
  ELSIF v_reason IS NULL OR char_length(v_reason) NOT BETWEEN 3 AND 300 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REASON_REQUIRED');
  END IF;
  UPDATE public.merchant_commission_topups
  SET status = CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END,
      approved_amount = CASE WHEN p_approve THEN p_approved_amount END,
      review_reason = v_reason,
      review_proof_path = NULLIF(COALESCE(p_review_proof_path, ''), ''),
      reviewed_by = auth.uid(), reviewed_at = now()
  WHERE id = p_topup_id;
  IF p_approve THEN
    v_new := public._mwallet_post(t.merchant_id, 'topup', p_approved_amount, t.id, 'topup ' || left(t.id::text, 8), auth.uid());
    IF v_new IS NULL THEN RAISE EXCEPTION 'CREDIT_CONFLICT'; END IF;
  END IF;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  VALUES (v_owner, CASE WHEN p_approve THEN 'تم شحن رصيد العمولة' ELSE 'تم رفض طلب شحن الرصيد' END,
          CASE WHEN p_approve AND p_approved_amount < t.amount
               THEN 'اتضاف ' || p_approved_amount::text || ' جنيه لرصيد العمولة من أصل ' || t.amount::text || ' المطلوبة.'
               WHEN p_approve THEN 'اتضاف ' || p_approved_amount::text || ' جنيه لرصيد العمولة.'
               ELSE 'طلب الشحن اترفض.' END,
          'commission_topup', jsonb_build_object('topup_id', t.id, 'approved', p_approve, 'approved_amount',
          CASE WHEN p_approve THEN p_approved_amount END), 'normal', true);
  RETURN jsonb_build_object('ok', true, 'balance', v_new, 'approved_amount',
    CASE WHEN p_approve THEN p_approved_amount END, 'status', CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_review_commission_topup(uuid, boolean, text, numeric, text, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_commission_topup(uuid, boolean, text, numeric, text, boolean) TO authenticated, service_role;

-- Storage authorization helpers. SECURITY DEFINER so storage policies never need
-- table grants on financial tables; identity always derives from auth.uid(); the
-- helpers read only public tables, never storage.objects (no recursion).
CREATE OR REPLACE FUNCTION public._can_read_topup_reply(p_name text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR p_name IS NULL THEN RETURN false; END IF;
  RETURN EXISTS (SELECT 1 FROM public.merchant_commission_topups t
                 JOIN public.merchants m ON m.id = t.merchant_id
                 WHERE t.review_proof_path = p_name AND m.owner_user_id = auth.uid());
END;
$function$;
REVOKE ALL ON FUNCTION public._can_read_topup_reply(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._can_read_topup_reply(text) TO authenticated, service_role;

-- A proof object is frozen the moment a top-up row references it (merchant proof
-- on submit, owner reply on review). Replacement means a NEW object, never a mutation.
CREATE OR REPLACE FUNCTION public._topup_proof_locked(p_name text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF p_name IS NULL THEN RETURN false; END IF;
  RETURN EXISTS (SELECT 1 FROM public.merchant_commission_topups
                 WHERE proof_path = p_name OR review_proof_path = p_name);
END;
$function$;
REVOKE ALL ON FUNCTION public._topup_proof_locked(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._topup_proof_locked(text) TO authenticated, service_role;

-- a merchant reads only the owner reply object attached to their own top-up
DROP POLICY IF EXISTS topup_proofs_select_review_reply ON storage.objects;
CREATE POLICY topup_proofs_select_review_reply ON storage.objects FOR SELECT TO authenticated
USING (bucket_id = 'topup-proofs' AND public._can_read_topup_reply(name));

-- referenced proof objects can no longer be overwritten, updated or deleted
DROP POLICY IF EXISTS topup_proofs_insert_self_owner ON storage.objects;
CREATE POLICY topup_proofs_insert_self_owner ON storage.objects AS PERMISSIVE FOR INSERT TO public
WITH CHECK ((bucket_id = 'topup-proofs'::text)
  AND (((split_part(name, '/'::text, 1))::uuid = auth.uid()) OR _is_owner_uid(auth.uid()))
  AND NOT public._topup_proof_locked(name));
DROP POLICY IF EXISTS topup_proofs_update_self_owner ON storage.objects;
CREATE POLICY topup_proofs_update_self_owner ON storage.objects AS PERMISSIVE FOR UPDATE TO public
USING ((bucket_id = 'topup-proofs'::text)
  AND (((split_part(name, '/'::text, 1))::uuid = auth.uid()) OR _is_owner_uid(auth.uid()))
  AND NOT public._topup_proof_locked(name));
DROP POLICY IF EXISTS topup_proofs_delete_self_owner ON storage.objects;
CREATE POLICY topup_proofs_delete_self_owner ON storage.objects AS PERMISSIVE FOR DELETE TO public
USING ((bucket_id = 'topup-proofs'::text)
  AND (((split_part(name, '/'::text, 1))::uuid = auth.uid()) OR _is_owner_uid(auth.uid()))
  AND NOT public._topup_proof_locked(name));

-- the owner review list must show credited-versus-requested and the review trail
CREATE OR REPLACE FUNCTION public.owner_list_commission_topups(p_status text DEFAULT 'pending'::text, p_limit integer DEFAULT 100)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  RETURN jsonb_build_object('ok', true, 'topups', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', id, 'merchant_id', merchant_id,
     'merchant_name', (SELECT name FROM public.merchants m WHERE m.id = t.merchant_id), 'amount', amount, 'reference', reference,
     'prior_claims', CASE WHEN NULLIF(t.reference, '') IS NULL THEN '[]'::jsonb ELSE
       (SELECT COALESCE(jsonb_agg(jsonb_build_object('id', p.id, 'status', p.status, 'amount', p.amount,
           'approved_amount', p.approved_amount, 'reviewed_at', p.reviewed_at) ORDER BY p.reviewed_at), '[]'::jsonb)
        FROM public.merchant_commission_topups p
        WHERE p.id <> t.id AND p.status <> 'pending' AND p.reference = t.reference) END,
     'proof_path', proof_path, 'status', status, 'created_at', created_at,
     'approved_amount', approved_amount, 'review_reason', review_reason, 'review_proof_path', review_proof_path) ORDER BY created_at DESC)
    FROM (SELECT * FROM public.merchant_commission_topups WHERE p_status IS NULL OR status = p_status ORDER BY created_at DESC
          LIMIT LEAST(GREATEST(COALESCE(p_limit, 100), 1), 200)) t), '[]'::jsonb));
END;
$function$;
REVOKE ALL ON FUNCTION public.owner_list_commission_topups(text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.owner_list_commission_topups(text, integer) TO authenticated, service_role;

-- the merchant sees the outcome of their own requests: credited amount and review trail
CREATE OR REPLACE FUNCTION public.merchant_list_commission_topups(p_merchant_id uuid DEFAULT NULL::uuid, p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_m uuid; v_code text;
BEGIN
  SELECT m_id, m_code INTO v_m, v_code FROM public._direct_resolve_merchant(p_merchant_id);
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', v_code); END IF;
  RETURN jsonb_build_object('ok', true, 'topups', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', id,
     'amount', amount, 'reference', reference, 'status', status, 'created_at', created_at,
     'approved_amount', approved_amount, 'review_reason', review_reason, 'review_proof_path', review_proof_path) ORDER BY created_at DESC)
    FROM (SELECT * FROM public.merchant_commission_topups WHERE merchant_id = v_m ORDER BY created_at DESC
          LIMIT LEAST(GREATEST(COALESCE(p_limit, 50), 1), 200)) t), '[]'::jsonb));
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_list_commission_topups(uuid, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_list_commission_topups(uuid, integer) TO authenticated, service_role;
