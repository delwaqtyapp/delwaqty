-- 973: drop the RLS policies that can never fire
--
-- A row-security policy does nothing unless the role it names holds the
-- privilege for the policy's own command. These name roles that hold none, so
-- they have never run and never will: weight on every plan, and worse, a false
-- sense of cover for whoever reads the policy list next.
--
-- MEASURED, NOT REMEMBERED. This list is the output of a catalog query run on
-- the chain that carries the migration (a throwaway probe branch whose tree was
-- master d07d98d6 plus one test file; pgTAP job 146082436111 of run 47649021902).
-- The query: for every policy on a public table, expand the roles it applies to
-- (PUBLIC means anon and authenticated), keep the policies where
-- has_table_privilege(role, table, <the policy's own command>) is false for
-- every one of them. Result that day: 360 policies on public tables, 36 of them
-- unfirable.
--
-- THE ARITHMETIC, so a reviewer can check it:
--   36  unfirable, measured
--   -5  already dropped by 918, the five insurance read policies (PR #908)
--   -1  kept here and made live by a GRANT (suggestions: users select own suggestions)
--   =30 dropped by this migration, on 20 tables
--
-- TWO POLICIES THAT LOOK LIKE THESE STAY: products "Merchant owners can manage
-- products" and service_providers "Admins can manage providers". They are
-- multi-command policies whose role holds some of those commands, so they do
-- fire for those writes. They are not in this list and must not be added to it.
--
-- THE PRECONDITION below re-runs the same query and refuses if the live set has
-- moved in either direction: a policy of the 31 that has gone live (someone
-- granted the privilege), or a dead policy that is not in this list (a new one
-- appeared). The five insurance rows are the one tolerated difference: on a
-- database where 918 has not run they are still present and still dead, and on
-- one where it has run they are gone. Either way this migration is correct.

DO $pre$
DECLARE
  -- The 31 rows this migration is a decision about: 30 drops and the one that
  -- gains a privilege. Format: table|policy|polcmd.
  expected text[] := ARRAY[
    'admin_management|admin_management owner delete|d',
    'admin_management|admin_management owner insert|a',
    'admin_management|admin_management owner update|w',
    'admin_permission_grants|admin_permission_grants owner delete|d',
    'admin_permission_grants|admin_permission_grants owner insert|a',
    'admin_permission_grants|admin_permission_grants owner update|w',
    'admin_region_assignments|admin_region_assignments owner delete|d',
    'admin_region_assignments|admin_region_assignments owner insert|a',
    'admin_region_assignments|admin_region_assignments owner update|w',
    'cashier_devices|cashier_devices_owner_read|r',
    'delivery_batches|delivery_batches_read_driver|r',
    'delivery_batches|delivery_batches_read_merchant|r',
    'driver_commission_accounts|driver_commission_read_own|r',
    'driver_commission_ledger|driver_commission_ledger_read_own|r',
    'driver_obligations|driver_obligations_read_own|r',
    'driver_tips_ledger|driver_tips_read_own|r',
    'merchant_cash_balances|merchant_cash_balances_read_own|r',
    'merchant_cash_ledger|merchant_cash_ledger_read_own|r',
    'merchant_cash_payout_requests|merchant_cash_payout_requests_read_own|r',
    'merchant_staff|merchant_staff_read|r',
    'merchants|Merchants readable by signed-in users|r',
    'products|Products are viewable by everyone|r',
    'reservations|res_user_create|a',
    'reservations|reservations_insert_own|a',
    'service_bookings|Users can create own bookings|a',
    'service_providers|Public can view available providers|r',
    'service_providers|service_providers_select_own|r',
    'settlement_requests|settlement_requests_read_own|r',
    'suggestions|admins insert suggestions|a',
    'suggestions|admins select suggestions|r',
    'suggestions|users select own suggestions|r'
  ];
  -- Owned by 918. Present and dead before it runs, absent after. The only
  -- tolerated difference, in that one direction only.
  allowed_extra text[] := ARRAY[
    'driver_insurance_accounts|driver_insurance_account_read_own|r',
    'driver_insurance_ledger|driver_insurance_ledger_read_own|r',
    'driver_insurance_reservations|driver_insurance_reservations_read_own|r',
    'merchant_insurance_accounts|merchant_insurance_account_read_own|r',
    'merchant_insurance_ledger|merchant_insurance_ledger_read_own|r'
  ];
  live_dead text[];
  missing text[];
  extra text[];
BEGIN
  WITH pol AS (
    SELECT ns.nspname AS sch, c.relname AS tbl, c.oid AS reloid,
           p.polname, p.polcmd,
           CASE p.polcmd WHEN 'r' THEN ARRAY['SELECT'] WHEN 'a' THEN ARRAY['INSERT']
                         WHEN 'w' THEN ARRAY['UPDATE'] WHEN 'd' THEN ARRAY['DELETE']
                         ELSE ARRAY['SELECT','INSERT','UPDATE','DELETE'] END AS privs,
           CASE WHEN p.polroles = '{0}' THEN ARRAY['anon','authenticated']
                ELSE (SELECT array_agg(pr.rolname::text) FROM pg_roles pr
                       WHERE pr.oid = ANY(p.polroles)
                         AND NOT pr.rolsuper AND NOT pr.rolbypassrls) END AS roles
      FROM pg_policy p
      JOIN pg_class c ON c.oid = p.polrelid
      JOIN pg_namespace ns ON ns.oid = c.relnamespace
     WHERE ns.nspname = 'public'),
  x AS (
    SELECT pol.*, ro.rolname AS rn,
           (SELECT array_agg(pv) FROM unnest(pol.privs) pv
             WHERE has_table_privilege(ro.rolname, pol.reloid, pv)) AS held
      FROM pol CROSS JOIN LATERAL unnest(pol.roles) ro(rolname))
  SELECT array_agg(format('%s|%s|%s', tbl, polname, polcmd)) INTO live_dead
    FROM x
   GROUP BY sch, tbl, polname, polcmd
  HAVING bool_and(held IS NULL);

  live_dead := coalesce(live_dead, ARRAY[]::text[]);

  SELECT array_agg(e ORDER BY e) INTO missing
    FROM unnest(expected) e WHERE e <> ALL (live_dead);

  SELECT array_agg(l ORDER BY l) INTO extra
    FROM unnest(live_dead) l
   WHERE l <> ALL (expected) AND l <> ALL (allowed_extra);

  IF missing IS NOT NULL OR extra IS NOT NULL THEN
    RAISE EXCEPTION
      '973 refuses: the unfirable-policy set moved. Expected but not dead now: %. Dead but not expected: %. '
      'Nothing was dropped. Re-measure the catalog and decide again.',
      coalesce(missing, ARRAY[]::text[]), coalesce(extra, ARRAY[]::text[]);
  END IF;
END
$pre$;

-- ── the 30 drops ─────────────────────────────────────────────────────────────
-- Grouped by table. No IF EXISTS: the precondition above already proved each
-- one is present, so a missing policy here is an error worth stopping for.

DROP POLICY "admin_management owner delete" ON public.admin_management;
DROP POLICY "admin_management owner insert" ON public.admin_management;
DROP POLICY "admin_management owner update" ON public.admin_management;

DROP POLICY "admin_permission_grants owner delete" ON public.admin_permission_grants;
DROP POLICY "admin_permission_grants owner insert" ON public.admin_permission_grants;
DROP POLICY "admin_permission_grants owner update" ON public.admin_permission_grants;

DROP POLICY "admin_region_assignments owner delete" ON public.admin_region_assignments;
DROP POLICY "admin_region_assignments owner insert" ON public.admin_region_assignments;
DROP POLICY "admin_region_assignments owner update" ON public.admin_region_assignments;

DROP POLICY cashier_devices_owner_read ON public.cashier_devices;

DROP POLICY delivery_batches_read_driver ON public.delivery_batches;
DROP POLICY delivery_batches_read_merchant ON public.delivery_batches;

DROP POLICY driver_commission_read_own ON public.driver_commission_accounts;
DROP POLICY driver_commission_ledger_read_own ON public.driver_commission_ledger;
DROP POLICY driver_obligations_read_own ON public.driver_obligations;
DROP POLICY driver_tips_read_own ON public.driver_tips_ledger;

DROP POLICY merchant_cash_balances_read_own ON public.merchant_cash_balances;
DROP POLICY merchant_cash_ledger_read_own ON public.merchant_cash_ledger;
DROP POLICY merchant_cash_payout_requests_read_own ON public.merchant_cash_payout_requests;

DROP POLICY merchant_staff_read ON public.merchant_staff;

DROP POLICY "Merchants readable by signed-in users" ON public.merchants;
DROP POLICY "Products are viewable by everyone" ON public.products;

DROP POLICY res_user_create ON public.reservations;
DROP POLICY reservations_insert_own ON public.reservations;

DROP POLICY "Users can create own bookings" ON public.service_bookings;

DROP POLICY "Public can view available providers" ON public.service_providers;
DROP POLICY service_providers_select_own ON public.service_providers;

DROP POLICY settlement_requests_read_own ON public.settlement_requests;

DROP POLICY "admins insert suggestions" ON public.suggestions;
DROP POLICY "admins select suggestions" ON public.suggestions;

-- ── the one policy that is kept, and made live ───────────────────────────────
-- suggestions "users select own suggestions" (USING user_id = auth.uid()) was
-- dead for the same reason as the rest: SELECT was never granted. It is the
-- owner reading his own suggestions, so the fix is the grant, not the drop.
-- authenticated only: anon has no business reading suggestions, and granting it
-- would make the policy live for a role that should never reach the table.
GRANT SELECT ON public.suggestions TO authenticated;

-- ── postcheck ────────────────────────────────────────────────────────────────
DO $post$
DECLARE
  leftover text[];
  suggestions_readable boolean;
BEGIN
  SELECT array_agg(c.relname || '.' || p.polname) INTO leftover
    FROM pg_policy p JOIN pg_class c ON c.oid = p.polrelid
    JOIN pg_namespace ns ON ns.oid = c.relnamespace
   WHERE ns.nspname = 'public'
     AND p.polname IN (
       'admin_management owner delete','admin_management owner insert','admin_management owner update',
       'admin_permission_grants owner delete','admin_permission_grants owner insert','admin_permission_grants owner update',
       'admin_region_assignments owner delete','admin_region_assignments owner insert','admin_region_assignments owner update',
       'cashier_devices_owner_read','delivery_batches_read_driver','delivery_batches_read_merchant',
       'driver_commission_read_own','driver_commission_ledger_read_own','driver_obligations_read_own','driver_tips_read_own',
       'merchant_cash_balances_read_own','merchant_cash_ledger_read_own','merchant_cash_payout_requests_read_own',
       'merchant_staff_read','Merchants readable by signed-in users','Products are viewable by everyone',
       'res_user_create','reservations_insert_own','Users can create own bookings',
       'Public can view available providers','service_providers_select_own','settlement_requests_read_own',
       'admins insert suggestions','admins select suggestions');
  IF leftover IS NOT NULL THEN
    RAISE EXCEPTION '973 postcheck: policies still present after the drops: %', leftover;
  END IF;

  suggestions_readable := has_table_privilege('authenticated', 'public.suggestions', 'SELECT');
  IF NOT suggestions_readable THEN
    RAISE EXCEPTION '973 postcheck: authenticated still has no SELECT on public.suggestions, so the kept policy is still dead';
  END IF;
END
$post$;
