-- 1124 stub schema: the minimum request_refund touches, and nothing else.
--
-- This is NOT a migration. It exists so the handoff refusal can be proven
-- without a full h435_template clone: request_refund reads orders, writes
-- refund_requests and calls write_audit, and the proof needs no other table.
-- Column names and types are the ones the real bodies read, so the same SQL
-- text runs here and in a real database.

-- Roles are cluster-wide, not per-database, so this must be idempotent for
-- the second and third arm of the harness.
DO $roles$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon NOLOGIN; END IF;
END $roles$;

CREATE SCHEMA IF NOT EXISTS auth;
CREATE OR REPLACE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $f$
  SELECT coalesce(nullif(current_setting('request.jwt.claim.sub', true), ''),
                  nullif(current_setting('request.jwt.claims', true)::jsonb ->> 'sub', ''))::uuid
$f$;

CREATE TABLE public.orders (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL,
  merchant_id uuid,
  status text NOT NULL DEFAULT 'pending',
  payment_status text NOT NULL DEFAULT 'pending',
  subtotal numeric(10,2) NOT NULL DEFAULT 0,
  total_amount numeric(10,2) NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  delivery_code text,
  delivery_code_used_at timestamptz
);

CREATE TABLE public.refund_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL REFERENCES public.orders(id),
  user_id uuid NOT NULL,
  amount numeric(10,2) NOT NULL,
  reason_code text NOT NULL,
  details text,
  status text NOT NULL DEFAULT 'pending',
  created_at timestamptz NOT NULL DEFAULT now()
);

-- 457's one-live-request-per-order index, same predicate.
CREATE UNIQUE INDEX refund_requests_one_live_per_order
  ON public.refund_requests (order_id) WHERE status IN ('pending','approved');

CREATE TABLE public.audit_log (
  id bigserial PRIMARY KEY,
  action text,
  table_name text,
  row_id text,
  details jsonb,
  at timestamptz NOT NULL DEFAULT now()
);

CREATE OR REPLACE FUNCTION public.write_audit(p_action text, p_table text, p_row text, p_details jsonb)
 RETURNS void LANGUAGE sql AS $f$
  INSERT INTO public.audit_log (action, table_name, row_id, details)
  VALUES (p_action, p_table, p_row, p_details)
$f$;

GRANT USAGE ON SCHEMA public TO authenticated, anon;
