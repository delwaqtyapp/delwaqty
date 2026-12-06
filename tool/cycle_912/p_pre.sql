-- 970 stage: the REAL 970 migration file and the REAL wallet_pay (601) and _ensure_wallet, on stub tables
-- (only the columns read), without the 410 ledger-guard triggers. auth.uid() is a session setting.
CREATE ROLE anon NOLOGIN; CREATE ROLE authenticated NOLOGIN;
CREATE TABLE public.wallets(id uuid DEFAULT gen_random_uuid() PRIMARY KEY, user_id uuid UNIQUE, balance numeric(10,2) DEFAULT 0 NOT NULL, currency text DEFAULT 'EGP', updated_at timestamptz DEFAULT now());
CREATE TABLE public.wallet_transactions(id uuid DEFAULT gen_random_uuid() PRIMARY KEY, wallet_id uuid, type text NOT NULL, amount numeric(10,2) NOT NULL, reference_type text, reference_id uuid, description text, balance_after numeric(10,2) NOT NULL, created_at timestamptz DEFAULT now(), user_id uuid);
CREATE TABLE public.customer_delivery_debts(id uuid DEFAULT gen_random_uuid() PRIMARY KEY, user_id uuid, order_id uuid, amount numeric(10,2), status text DEFAULT 'open', settled_at timestamptz, settled_by uuid, settle_reference text, settle_note text, created_at timestamptz DEFAULT now());
CREATE TABLE public.notifications(id uuid DEFAULT gen_random_uuid(), user_id uuid, title text, body text, type text, data jsonb, send_push boolean);
CREATE SCHEMA IF NOT EXISTS auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT nullif(current_setting('t.uid', true),'')::uuid $$;
CREATE FUNCTION public.write_audit(a text, b text, c text, d jsonb) RETURNS void LANGUAGE sql AS $$ SELECT 1 $$;
