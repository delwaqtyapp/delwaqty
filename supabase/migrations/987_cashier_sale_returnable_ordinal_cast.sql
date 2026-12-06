-- 987: cast the ordinal before calling _pos_line_net.
--
-- cashier_sale_returnable builds the line list for an existing sale and prices each line with
-- public._pos_line_net(v_sale.items, v_sale.total_amount, t.i - 1). t.i comes from
-- jsonb_array_elements(...) WITH ORDINALITY, which returns bigint, and _pos_line_net's third
-- parameter is int. bigint to integer is an assignment cast, not an implicit one, so PostgreSQL
-- finds no candidate while resolving the call and raises
--
--   function public._pos_line_net(jsonb, numeric, bigint) does not exist
--
-- It is not a type complaint; it is a missing function. The lookup fails on every existing sale,
-- so the return dialog cannot open and no return can be started from the till at all.
--
-- WHY THIS IS ITS OWN MIGRATION AND NOT A LINE IN 984. 984's contract is that it installs 856's
-- text byte for byte - cashier_return_sale at md5 1730a88e5df0f21454a623acc9864d73, length
-- 10936 - because 985's precondition pins that body and every rollback below restores to it.
-- Changing a second function inside 984 would leave its tree no longer equal to 856's with
-- nothing recording which function moved. One line, one file, its own revert.
--
-- The defect is 856's: 856:253 carries the same uncast expression, and 984 is the first migration
-- that installs it on a database. Nothing after 984 re-installs the line - 1015's t.i - 1 uses are
-- comparisons and jsonb values, not function calls - so this fix is not undone by a later file.
--
-- Order: after 984 (declared in DEPENDENCIES.txt). Refuses if 984 has not run. No top-level
-- BEGIN/COMMIT.
--
DO $pre$
DECLARE v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_sale_returnable(uuid,text)');
  IF v_src IS NULL THEN
    RAISE EXCEPTION '987 precondition failed: cashier_sale_returnable is missing (984)';
  END IF;
  IF md5(v_src) <> '55e04d2cd130229c3e478655695ab391' THEN
    RAISE EXCEPTION '987 precondition failed: cashier_sale_returnable is not the body 984 installs (md5 %), so this is not the base 987 was written against', md5(v_src);
  END IF;
END
$pre$;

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
           'net_total', public._pos_line_net(v_sale.items, v_sale.total_amount, (t.i - 1)::int),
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

DO $post$
DECLARE v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_sale_returnable(uuid,text)');
  ASSERT md5(v_src) = 'e567bc57829cbaa5e0159171dfc23cd4' AND length(v_src) = 2705,
    '987 post: cashier_sale_returnable is not the body this file installs';
  -- The cast is the whole fix, so assert the shape of the call and not only the hash.
  ASSERT position('(t.i - 1)::int' IN v_src) > 0,
    '987 post: the ordinal is not cast, so the call would fail resolution again';
  ASSERT position('_pos_line_net(v_sale.items, v_sale.total_amount, t.i - 1)' IN v_src) = 0,
    '987 post: an uncast ordinal is still passed to _pos_line_net';
END
$post$;
