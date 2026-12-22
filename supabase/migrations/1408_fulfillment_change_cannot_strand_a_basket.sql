-- 1408: a fulfillment-type change cannot strand a basket that is mid-checkout.
--
-- THE DEFECT (CodeRabbit on #910, confirmed by the UI lane). Multi-store checkout commits one
-- order per store, one store at a time. The fulfillment-type doors flipped a store to
-- 'shipping' with no regard for a basket in flight: the next store's create_order was refused
-- MIXED_FULFILLMENT after the first store's order had committed, and nothing rolled it back.
-- One basket, one payment, one order placed, the rest refused.
--
-- WHERE THE DOORS ARE, measured rather than assumed. The admin screen does NOT call the type
-- setter: merchant_delivery_policy_dialog.dart saves through
-- admin_save_merchant_delivery_policy, passing p_fulfillment_type inside the combined save.
-- So the combined save is the path an admin actually takes and carries the guard first; the
-- setter keeps a guard too, because a second door with no guard is how this defect existed.
--
-- THE RULE. A basket that has committed cannot be invalidated by a later configuration change;
-- a basket that has not committed may be. "Started" is a group with at least one order; "still
-- open" is the same 30-minute freshness window create_order enforces on the group
-- (CHECKOUT_GROUP_EXPIRED), because after it no store can join and nothing can be stranded.
-- Only delivery -> shipping can invalidate a group - create_order refuses a group containing a
-- shipping store - so only that direction is refused; 'shipping' -> 'delivery' only ever makes
-- a group valid.
--
-- THE PAYLOAD. Both doors already returned jsonb, so neither signature moves: the setter is
-- pinned at (uuid,text,text) by 969's combined save and the 592/652 permission tests, and the
-- combined save at seven arguments by 1014/1383. The refusal is
--   {ok:false, code:FULFILLMENT_CHANGE_BLOCKED, fulfillment_type, requested, blocked:[...]}
-- and the success payload keeps every key it had and gains two:
--   combined save: {ok:true, fulfillment_type, delivery_fee, min_order, delivery_time_min, blocked:[]}
--   setter:        {ok:true, fulfillment_type, blocked:[]}
-- `ok` is NEW on both functions and is present in BOTH branches on purpose: a discriminator that
-- exists only on the failure side is one a caller can miss by reading the shape it has always
-- read. The four combined-save keys are what the dialog renders, so replacing that shape would
-- break a screen to deliver a flag.
--
-- THE DUPLICATE TYPE CHECK, AND WHY THE GUARD SITS WHERE IT DOES. The applied body validates
-- p_fulfillment_type twice - once before the fee refusal and once after the nothing-to-change
-- check - because 1383 spliced around 1014's text rather than replacing it. Both checks are the
-- same rule and neither is where this guard belongs: the guard goes once, immediately before the
-- UPDATE, after every refusal the body already has. That way no path reaches the write unguarded
-- and the guard does not depend on which of the two checks a later edit keeps. The duplicate
-- stays as it is - removing it would mean hand-editing the body this file's rollback restores
-- verbatim, and a rollback that has to re-derive text is a rollback that can restore the wrong
-- one.
--
-- EACH BLOCKED BASKET CARRIES THE STORE NAMES, not only ids: the dialog shows this list before
-- the admin gives up, and a refusal with a list of uuids is a refusal nobody can act on. One
-- entry per basket: checkout_group_id, started_at, stores[{merchant_id, merchant_name}].
--
-- THE TRAP, KEPT. 673's merchants_guard_sensitive_fields refuses a direct write of
-- fulfillment_type from an authenticated non-admin. Both bodies stay SECURITY DEFINER with the
-- same search_path: the definer role is what keeps their UPDATEs passing that guard. Switching
-- either to SECURITY INVOKER would make the function refuse itself.
--
-- NO GATE ON create_order, AND WHY. The first cut of this file refused to apply unless
-- create_order(uuid,jsonb,text,double precision,double precision,...) existed. That was an
-- assumption, and it was wrong twice: the tree has three arities of create_order (the 9-arg in
-- 000_baseline, 673's 10-arg, and 788's 12-arg, which DROPS the 10-arg), and every one of them
-- takes numeric coordinates rather than double precision. A file that never calls create_order
-- has no business gating on its signature, and to_regprocedure compares types exactly, so the
-- gate fired on a database holding exactly the function this file reasons about. What this file
-- actually needs is orders.checkout_group_id and the 30-minute freshness rule, and it carries
-- that rule itself - with the pgTAP suite asserting that whichever create_order body is
-- installed still enforces the same window, so the copy cannot drift unnoticed.
--
-- WHY THIS FILE DECLARES 1383. It pins the post-1383 body of the combined save, and 1383 is the
-- file that grows 1014's body into it - so it cannot apply before 1383 has run. The returns-gap
-- job holds 1383 out of the startup set, which is how this surfaced: without the edge, 1408
-- applied while the body was still 1014's, and its own pre-image gate refused it. The dependency
-- is what the file actually needs, not paperwork.
--
-- PINS. The two numbers below are the ones a reader checks against production when this file
-- refuses, so they get their own lines:
--     admin_save_merchant_delivery_policy  prosrc md5 a488e13515e329fa0c133c8799fe4fba, length 5715
--     admin_set_merchant_fulfillment_type  prosrc md5 68d11fb9319c27e6bc3a7e233654123f, length 1358
-- Both were read from production, not replayed from the tree, and both are A0 pre-image gates: a
-- drifted body refuses instead of being silently overwritten. They stay literals because they
-- describe text this file does not write.
--
-- The bodies this file DOES write carry no byte comparison of their own, on purpose. Both bodies
-- are installed by a static CREATE OR REPLACE, so tool/sqlbody.py parses them, replays them and
-- answers for them by name - that is the byte check, and it is the one that fails loudly. A
-- second, hand-maintained copy of the same fact is how this file came to install the right
-- function and then refuse its own output: the body it wrote was ONE BYTE LONGER than the string
-- that was hashed, because a leading newline was added when the file was emitted. That is the
-- defect class worth remembering - a pin that describes your own text is a second copy of it, and
-- two copies of one fact drift silently and then fail loudly in the wrong direction.
--
-- What this file asserts about its own bodies instead is the property: the installed functions
-- still carry the guard and still call the helper. That cannot go stale against this file's text
-- because it does not describe the text; and it does fail if a later file reinstalls one of these
-- bodies without the guard, which is the failure the byte comparison was reaching for.
--
-- --- A0: the functions this file replaces, and the bodies it expects to find ---------------
DO $a0$
DECLARE
  v_md5 text;
  v_len integer;
BEGIN
  IF to_regprocedure('public.admin_set_merchant_fulfillment_type(uuid,text,text)') IS NULL THEN
    RAISE EXCEPTION '1408 A0: admin_set_merchant_fulfillment_type(uuid,text,text) is missing';
  END IF;
  IF to_regprocedure('public.admin_save_merchant_delivery_policy(uuid,text,numeric,numeric,integer,text,text[])') IS NULL THEN
    RAISE EXCEPTION '1408 A0: the 7-arg admin_save_merchant_delivery_policy is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_attribute
                  WHERE attrelid = 'public.orders'::regclass
                    AND attname = 'checkout_group_id' AND NOT attisdropped) THEN
    RAISE EXCEPTION '1408 A0: orders.checkout_group_id is missing';
  END IF;

  -- pre-images: bodies this file does not write, so a literal is the whole point
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.admin_save_merchant_delivery_policy(uuid,text,numeric,numeric,integer,text,text[])'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'a488e13515e329fa0c133c8799fe4fba' OR v_len IS DISTINCT FROM 5715 THEN
    RAISE EXCEPTION '1408 A0: the combined save is prosrc md5 % length %, not the applied body 1014+1383 leaves (a488e135 / 5715). Read the difference before replacing it', v_md5, v_len;
  END IF;
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.admin_set_merchant_fulfillment_type(uuid,text,text)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '68d11fb9319c27e6bc3a7e233654123f' OR v_len IS DISTINCT FROM 1358 THEN
    RAISE EXCEPTION '1408 A0: the type setter is prosrc md5 % length %, not 673''s body (68d11fb9 / 1358). Read the difference before replacing it', v_md5, v_len;
  END IF;
END
$a0$;

-- --- 1a. the helper both doors read -------------------------------------------------------
-- One definition of "a basket this store is in that can still take another store", so the
-- rule cannot drift between the two doors or between a door and anything that asks the same
-- question.
CREATE OR REPLACE FUNCTION public._fulfillment_open_baskets(
  p_merchant_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT coalesce(jsonb_agg(basket ORDER BY started_at), '[]'::jsonb)
    FROM (
      SELECT min(o.created_at) AS started_at,
             jsonb_build_object(
               'checkout_group_id', o.checkout_group_id,
               'started_at', min(o.created_at),
               'stores', jsonb_agg(jsonb_build_object(
                           'merchant_id', o.merchant_id,
                           'merchant_name', o.merchant_name) ORDER BY o.created_at)
             ) AS basket
        FROM public.orders o
       WHERE o.checkout_group_id IN (
               SELECT s.checkout_group_id
                 FROM public.orders s
                WHERE s.merchant_id = p_merchant_id
                  AND s.checkout_group_id IS NOT NULL)
       GROUP BY o.checkout_group_id
      HAVING min(o.created_at) > now() - interval '30 minutes'
    ) open_baskets;
$function$;
-- --- 1b. the combined save: the path the admin screen takes -------------------------------
CREATE OR REPLACE FUNCTION public.admin_save_merchant_delivery_policy(
  p_merchant_id uuid,
  p_fulfillment_type text DEFAULT NULL,
  p_delivery_fee numeric DEFAULT NULL,
  p_min_order numeric DEFAULT NULL,
  p_delivery_time_min integer DEFAULT NULL,
  p_reason text DEFAULT NULL,
  p_clear_fields text[] DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_old public.merchants%ROWTYPE;
  v_new public.merchants%ROWTYPE;
  v_blocked jsonb;
  v_clear text[] := COALESCE(p_clear_fields, '{}'::text[]);
  v_bad text;
  v_has_policy boolean;
  v_reason text := NULLIF(btrim(p_reason), '');
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authenticated' USING ERRCODE = '28000';
  END IF;
  IF NOT public.admin_has_permission('MERCHANT_EDIT') THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  -- The clear list is whitelisted by name; anything else is refused rather
  -- than ignored, so a typo cannot look like a successful clear.
  -- COALESCE so a NULL element shows up in the message instead of vanishing
  -- into a NULL aggregate, which would read as "nothing wrong".
  SELECT string_agg(DISTINCT COALESCE(btrim(f), '<null>'), ', '
                    ORDER BY COALESCE(btrim(f), '<null>'))
    INTO v_bad
    FROM unnest(v_clear) AS f
   WHERE f IS NULL
      OR btrim(f) NOT IN ('delivery_fee', 'min_order', 'delivery_time_min');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'Unknown clear field(s): %', v_bad;
  END IF;
  IF ('delivery_fee' = ANY(v_clear) AND p_delivery_fee IS NOT NULL)
     OR ('min_order' = ANY(v_clear) AND p_min_order IS NOT NULL)
     OR ('delivery_time_min' = ANY(v_clear) AND p_delivery_time_min IS NOT NULL) THEN
    RAISE EXCEPTION 'A field cannot be cleared and set in the same save';
  END IF;

  -- 1383: the type refusal keeps its precedence over the fee refusal
  -- below (the original check further down stays as the same guard).
  IF p_fulfillment_type IS NOT NULL AND p_fulfillment_type NOT IN ('delivery', 'shipping') THEN
    RAISE EXCEPTION 'Invalid fulfillment type';
  END IF;
  -- 1383: the delivery fee is admin-priced (scoped rules / automatic
  -- rate / default), never per-merchant. Setting one here is refused
  -- instead of stored-and-ignored; passing the resolved base price
  -- itself changes nothing (a stale client sending it alongside real
  -- fields still lands those fields).
  IF p_delivery_fee IS NOT NULL AND p_delivery_fee IS DISTINCT FROM public.resolve_base_delivery_fee(p_merchant_id) THEN
    RAISE EXCEPTION 'DELIVERY_FEE_FIXED: the delivery fee is admin-priced (% EGP for this shop) and cannot be set per merchant', public.resolve_base_delivery_fee(p_merchant_id);
  END IF;
  IF 'delivery_fee' = ANY(v_clear) THEN
    RAISE EXCEPTION 'DELIVERY_FEE_FIXED: the delivery fee is admin-priced and cannot be cleared per merchant';
  END IF;
  -- 1383: a delivery-fee parameter no longer counts as a policy change.
  v_has_policy := p_min_order IS NOT NULL
                  OR p_delivery_time_min IS NOT NULL
                  OR cardinality(v_clear) > 0;

  IF p_fulfillment_type IS NULL AND NOT v_has_policy THEN
    RAISE EXCEPTION 'Nothing to change';
  END IF;
  IF p_fulfillment_type IS NOT NULL AND p_fulfillment_type NOT IN ('delivery', 'shipping') THEN
    RAISE EXCEPTION 'Invalid fulfillment type';
  END IF;
  -- 1383: the per-merchant fee bounds are gone with the fee itself;
  -- setting or clearing a fee is refused above, before the
  -- nothing-to-change check (a fee-only call is a refusal, not an
  -- empty change).
  IF p_min_order IS NOT NULL AND (p_min_order < 0 OR p_min_order > 10000) THEN
    RAISE EXCEPTION 'Minimum order must be between 0 and 10000';
  END IF;
  IF p_delivery_time_min IS NOT NULL AND (p_delivery_time_min < 5 OR p_delivery_time_min > 240) THEN
    RAISE EXCEPTION 'Delivery time must be between 5 and 240 minutes';
  END IF;

  SELECT * INTO v_old FROM public.merchants WHERE id = p_merchant_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Merchant not found';
  END IF;
  -- Same shape as the live 592 body after 652/655: write scope AND the row-level
  -- permission for the store's region. 673's type setter had only the scope; the
  -- combined save takes the stricter of the two for both halves.
  IF NOT (public._admin_write_scope(public._merchant_region_id(p_merchant_id))
          AND public.admin_has_row_permission('MERCHANT_EDIT', public._merchant_region_id(p_merchant_id))) THEN
    RAISE EXCEPTION 'Outside authorized region';
  END IF;

  -- 1408: a basket that is mid-checkout cannot be stranded by this change. This is the path
  -- the admin screen actually takes - the dialog sends the type through this RPC - so the
  -- guard lives here first and in the type setter second, because a second door with no guard
  -- is how this defect existed at all. Only delivery -> shipping can invalidate a group
  -- (create_order refuses a group containing a shipping store), so only that direction is
  -- refused, and only while the group is inside the freshness window create_order enforces.
  IF p_fulfillment_type = 'shipping' AND v_old.fulfillment_type = 'delivery' THEN
    v_blocked := public._fulfillment_open_baskets(p_merchant_id);
    IF jsonb_array_length(v_blocked) > 0 THEN
      RETURN jsonb_build_object(
        'ok', false,
        'code', 'FULFILLMENT_CHANGE_BLOCKED',
        'fulfillment_type', v_old.fulfillment_type,
        'requested', p_fulfillment_type,
        'blocked', v_blocked);
    END IF;
  END IF;

  UPDATE public.merchants
     SET fulfillment_type  = COALESCE(p_fulfillment_type, fulfillment_type),
         delivery_fee      = public.resolve_base_delivery_fee(p_merchant_id),
         min_order         = CASE WHEN 'min_order' = ANY(v_clear) THEN NULL
                                  ELSE COALESCE(p_min_order, min_order) END,
         delivery_time_min = CASE WHEN 'delivery_time_min' = ANY(v_clear) THEN NULL
                                  ELSE COALESCE(p_delivery_time_min, delivery_time_min) END,
         updated_at        = now()
   WHERE id = p_merchant_id
   RETURNING * INTO v_new;

  IF p_fulfillment_type IS NOT NULL THEN
    PERFORM public.log_admin_action(
      'MERCHANT_FULFILLMENT_TYPE_UPDATE', 'merchants', p_merchant_id::text,
      jsonb_build_object('fulfillment_type', v_old.fulfillment_type),
      jsonb_build_object('fulfillment_type', v_new.fulfillment_type),
      v_reason, NULL);
  END IF;
  IF v_has_policy THEN
    PERFORM public.log_admin_action(
      'MERCHANT_DELIVERY_POLICY_UPDATE', 'merchants', p_merchant_id::text,
      jsonb_build_object('delivery_fee', v_old.delivery_fee, 'min_order', v_old.min_order, 'delivery_time_min', v_old.delivery_time_min),
      jsonb_build_object('delivery_fee', v_new.delivery_fee, 'min_order', v_new.min_order, 'delivery_time_min', v_new.delivery_time_min),
      v_reason, NULL);
  END IF;

  -- The four keys this RPC returned before 1408 are unchanged: the dialog renders them, and
  -- replacing the shape would break a screen to deliver a flag. ok/blocked are added to both
  -- branches so the discriminator does not exist only on the failure side.
  RETURN jsonb_build_object(
    'ok', true,
    'fulfillment_type', v_new.fulfillment_type,
    'delivery_fee', v_new.delivery_fee,
    'min_order', v_new.min_order,
    'delivery_time_min', v_new.delivery_time_min,
    'blocked', '[]'::jsonb);
END;
$function$;
-- --- 1c. the type setter: the second door -------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_set_merchant_fulfillment_type(
  p_merchant_id uuid,
  p_fulfillment_type text,
  p_reason text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_old public.merchants%ROWTYPE;
  v_new public.merchants%ROWTYPE;
  v_blocked jsonb;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authenticated' USING ERRCODE = '28000';
  END IF;
  IF NOT public.admin_has_permission('MERCHANT_EDIT') THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_fulfillment_type IS NULL
     OR p_fulfillment_type NOT IN ('delivery', 'shipping') THEN
    RAISE EXCEPTION 'Invalid fulfillment type';
  END IF;

  SELECT * INTO v_old FROM public.merchants WHERE id = p_merchant_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Merchant not found';
  END IF;
  IF NOT public._admin_write_scope(public._merchant_region_id(p_merchant_id)) THEN
    RAISE EXCEPTION 'Outside authorized region';
  END IF;

  -- 1408: a basket that is mid-checkout cannot be stranded by this change. Going to
  -- 'shipping' is the only direction that invalidates anything - create_order refuses a
  -- group that contains a shipping store - so it is the only direction that can be
  -- refused. The baskets named here are the ones that have started (at least one store
  -- committed) and can still take another store, which is the 30-minute freshness window
  -- create_order enforces on the group.
  IF p_fulfillment_type = 'shipping' AND v_old.fulfillment_type = 'delivery' THEN
    v_blocked := public._fulfillment_open_baskets(p_merchant_id);
    IF jsonb_array_length(v_blocked) > 0 THEN
      RETURN jsonb_build_object(
        'ok', false,
        'code', 'FULFILLMENT_CHANGE_BLOCKED',
        'fulfillment_type', v_old.fulfillment_type,
        'requested', p_fulfillment_type,
        'blocked', v_blocked);
    END IF;
  END IF;

  UPDATE public.merchants
     SET fulfillment_type = p_fulfillment_type,
         updated_at       = now()
   WHERE id = p_merchant_id
   RETURNING * INTO v_new;

  PERFORM public.log_admin_action(
    'MERCHANT_FULFILLMENT_TYPE_UPDATE', 'merchants', p_merchant_id::text,
    jsonb_build_object('fulfillment_type', v_old.fulfillment_type),
    jsonb_build_object('fulfillment_type', v_new.fulfillment_type),
    NULLIF(btrim(p_reason), ''), NULL);

  RETURN jsonb_build_object(
    'ok', true,
    'fulfillment_type', v_new.fulfillment_type,
    'blocked', '[]'::jsonb);
END;
$function$;
-- --- 2. privileges --------------------------------------------------------------------------
REVOKE ALL ON FUNCTION public._fulfillment_open_baskets(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._fulfillment_open_baskets(uuid) TO service_role;
REVOKE ALL ON FUNCTION public.admin_save_merchant_delivery_policy(uuid, text, numeric, numeric, integer, text, text[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_save_merchant_delivery_policy(uuid, text, numeric, numeric, integer, text, text[]) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.admin_set_merchant_fulfillment_type(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_merchant_fulfillment_type(uuid, text, text) TO authenticated, service_role;

-- --- 3. postcheck: the state this file leaves ----------------------------------------------
DO $post$
DECLARE
  v_def text;
BEGIN
  v_def := pg_get_functiondef('public.admin_save_merchant_delivery_policy(uuid,text,numeric,numeric,integer,text,text[])'::regprocedure);
  IF position('FULFILLMENT_CHANGE_BLOCKED' in v_def) = 0 OR position('_fulfillment_open_baskets' in v_def) = 0 THEN
    RAISE EXCEPTION '1408 post: the combined save does not carry the guard';
  END IF;
  IF position('SECURITY DEFINER' in v_def) = 0 THEN
    RAISE EXCEPTION '1408 post: the combined save is no longer SECURITY DEFINER, so 673''s guard would refuse its own UPDATE';
  END IF;
  IF position($q$'delivery_fee', v_new.delivery_fee$q$ in v_def) = 0
     OR position($q$'min_order', v_new.min_order$q$ in v_def) = 0
     OR position($q$'delivery_time_min', v_new.delivery_time_min$q$ in v_def) = 0
     OR position($q$'fulfillment_type', v_new.fulfillment_type$q$ in v_def) = 0 THEN
    RAISE EXCEPTION '1408 post: the combined save lost one of the four keys the dialog renders';
  END IF;
  IF position($q$'ok', true$q$ in v_def) = 0 OR position($q$'ok', false$q$ in v_def) = 0 THEN
    RAISE EXCEPTION '1408 post: ok is not present in both branches of the combined save';
  END IF;

  v_def := pg_get_functiondef('public.admin_set_merchant_fulfillment_type(uuid,text,text)'::regprocedure);
  IF position('FULFILLMENT_CHANGE_BLOCKED' in v_def) = 0 OR position('SECURITY DEFINER' in v_def) = 0 THEN
    RAISE EXCEPTION '1408 post: the setter does not carry the guard as a SECURITY DEFINER function';
  END IF;
  IF position($q$'ok', true$q$ in v_def) = 0 OR position($q$'ok', false$q$ in v_def) = 0 THEN
    RAISE EXCEPTION '1408 post: ok is not present in both branches of the setter';
  END IF;

  IF has_function_privilege('authenticated', 'public._fulfillment_open_baskets(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '1408 post: the helper is executable by authenticated; it is internal';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.admin_set_merchant_fulfillment_type(uuid,text,text)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.admin_save_merchant_delivery_policy(uuid,text,numeric,numeric,integer,text,text[])', 'EXECUTE') THEN
    RAISE EXCEPTION '1408 post: a door lost its authenticated grant';
  END IF;
END
$post$;

NOTIFY pgrst, 'reload schema';
