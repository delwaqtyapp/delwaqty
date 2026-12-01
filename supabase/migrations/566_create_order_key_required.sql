-- 566: create_order refuses a NULL or empty idempotency key.
--
-- Without a key the advisory-lock + replay path is skipped, so a retried
-- checkout (double tap, lost response) creates a second order and takes the
-- stock and coupon twice. The only app path (checkout_page via
-- OrderRepository.createOrder) always sends 'checkout-<cart id>', and
-- create_order_idempotent forwards its own key, so no current caller is
-- affected. New rule: NULL or blank key -> exception INVALID_IDEMPOTENCY_KEY,
-- raised before any other work.
--
-- Method: the live function text is patched in place (pg_get_functiondef),
-- inserting one guard before the F4a delivery-location check. This keeps
-- every other line of the prod body (including the 550 search_path) exactly
-- as it is. A0 requires the anchor exactly once and the guard absent.

DO $do$
DECLARE
  v_oid oid := 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text)'::regprocedure;
  v_def text := pg_get_functiondef(v_oid);
  v_anchor text := E'  -- F4a: an order without delivery coordinates';
  v_guard text := $g$  -- 566: a key is mandatory (retry safety)
  if p_idempotency_key is null or btrim(p_idempotency_key) = '' then
    raise exception 'INVALID_IDEMPOTENCY_KEY';
  end if;

$g$;
BEGIN
  IF position('566: a key is mandatory' in v_def) > 0 THEN
    RAISE NOTICE '566: already applied';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '566 A0: create_order anchor not found exactly once (body drifted); md5(prosrc)=%',
      md5((SELECT prosrc FROM pg_proc WHERE oid = v_oid));
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = v_oid) THEN
    RAISE EXCEPTION '566 A0: create_order is not SECURITY DEFINER';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_guard || v_anchor);
  IF position('566: a key is mandatory' in pg_get_functiondef(v_oid)) = 0 THEN
    RAISE EXCEPTION '566: patch did not land';
  END IF;
  -- grants survive CREATE OR REPLACE; verify the posture did not move
  IF has_function_privilege('anon', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '566: anon can execute create_order';
  END IF;
  IF NOT has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '566: authenticated lost create_order';
  END IF;
END $do$;
