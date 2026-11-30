-- Client contract overlay for 528/529. Existing money functions are unchanged.
CREATE OR REPLACE FUNCTION public.direct_payment_context(p_order_id uuid)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
 o public.orders%ROWTYPE;
 d public.order_direct_payments%ROWTYPE;
 q public.order_delivery_quotes%ROWTYPE;
 v_uid uuid := auth.uid();
 v_customer boolean;
 v_merchant boolean;
 v_driver boolean;
 v_base jsonb;
 v_methods jsonb := '[]'::jsonb;
BEGIN
 IF v_uid IS NULL THEN RETURN jsonb_build_object('ok',false,'code','UNAUTHENTICATED'); END IF;
 SELECT * INTO o FROM public.orders WHERE id=p_order_id;
 IF NOT FOUND THEN RETURN jsonb_build_object('ok',false,'code','NOT_FOUND'); END IF;
 v_customer := o.user_id=v_uid;
 v_merchant := EXISTS(SELECT 1 FROM public.merchants m WHERE m.id=o.merchant_id AND m.owner_user_id=v_uid);
 v_driver := EXISTS(SELECT 1 FROM public.drivers dr WHERE dr.id=o.driver_id AND dr.user_id=v_uid);
 IF NOT (COALESCE(v_customer,false) OR v_merchant OR v_driver OR public._is_owner_uid(v_uid)) THEN
   RETURN jsonb_build_object('ok',false,'code','NOT_FOUND');
 END IF;
 v_base := public.get_direct_payment(p_order_id);
 SELECT * INTO d FROM public.order_direct_payments WHERE order_id=p_order_id;
 SELECT * INTO q FROM public.order_delivery_quotes WHERE order_id=p_order_id
   AND status IN ('proposed','driver_accepted') ORDER BY created_at DESC LIMIT 1;
 -- Customer-only discovery, only while their own transfer order is payable and no other flow exists.
 IF v_customer AND d.order_id IS NULL AND o.payment_method IN ('instapay','vodafone_cash')
   AND o.status IN ('pending','confirmed','preparing','ready') AND o.payment_status IN ('unpaid','pending')
   AND COALESCE((SELECT direct_payment_live FROM public._settlement_settings()),false)
   AND COALESCE((SELECT direct_enabled FROM public.merchant_payment_settings WHERE merchant_id=o.merchant_id),false)
   AND NOT EXISTS(SELECT 1 FROM public.order_payments WHERE order_id=p_order_id) THEN
   SELECT COALESCE(jsonb_agg(jsonb_build_object('id',m.id,'kind',m.kind,'label',m.label,
      'payee_masked','•••'||right(m.payee_ref,3)) ORDER BY m.created_at),'[]'::jsonb)
    INTO v_methods FROM public.merchant_payment_methods m WHERE m.merchant_id=o.merchant_id
      AND m.is_active AND (o.payment_method='vodafone_cash' OR m.kind='instapay');
 END IF;
 RETURN v_base || jsonb_build_object(
   'order_status',o.status,
   'quote_id',q.id,
   'methods',v_methods,
   'quote_total',CASE WHEN q.id IS NOT NULL THEN GREATEST(COALESCE(o.total_amount,0)-COALESCE(o.delivery_fee,0)+q.fee,0) ELSE NULL END,
   'refund_by_merchant',d.state='cancelled' AND (d.paid_marked_at IS NOT NULL OR d.confirmed_at IS NOT NULL),
   'server_now',now());
END;
$function$;
REVOKE ALL ON FUNCTION public.direct_payment_context(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.direct_payment_context(uuid) TO authenticated,service_role;

-- Driver dashboard discovery. Never returns payees, customer data, or merchant reasons.
CREATE OR REPLACE FUNCTION public.driver_direct_orders()
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
 IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok',false,'code','UNAUTHENTICATED'); END IF;
 RETURN jsonb_build_object('ok',true,'orders',COALESCE((
   SELECT jsonb_agg(jsonb_build_object('order_id',t.id,'state',t.state) ORDER BY t.created_at DESC)
   FROM (SELECT o.id,d.state,o.created_at FROM public.orders o
     JOIN public.order_direct_payments d ON d.order_id=o.id
     JOIN public.drivers dr ON dr.id=o.driver_id
     WHERE dr.user_id=auth.uid() AND o.status IN ('pending','confirmed','preparing','ready','delivering')
       AND d.state NOT IN ('closed_unpaid','cancelled') ORDER BY o.created_at DESC LIMIT 50) t
 ),'[]'::jsonb));
END;
$function$;
REVOKE ALL ON FUNCTION public.driver_direct_orders() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.driver_direct_orders() TO authenticated,service_role;

-- Compare-and-set before delegating to the existing actor-scoped RPC. The order
-- row lock is the same first lock used by proposal, redispatch and acceptance.
CREATE OR REPLACE FUNCTION public.respond_direct_quote(
 p_order_id uuid, p_actor text, p_accept boolean, p_quote_id uuid,
 p_expected_fee numeric, p_expected_total numeric DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE o public.orders%ROWTYPE; q public.order_delivery_quotes%ROWTYPE;
BEGIN
 IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok',false,'code','UNAUTHENTICATED'); END IF;
 SELECT * INTO o FROM public.orders WHERE id=p_order_id FOR UPDATE;
 IF NOT FOUND THEN RETURN jsonb_build_object('ok',false,'code','NOT_FOUND'); END IF;
 IF p_actor IS NULL OR p_actor NOT IN ('driver','customer') OR p_accept IS NULL THEN
   RETURN jsonb_build_object('ok',false,'code','INVALID_INPUT');
 END IF;
 IF (p_actor='customer' AND o.user_id IS DISTINCT FROM auth.uid()) OR
    (p_actor='driver' AND NOT EXISTS(SELECT 1 FROM public.drivers dr WHERE dr.id=o.driver_id AND dr.user_id=auth.uid())) THEN
   RETURN jsonb_build_object('ok',false,'code','NOT_FOUND');
 END IF;
 SELECT * INTO q FROM public.order_delivery_quotes WHERE order_id=p_order_id
   AND status=CASE WHEN p_actor='driver' THEN 'proposed' ELSE 'driver_accepted' END FOR UPDATE;
 IF NOT FOUND OR p_quote_id IS DISTINCT FROM q.id OR p_expected_fee IS DISTINCT FROM q.fee THEN
   RETURN jsonb_build_object('ok',false,'code','TOTAL_CHANGED');
 END IF;
 IF p_actor='customer' AND p_expected_total IS DISTINCT FROM
    GREATEST(COALESCE(o.total_amount,0)-COALESCE(o.delivery_fee,0)+q.fee,0) THEN
   RETURN jsonb_build_object('ok',false,'code','TOTAL_CHANGED');
 END IF;
 IF p_actor='driver' THEN RETURN public.driver_respond_delivery_fee(p_order_id,p_accept); END IF;
 RETURN public.customer_respond_delivery_total(p_order_id,p_accept);
END;
$function$;
REVOKE ALL ON FUNCTION public.respond_direct_quote(uuid,text,boolean,uuid,numeric,numeric) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.respond_direct_quote(uuid,text,boolean,uuid,numeric,numeric) TO authenticated,service_role;
