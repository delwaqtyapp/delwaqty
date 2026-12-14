-- Rollback for 1382_pharmacy_license_remaining_deltas.sql.
--
-- Restores the pre-1382 state on either apply state:
--   * _pharmacy_license_can_decide returns to the 1355 body
--     (prosrc md5 d740ac6b91f4635879aa684fc87566cd, length 757).
--   * search_products_ar / search_merchants_ar return to their
--     baseline bodies (the 1382 insertions removed; the 588 grant
--     closure is untouched either way).
--   * the events append-only triggers and their function drop;
--     1355's grant closure (no client access, service_role
--     UPDATE/DELETE revoked) remains as it was.
--   * _medicine_category_match / _product_is_medicine drop ONLY
--     when 1366 is absent (no _medicine_lines_blocked): where
--     1366 is applied those bodies are 1366's and stay. The search
--     bodies are restored first, so nothing 1382 installed still
--     reads them at drop time.
-- Refuses on drift the same way the migration does. No top-level
-- BEGIN/COMMIT (applier wraps).

-- ── G1: decide predicate back to the 1355 body ───────────────────
DO $rb1382_decider_pin$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public._pharmacy_license_can_decide(uuid,uuid)');
  IF md5(v_src) = 'd740ac6b91f4635879aa684fc87566cd' AND length(v_src) = 757 THEN
    RETURN; -- already rolled back
  END IF;
  IF position('/* 1382 */' in v_src) = 0 THEN
    RAISE EXCEPTION '1382 rollback aborted: _pharmacy_license_can_decide is neither the 1355 body nor the 1382 body - reconcile before rolling back';
  END IF;
END $rb1382_decider_pin$;

CREATE OR REPLACE FUNCTION public._pharmacy_license_can_decide(p_actor uuid, p_merchant_id uuid)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT CASE
    WHEN p_actor IS NULL THEN false
    WHEN public._is_owner_uid(p_actor) THEN true
    WHEN NOT public._is_active_admin_uid(p_actor) THEN false
    WHEN EXISTS (SELECT 1 FROM public.merchants m
                  WHERE m.id = p_merchant_id AND m.owner_user_id = p_actor) THEN false
    ELSE EXISTS (SELECT 1 FROM public.admin_permission_grants g
                  WHERE g.admin_id = p_actor
                    AND g.permission = 'PHARMACY_LICENSE_APPROVE'
                    AND (g.region_id IS NULL
                         OR (public._merchant_region_id(p_merchant_id) IS NOT NULL
                             AND public._region_within(g.region_id,
                                   public._merchant_region_id(p_merchant_id)))))
  END;
$function$;
REVOKE ALL ON FUNCTION public._pharmacy_license_can_decide(uuid, uuid) FROM PUBLIC, anon, authenticated;

-- ── G2: search bodies back to baseline ───────────────────────────
DO $rb1382_searchp$
DECLARE
  v_def text;
  v_inserted constant text := $A$    FROM products p
   WHERE NOT public._product_is_medicine(p.merchant_id, p.is_medicine, p.name, p.name_ar, p.category)
     AND NOT EXISTS (SELECT 1 FROM public.merchants m1382 WHERE m1382.id = p.merchant_id AND m1382.type = 'pharmacy') /* 1382 */
     AND ($A$;
  v_anchor constant text := $A$    FROM products p
   WHERE
     ($A$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.search_products_ar(text,integer)'));
  IF position('/* 1382 */' in v_def) = 0 THEN
    RETURN; -- already rolled back
  END IF;
  IF (length(v_def) - length(replace(v_def, v_inserted, ''))) / length(v_inserted) <> 1 THEN
    RAISE EXCEPTION '1382 rollback aborted: search_products_ar 1382 insertion not found exactly once - reconcile before rolling back';
  END IF;
  EXECUTE replace(v_def, v_inserted, v_anchor);
  IF position('/* 1382 */' in pg_get_functiondef(to_regprocedure('public.search_products_ar(text,integer)'))) > 0 THEN
    RAISE EXCEPTION '1382 rollback postcheck failed for search_products_ar';
  END IF;
END $rb1382_searchp$;

DO $rb1382_searchm$
DECLARE
  v_def text;
  v_inserted constant text := $A$    FROM merchants m
   WHERE m.type <> 'pharmacy' /* 1382 */
     AND ($A$;
  v_anchor constant text := $A$    FROM merchants m
   WHERE
     ($A$;
BEGIN
  v_def := pg_get_functiondef(to_regprocedure('public.search_merchants_ar(text,integer)'));
  IF position('/* 1382 */' in v_def) = 0 THEN
    RETURN; -- already rolled back
  END IF;
  IF (length(v_def) - length(replace(v_def, v_inserted, ''))) / length(v_inserted) <> 1 THEN
    RAISE EXCEPTION '1382 rollback aborted: search_merchants_ar 1382 insertion not found exactly once - reconcile before rolling back';
  END IF;
  EXECUTE replace(v_def, v_inserted, v_anchor);
  IF position('/* 1382 */' in pg_get_functiondef(to_regprocedure('public.search_merchants_ar(text,integer)'))) > 0 THEN
    RAISE EXCEPTION '1382 rollback postcheck failed for search_merchants_ar';
  END IF;
END $rb1382_searchm$;

-- ── G3: events triggers drop ─────────────────────────────────────
DROP TRIGGER IF EXISTS trg_pharmacy_license_events_append_only ON public.merchant_pharmacy_license_events;
DROP TRIGGER IF EXISTS trg_pharmacy_license_events_no_truncate ON public.merchant_pharmacy_license_events;
DROP FUNCTION IF EXISTS public._pharmacy_license_events_append_only();

-- ── G2 definitions: drop only where 1366 does not own them ───────
DO $rb1382_defs$
BEGIN
  IF to_regprocedure('public._medicine_lines_blocked(uuid,jsonb)') IS NULL THEN
    DROP FUNCTION IF EXISTS public._product_is_medicine(uuid, boolean, text, text, text);
    DROP FUNCTION IF EXISTS public._medicine_category_match(text);
  END IF;
END $rb1382_defs$;

-- ── postcheck ────────────────────────────────────────────────────
DO $rb1382_post$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public._pharmacy_license_can_decide(uuid,uuid)');
  IF md5(v_src) <> 'd740ac6b91f4635879aa684fc87566cd' OR length(v_src) <> 757 THEN
    RAISE EXCEPTION '1382 rollback postcheck: _pharmacy_license_can_decide is not the 1355 body';
  END IF;
  IF position('/* 1382 */' in pg_get_functiondef(to_regprocedure('public.search_products_ar(text,integer)'))) > 0
     OR position('/* 1382 */' in pg_get_functiondef(to_regprocedure('public.search_merchants_ar(text,integer)'))) > 0 THEN
    RAISE EXCEPTION '1382 rollback postcheck: a search body still carries the 1382 exclusion';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_trigger
              WHERE tgrelid = 'public.merchant_pharmacy_license_events'::regclass
                AND tgname IN ('trg_pharmacy_license_events_append_only',
                               'trg_pharmacy_license_events_no_truncate')
                AND NOT tgisinternal) THEN
    RAISE EXCEPTION '1382 rollback postcheck: an events append-only trigger remains';
  END IF;
END $rb1382_post$;

NOTIFY pgrst, 'reload schema';
