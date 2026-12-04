-- Run after 710. Fixtures rolled back.
-- Verifies (ADM-003):
--   A. list_region_topup_requests runs for an admin instead of raising
--      42803 (the error fired at analysis time, so even an empty table
--      proves the fix: before 710 this call raised);
--   B. the ORDER BY really moved INSIDE jsonb_agg (the definition must
--      carry "ORDER BY t.created_at DESC)" and must not carry the outer
--      ORDER BY line any more) — guards against a "fix" that merely
--      deletes the ordering;
--   C. a non-admin still gets NULL (the gate is untouched).
--
-- No topup_requests rows are inserted: the fixture for a full row
-- (account FK, status, currency) is not pinned in this session, and
-- the 42803 fires with zero rows, so the empty-table call is the exact
-- regression for the reported crash. A row-ordering check belongs with
-- a real topup fixture.

BEGIN;

DO $$
DECLARE
  a1 uuid := gen_random_uuid();
  c1 uuid := gen_random_uuid();
  o  uuid := gen_random_uuid();
  v_result jsonb;
  v_def text;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (o,o::text||'@x.invalid'),(a1,a1::text||'@x.invalid'),
    (c1,c1::text||'@x.invalid');
  INSERT INTO public.users(id,email,role,account_status) VALUES
    (o,  o::text||'@x.invalid',  'owner',    'active'),
    (a1, a1::text||'@x.invalid', 'admin',    'active'),
    (c1, c1::text||'@x.invalid', 'customer', 'active')
  ON CONFLICT (id) DO UPDATE SET role = excluded.role,
                                 account_status = excluded.account_status;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES
    (a1, o, true);

  -- ─── A. admin call runs (was 42803) ───────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', a1::text, true);
  v_result := public.list_region_topup_requests(NULL);
  ASSERT v_result IS NOT NULL AND v_result->>'requests' IS NOT NULL,
    format('710 A: unexpected result %s', v_result);
  ASSERT v_result->'requests' = '[]'::jsonb,
    format('710 A: expected an empty list, got %s', v_result);

  -- ─── B. the ORDER BY is inside jsonb_agg ─────────────────────────────
  v_def := pg_get_functiondef('public.list_region_topup_requests(text)'::regprocedure);
  ASSERT position('ORDER BY t.created_at DESC)' in v_def) > 0,
    '710 B: ORDER BY is not inside jsonb_agg';
  ASSERT position('ORDER BY t.created_at DESC' || chr(10) || '  ), ' in v_def) = 0,
    '710 B: the outer ORDER BY is still there';

  -- ─── C. non-admin still gets NULL ─────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', c1::text, true);
  v_result := public.list_region_topup_requests(NULL);
  ASSERT v_result IS NULL, format('710 C: non-admin must get NULL, got %s', v_result);

  PERFORM set_config('request.jwt.claim.sub', '', true);
END $$;

ROLLBACK;
