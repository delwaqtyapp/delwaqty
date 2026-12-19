-- 1366 post-image pin: the measurement query.
--
-- RUN AT: master 0335197fe47aed4421c2ed3967575d2dba7d51ad, on a database built by
--         tool/apply_migration_chain.py that has reached 1366 (check part 0 below: it
--         prints the registry row for 1366 and the count of files applied after it).
-- RUN AS: postgres, one session, one statement block. Read-only: nothing here writes.
-- OUTPUT:  part 1 - one row per pinned object, in fixed order, with its own md5.
--          part 2 - ONE row: the overall md5 over the same objects in the same order.
--
-- WHY EACH OBJECT IS HERE. 1366 changes three kinds of thing, and a pin that covers only
-- one kind is a pin a later migration can walk past:
--   1. ten functions it creates or replaces outright (CREATE OR REPLACE in 1366);
--   2. three functions it patches by string surgery on their live bodies - pos_create_sale,
--      cashier_sync_push, cashier_sync_pull (1366:548-560 does pg_get_functiondef, replaces
--      the medicine loop, and EXECUTEs the result) - these have no CREATE in 1366 and are
--      exactly the ones a reader forgets;
--   3. two views and four policies it redefines (products_public, merchant_storefront, and
--      the anon/customer restrictions on products and merchants).
--
-- WHAT A MISMATCH MEANS, so the runner does not have to interpret it: if any object_md5
-- differs from the pin's recorded value at the same head, the post-image 1366 produces is
-- not the post-image the pin asserts - either a later migration re-emitted one of these
-- objects (a re-emit silently undoes 1366's change), or the chain did not reach 1366, or
-- the database was built from a different tree. The pin refuses in all three cases and the
-- object_md5 that moved names which object to read. An '<absent>' definition is the chain
-- not reaching 1366, and is a finding rather than a digest.
--
-- EXTENSION, 2026-12-20 01:47, on the security lane's reading. Two claims were wider than the
-- comparison:
--   1. the policy digest covered table, name, command, qual and with-check, but not polroles or
--      polpermissive - so re-pointing a policy at a different role set, or flipping it between
--      permissive and restrictive, left the digest identical and the pin green;
--   2. nothing pinned relrowsecurity or relforcerowsecurity on the two tables. `ALTER TABLE
--      products DISABLE ROW LEVEL SECURITY` leaves all four policies byte-identical and the pin
--      green, while the protection the pin exists to record is gone.
-- Both are now in the hashed text: the policy arm carries the role set (resolved to role NAMES,
-- not oids, so the digest survives a different cluster) and polpermissive, and two new rows carry
-- the RLS flags for products and merchants. Every digest changes with this arm; the numbers from
-- job 50554989645 are superseded and must not be recorded against this file.
--
-- CORRECTION, 2026-12-20 01:40. The first cut of this query resolved policies by
-- `c.relname = p.name` - the TABLE name - so the four policy rows asked for policies on tables
-- named after the policies, found none, and reported four absent objects. That was a defect in
-- the measurement, not a fact about the database. Policies are now pinned as a (table, policy)
-- pair, matched on pol.polname and resolved through pol.polrelid, because a policy name alone is
-- not unique across tables.
--
-- REPRODUCIBILITY. Every aggregate has a total order (ord for the object list, and
-- oid::regprocedure::text inside a function's overloads), pg_get_viewdef is called with
-- pretty-print OFF so whitespace is the catalogue's own, and nothing in the query depends
-- on the current user, the clock, or a search_path. A second run on the same database
-- reproduces both digests byte for byte.

-- ── part 0: did the chain reach 1366 ────────────────────────────────────────────────
SELECT
  (SELECT count(*) FROM supabase_migrations.schema_migrations WHERE version LIKE '1366%') AS registry_rows_1366,
  (SELECT count(*) FROM supabase_migrations.schema_migrations
    WHERE substring(version from '^[0-9]+')::bigint > 1366)                             AS applied_after_1366,
  current_database()                                                                     AS db,
  (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = '_product_is_medicine')                   AS probe_fn_present;

-- ── part 1: one row per pinned object, fixed order ──────────────────────────────────
WITH pinned(ord, kind, name, rel) AS (VALUES
  ( 1, 'function', '_medicine_category_match', NULL),
  ( 2, 'function', '_product_is_medicine', NULL),
  ( 3, 'function', '_medicine_lines_blocked', NULL),
  ( 4, 'function', '_medicine_assert_lines_allowed', NULL),
  ( 5, 'function', '_products_pharmacy_license_guard', NULL),
  ( 6, 'function', '_order_items_medicine_guard', NULL),
  ( 7, 'function', '_1366_storefront_preimage_assert', NULL),
  ( 8, 'function', '_pharmacy_merchant_staff', NULL),
  ( 9, 'function', '_pos_sales_medicine_guard', NULL),
  (10, 'function', '_valid_permission', NULL),
  (11, 'function', 'pos_create_sale', NULL),
  (12, 'function', 'cashier_sync_push', NULL),
  (13, 'function', 'cashier_sync_pull', NULL),
  (14, 'view',     'products_public', NULL),
  (15, 'view',     'merchant_storefront', NULL),
  (16, 'policy',   'products_no_medicine_to_anon',            'products'),
  (17, 'policy',   'products_no_medicine_to_customers',       'products'),
  (18, 'policy',   'merchants_no_pharmacy_to_anon',           'merchants'),
  (19, 'policy',   'merchants_no_pharmacy_to_customers',      'merchants'),
  (20, 'table',    'products',                                 NULL),
  (21, 'table',    'merchants',                                NULL)
), resolved AS (
  SELECT p.ord, p.kind, p.name,
         CASE p.kind
           WHEN 'function' THEN (
             SELECT string_agg(f.oid::regprocedure::text || E'\n' || pg_get_functiondef(f.oid),
                               E'\n---\n' ORDER BY f.oid::regprocedure::text)
               FROM pg_proc f
               JOIN pg_namespace n ON n.oid = f.pronamespace
              WHERE n.nspname = 'public' AND f.proname = p.name)
           WHEN 'view' THEN (
             SELECT pg_get_viewdef(c.oid, false)
               FROM pg_class c
               JOIN pg_namespace n ON n.oid = c.relnamespace
              WHERE n.nspname = 'public' AND c.relname = p.name AND c.relkind IN ('v', 'm'))
           WHEN 'policy' THEN (
             SELECT string_agg(
                      format('%s|%s|%s|permissive=%s|roles=%s|%s|%s',
                             c.relname, pol.polname, pol.polcmd, pol.polpermissive,
                             coalesce((SELECT string_agg(rn, ',' ORDER BY rn)
                                         FROM (SELECT CASE WHEN ro = 0 THEN 'PUBLIC'
                                                           ELSE (SELECT g.rolname FROM pg_roles g WHERE g.oid = ro)
                                                      END AS rn
                                                 FROM unnest(pol.polroles) AS ro) s), '-'),
                             coalesce(pg_get_expr(pol.polqual, pol.polrelid), '-'),
                             coalesce(pg_get_expr(pol.polwithcheck, pol.polrelid), '-')),
                      E'\n' ORDER BY c.relname, pol.polname)
               FROM pg_policy pol
               JOIN pg_class c ON c.oid = pol.polrelid
               JOIN pg_namespace n ON n.oid = c.relnamespace
              WHERE n.nspname = 'public'
                AND c.relname = p.rel
                AND pol.polname = p.name)
           WHEN 'table' THEN (
             SELECT format('%s|rls=%s|force=%s', c.relname, c.relrowsecurity, c.relforcerowsecurity)
               FROM pg_class c
               JOIN pg_namespace n ON n.oid = c.relnamespace
              WHERE n.nspname = 'public' AND c.relname = p.name AND c.relkind IN ('r', 'p'))
         END AS def
    FROM pinned p
)
SELECT ord, kind, name,
       md5(coalesce(def, '<absent>')) AS object_md5,
       coalesce(length(def), 0)       AS bytes
  FROM resolved
 ORDER BY ord;

-- ── part 2: the pin's digest, one row ───────────────────────────────────────────────
WITH pinned(ord, kind, name, rel) AS (VALUES
  ( 1, 'function', '_medicine_category_match', NULL),
  ( 2, 'function', '_product_is_medicine', NULL),
  ( 3, 'function', '_medicine_lines_blocked', NULL),
  ( 4, 'function', '_medicine_assert_lines_allowed', NULL),
  ( 5, 'function', '_products_pharmacy_license_guard', NULL),
  ( 6, 'function', '_order_items_medicine_guard', NULL),
  ( 7, 'function', '_1366_storefront_preimage_assert', NULL),
  ( 8, 'function', '_pharmacy_merchant_staff', NULL),
  ( 9, 'function', '_pos_sales_medicine_guard', NULL),
  (10, 'function', '_valid_permission', NULL),
  (11, 'function', 'pos_create_sale', NULL),
  (12, 'function', 'cashier_sync_push', NULL),
  (13, 'function', 'cashier_sync_pull', NULL),
  (14, 'view',     'products_public', NULL),
  (15, 'view',     'merchant_storefront', NULL),
  (16, 'policy',   'products_no_medicine_to_anon',            'products'),
  (17, 'policy',   'products_no_medicine_to_customers',       'products'),
  (18, 'policy',   'merchants_no_pharmacy_to_anon',           'merchants'),
  (19, 'policy',   'merchants_no_pharmacy_to_customers',      'merchants'),
  (20, 'table',    'products',                                 NULL),
  (21, 'table',    'merchants',                                NULL)
), resolved AS (
  SELECT p.ord, p.kind, p.name,
         CASE p.kind
           WHEN 'function' THEN (
             SELECT string_agg(f.oid::regprocedure::text || E'\n' || pg_get_functiondef(f.oid),
                               E'\n---\n' ORDER BY f.oid::regprocedure::text)
               FROM pg_proc f
               JOIN pg_namespace n ON n.oid = f.pronamespace
              WHERE n.nspname = 'public' AND f.proname = p.name)
           WHEN 'view' THEN (
             SELECT pg_get_viewdef(c.oid, false)
               FROM pg_class c
               JOIN pg_namespace n ON n.oid = c.relnamespace
              WHERE n.nspname = 'public' AND c.relname = p.name AND c.relkind IN ('v', 'm'))
           WHEN 'policy' THEN (
             SELECT string_agg(
                      format('%s|%s|%s|permissive=%s|roles=%s|%s|%s',
                             c.relname, pol.polname, pol.polcmd, pol.polpermissive,
                             coalesce((SELECT string_agg(rn, ',' ORDER BY rn)
                                         FROM (SELECT CASE WHEN ro = 0 THEN 'PUBLIC'
                                                           ELSE (SELECT g.rolname FROM pg_roles g WHERE g.oid = ro)
                                                      END AS rn
                                                 FROM unnest(pol.polroles) AS ro) s), '-'),
                             coalesce(pg_get_expr(pol.polqual, pol.polrelid), '-'),
                             coalesce(pg_get_expr(pol.polwithcheck, pol.polrelid), '-')),
                      E'\n' ORDER BY c.relname, pol.polname)
               FROM pg_policy pol
               JOIN pg_class c ON c.oid = pol.polrelid
               JOIN pg_namespace n ON n.oid = c.relnamespace
              WHERE n.nspname = 'public'
                AND c.relname = p.rel
                AND pol.polname = p.name)
           WHEN 'table' THEN (
             SELECT format('%s|rls=%s|force=%s', c.relname, c.relrowsecurity, c.relforcerowsecurity)
               FROM pg_class c
               JOIN pg_namespace n ON n.oid = c.relnamespace
              WHERE n.nspname = 'public' AND c.relname = p.name AND c.relkind IN ('r', 'p'))
         END AS def
    FROM pinned p
)
SELECT md5(string_agg(coalesce(def, '<absent>'), E'\n' ORDER BY ord)) AS pin_md5,
       count(*)                                                       AS objects,
       count(*) FILTER (WHERE def IS NULL)                            AS absent_objects
  FROM resolved;
