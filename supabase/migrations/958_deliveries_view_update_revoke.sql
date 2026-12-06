-- 958: authenticated must not UPDATE public.deliveries.
--
-- THE HOLE
-- 216_deliveries_view_fleet_types.sql:40 grants UPDATE on the view to
-- authenticated, and 556_public_table_select_revokes.sql:216 re-grants it when the
-- view is rebuilt. The view carries an INSTEAD OF UPDATE trigger,
-- deliveries_view_update(), which is SECURITY DEFINER and therefore runs as its
-- owner (postgres), and it writes public.rides (status, delivery_status, driver_id,
-- timestamps, cancelled_by) and public.orders (dispatch_status, status).
--
-- public.rides has RLS enabled but NOT forced (measured on prod 2026-12-06:
-- relrowsecurity = true, relforcerowsecurity = false), so the table's admin-only
-- UPDATE policy does not apply to a write made by the definer. The privilege on the
-- view is therefore the only gate, and it is the gate that is open.
--
-- REACHABLE, AND MEASURED RATHER THAN ARGUED
-- A driver sees their own assigned rides through the view, so an authenticated
-- driver can move a ride accepted -> arrived -> picked_up and can cancel it, without
-- the pickup handoff code that start_trip requires and without the cancellation
-- settlement path. 'delivered' is already blocked by the trigger's own proof
-- requirement. Self-assigning an unassigned ride is NOT reachable this way: a
-- searching ride is invisible to that driver through the view, so that half is
-- closed by visibility, not by the grant.
--
-- THE FIX
-- One statement: REVOKE UPDATE ON public.deliveries FROM authenticated. SELECT
-- stays, so every read through the view keeps working.
--
-- WHY THIS IS SAFE FOR THE CLIENTS WE CAN SEE, AND WHAT WE CANNOT SEE
-- At master 2a2e1703 the repository contains zero occurrences of
-- from('deliveries') or table('deliveries') in any language. The remaining hits on
-- the word are Dart variable names, the total_deliveries column, and the
-- admin_update_delivery_status RPC - none of them this view. The Windows POS build
-- is NOT in this repository and has not been inspected: if that client updates the
-- view, this revoke stops a shopkeeper's till. That check is outstanding and this
-- migration must not be applied until it is done.
--
-- PRE-IMAGE, measured on prod 2026-12-06 by position (pg_class.relacl):
--   postgres=arwdDxtm/postgres | service_role=arwdDxtm/postgres |
--   authenticated=rw/postgres | backup=r/postgres
-- so authenticated held exactly SELECT and UPDATE. The migration prints the same
-- reading into the log as its pre-image, so the run book carries a before and an
-- after rather than only an after.
--
-- No top-level BEGIN/COMMIT: the applier wraps each file in one transaction, and an
-- internal COMMIT would defeat that (the lint bans it for files >= 470).

SET LOCAL lock_timeout = '10s';

DO $do$
DECLARE
  v_acl text;
BEGIN
  IF to_regclass('public.deliveries') IS NULL THEN
    RAISE NOTICE '958: public.deliveries absent here, nothing to revoke';
    RETURN;
  END IF;

  SELECT coalesce(array_to_string(relacl, ' | '), 'NULL')
    INTO v_acl
    FROM pg_class WHERE oid = 'public.deliveries'::regclass;
  RAISE NOTICE '958 pre-image: %', v_acl;

  REVOKE UPDATE ON public.deliveries FROM authenticated;

  -- Postcheck, both halves. The negative proves the hole closed; the positive
  -- proves the revoke did not take a read path or the service role with it.
  IF has_table_privilege('authenticated', 'public.deliveries', 'UPDATE') THEN
    RAISE EXCEPTION '958: authenticated still holds UPDATE on public.deliveries';
  END IF;
  IF NOT has_table_privilege('authenticated', 'public.deliveries', 'SELECT') THEN
    RAISE EXCEPTION '958: authenticated lost SELECT - the revoke was too wide';
  END IF;
  IF NOT has_table_privilege('service_role', 'public.deliveries', 'UPDATE') THEN
    RAISE EXCEPTION '958: service_role lost UPDATE - the revoke was too wide';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.deliveries'::regclass
                    AND tgname = 'deliveries_view_update'
                    AND NOT tgisinternal) THEN
    RAISE EXCEPTION '958: the INSTEAD OF UPDATE trigger is gone - this file only revokes a privilege';
  END IF;

  SELECT coalesce(array_to_string(relacl, ' | '), 'NULL')
    INTO v_acl
    FROM pg_class WHERE oid = 'public.deliveries'::regclass;
  RAISE NOTICE '958 postcheck: authenticated UPDATE revoked, SELECT and service_role UPDATE intact';
  RAISE NOTICE '958 post-image: %', v_acl;
END
$do$;

-- CONSIDERED AND NOT DONE: REVOKE EXECUTE ON FUNCTION public.deliveries_view_update()
-- FROM authenticated. The function is directly executable by authenticated today
-- (measured: postgres=X | authenticated=X | service_role=X), but a trigger function
-- cannot be called directly - PostgreSQL raises "trigger functions can only be called
-- as triggers" - so the grant is not a second route to the hole. It belongs in an ACL
-- sweep with the rest of 424a's revokes, not in a fix for this bug.
