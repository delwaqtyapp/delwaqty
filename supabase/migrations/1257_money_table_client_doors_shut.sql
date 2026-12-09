-- 1257: two client doors on money tables that the product never uses, shut.
--
-- Read at master `661cb98739f0ff925b62b106c65b662f9572a098`; tip 1256. Production reads cited below
-- were taken 2026-12-09 10:41-10:44 EET, project bttnlkmwhorjamzemwda, read-only.
--
-- WHAT WAS FOUND. A read of the policies on the 20 money tables returned 26 policies, every one
-- applying to `authenticated` and none to `anon`. Two of them grant a capability no client uses and
-- no trigger bounds:
--
--   1. `platform_settlements`, policy `settlements_admin_insert`, last word at
--      367_admin_policy_sweep_stage2.sql:105: WITH CHECK (admin_id = auth.uid() AND
--      _is_country_admin_uid(auth.uid())). Nothing else bounds the row - no INSERT trigger - so
--      `amount`, `status` and `region_id` are whatever the inserter writes. A country admin can
--      insert `status = 'approved'` directly and skip the submit-then-review path that
--      `submit_settlement_request` enforces, and outstanding is computed as collected minus the SUM
--      of approved settlements: a forged approved row masks a shortfall in the platform's own cash
--      accounting. Reach today is the owner's account plus the `+sim-customer` simulation account,
--      which is what makes this a door to shut rather than an incident.
--
--   2. `pos_sales`, policy `pos_sales_admin`, FOR ALL TO authenticated on
--      _admin_write_scope(_merchant_region_id(merchant_id)). `pos_sales` has no triggers at all, so
--      every in-scope admin holds DELETE on it. Production rows are voided, never deleted, and no
--      client writes the table directly.
--
-- WHAT THIS DOES. Shuts both, and nothing else:
--   * platform_settlements: REVOKE INSERT, UPDATE, DELETE and TRUNCATE FROM authenticated and anon,
--     and drop the policy.
--     Neither client uses the door; the admin screen selects and submits through the RPC.
--   * pos_sales: REVOKE INSERT, UPDATE, DELETE and TRUNCATE FROM authenticated and anon, and replace
--     `pos_sales_admin`
--     with a FOR SELECT policy carrying the same USING expression. The writes go through the definer
--     RPCs (`pos_create_sale` and the void paths), so nothing in the product loses a path - but if an
--     admin tool ever needs a write on the table directly, that is a GRANT someone makes on purpose,
--     with a name and a reason attached.
--
--     The three verbs are revoked rather than left to the policy, and that is deliberate. The old
--     policy was FOR ALL, so it was what allowed the client role's INSERT and UPDATE: closing them by
--     replacing the policy with a FOR SELECT one closes them only for as long as nobody adds a
--     FOR UPDATE or FOR ALL policy back. A revoke has to be undone on purpose. A verb held shut by the
--     absence of a policy is a verb waiting for the next person to write one, and the postcheck would
--     keep passing while it reopened.
--
-- WHY ANON AS WELL, AND WHY TRUNCATE. Both tables also grant `anon` every write verb the client role
-- had - INSERT, UPDATE, DELETE and TRUNCATE (000_baseline.sql:22288-22316, 22318-22346) - and the
-- first cut of this file revoked from `authenticated` only. That leaves the defect this file exists
-- to close standing one role wider, and refused today only because no policy on either table is a
-- write policy for anon. That is the argument three paragraphs up, applied to the role the shipped
-- key reaches: a verb held shut by the absence of a policy is a verb waiting for the next person to
-- write one. The revokes below name both roles and the postcheck asserts both, so the title is true
-- for both.
--
-- TRUNCATE is revoked for the reason it is held, not for a reachable exploit. Row-level security does
-- not apply to TRUNCATE at all - no policy can bound it, so the grant is the whole protection - and
-- PostgREST does not issue it, which makes it unreachable through the API today. "Not reachable
-- today" is the sentence that stops being true the day a route or a definer function takes a verb
-- from its caller. It was held for no reason, and it is taken away for that reason.
--
-- RECORDED, NOT FIXED: anon also holds MAINTAIN, REFERENCES and TRIGGER on both tables. None of the
-- three writes a row - MAINTAIN covers VACUUM, ANALYZE, REINDEX and CLUSTER, REFERENCES lets a role
-- create a foreign key pointing at the table, TRIGGER lets it create a trigger on it - so they sit
-- outside this file's subject. They are named so the next reader does not have to rediscover them.
--
-- RECORDED, NOT FIXED: `orders_update_merchant_owner` (UPDATE on public.orders, USING and WITH CHECK
-- `(user_id = auth.uid()) OR _is_merchant_owner_only(merchant_id)`) reads as though `merchant_id`
-- were client-writable, and it is not: `orders_guard_sensitive` is a BEFORE UPDATE trigger since
-- 000_baseline.sql:19480, last defined at 556_public_table_select_revokes.sql:240, and for
-- `authenticated` and `anon` it raises unless only `status` and `updated_at` differ. So the WITH
-- CHECK can only ever see the merchant the row already had. **The whole protection is that one
-- trigger and its freeze list, and the policy is written as if the column were writable - any edit
-- to that list reopens this silently.** That is why the sentence is here rather than a change: the
-- fix would rewrite a working path (the merchant kitchen updates status through this door) to close
-- a hole a trigger already closes.
--
-- NOT THIS FILE'S BUSINESS, recorded because it was found in the same read: the platform's only
-- superuser is `supabase_admin`, `pg_auth_members` holds no member of it, and `postgres` is not a
-- superuser. The `supabase_admin` table-default block at 000_baseline.sql:25373-25409 reads as
-- though it grants anon and authenticated INSERT, UPDATE, DELETE and TRUNCATE on new tables, and it
-- does not: every line is DO $$ BEGIN EXECUTE 'ALTER DEFAULT PRIVILEGES ...'; EXCEPTION WHEN
-- insufficient_privilege THEN NULL; END $$, so wherever the applier is not `supabase_admin` the
-- block is inert and grants nothing. The defaults that did leave new tables write-open are the
-- stock init defaults for the postgres role, and the file that rewrites them is
-- 667_default_privileges_and_write_sweep.sql.
--
-- REVERSIBLE: both revokes are restorable with GRANT and the dropped policy is restorable from its
-- definition quoted above. The rollback is a file, not a copy of this header:
-- supabase/rollback/1257_money_table_client_doors_shut_rollback.sql. No data changes, no object is
-- created.

DO $door$
DECLARE
  v_grants text;
BEGIN
  -- platform_settlements: the door out of the client role entirely.
  EXECUTE 'REVOKE INSERT, UPDATE, DELETE ON public.platform_settlements FROM authenticated, anon';
  EXECUTE 'REVOKE TRUNCATE ON public.platform_settlements FROM authenticated, anon';
  EXECUTE 'DROP POLICY IF EXISTS settlements_admin_insert ON public.platform_settlements';

  -- pos_sales: DELETE out, and the FOR ALL policy replaced by the SELECT half of it.
  EXECUTE 'REVOKE INSERT, UPDATE, DELETE ON public.pos_sales FROM authenticated, anon';
  EXECUTE 'REVOKE TRUNCATE ON public.pos_sales FROM authenticated, anon';
  EXECUTE 'DROP POLICY IF EXISTS pos_sales_admin ON public.pos_sales';
  EXECUTE 'CREATE POLICY pos_sales_admin ON public.pos_sales FOR SELECT TO authenticated USING (_admin_write_scope(_merchant_region_id(merchant_id)))';

  -- The 471 policy pin. This file changes pos_sales's access surface twice - the DELETE revoke and
  -- the policy swap - so its pin has to be retaken here, or every later migration and every pgTAP
  -- file that calls cashier_policy_pin_drift() reports pos_sales. A pin that says "the access
  -- surface changed" when what changed is this reviewed file turns a guard into noise, and the next
  -- real drift gets read as the same noise. 757:222 is the same pattern. pos_sales is the whole
  -- list: platform_settlements is this file's other table and it holds no 471 pin.
  INSERT INTO public.cashier_policy_pins(table_name, pin)
  VALUES ('pos_sales', public._cashier_policy_set_md5('pos_sales'))
  ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();

  -- Postcheck: assert the state this file exists to create, by name.
  SELECT string_agg(p, ', ') INTO v_grants
    FROM unnest(ARRAY[
      CASE WHEN has_table_privilege('authenticated','public.platform_settlements','INSERT') THEN 'platform_settlements INSERT' END,
      CASE WHEN has_table_privilege('authenticated','public.platform_settlements','UPDATE') THEN 'platform_settlements UPDATE' END,
      CASE WHEN has_table_privilege('authenticated','public.platform_settlements','DELETE') THEN 'platform_settlements DELETE' END,
      CASE WHEN has_table_privilege('authenticated','public.pos_sales','INSERT') THEN 'pos_sales INSERT' END,
      CASE WHEN has_table_privilege('authenticated','public.pos_sales','UPDATE') THEN 'pos_sales UPDATE' END,
      CASE WHEN has_table_privilege('authenticated','public.pos_sales','DELETE') THEN 'pos_sales DELETE' END,
      CASE WHEN has_table_privilege('anon','public.platform_settlements','INSERT') THEN 'platform_settlements INSERT (anon)' END,
      CASE WHEN has_table_privilege('anon','public.platform_settlements','UPDATE') THEN 'platform_settlements UPDATE (anon)' END,
      CASE WHEN has_table_privilege('anon','public.platform_settlements','DELETE') THEN 'platform_settlements DELETE (anon)' END,
      CASE WHEN has_table_privilege('anon','public.pos_sales','INSERT') THEN 'pos_sales INSERT (anon)' END,
      CASE WHEN has_table_privilege('anon','public.pos_sales','UPDATE') THEN 'pos_sales UPDATE (anon)' END,
      CASE WHEN has_table_privilege('anon','public.pos_sales','DELETE') THEN 'pos_sales DELETE (anon)' END,
      CASE WHEN has_table_privilege('authenticated','public.platform_settlements','TRUNCATE') THEN 'platform_settlements TRUNCATE (authenticated)' END,
      CASE WHEN has_table_privilege('anon','public.platform_settlements','TRUNCATE') THEN 'platform_settlements TRUNCATE (anon)' END,
      CASE WHEN has_table_privilege('authenticated','public.pos_sales','TRUNCATE') THEN 'pos_sales TRUNCATE (authenticated)' END,
      CASE WHEN has_table_privilege('anon','public.pos_sales','TRUNCATE') THEN 'pos_sales TRUNCATE (anon)' END
    ]) AS p
   WHERE p IS NOT NULL;

  IF v_grants IS NOT NULL THEN
    RAISE EXCEPTION '1257: a client write privilege survived the revoke: %', v_grants;
  END IF;

  IF EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='platform_settlements' AND policyname='settlements_admin_insert') THEN
    RAISE EXCEPTION '1257: settlements_admin_insert still exists';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='pos_sales' AND policyname='pos_sales_admin' AND cmd='SELECT') THEN
    RAISE EXCEPTION '1257: pos_sales_admin is not the SELECT-only policy this file creates';
  END IF;

  IF EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift() AS d(x) WHERE x = 'pos_sales') THEN
    RAISE EXCEPTION '1257: the pos_sales policy pin still drifts after the re-pin';
  END IF;

  RAISE NOTICE '1257: settlements and pos_sales INSERT/UPDATE/DELETE/TRUNCATE are closed to authenticated and anon; pos_sales_admin is SELECT-only';
END
$door$;
