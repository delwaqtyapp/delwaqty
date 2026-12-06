-- Slice test of the dispute path. Real 912 function text AND the real permission and scope
-- helpers (d_real.sql: has_financial_permission, _admin_scope_allows, _is_active_admin_uid,
-- is_admin, _admin_covers_region, _is_owner_uid). Stubbed: the tables (only the columns
-- these functions read), auth.uid() (a session setting), write_audit.
-- account_status is not decoration: _is_active_admin_uid requires 'active', so a
-- fixture without it cannot tell an active admin from a restricted one.
CREATE TABLE public.users(id uuid PRIMARY KEY, role text, region_id uuid, account_status text);
CREATE TABLE public.regions(id uuid PRIMARY KEY, parent_region_id uuid);
CREATE TABLE public.admin_management(admin_id uuid, is_active boolean);
CREATE TABLE public.admin_region_assignments(admin_id uuid, region_id uuid, scope text DEFAULT 'descendants');
CREATE TABLE public.orders(id uuid PRIMARY KEY, user_id uuid, merchant_id uuid);
CREATE TABLE public.merchants(id uuid PRIMARY KEY, owner_user_id uuid);
CREATE TABLE public.notifications(id uuid DEFAULT gen_random_uuid(), user_id uuid, title text, body text, type text, data jsonb, send_push boolean);
CREATE TABLE public.financial_permissions(user_id uuid, permission text, revoked_at timestamptz);
CREATE TABLE public.delivery_incidents(id uuid DEFAULT gen_random_uuid() PRIMARY KEY, order_id uuid, kind text, status text, refusal_reason_code text, merchant_disputed_at timestamptz, merchant_dispute_note text, created_at timestamptz DEFAULT now());
CREATE TABLE public.merchant_commission_ledger(id bigserial, merchant_id uuid, kind text, order_id uuid, amount numeric, created_at timestamptz DEFAULT now());
CREATE TABLE public.customer_delivery_debts(id uuid DEFAULT gen_random_uuid(), user_id uuid, order_id uuid, amount numeric, status text DEFAULT 'open', created_at timestamptz DEFAULT now());
CREATE TABLE public.order_direct_payments(order_id uuid, state text, confirm_deadline timestamptz);
CREATE SCHEMA IF NOT EXISTS auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT nullif(current_setting('t.uid', true),'')::uuid $$;
CREATE FUNCTION public.write_audit(a text, b text, c text, d jsonb) RETURNS void LANGUAGE sql AS $$ SELECT 1 $$;
