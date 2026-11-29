-- 483: Advertising & Promotion stores. Ad companies register as a MERCHANT
-- type 'advertising' (product catalog, orders, wallet, admin approval all reuse
-- the store flow). Goods are sold, so it joins the cashier-type list.
ALTER TABLE public.merchants DROP CONSTRAINT merchants_type_check;
ALTER TABLE public.merchants ADD CONSTRAINT merchants_type_check
  CHECK ((type = ANY (ARRAY['food'::text, 'restaurant'::text, 'grocery'::text, 'supermarket'::text, 'electronics'::text, 'fashion'::text, 'flowers'::text, 'bakery'::text, 'general'::text, 'fruits'::text, 'meat'::text, 'seafood'::text, 'sweets'::text, 'clothing'::text, 'shoes'::text, 'mobile'::text, 'furniture'::text, 'home'::text, 'cafe'::text, 'petShop'::text, 'fitness'::text, 'gas'::text, 'carwash'::text, 'perfumes'::text, 'spices'::text, 'dairy'::text, 'accessories'::text, 'butcher'::text, 'vegetables'::text, 'service'::text, 'home_services'::text, 'plumbing'::text, 'electrical'::text, 'cleaning'::text, 'handyman'::text, 'carpentry'::text, 'ac_maintenance'::text, 'painting'::text, 'pest_control'::text, 'appliance_repair'::text, 'doctor'::text, 'clinic'::text, 'other'::text, 'juice_shop'::text, 'advertising'::text])));

CREATE OR REPLACE FUNCTION public.is_cashier_type(p_type text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT coalesce(p_type = ANY (ARRAY[
    'food','restaurant','cafe','juice_shop','bakery','sweets','grocery',
    'supermarket','fruits','vegetables','butcher','meat','seafood','dairy',
    'spices','general','electronics','mobile','fashion','clothing','shoes',
    'accessories','perfumes','flowers','petShop','furniture','home',
    'advertising'
  ]), false);
$function$;

CREATE OR REPLACE FUNCTION public.submit_work_request(p_account_type text, p_service text, p_display_name text, p_id_card_path text DEFAULT NULL::text, p_driving_license_path text DEFAULT NULL::text, p_trade_license_path text DEFAULT NULL::text, p_commercial_register_path text DEFAULT NULL::text, p_contact_phone text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_u record;
  v_phone text;
  v_id uuid;
  v_name text := btrim(coalesce(p_display_name, ''));
  v_service text := btrim(coalesce(p_service, ''));
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Not authorized'; END IF;
  SELECT role, user_type, account_status, status, anonymized_at, phone, contact_phone
    INTO v_u FROM public.users WHERE id = v_uid FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Member not found'; END IF;
  IF v_u.role <> 'customer' OR v_u.user_type <> 'customer'
     OR v_u.account_status <> 'active' OR v_u.anonymized_at IS NOT NULL THEN
    RAISE EXCEPTION 'NOT_ELIGIBLE: only active customer accounts can send a work request';
  END IF;
  IF p_account_type NOT IN ('merchant', 'provider', 'driver') THEN
    RAISE EXCEPTION 'INVALID_ACCOUNT_TYPE';
  END IF;
  IF char_length(v_name) < 2 OR char_length(v_name) > 80 THEN
    RAISE EXCEPTION 'INVALID_NAME';
  END IF;
  IF p_account_type = 'merchant' AND v_service NOT IN
     ('restaurant','cafe','bakery','sweets','grocery','supermarket','fashion','electronics','advertising','general') THEN
    RAISE EXCEPTION 'INVALID_SERVICE';
  ELSIF p_account_type = 'provider' AND v_service NOT IN
     ('plumbing','electrical','cleaning','handyman','carpentry','ac_maintenance','painting',
      'pest_control','appliance_repair','doctor','clinic','home_services','other') THEN
    RAISE EXCEPTION 'INVALID_SERVICE';
  ELSIF p_account_type = 'driver' AND v_service NOT IN ('motorcycle','tuk_tuk','tricycle','car') THEN
    RAISE EXCEPTION 'INVALID_SERVICE';
  END IF;
  -- required documents come from document_requirements (flip a row to change a rule)
  IF public._doc_required_now(p_account_type, 'id_card')
     AND (NOT public._work_request_path_ok(p_id_card_path, v_uid)
          OR NOT public._work_request_file_exists(p_id_card_path)) THEN
    RAISE EXCEPTION 'ID_CARD_REQUIRED';
  END IF;
  IF (public._doc_required_now(p_account_type, 'driving_license') AND p_driving_license_path IS NULL)
     OR (public._doc_required_now(p_account_type, 'trade_license') AND p_trade_license_path IS NULL)
     OR (public._doc_required_now(p_account_type, 'commercial_register') AND p_commercial_register_path IS NULL) THEN
    RAISE EXCEPTION 'DOCUMENT_REQUIRED';
  END IF;
  IF p_id_card_path IS NOT NULL AND (NOT public._work_request_path_ok(p_id_card_path, v_uid)
                                     OR NOT public._work_request_file_exists(p_id_card_path)) THEN
    RAISE EXCEPTION 'INVALID_DOCUMENT_PATH';
  END IF;
  -- optional documents: when present they must be in the caller's folder and exist
  IF (p_driving_license_path IS NOT NULL AND NOT (public._work_request_path_ok(p_driving_license_path, v_uid) AND public._work_request_file_exists(p_driving_license_path)))
     OR (p_trade_license_path IS NOT NULL AND NOT (public._work_request_path_ok(p_trade_license_path, v_uid) AND public._work_request_file_exists(p_trade_license_path)))
     OR (p_commercial_register_path IS NOT NULL AND NOT (public._work_request_path_ok(p_commercial_register_path, v_uid) AND public._work_request_file_exists(p_commercial_register_path))) THEN
    RAISE EXCEPTION 'INVALID_DOCUMENT_PATH';
  END IF;
  v_phone := NULLIF(public._normalize_egypt_phone(coalesce(p_contact_phone, v_u.contact_phone, v_u.phone, '')), '');
  IF v_phone IS NOT NULL AND v_phone !~ '^\+201[0-9]{9}$' THEN v_phone := NULL; END IF;
  -- at most 5 requests per day
  IF (SELECT count(*) FROM public.work_requests
       WHERE user_id = v_uid AND created_at > now() - interval '24 hours') >= 5 THEN
    RAISE EXCEPTION 'RATE_LIMITED';
  END IF;
  IF EXISTS (SELECT 1 FROM public.work_requests WHERE user_id = v_uid AND status = 'pending') THEN
    RAISE EXCEPTION 'REQUEST_ALREADY_PENDING';
  END IF;
  INSERT INTO public.work_requests(user_id, account_type, service, display_name, contact_phone,
         id_card_path, driving_license_path, trade_license_path, commercial_register_path)
  VALUES (v_uid, p_account_type, v_service, v_name, v_phone,
          p_id_card_path, p_driving_license_path, p_trade_license_path, p_commercial_register_path)
  RETURNING id INTO v_id;
  INSERT INTO public.notifications(user_id, title, body, type, data, deep_link, idempotency_key, audience, send_push)
  VALUES (v_uid, 'وصل طلبك', 'استلمنا طلب "اعمل معنا" وهنراجعه، وهيوصلك إشعار أول ما الإدارة تقرر.',
          'account', jsonb_build_object('work_request_id', v_id, 'status', 'pending'),
          '/profile', 'work-request-submitted-' || v_id, 'customer', false);
  PERFORM public.write_audit('WORK_REQUEST_SUBMITTED', 'work_requests', v_id::text,
    jsonb_build_object('account_type', p_account_type, 'service', v_service));
  RETURN v_id;
END
$function$;
