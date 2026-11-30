-- Rollback for 544 (manual top-up review). Restores the original 3-arg
-- admin_review_commission_topup body (captured live pre-image), reasserts its
-- live ACL {postgres=X/postgres, service_role=X/postgres, authenticated=X/postgres},
-- and removes the 544 columns, guard trigger and storage reply policy.
-- SAFETY: if any top-up has already been reviewed, the approved amounts and reply
-- paths are accounting evidence. Refuse to destroy them - fix forward instead.
DO $guard$
BEGIN
  IF EXISTS (SELECT 1 FROM public.merchant_commission_topups WHERE status <> 'pending') THEN
    RAISE EXCEPTION 'ROLLBACK_REFUSED: reviewed top-up rows exist; dropping approved_amount/review_proof_path would destroy financial records. Use a forward fix.';
  END IF;
END $guard$;
DROP POLICY IF EXISTS topup_proofs_select_review_reply ON storage.objects;
-- restores the exact live 411 definitions (TO authenticated, qualified helper)
DROP POLICY IF EXISTS topup_proofs_insert_self_owner ON storage.objects;
CREATE POLICY topup_proofs_insert_self_owner ON storage.objects
  AS PERMISSIVE FOR INSERT TO authenticated
  WITH CHECK ((bucket_id = 'topup-proofs'::text) AND (((split_part(name, '/'::text, 1))::uuid = auth.uid()) OR public._is_owner_uid(auth.uid())));
DROP POLICY IF EXISTS topup_proofs_update_self_owner ON storage.objects;
CREATE POLICY topup_proofs_update_self_owner ON storage.objects
  AS PERMISSIVE FOR UPDATE TO authenticated
  USING ((bucket_id = 'topup-proofs'::text) AND (((split_part(name, '/'::text, 1))::uuid = auth.uid()) OR public._is_owner_uid(auth.uid())));
DROP POLICY IF EXISTS topup_proofs_delete_self_owner ON storage.objects;
CREATE POLICY topup_proofs_delete_self_owner ON storage.objects
  AS PERMISSIVE FOR DELETE TO authenticated
  USING ((bucket_id = 'topup-proofs'::text) AND (((split_part(name, '/'::text, 1))::uuid = auth.uid()) OR public._is_owner_uid(auth.uid())));
DROP FUNCTION IF EXISTS public._can_read_topup_reply(text);
DROP FUNCTION IF EXISTS public._topup_proof_locked(text);
DROP FUNCTION IF EXISTS public.merchant_list_commission_topups(uuid, integer);
DROP FUNCTION IF EXISTS public.admin_review_commission_topup(uuid, boolean, text, numeric, text);
CREATE OR REPLACE FUNCTION public.admin_review_commission_topup(p_topup_id uuid, p_approve boolean, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE t public.merchant_commission_topups%ROWTYPE; v_new numeric; v_owner uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  SELECT * INTO t FROM public.merchant_commission_topups WHERE id = p_topup_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  SELECT owner_user_id INTO v_owner FROM public.merchants WHERE id = t.merchant_id;
  IF v_owner = auth.uid() THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF t.status <> 'pending' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  UPDATE public.merchant_commission_topups SET status = CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END,
    reviewed_by = auth.uid(), reviewed_at = now(), review_reason = left(p_reason, 300) WHERE id = p_topup_id;
  IF p_approve THEN
    v_new := public._mwallet_post(t.merchant_id, 'topup', t.amount, NULL, 'topup ' || left(t.id::text, 8), auth.uid());
  END IF;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  VALUES (v_owner, CASE WHEN p_approve THEN 'تم شحن رصيد العمولة' ELSE 'تم رفض طلب شحن الرصيد' END,
          CASE WHEN p_approve THEN 'اتضاف ' || t.amount::text || ' جنيه لرصيد العمولة.' ELSE 'طلب الشحن اترفض.' END,
          'commission_topup', jsonb_build_object('topup_id', t.id, 'approved', p_approve), 'normal', true);
  RETURN jsonb_build_object('ok', true, 'balance', v_new);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_review_commission_topup(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_commission_topup(uuid, boolean, text) TO authenticated, service_role;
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
     'proof_path', proof_path, 'status', status, 'created_at', created_at) ORDER BY created_at DESC)
    FROM (SELECT * FROM public.merchant_commission_topups WHERE p_status IS NULL OR status = p_status ORDER BY created_at DESC
          LIMIT LEAST(GREATEST(COALESCE(p_limit, 100), 1), 200)) t), '[]'::jsonb));
END;
$function$;
REVOKE ALL ON FUNCTION public.owner_list_commission_topups(text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.owner_list_commission_topups(text, integer) TO authenticated, service_role;
DROP TRIGGER IF EXISTS topups_guard_immutable ON public.merchant_commission_topups;
DROP FUNCTION IF EXISTS public._topups_guard_immutable();
ALTER TABLE public.merchant_commission_topups
  DROP CONSTRAINT IF EXISTS merchant_commission_topups_approved_amount_check,
  DROP CONSTRAINT IF EXISTS merchant_commission_topups_approved_only_check,
  DROP CONSTRAINT IF EXISTS merchant_commission_topups_review_proof_path_check,
  DROP COLUMN IF EXISTS approved_amount,
  DROP COLUMN IF EXISTS review_proof_path;
