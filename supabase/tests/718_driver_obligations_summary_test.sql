-- Run after 718. Fixtures rolled back.
-- Verifies:
--   A. the captain reads his own open debts: total counts goods + commission
--      minus a reversal, settled rows are excluded, rows come soonest-due
--      first, earliest-due is the soonest due date;
--   B. a country admin reads the same summary for another captain (617 gate);
--   C. another user is FORBIDDEN, anonymous is UNAUTHENTICATED, an unknown
--      driver id is FORBIDDEN (same as 617: no row matches the gate);
--   D. a captain with no open debts reads zeros and an empty list.
--
-- Country-admin fixtures follow the 617 test: an active admin with a
-- 'descendants' assignment on a country region. Role switches use
-- set_config, the 676 convention (no SET LOCAL ROLE).

BEGIN;

DO $$
DECLARE
  u uuid := gen_random_uuid();
  u2 uuid := gen_random_uuid();
  own uuid := gen_random_uuid();
  other uuid := gen_random_uuid();
  ca uuid := gen_random_uuid();
  d uuid := gen_random_uuid();
  d2 uuid := gen_random_uuid();
  root uuid := gen_random_uuid();
  due1 timestamptz := now() + interval '1 day';
  due2 timestamptz := now() + interval '2 days';
  due3 timestamptz := now() + interval '3 days';
  r jsonb;
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (u, u::text||'@example.invalid'),
    (u2, u2::text||'@example.invalid'),
    (own, own::text||'@example.invalid'),
    (other, other::text||'@example.invalid'),
    (ca, ca::text||'@example.invalid');
  INSERT INTO public.users(id, email, role, account_status) VALUES
    (u, u::text||'@example.invalid', 'delivery', 'active'),
    (u2, u2::text||'@example.invalid', 'delivery', 'active'),
    (own, own::text||'@example.invalid', 'owner', 'active'),
    (other, other::text||'@example.invalid', 'customer', 'active'),
    (ca, ca::text||'@example.invalid', 'admin', 'active')
  ON CONFLICT (id) DO UPDATE SET role = excluded.role,
                                 account_status = excluded.account_status;
  INSERT INTO public.regions(id, code, type, name_ar, name_en)
    VALUES (root, 'ZZ718R', 'country', '718 root', 'zz718 root');
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active)
    VALUES (ca, own, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope)
    VALUES (ca, root, 'descendants');

  INSERT INTO public.drivers(id, user_id, full_name, is_verified, is_online)
    VALUES (d, u, '718 driver', true, true),
           (d2, u2, '718 driver two', true, true);

  INSERT INTO public.driver_obligations
    (id, driver_id, kind, amount, currency, owed_to, status, due_at)
    VALUES
      (gen_random_uuid(), d, 'goods', 100, 'EGP', 'platform', 'open', due1),
      (gen_random_uuid(), d, 'commission', 50, 'EGP', 'platform', 'open', due2),
      (gen_random_uuid(), d, 'reversal', 20, 'EGP', 'platform', 'open', due3),
      (gen_random_uuid(), d, 'goods', 1000, 'EGP', 'merchant', 'settled', due1);

  -- ─── A. own summary ───────────────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  PERFORM set_config('role', 'authenticated', true);
  r := public.get_driver_obligations_summary(d);
  ASSERT r->>'ok' = 'true', format('718 A: expected ok, got %s', r);
  ASSERT (r->>'open_total')::numeric = 130,
    format('718 A: open total must be 100 + 50 - 20, got %s', r);
  ASSERT (r->>'open_count')::int = 3,
    format('718 A: open count must be 3 (settled excluded), got %s', r);
  ASSERT (r->>'earliest_due_at')::timestamptz = due1,
    format('718 A: earliest due must be due1, got %s', r);
  ASSERT r->>'currency' = 'EGP', format('718 A: currency must be EGP, got %s', r);
  ASSERT r->'obligations'->0->>'kind' = 'goods',
    format('718 A: first row must be the soonest-due goods row, got %s', r);
  ASSERT r->'obligations'->1->>'kind' = 'commission',
    format('718 A: second row must be commission, got %s', r);
  ASSERT r->'obligations'->2->>'kind' = 'reversal',
    format('718 A: third row must be the reversal, got %s', r);
  ASSERT jsonb_array_length(r->'obligations') = 3,
    format('718 A: exactly 3 open rows, got %s', r);
  PERFORM set_config('role', 'none', true);

  -- ─── B. country admin reads another captain ───────────────────────────
  PERFORM set_config('request.jwt.claim.sub', ca::text, true);
  PERFORM set_config('role', 'authenticated', true);
  r := public.get_driver_obligations_summary(d);
  ASSERT r->>'ok' = 'true', format('718 B: country admin must read the summary, got %s', r);
  ASSERT (r->>'open_total')::numeric = 130,
    format('718 B: country admin must see the same total, got %s', r);
  PERFORM set_config('role', 'none', true);

  -- ─── C. gates ─────────────────────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', other::text, true);
  PERFORM set_config('role', 'authenticated', true);
  r := public.get_driver_obligations_summary(d);
  ASSERT r->>'code' = 'FORBIDDEN', format('718 C: another user must be FORBIDDEN, got %s', r);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  r := public.get_driver_obligations_summary(d);
  ASSERT r->>'code' = 'UNAUTHENTICATED', format('718 C: anonymous must be UNAUTHENTICATED, got %s', r);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
  r := public.get_driver_obligations_summary(gen_random_uuid());
  ASSERT r->>'code' = 'FORBIDDEN', format('718 C: unknown driver must be FORBIDDEN, got %s', r);
  PERFORM set_config('role', 'none', true);

  -- ─── D. no open debts ─────────────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', u2::text, true);
  PERFORM set_config('role', 'authenticated', true);
  r := public.get_driver_obligations_summary(d2);
  ASSERT r->>'ok' = 'true', format('718 D: expected ok, got %s', r);
  ASSERT (r->>'open_total')::numeric = 0,
    format('718 D: open total must be 0, got %s', r);
  ASSERT (r->>'open_count')::int = 0,
    format('718 D: open count must be 0, got %s', r);
  ASSERT r->>'earliest_due_at' IS NULL,
    format('718 D: earliest due must be null, got %s', r);
  ASSERT r->'obligations' = '[]'::jsonb,
    format('718 D: obligations must be an empty array, got %s', r);
  PERFORM set_config('role', 'none', true);
END $$;

ROLLBACK;
