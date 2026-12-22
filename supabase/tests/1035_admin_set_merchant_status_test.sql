-- Run after 592, 673, 969 and 1035. Synthetic fixtures, rolled back.
--   A. the function exists and its execute grants are right.
--   B. the reason it exists: as an admin, a direct UPDATE of a PENDING merchant
--      matches zero rows with no error, and the RPC changes it.
--   C. the one-way trap: suspend works through the RPC, the direct path then
--      cannot bring the row back, and the RPC can.
--   D. a status outside the check constraint is refused by name, nothing changes.
--   E. a customer is refused.
--   F. setting the status it already has is a no-op with no audit row.
--   G. the 673 guard still refuses a direct status write by a non-admin owner.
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

CREATE TEMP TABLE tnnnn AS
SELECT gen_random_uuid() AS owner_id, gen_random_uuid() AS plain_id,
       gen_random_uuid() AS m_pending, gen_random_uuid() AS m_active;
GRANT SELECT ON tnnnn TO PUBLIC;
INSERT INTO auth.users(id,email,raw_user_meta_data)
SELECT owner_id,'zznnnn-owner@example.invalid','{"user_type":"owner"}'::jsonb FROM tnnnn UNION ALL
SELECT plain_id,'zznnnn-plain@example.invalid','{"user_type":"customer"}'::jsonb FROM tnnnn;
UPDATE public.users SET role='owner',user_type='owner',verification_status='approved' WHERE id=(SELECT owner_id FROM tnnnn);
INSERT INTO public.merchants(id,owner_user_id,name,email,phone,type,status,is_open,delivery_fee,min_order,delivery_time_min,rating,fulfillment_type)
SELECT m_pending,plain_id,'zznnnn pending','zznnnn1@example.invalid','000','grocery','pending',false,15,0,30,5,'delivery' FROM tnnnn UNION ALL
SELECT m_active, plain_id,'zznnnn active', 'zznnnn2@example.invalid','000','grocery','active', true, 15,0,30,5,'delivery' FROM tnnnn;

-- A: grants
DO $t$
BEGIN
  ASSERT to_regprocedure('public.admin_set_merchant_status(uuid,text,text)') IS NOT NULL, 'A: function missing';
  ASSERT NOT has_function_privilege('anon','public.admin_set_merchant_status(uuid,text,text)','EXECUTE'), 'A: anon cannot execute';
  ASSERT has_function_privilege('authenticated','public.admin_set_merchant_status(uuid,text,text)','EXECUTE'), 'A: authenticated can execute';
END $t$;

SET LOCAL ROLE authenticated;

-- B: the direct path cannot see the pending row at all, and the RPC can
DO $t$
DECLARE t record; n int; r jsonb;
BEGIN
  SELECT * INTO t FROM tnnnn;
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM pg_temp.assert_ctx(t.owner_id, 'authenticated');

  UPDATE public.merchants SET status='active' WHERE id=t.m_pending;
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, format('B: harness assumption broken - the direct update matched %s rows, so the RLS reason for this RPC no longer holds', n);

  r := public.admin_set_merchant_status(t.m_pending, 'active', 'zznnnn approve');
  ASSERT r->>'status' = 'active' AND (r->>'changed')::boolean, 'B: the RPC did not report the change';
END $t$;

-- C: suspend through the RPC, then the direct path cannot undo it, then the RPC can
DO $t$
DECLARE t record; n int; r jsonb;
BEGIN
  SELECT * INTO t FROM tnnnn;
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM pg_temp.assert_ctx(t.owner_id, 'authenticated');

  r := public.admin_set_merchant_status(t.m_active, 'suspended', 'zznnnn suspend');
  ASSERT r->>'status' = 'suspended', 'C: suspend did not land';

  UPDATE public.merchants SET status='active' WHERE id=t.m_active;
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, format('C: the direct update matched %s rows on a suspended merchant', n);

  r := public.admin_set_merchant_status(t.m_active, 'active', 'zznnnn reinstate');
  ASSERT r->>'status' = 'active' AND (r->>'changed')::boolean, 'C: reinstate did not land';
END $t$;

-- D: a status the schema does not model is refused by name
DO $t$
DECLARE t record;
BEGIN
  SELECT * INTO t FROM tnnnn;
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM pg_temp.assert_ctx(t.owner_id, 'authenticated');
  BEGIN
    PERFORM public.admin_set_merchant_status(t.m_pending, 'verified', 'zznnnn bad status');
    RAISE EXCEPTION 'ZZ1035 D: verified was accepted';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'Invalid merchant status: verified' THEN
      RAISE EXCEPTION 'D: wrong refusal: % (%)', SQLERRM, SQLSTATE;
    END IF;
  END;
END $t$;

-- E: a customer is refused
DO $t$
DECLARE t record;
BEGIN
  SELECT * INTO t FROM tnnnn;
  PERFORM pg_temp.as_user(t.plain_id);
  PERFORM pg_temp.assert_ctx(t.plain_id, 'authenticated');
  BEGIN
    PERFORM public.admin_set_merchant_status(t.m_active, 'suspended', 'zznnnn customer');
    RAISE EXCEPTION 'ZZ1035 E: a customer changed a status';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'Not authorized' THEN RAISE EXCEPTION 'E: wrong refusal: % (%)', SQLERRM, SQLSTATE; END IF;
  END;
END $t$;

-- F: setting the status it already has writes nothing
DO $t$
DECLARE t record; r jsonb;
BEGIN
  SELECT * INTO t FROM tnnnn;
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM pg_temp.assert_ctx(t.owner_id, 'authenticated');
  r := public.admin_set_merchant_status(t.m_active, 'active', 'zznnnn no change');
  ASSERT r->>'status' = 'active' AND NOT (r->>'changed')::boolean, 'F: a no-op reported a change';
END $t$;

-- G: the 673 guard still refuses the owner's own direct write
DO $t$
DECLARE t record;
BEGIN
  SELECT * INTO t FROM tnnnn;
  PERFORM pg_temp.as_user(t.plain_id);
  PERFORM pg_temp.assert_ctx(t.plain_id, 'authenticated');
  BEGIN
    -- 1035: this must write a status the row does not already have. m_active is
    -- 'active' by now, and the 673 guard raises only on
    -- NEW.status IS DISTINCT FROM OLD.status, so writing 'active' here is a no-op
    -- that no guard can see - which is what this case did before, and why it
    -- failed on its own RAISE instead of the guard's.
    UPDATE public.merchants SET status='suspended' WHERE id=t.m_active;
    RAISE EXCEPTION 'ZZ1035 G: the owner changed status directly';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'status is managed by the admin RPCs' THEN
      RAISE EXCEPTION 'G: wrong refusal: % (%)', SQLERRM, SQLSTATE;
    END IF;
  END;
END $t$;

RESET ROLE;
SELECT pg_temp.no_user();
DO $t$
BEGIN
  ASSERT EXISTS(SELECT 1 FROM public.merchants m, tnnnn t WHERE m.id=t.m_pending AND m.status='active'),
    'B: the pending merchant is not active after the RPC';
  ASSERT EXISTS(SELECT 1 FROM public.merchants m, tnnnn t WHERE m.id=t.m_active AND m.status='active'),
    'C: the suspended merchant was not reinstated';
  -- B, C and C-again changed something; D, E, F and G did not.
  ASSERT (SELECT count(*) FROM public.audit_log a, tnnnn t WHERE a.resource_id=t.m_pending::text
    AND a.action='MERCHANT_STATUS_UPDATE') = 1, 'B/D: expected one audit row for the pending merchant';
  ASSERT (SELECT count(*) FROM public.audit_log a, tnnnn t WHERE a.resource_id=t.m_active::text
    AND a.action='MERCHANT_STATUS_UPDATE') = 2, 'C/E/F: expected two audit rows for the active merchant (suspend, reinstate)';
END $t$;
SELECT 'PASS1035: an admin can move a merchant through every status, and a refusal is loud' result;
