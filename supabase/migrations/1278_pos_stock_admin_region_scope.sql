-- 1278: the stock lane's admin door is region-scoped, the way every other door in this database is.
--
-- 1239 (1239_pos_stock_batches.sql) shipped five RLS policies as
-- `public.is_merchant_owner(merchant_id) OR public.is_admin()`, and pos_stock_apply authorises with the
-- same disjunction (1239:883). Since 617, `is_merchant_owner` is OWNER-ONLY: 617 redefined it at
-- 617:417-430 and says so in its own comment, "Any later caller that needs admin access must use
-- _merchant_owner_or_scoped_admin explicitly". So the second disjunct is the whole admin door, and
-- `is_admin()` is `_is_active_admin_uid(auth.uid())` (000_baseline) - no region in it at all. Any
-- active admin, including one assigned to a single village, passes it for any merchant on the platform.
--
-- This is not a new class. It is a re-opened one, and 359 says so in its header: "pre-existing
-- permissive policies with hidden admin pass-throughs (is_merchant_owner ends with OR is_admin();
-- several policies OR is_admin()) still allowed cross-region writes. This migration removes the admin
-- pass-through from merchant-SELF policies and replaces bare is_admin() admin-write policies with
-- region-scoped ones." 1239 shipped the stock tables after 359 and put the pattern back.
--
-- The house helper already exists and is the right door:
--   _merchant_owner_or_scoped_admin(p_merchant_id)   (617:286-292)
--     = _is_merchant_owner_only(p_merchant_id)       (359:12-22)
--       OR _admin_write_scope(_ops_scope_region(_merchant_region_id(p_merchant_id)))
-- An owner passes. A country-level or owner admin passes. A region admin passes only for merchants in
-- a region they cover. An active admin with no assignment gets nothing (356). Nothing else moves.
--
-- What this file changes:
--   1. pos_stock_apply: the authorisation line only, by anchored replacement of the live body, with a
--      postcheck that the old text is gone, the new text is present, the function is still
--      SECURITY DEFINER and still has its search_path pinned. The refusal code stays FORBIDDEN.
--   2. the five policies 1239 created: dropped and recreated with the scoped helper, keeping each
--      policy's command and both halves exactly as 1239 wrote them.
--
-- Same class, NOT fixed here, so that the lane is not mistaken for closed: six more function doors
-- carry the identical disjunction (1240:116, 1240:214, 1240:245, 1242:668, 1242:812, 1243:759) and
-- three more policies do too (1239:920 pos_stock_backfill_log_admin, 1242:569
-- pos_stock_reconcile_read, 1243:192 pos_stock_flags_read). They take the same one-line substitution
-- and they belong in the same change or an immediate follow-up. This file is the two doors that were
-- named, so that a reviewer can hold the change in one hand.
--
-- Why the proof is a fixture and not the chain: this sandbox's from-empty chain to 1265 does not
-- create is_merchant_owner or _merchant_owner_or_scoped_admin at all (617's rewrite loop and 361's
-- definitions need a geo surface a substituted build does not have), so that chain cannot be the
-- oracle for a scoping change. The test runs on a fixture database carrying the verbatim bodies of
-- _is_merchant_owner_only (359), is_merchant_owner and _merchant_owner_or_scoped_admin (617),
-- _merchant_region_id (356) and the chain's own _admin_write_scope, _ops_scope_region and
-- _admin_covers_region, with only the point-to-region lookup at the bottom stubbed.

BEGIN;

DO $pre$
DECLARE
  v_n int;
BEGIN
  IF to_regprocedure('public._merchant_owner_or_scoped_admin(uuid)') IS NULL THEN
    RAISE EXCEPTION '1278: public._merchant_owner_or_scoped_admin(uuid) is missing; refusing to route an authorisation path through a helper that is not there';
  END IF;
  SELECT count(*) INTO v_n FROM pg_proc WHERE proname = 'pos_stock_apply' AND pronamespace = 'public'::regnamespace;
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1278: expected exactly one public.pos_stock_apply, found %', v_n;
  END IF;
END
$pre$;

-- ─── 1. pos_stock_apply: the caller check ────────────────────────────────────
DO $apply$
DECLARE
  v_sig regprocedure;
  v_def text;
  v_new text;
  v_old text := 'IF NOT (public.is_merchant_owner(p_merchant_id) OR public.is_admin()) THEN';
  v_rep text := 'IF NOT (public._merchant_owner_or_scoped_admin(p_merchant_id)) THEN';
  v_n int;
BEGIN
  SELECT oid::regprocedure INTO v_sig FROM pg_proc
   WHERE proname = 'pos_stock_apply' AND pronamespace = 'public'::regnamespace;

  v_def := pg_get_functiondef(v_sig);
  IF position(v_rep in v_def) > 0 AND position(v_old in v_def) = 0 THEN
    RAISE NOTICE '1278: pos_stock_apply already authorises through the scoped helper';
    RETURN;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1278: the authorisation line appears % times in pos_stock_apply, expected exactly once; nothing changed', v_n;
  END IF;
  v_new := replace(v_def, v_old, v_rep);
  EXECUTE v_new;

  v_def := pg_get_functiondef(v_sig);
  IF position(v_old in v_def) > 0 THEN
    RAISE EXCEPTION '1278 postcheck: pos_stock_apply still carries the unscoped admin door';
  END IF;
  IF position('_merchant_owner_or_scoped_admin(p_merchant_id)' in v_def) = 0 THEN
    RAISE EXCEPTION '1278 postcheck: pos_stock_apply does not authorise through the scoped helper';
  END IF;
  IF position('is_admin()' in v_def) > 0 THEN
    RAISE EXCEPTION '1278 postcheck: pos_stock_apply still calls is_admin()';
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = v_sig) THEN
    RAISE EXCEPTION '1278 postcheck: pos_stock_apply lost SECURITY DEFINER';
  END IF;
  IF coalesce((SELECT array_to_string(proconfig, ',') FROM pg_proc WHERE oid = v_sig), '')
     NOT LIKE '%search_path=%' THEN
    RAISE EXCEPTION '1278 postcheck: pos_stock_apply lost its pinned search_path';
  END IF;
  RAISE NOTICE '1278: pos_stock_apply authorises through _merchant_owner_or_scoped_admin';
END
$apply$;

-- ─── 2. the five policies 1239 created ──────────────────────────────────────
-- Commands and both halves preserved exactly as 1239:196-223 wrote them; only the predicate changes.
DROP POLICY IF EXISTS pos_stock_batches_owner ON public.pos_stock_batches;
CREATE POLICY pos_stock_batches_owner ON public.pos_stock_batches FOR ALL TO authenticated
  USING (public._merchant_owner_or_scoped_admin(merchant_id))
  WITH CHECK (public._merchant_owner_or_scoped_admin(merchant_id));

DROP POLICY IF EXISTS pos_stock_receipts_owner ON public.pos_stock_receipts;
CREATE POLICY pos_stock_receipts_owner ON public.pos_stock_receipts FOR ALL TO authenticated
  USING (public._merchant_owner_or_scoped_admin(merchant_id))
  WITH CHECK (public._merchant_owner_or_scoped_admin(merchant_id));

-- levels carry no merchant column; the batch owns it.
DROP POLICY IF EXISTS pos_stock_levels_owner ON public.pos_stock_levels;
CREATE POLICY pos_stock_levels_owner ON public.pos_stock_levels FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.pos_stock_batches b
                  WHERE b.id = pos_stock_levels.batch_id
                    AND public._merchant_owner_or_scoped_admin(b.merchant_id)));

DROP POLICY IF EXISTS pos_stock_ops_owner ON public.pos_stock_ops;
CREATE POLICY pos_stock_ops_owner ON public.pos_stock_ops FOR SELECT TO authenticated
  USING (public._merchant_owner_or_scoped_admin(merchant_id));

DROP POLICY IF EXISTS pos_alert_dismissals_owner ON public.pos_alert_dismissals;
CREATE POLICY pos_alert_dismissals_owner ON public.pos_alert_dismissals FOR ALL TO authenticated
  USING (public._merchant_owner_or_scoped_admin(merchant_id))
  WITH CHECK (public._merchant_owner_or_scoped_admin(merchant_id));

-- ─── 3. postcheck ───────────────────────────────────────────────────────────
DO $post$
DECLARE
  v_bad text;
  v_def text;
BEGIN
  SELECT string_agg(policyname, ', ') INTO v_bad
    FROM pg_policies
   WHERE schemaname = 'public'
     AND tablename IN ('pos_stock_batches','pos_stock_receipts','pos_stock_levels','pos_stock_ops','pos_alert_dismissals')
     AND (coalesce(qual,'') || coalesce(with_check,'')) LIKE '%is_admin%';
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '1278 postcheck: these policies still name is_admin: %', v_bad;
  END IF;

  SELECT string_agg(policyname, ', ') INTO v_bad
    FROM pg_policies
   WHERE schemaname = 'public'
     AND policyname IN ('pos_stock_batches_owner','pos_stock_receipts_owner','pos_stock_levels_owner','pos_stock_ops_owner','pos_alert_dismissals_owner')
     AND (coalesce(qual,'') || coalesce(with_check,'')) NOT LIKE '%_merchant_owner_or_scoped_admin%';
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '1278 postcheck: these policies do not use the scoped helper: %', v_bad;
  END IF;

  v_def := pg_get_functiondef((SELECT oid FROM pg_proc WHERE proname='pos_stock_apply' AND pronamespace='public'::regnamespace));
  IF position('_merchant_owner_or_scoped_admin' in v_def) = 0 THEN
    RAISE EXCEPTION '1278 postcheck: pos_stock_apply lost the scoped helper';
  END IF;

  RAISE NOTICE '1278: five policies and pos_stock_apply now resolve an admin write scope from the merchant region';
END
$post$;

COMMIT;
