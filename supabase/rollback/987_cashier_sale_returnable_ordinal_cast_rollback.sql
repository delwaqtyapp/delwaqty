-- Rollback for 987: cashier_sale_returnable goes back to 984's body.
--
-- A rollback pins the body it replaces. The guard holds the 987 body (md5 e567bc57829cbaa5e0159171dfc23cd4, length
-- 2705) and restores 984's (md5 55e04d2cd130229c3e478655695ab391, length 2698). 984's body is 856's
-- text, so restoring it is restoring what 856 wrote: the ordinal cast was this file's only change.
--
-- Rolling this back re-breaks the return dialog. With the uncast ordinal the lookup raises
-- 'function public._pos_line_net(jsonb, numeric, bigint) does not exist' and no return can be
-- started. That is what rolling back a fix means; it is written here so the restored body is not
-- read as a healthy state.
--
DO $rollback$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_sale_returnable(uuid,text)');
  IF v_src IS NULL OR md5(v_src) <> 'e567bc57829cbaa5e0159171dfc23cd4' THEN
    RAISE EXCEPTION '987 rollback: cashier_sale_returnable is not the 987 body (md5 %), refusing to overwrite a body this rollback did not install', md5(v_src);
  END IF;

CREATE OR REPLACE FUNCTION public.cashier_sale_returnable(p_merchant_id uuid, p_sale_ref text)
 RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_sale public.pos_sales%ROWTYPE;
  v_lines jsonb;
  v_hist jsonb;
BEGIN
  -- STAFF ARE NOT WIRED INTO THE TILL YET (the staff sign-in / switch-staff UI and the
  -- device-registered sale path are not shipped). This refusal is that gap, not a
  -- permissions defect. Do NOT open it to a staff role to "fix" it: a return moves cash
  -- out of the drawer, and it must stay owner-only until staff identities, devices and a
  -- can_return permission exist end to end.
  IF auth.uid() IS NULL OR NOT public._is_merchant_owner_only(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  SELECT * INTO v_sale FROM public.pos_sales
   WHERE merchant_id = p_merchant_id AND (id::text = p_sale_ref OR idempotency_key = p_sale_ref)
   ORDER BY (id::text = p_sale_ref) DESC LIMIT 1;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'SALE_NOT_FOUND'); END IF;
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'line_index', t.i - 1,
           'name', t.l->>'name',
           'qty', (t.l->>'qty')::numeric,
           'is_weight_based', COALESCE((t.l->>'is_weight_based')::boolean, false),
           'net_total', public._pos_line_net(v_sale.items, v_sale.total_amount, t.i - 1),
           'returned_qty', COALESCE((SELECT sum(rl.qty) FROM public.pos_return_lines rl
                                      WHERE rl.sale_id = v_sale.id AND rl.line_index = t.i - 1), 0),
           'refundable_qty', (t.l->>'qty')::numeric - COALESCE((SELECT sum(rl.qty) FROM public.pos_return_lines rl
                                      WHERE rl.sale_id = v_sale.id AND rl.line_index = t.i - 1), 0)
         ) ORDER BY t.i), '[]'::jsonb)
    INTO v_lines
    FROM jsonb_array_elements(v_sale.items) WITH ORDINALITY AS t(l, i);
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'return_id', r.id, 'number', r.number, 'kind', r.kind, 'total_refund', r.total_refund,
           'created_at', r.created_at,
           'undoable', (r.kind = 'return'
                        AND NOT EXISTS (SELECT 1 FROM public.pos_returns u WHERE u.undoes_return_id = r.id)
                        AND EXISTS (SELECT 1 FROM public.pos_shifts s WHERE s.id = r.shift_id AND s.closed_at IS NULL))
         ) ORDER BY r.number), '[]'::jsonb)
    INTO v_hist FROM public.pos_returns r WHERE r.sale_id = v_sale.id;
  RETURN jsonb_build_object('ok', true, 'sale_id', v_sale.id, 'status', v_sale.status,
    'total_amount', v_sale.total_amount, 'created_at', v_sale.created_at,
    'payment_method', v_sale.payment_method,
    'returned_total', COALESCE((SELECT sum(r.total_refund) FROM public.pos_returns r WHERE r.sale_id = v_sale.id), 0),
    'lines', v_lines, 'returns', v_hist);
END;
$function$;

REVOKE ALL ON FUNCTION public.cashier_sale_returnable(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_sale_returnable(uuid, text) TO authenticated;

  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_sale_returnable(uuid,text)');
  ASSERT md5(v_src) = '55e04d2cd130229c3e478655695ab391' AND length(v_src) = 2698,
    '987 rollback post: cashier_sale_returnable is not 984''s body';
END
$rollback$;
