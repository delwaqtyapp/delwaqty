-- 1154_member_scope_guard.sql
--
-- NUMBERED 1154, NOT 1035. The file was cut as 1035 and master already carries a
-- different 1035 (1035_admin_set_merchant_status.sql), so the guard refused two files
-- claiming one number - the same race that produced that file's own number: its header
-- records high-water 1023 with 1024-1034 claimed by open branches, two of them twice.
--
-- 1154 rather than 1151, 1152 or 1153: those three are one chain on one function. 1151
-- installs the guards, 1152 re-emits the weight/grams body, 1153 re-emits the shift
-- resolution, and each is cut from the body above it, so each must sort after the one it
-- was cut against. This file is a different function and joins nothing: it only has to
-- sort above the high-water for the applier to select it. 1116 is the admin-scope guard
-- it builds on, and 1154 is the first number above that chain that no one holds.
--
-- WHY THIS EXISTS. 1116 (cut as 1034) fixed the argument-before-call defect in five policies by
-- moving the admin check in front of the region call. The same defect lives one
-- frame deeper, inside public._admin_member_scope:
--
--   SELECT public._admin_write_scope(public._ops_scope_region(public._member_region_id(p_user_id)));
--
-- _ops_scope_region's result is an argument to _admin_write_scope, so it is
-- evaluated before _admin_write_scope can short-circuit for anyone - the owner, a
-- country admin, and every caller who is not an admin at all. Twenty-six live
-- policies call this helper (the drivers set, notifications, complaints, users,
-- sanctions, provider profiles, verification attempts, service audio logs, grace
-- accounts, location updates and more), so a NULL member region with two roots
-- raises for the member whose row is being read, not only for an admin.
--
-- MEASURED, on staging, one rolled-back transaction, 1007 applied, a second root
-- region inserted, a driver with no row in user_region_preferences: an unfiltered
-- SELECT count(*) FROM driver_obligations AS that driver raised
-- 'ops_scope_region: 2 root regions exist' from inside the EXISTS subquery's read of
-- public.drivers, whose "Admins can view all drivers" policy is
-- _admin_member_scope(user_id). The driver's own row was readable; the scan was not.
--
-- WHAT IT DOES. Replaces the body with
--   SELECT public._admin_scope_guard(public._member_region_id(p_user_id));
-- _admin_scope_guard is 1116's helper and answers exactly what the old body answered
-- for an owner, for a country admin, for an active admin and for everyone else, and
-- it answers it without evaluating the region call for the owner, for a non-admin,
-- or for a country admin. An admin keeps today's answer, including the refusal when
-- a region-less row meets more than one root.
--
-- WHAT IT DOES NOT DO. It does not touch a single policy: the twenty-six policies
-- that call this helper keep calling it, and the fix is in the place the defect is.
-- It does not decide what a NULL region means.
--
-- WHAT IT LEAVES BEHIND, MEASURED. The defect is not gone from the tree. Twenty-five
-- RPC bodies still call _admin_write_scope(_ops_scope_region(...)) directly
-- (add_order_items, cancel_order, dispatch_order, update_order_status,
-- update_reservation_status, modify_reservation, pos_void_sale and eighteen more,
-- among them _merchant_owner_or_scoped_admin and _storage_doc_admin_scope, which
-- break the line after the parenthesis and so were invisible to a count that matched
-- the flat spelling only; review_driver_application is not among them, because 790
-- replaced its body and 791 re-created it without the shape),
-- and twenty policies carry the bare wrapper in their arm - the chat set,
-- product_inventory and reservations, plus five the first draft of this file missed
-- and 1007's header had already counted: driver_obligations_read_own,
-- merchant_ledger_read_own, merchant_payout_requests_read_own, ot_insert_participants
-- and ot_view_participants. Measured with the test's own predicate on staging (877)
-- and on production: twenty on both. Those twenty are not safe because they were
-- written for an admin: a permissive policy's arm is evaluated for every reader of the
-- table, so a non-admin covered by a different policy on the same table can still be
-- raised at. That surface is pinned by name in this file's test, so it cannot grow
-- quietly, and it is the next number's work rather than something this file claims to
-- have fixed.
--
-- DEPENDS ON 1116. 1154 is written on top of _admin_scope_guard and refuses to run
-- without it, rather than defining a second copy of the same CASE in a second place.
--
-- Test: supabase/tests/1154_member_scope_guard_test.sql

-- ---------- preflight: 1116 applied, and the pre-image is the body 1154 was cut against ----------
DO $pre1154$
DECLARE
  v_body text;
  c_old CONSTANT text := '647b569bdf3d82b9d0fe5ddfce274668';
  c_new CONSTANT text := 'd8736918bd56b38fbd1f84a65c376ed8';
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = '_admin_scope_guard'
  ) THEN
    RAISE EXCEPTION '1154 preflight: public._admin_scope_guard(uuid) does not exist. 1154 is written on top of 1116 and does not carry a second copy of that CASE. Apply 1116 first.'
      USING ERRCODE = 'raise_exception';
  END IF;

  SELECT p.prosrc INTO v_body
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = '_admin_member_scope';

  IF v_body IS NULL THEN
    RAISE EXCEPTION '1154 preflight: public._admin_member_scope(uuid) does not exist. Refusing to create it here: the policies that call it were written against a definition this file does not carry.'
      USING ERRCODE = 'raise_exception';
  END IF;

  IF md5(v_body) = c_new THEN
    RAISE NOTICE '1154: already applied - the installed body is byte for byte the one this file writes (md5 %). Re-writing the same body, which is a no-op.', c_new;
  ELSIF md5(v_body) <> c_old THEN
    RAISE EXCEPTION '1154 preflight: public._admin_member_scope(uuid) is not the definition 1154 was written against (md5 %, % chars). Refusing to overwrite it. Found: %',
      md5(v_body), length(v_body), v_body
      USING ERRCODE = 'raise_exception';
  END IF;
END
$pre1154$;

-- ---------- the body ----------
CREATE OR REPLACE FUNCTION public._admin_member_scope(p_user_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- Same shape as 1116's guard, one frame earlier: CASE evaluates only the branch
  -- it selects, so a caller who is not an admin never reaches _ops_scope_region and
  -- cannot be raised at by an ambiguity that has nothing to do with them. This is
  -- not a region resolver and it does not decide what a NULL region means.
  SELECT public._admin_scope_guard(public._member_region_id(p_user_id));
$function$;

-- ---------- post-pin: what got installed is what this file wrote ----------
-- The preflight pins the body this file was cut against. This pins the body it installs,
-- and it is the only thing that will ever assert it: 1154 is not part of the 1115 cashier
-- chain, so no later migration re-emits this body, and a body that went stale after a
-- restore or a hand-edit would otherwise never be noticed. Refusal names actual and
-- expected, the shape 1115 uses.
DO $post1154$
DECLARE
  v_md5 text;
  v_len int;
  c_new CONSTANT text := 'd8736918bd56b38fbd1f84a65c376ed8';
  c_len CONSTANT int := 401;
BEGIN
  SELECT md5(p.prosrc), length(p.prosrc) INTO v_md5, v_len
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = '_admin_member_scope' AND p.pronargs = 1;

  IF v_md5 IS DISTINCT FROM c_new OR v_len IS DISTINCT FROM c_len THEN
    RAISE EXCEPTION '1154 post-pin: public._admin_member_scope(uuid) is % / %, expected % / %. The body that got installed is not the one this file wrote - do not record 1154 as applied.',
      coalesce(v_md5, '<missing>'), coalesce(v_len, -1), c_new, c_len;
  END IF;
END
$post1154$;
