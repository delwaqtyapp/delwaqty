-- 1279: the rest of the stock lane's admin doors, and the one door that cannot be scoped is closed.
--
-- 1278 fixed pos_stock_apply and the five policies 1239 created. The same disjunction,
-- `public.is_admin() OR public.is_merchant_owner(...)`, is still in the rest of this lane, and a policy
-- that reads is_admin is the same hole whether it sits in a USING clause or in a function body.
--
-- WHAT IS IN THIS FILE, AND WHY IT IS SEVEN EDITS AND NOT NINE.
-- The nine sites listed in 1278's header are nine sites in the tree's text, but three of them are the
-- same function written three times: cashier_inventory_board is created at 1240:116, replaced at
-- 1242:668 and replaced again at 1243:759. Only the last body is in the tree; the other two are
-- history, and a migration that edited them would be editing a file it does not run. So the live
-- surface is four functions, two policies, and one policy that is dropped:
--   1. cashier_inventory_board         (live body at 1243:759)
--   2. cashier_alert_dismiss           (1240:214)
--   3. cashier_shortage_list           (1240:245) - A FOURTH DISTINCT CASE, not the same substitution.
--      Its disjunction is `is_admin() OR _is_merchant_owner_only(...)`: the owner half is already the
--      owner-only helper rather than is_merchant_owner, so the text being replaced is different even
--      though the door it leaves open is identical. It is listed separately because a reviewer
--      matching on "the nine take the substitution" would otherwise read it as the same edit.
--   4. cashier_stock_reconcile_resolve (1242:812)
--   5. pos_stock_reconcile_read        (1242:569)
--   6. pos_stock_flags_read            (1243:192)
--   7. pos_stock_backfill_log_admin    (1239:920) - DROPPED, not scoped.
--
-- THE ONE THAT CANNOT BE SCOPED. pos_stock_backfill_log has no merchant column at all: its columns
-- are ran_at, products_with_stock, opening_batches, inventory_mismatches, inventory_qty_delta and
-- note. There is nothing to resolve a region from, so it cannot take the helper, and an admin-only
-- read of a platform-wide backfill log is not a door anyone needs. Settled from call sites rather
-- than from the body, because a body cannot answer this question: nothing in lib/ or
-- supabase/functions reads the table, its only writers are the two SECURITY DEFINER backfills at
-- 1239:966 and 1242:631, and 1244:248 reads it inside a migration. So the authenticated SELECT
-- policy goes and the table is left to the service role. Fail closed on the door that cannot be
-- scoped, rather than keeping it and writing "by design" about a policy nobody uses.
--
-- Everything else takes 1278's substitution unchanged: the authorisation line becomes
-- `public._merchant_owner_or_scoped_admin(p_merchant_id)`, by anchored replacement of each live body,
-- with a postcheck that the old text is gone, the helper is present, the function is still
-- SECURITY DEFINER, still has search_path pinned, and still carries the signature it had.
--
-- A KNOWN INCONSISTENCY IN THIS LANE, NAMED HERE AND NOT FIXED HERE. The four doors refuse in two
-- different shapes. Three raise: cashier_inventory_board (live body 1243:759), cashier_alert_dismiss
-- (1240:214) and cashier_shortage_list (1240:245) all `RAISE EXCEPTION 'Not authorized'`. One answers
-- with a code: cashier_stock_reconcile_resolve (1242:812) returns
-- `jsonb_build_object('ok', false, 'code', 'FORBIDDEN')`, and pos_stock_apply (1239:883, fixed by
-- 1278) does the same. So a client that catches exceptions sees three of these and a client that reads
-- codes sees two, and the string 'FORBIDDEN' means the door in one place and nothing in another. That
-- is a real defect and it is not this migration's: unifying the refusal surface would change client
-- behaviour on five doors and make this diff a different PR. It is recorded so the next person reads
-- the inconsistency as known rather than discovers it the way the test did.
--
-- The proof is a fixture, for the same reason as 1278: this sandbox's from-empty chain to 1265 has
-- `is_admin(uuid)` and no zero-argument is_admin(), and neither is_merchant_owner nor
-- _merchant_owner_or_scoped_admin, so the chain cannot be the oracle for a scoping change. It proves
-- these doors' logic and it does not prove that production's region tree maps any merchant where you
-- think it does.

BEGIN;

DO $pre$
DECLARE
  v_missing text;
BEGIN
  IF to_regprocedure('public._merchant_owner_or_scoped_admin(uuid)') IS NULL THEN
    RAISE EXCEPTION '1279: public._merchant_owner_or_scoped_admin(uuid) is missing; refusing to route authorisation through a helper that is not there';
  END IF;
  SELECT string_agg(n, ', ') INTO v_missing
    FROM unnest(ARRAY['cashier_inventory_board','cashier_alert_dismiss','cashier_shortage_list','cashier_stock_reconcile_resolve']) n
   WHERE NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.proname = n AND p.pronamespace = 'public'::regnamespace);
  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION '1279: these functions are missing: %', v_missing;
  END IF;
END
$pre$;

-- ─── 1..4. the four live function bodies ────────────────────────────────────
DO $apply$
DECLARE
  v_fn  text;
  v_sig regprocedure;
  v_def text;
  v_new text;
  v_n   int;
  v_hits int;
  pats text[] := ARRAY[
    'public.is_admin() OR public.is_merchant_owner(p_merchant_id)',
    'public.is_merchant_owner(p_merchant_id) OR public.is_admin()',
    'public.is_admin() OR public._is_merchant_owner_only(p_merchant_id)'
  ];
  rep  text := 'public._merchant_owner_or_scoped_admin(p_merchant_id)';
BEGIN
  FOREACH v_fn IN ARRAY ARRAY['cashier_inventory_board','cashier_alert_dismiss','cashier_shortage_list','cashier_stock_reconcile_resolve'] LOOP
    SELECT oid::regprocedure INTO v_sig FROM pg_proc
     WHERE proname = v_fn AND pronamespace = 'public'::regnamespace;
    IF v_sig IS NULL THEN
      RAISE EXCEPTION '1279: % has no single live body', v_fn;
    END IF;
    v_def := pg_get_functiondef(v_sig);

    IF position(rep in v_def) > 0 AND position('is_admin()' in v_def) = 0 THEN
      RAISE NOTICE '1279: % already authorises through the scoped helper', v_fn;
      CONTINUE;
    END IF;

    v_new := v_def; v_hits := 0;
    FOR i IN 1 .. array_length(pats, 1) LOOP
      v_n := (length(v_new) - length(replace(v_new, pats[i], ''))) / length(pats[i]);
      IF v_n > 0 THEN
        v_hits := v_hits + v_n;
        v_new := replace(v_new, pats[i], rep);
      END IF;
    END LOOP;
    IF v_hits <> 1 THEN
      RAISE EXCEPTION '1279: % carries % authorisation lines I recognise, expected exactly one; nothing changed for it', v_fn, v_hits;
    END IF;
    EXECUTE v_new;

    v_def := pg_get_functiondef(v_sig);
    IF position('is_admin()' in v_def) > 0 THEN
      RAISE EXCEPTION '1279 postcheck: % still calls is_admin()', v_fn;
    END IF;
    IF position(rep in v_def) = 0 THEN
      RAISE EXCEPTION '1279 postcheck: % does not authorise through the scoped helper', v_fn;
    END IF;
    IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = v_sig) THEN
      RAISE EXCEPTION '1279 postcheck: % lost SECURITY DEFINER', v_fn;
    END IF;
    IF coalesce((SELECT array_to_string(proconfig, ',') FROM pg_proc WHERE oid = v_sig), '') NOT LIKE '%search_path=%' THEN
      RAISE EXCEPTION '1279 postcheck: % lost its pinned search_path', v_fn;
    END IF;
    RAISE NOTICE '1279: % authorises through _merchant_owner_or_scoped_admin', v_fn;
  END LOOP;
END
$apply$;

-- ─── 5..6. the two policies that can be scoped ──────────────────────────────
DROP POLICY IF EXISTS pos_stock_reconcile_read ON public.pos_stock_reconcile;
CREATE POLICY pos_stock_reconcile_read ON public.pos_stock_reconcile FOR SELECT TO authenticated
  USING (public._merchant_owner_or_scoped_admin(merchant_id));

DROP POLICY IF EXISTS pos_stock_flags_read ON public.pos_stock_flags;
CREATE POLICY pos_stock_flags_read ON public.pos_stock_flags FOR SELECT TO authenticated
  USING (public._merchant_owner_or_scoped_admin(merchant_id));

-- ─── 7. the door that cannot be scoped ──────────────────────────────────────
-- No merchant column, no client reader, two definer writers. See the header.
DROP POLICY IF EXISTS pos_stock_backfill_log_admin ON public.pos_stock_backfill_log;

-- ─── postcheck: nothing in this lane reads is_admin any more ────────────────
DO $post$
DECLARE
  v_bad text;
  v_fn  text;
  v_def text;
BEGIN
  SELECT string_agg(policyname || ' on ' || tablename, ', ') INTO v_bad
    FROM pg_policies
   WHERE schemaname = 'public'
     AND (tablename LIKE 'pos_%')
     AND (coalesce(qual,'') || coalesce(with_check,'')) LIKE '%is_admin%';
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '1279 postcheck: these policies still name is_admin: %', v_bad;
  END IF;

  IF EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public'
              AND tablename = 'pos_stock_backfill_log' AND policyname = 'pos_stock_backfill_log_admin') THEN
    RAISE EXCEPTION '1279 postcheck: pos_stock_backfill_log_admin is still there';
  END IF;

  FOREACH v_fn IN ARRAY ARRAY['cashier_inventory_board','cashier_alert_dismiss','cashier_shortage_list','cashier_stock_reconcile_resolve'] LOOP
    v_def := pg_get_functiondef((SELECT oid FROM pg_proc WHERE proname = v_fn AND pronamespace = 'public'::regnamespace));
    IF position('is_admin()' in v_def) > 0 THEN
      RAISE EXCEPTION '1279 postcheck: % still calls is_admin()', v_fn;
    END IF;
  END LOOP;

  RAISE NOTICE '1279: four function doors and two policies are region-scoped, and the backfill log has no client read at all';
END
$post$;

COMMIT;
