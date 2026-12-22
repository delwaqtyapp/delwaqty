-- Run after 592, 673, 969 and 1014. Synthetic fixtures, rolled back.
--   A. one signature only (the 6-arg one is gone), and the gates on it.
--   B. an explicit clear lands and leaves the other two fields alone.
--   C. a set and a clear in the same call both land.
--   D. a clear combined with an out-of-range value applies nothing at all.
--   E. an unknown or null name in the clear list is refused, not ignored.
--   F. clearing and setting the same field is refused.
--   G. a customer is refused, and an empty clear list is still 'Nothing to change'.
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub',u,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;
CREATE FUNCTION pg_temp.no_user() RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', '', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
END $f$;
CREATE FUNCTION pg_temp.assert_ctx(u uuid, r text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  IF auth.uid() IS DISTINCT FROM u THEN RAISE EXCEPTION 'harness: auth.uid() is %, expected %', auth.uid(), u; END IF;
  IF current_user <> r THEN RAISE EXCEPTION 'harness: current_user is %, expected %', current_user, r; END IF;
END $f$;

CREATE TEMP TABLE tnnn AS SELECT gen_random_uuid() AS owner_id, gen_random_uuid() AS plain_id, gen_random_uuid() AS m_id;
GRANT SELECT ON tnnn TO PUBLIC;
INSERT INTO auth.users(id,email,raw_user_meta_data)
SELECT owner_id,'zznnn-owner@example.invalid','{"user_type":"owner"}'::jsonb FROM tnnn UNION ALL
SELECT plain_id,'zznnn-plain@example.invalid','{"user_type":"customer"}'::jsonb FROM tnnn;
UPDATE public.users SET role='owner',user_type='owner',verification_status='approved' WHERE id=(SELECT owner_id FROM tnnn);
INSERT INTO public.merchants(id,owner_user_id,name,email,phone,type,status,is_open,delivery_fee,min_order,delivery_time_min,rating,fulfillment_type)
SELECT m_id,plain_id,'zznnn','zznnnm@example.invalid','000','grocery','active',true,15,0,30,5,'delivery' FROM tnnn;

-- A: exactly one signature, and the same gate on it as 969 had
DO $t$
BEGIN
  ASSERT to_regprocedure('public.admin_save_merchant_delivery_policy(uuid,text,numeric,numeric,integer,text)') IS NULL,
    'A: the 6-arg signature still exists, so a named call has two candidates';
  ASSERT to_regprocedure('public.admin_save_merchant_delivery_policy(uuid,text,numeric,numeric,integer,text,text[])') IS NOT NULL,
    'A: the 7-arg signature is missing';
  ASSERT NOT has_function_privilege('anon','public.admin_save_merchant_delivery_policy(uuid,text,numeric,numeric,integer,text,text[])','EXECUTE'),
    'A: anon cannot execute';
  ASSERT has_function_privilege('authenticated','public.admin_save_merchant_delivery_policy(uuid,text,numeric,numeric,integer,text,text[])','EXECUTE'),
    'A: authenticated can execute';
END $t$;

SET LOCAL ROLE authenticated;

-- B: a clear on its own lands, and the other two fields keep their values
DO $t$
DECLARE t record; r jsonb;
BEGIN
  SELECT * INTO t FROM tnnn;
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM pg_temp.assert_ctx(t.owner_id, 'authenticated');
  r := public.admin_save_merchant_delivery_policy(t.m_id, NULL::text, NULL::numeric, NULL::numeric, NULL::integer, 'zznnn clear min', ARRAY['min_order']::text[]);
  ASSERT r->>'min_order' IS NULL, 'B: the return value still carries a min_order';
  ASSERT (r->>'delivery_fee')::numeric = 15 AND (r->>'delivery_time_min')::int = 30,
    'B: the clear disturbed the other two fields';
END $t$;

-- C: a set and a clear in the same call
DO $t$
DECLARE t record; r jsonb;
BEGIN
  SELECT * INTO t FROM tnnn;
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM pg_temp.assert_ctx(t.owner_id, 'authenticated');
  r := public.admin_save_merchant_delivery_policy(t.m_id, NULL::text, NULL::numeric, 25::numeric, NULL::integer, 'zznnn set min clear time', ARRAY['delivery_time_min']::text[]);
  ASSERT (r->>'delivery_fee')::numeric = 15, 'C: the fee moved off the platform price';
  ASSERT r->>'delivery_time_min' IS NULL, 'C: the time was not cleared';
  ASSERT (r->>'min_order')::numeric = 25, 'C: the min_order did not land';
END $t$;

RESET ROLE;
SELECT pg_temp.no_user();
DO $t$
BEGIN
  ASSERT EXISTS(SELECT 1 FROM public.merchants m, tnnn t WHERE m.id=t.m_id
    AND m.delivery_fee=15 AND m.min_order=25 AND m.delivery_time_min IS NULL),
    'B/C: the stored row is not what the two saves returned';
  ASSERT (SELECT count(*) FROM public.audit_log a, tnnn t WHERE a.resource_id=t.m_id::text
    AND a.action='MERCHANT_DELIVERY_POLICY_UPDATE') = 2, 'B/C: expected two policy audit rows';
END $t$;

SET LOCAL ROLE authenticated;
-- D: a clear combined with an out-of-range value applies nothing at all
DO $t$
DECLARE t record;
BEGIN
  SELECT * INTO t FROM tnnn;
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM pg_temp.assert_ctx(t.owner_id, 'authenticated');
  BEGIN
    PERFORM public.admin_save_merchant_delivery_policy(t.m_id, NULL::text, 501::numeric, NULL::numeric, NULL::integer, 'zznnn bad fee', ARRAY['min_order']::text[]);
    RAISE EXCEPTION 'ZZ1014 D: an out-of-range fee with a clear was accepted';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'DELIVERY_FEE_FIXED%' THEN RAISE EXCEPTION 'D: wrong refusal: % (%)', SQLERRM, SQLSTATE; END IF;
  END;
END $t$;

-- E: an unknown name, and a null element, are refused rather than ignored
DO $t$
DECLARE t record;
BEGIN
  SELECT * INTO t FROM tnnn;
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM pg_temp.assert_ctx(t.owner_id, 'authenticated');
  BEGIN
    PERFORM public.admin_save_merchant_delivery_policy(t.m_id, NULL::text, NULL::numeric, NULL::numeric, NULL::integer, NULL::text, ARRAY['rating']::text[]);
    RAISE EXCEPTION 'ZZ1014 E: an unknown clear name was accepted';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'Unknown clear field(s): rating' THEN RAISE EXCEPTION 'E: wrong refusal for rating: % (%)', SQLERRM, SQLSTATE; END IF;
  END;
  BEGIN
    PERFORM public.admin_save_merchant_delivery_policy(t.m_id, NULL::text, NULL::numeric, NULL::numeric, NULL::integer, NULL::text, ARRAY[NULL]::text[]);
    RAISE EXCEPTION 'ZZ1014 E: a null clear name was accepted';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'Unknown clear field(s): <null>' THEN RAISE EXCEPTION 'E: wrong refusal for a null name: % (%)', SQLERRM, SQLSTATE; END IF;
  END;
END $t$;

-- F: clearing and setting the same field in one call
DO $t$
DECLARE t record;
BEGIN
  SELECT * INTO t FROM tnnn;
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM pg_temp.assert_ctx(t.owner_id, 'authenticated');
  BEGIN
    PERFORM public.admin_save_merchant_delivery_policy(t.m_id, NULL::text, 10::numeric, NULL::numeric, NULL::integer, NULL::text, ARRAY['delivery_fee']::text[]);
    RAISE EXCEPTION 'ZZ1014 F: a clear and a value for the same field was accepted';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'A field cannot be cleared and set in the same save' THEN RAISE EXCEPTION 'F: wrong refusal: % (%)', SQLERRM, SQLSTATE; END IF;
  END;
END $t$;

-- G: an empty clear list is still nothing to change
DO $t$
DECLARE t record;
BEGIN
  SELECT * INTO t FROM tnnn;
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM pg_temp.assert_ctx(t.owner_id, 'authenticated');
  BEGIN
    PERFORM public.admin_save_merchant_delivery_policy(t.m_id, NULL::text, NULL::numeric, NULL::numeric, NULL::integer, 'only a reason', '{}'::text[]);
    RAISE EXCEPTION 'ZZ1014 G: a lone reason with an empty clear list was accepted';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'Nothing to change' THEN RAISE EXCEPTION 'G: wrong refusal: % (%)', SQLERRM, SQLSTATE; END IF;
  END;
END $t$;

-- G2: a customer is refused
DO $t$
DECLARE t record;
BEGIN
  SELECT * INTO t FROM tnnn;
  PERFORM pg_temp.as_user(t.plain_id);
  PERFORM pg_temp.assert_ctx(t.plain_id, 'authenticated');
  BEGIN
    PERFORM public.admin_save_merchant_delivery_policy(t.m_id, NULL::text, NULL::numeric, NULL::numeric, NULL::integer, NULL::text, ARRAY['min_order']::text[]);
    RAISE EXCEPTION 'ZZ1014 G2: a customer was allowed to clear a field';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'Not authorized' THEN RAISE EXCEPTION 'G2: wrong refusal: % (%)', SQLERRM, SQLSTATE; END IF;
  END;
END $t$;

RESET ROLE;
SELECT pg_temp.no_user();
DO $t$
BEGIN
  ASSERT EXISTS(SELECT 1 FROM public.merchants m, tnnn t WHERE m.id=t.m_id
    AND m.delivery_fee=15 AND m.min_order=25 AND m.delivery_time_min IS NULL),
    'D/E/F/G: a refused call changed the merchant';
  ASSERT (SELECT count(*) FROM public.audit_log a, tnnn t WHERE a.resource_id=t.m_id::text
    AND a.action IN ('MERCHANT_FULFILLMENT_TYPE_UPDATE','MERCHANT_DELIVERY_POLICY_UPDATE')) = 2,
    'D/E/F/G: a refused call left an audit row';
END $t$;
SELECT 'PASS1014: the delivery-policy save can clear a field, and only the fields it names' result;
