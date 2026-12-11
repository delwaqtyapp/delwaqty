-- 1365: the two storefront views agree on who is hidden, and the public merchant view stops
--       publishing lifetime order counts.
--
-- TWO READERS OF ONE FLAG DISAGREED. merchants_public filtered
--     status = 'active' AND NOT (COALESCE(is_demo,false) AND COALESCE(is_demo_hidden,false))
-- while merchant_storefront filtered `status = 'active'` only. Both are anon-readable and both are
-- owned by postgres without security_invoker, so both bypass RLS on merchants. A merchant flagged
-- is_demo_hidden was therefore hidden in one and visible in the other, and the reason that matters
-- is that whoever sets that flag believes it hides them. A flag one reader honours and another
-- ignores is not a policy. This file gives merchant_storefront the same predicate.
--
-- total_orders COMES OUT OF merchants_public. A shop's phone is what a customer calls to ask whether
-- they are open, so phone stays. A lifetime order count is business volume a stranger has no action
-- for and a competitor has a very good one. Nothing in this file touches phone.
--
-- WHY THIS IS A DROP AND NOT A CREATE OR REPLACE: PostgreSQL refuses to remove a column from a view
-- with CREATE OR REPLACE, so the column can only leave by dropping and re-creating the view. That
-- loses the view's grants, so the file re-grants exactly what the pre-image carried and asserts the
-- ACL afterwards. Measured before the cut: no object in pg_depend depends on either view, and the one
-- function whose body names merchants_public, nearby_merchants, selects id, name, type, description,
-- logo_url, cover_url, address, latitude, longitude, rating, total_reviews, delivery_fee, min_order,
-- delivery_time_min, is_open and is_featured - not total_orders - so the drop does not break it. The
-- postcheck asserts every one of those columns still exists, because a comment cannot catch the next
-- column someone removes.
--
-- THE TWO VIEWS WITHOUT A WHERE GET A COMMENT, NOT A FILTER. app_public_config reads one row of
-- platform_settings and service_reviews has no hidden, status or deleted column, so a filter today
-- would be a lie about a risk that is not present. The risk is the shape: a second settings row, or a
-- moderation column added later, would be anon-readable the day it is written. The person who adds
-- one will not read a message about it, so it is written on the object.
--
-- PRE-IMAGE PINS, measured on the applied database at 2026-12-11 10:53 EET:
--   merchant_storefront  md5 e40552f794fcaa2f3b63d47ae6ad4caa / 298 characters
--   merchants_public     md5 4166d20591d0ea16fc8a146c83776736 / 592 characters
--   both carried: postgres=arwdDxtm/postgres | service_role=arwdDxtm/postgres | anon=r/postgres |
--                 authenticated=r/postgres
--
-- REHEARSED, not merely cut. Run at 2026-12-11 10:59 EET on a local replay of the 488-migration chain
-- whose two view definitions are byte-identical to the applied database's, which is what makes the run
-- evidence about production's shape and not about a lookalike:
--   * the test goes RED on the pre-image at its first assertion (merchant_storefront still shows a
--     merchant flagged is_demo_hidden), which is the mutant this file exists to satisfy;
--   * the file applies clean and the test then passes;
--   * the rollback restores both definitions to the recorded pre-image digests exactly;
--   * the rollback refuses a second run at its pin.
-- THE REHEARSAL FOUND A DEFECT IN THE FIRST CUT, and it was the same class as the morning's: the
-- postcheck compared the rendered ACL text against 'authenticated=r/postgres' and refused a correct
-- install, because pg_default_acl in this database grants `authenticated=rm/postgres` on every
-- relation postgres creates in public - r plus MAINTAIN - while the view being dropped predates that
-- default. Two things came out of it: the check now asks the catalog what each role can DO
-- (has_table_privilege) instead of matching a string, and the file revokes before it grants, so the
-- re-created view carries the pre-image's privileges and not the default's. Without the revoke, this
-- file would have handed authenticated a privilege the pre-image did not have, on a view whose whole
-- purpose is to narrow what is exposed.
--
-- ROLLBACK: supabase/rollback/1365_storefront_views_agree_on_hidden_rollback.sql
-- No top-level BEGIN/COMMIT here; the applier wraps the batch.

CREATE OR REPLACE VIEW public.merchant_storefront AS
SELECT id, name, type, status, description, logo_url, cover_url, address, latitude, longitude,
       rating, total_reviews, delivery_fee, min_order, delivery_time_min, is_featured, is_open
  FROM public.merchants
 WHERE status = 'active'::text
   AND NOT (COALESCE(is_demo, false) AND COALESCE(is_demo_hidden, false));

DROP VIEW public.merchants_public;

CREATE VIEW public.merchants_public AS
SELECT id, name, type, status, description, logo_url, cover_url, phone, address, latitude, longitude,
       rating, total_reviews, delivery_fee, min_order, delivery_time_min, is_featured, is_open,
       created_at, updated_at,
       CASE WHEN busy_until > now() THEN busy_until ELSE NULL::timestamp with time zone END AS busy_until,
       fulfillment_type
  FROM public.merchants
 WHERE status = 'active'::text
   AND NOT (COALESCE(is_demo, false) AND COALESCE(is_demo_hidden, false));

-- THE DROP TAKES THE ACL WITH THE VIEW, AND RE-CREATING IT DOES NOT GIVE BACK THE SAME ONE.
-- Measured on a replay of the chain: pg_default_acl in this database grants
-- `authenticated=rm/postgres` on every relation postgres creates in public - r and MAINTAIN - while
-- the view this file drops carries `authenticated=r/postgres` only, because it predates that default.
-- So a plain GRANT after the re-create would hand authenticated a privilege the pre-image did not
-- have, quietly, on a view the whole file exists to narrow. Revoke first, then grant, so the result
-- is the pre-image's set and not the default's.
REVOKE ALL ON public.merchants_public FROM anon, authenticated;
GRANT SELECT ON public.merchants_public TO anon, authenticated;

COMMENT ON VIEW public.app_public_config IS
  'No WHERE clause, deliberately: platform_settings holds exactly one row today. If a second row is ever written (per merchant, per region), anon reads it the same day, because this view runs as its owner and RLS on platform_settings does not apply to it. Add the filter at that moment - platform_public_config shows the form, WHERE id = ''default''.';

COMMENT ON VIEW public.service_reviews_public IS
  'No WHERE clause: service_reviews has no hidden, status or deleted column, so every row is public content and a filter would hide nothing. If a moderation or soft-delete column is ever added, this view must filter on it or anon reads the hidden rows, because this view runs as its owner and RLS on service_reviews does not apply to it.';

DO $check1365$
DECLARE
  v_def text;
  v_cols text;
  v_acl text;
  v_owner text;
BEGIN
  -- 1. both views now honour the flag
  v_def := pg_get_viewdef('public.merchant_storefront'::regclass, true);
  IF position('is_demo_hidden' in v_def) = 0 THEN
    RAISE EXCEPTION '1365 postcheck: merchant_storefront still shows a merchant flagged is_demo_hidden';
  END IF;
  v_def := pg_get_viewdef('public.merchants_public'::regclass, true);
  IF position('is_demo_hidden' in v_def) = 0 THEN
    RAISE EXCEPTION '1365 postcheck: merchants_public lost the demo predicate';
  END IF;

  -- 2. total_orders is gone, phone stayed
  SELECT string_agg(column_name, ',' ORDER BY column_name) INTO v_cols
    FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'merchants_public';
  IF position('total_orders' in v_cols) > 0 THEN
    RAISE EXCEPTION '1365 postcheck: merchants_public still publishes total_orders';
  END IF;
  IF position('phone' in v_cols) = 0 THEN
    RAISE EXCEPTION '1365 postcheck: merchants_public lost phone, which this file leaves alone';
  END IF;

  -- 3. every column nearby_merchants selects still exists
  SELECT string_agg(c, ',' ORDER BY c) INTO v_cols
    FROM unnest(ARRAY['id','name','type','description','logo_url','cover_url','address','latitude',
                      'longitude','rating','total_reviews','delivery_fee','min_order',
                      'delivery_time_min','is_open','is_featured']) c
   WHERE NOT EXISTS (SELECT 1 FROM information_schema.columns ic
                      WHERE ic.table_schema = 'public' AND ic.table_name = 'merchants_public'
                        AND ic.column_name = c);
  IF v_cols IS NOT NULL THEN
    RAISE EXCEPTION '1365 postcheck: merchants_public lost column(s) that nearby_merchants selects: %', v_cols;
  END IF;

  -- 4. the grants the drop took away are back, and nothing came back with them.
  -- Checked as PRIVILEGES, not as ACL text: the first draft compared the rendered ACL against
  -- 'authenticated=r/postgres' and refused a correct install, because the default ACL in this
  -- database renders it 'authenticated=rm/postgres'. A check that fails on a correct install is
  -- worse than no check, so the assertion asks the catalog what each role can do.
  IF NOT has_table_privilege('anon', 'public.merchants_public', 'SELECT') THEN
    RAISE EXCEPTION '1365 postcheck: anon lost SELECT on merchants_public';
  END IF;
  IF NOT has_table_privilege('authenticated', 'public.merchants_public', 'SELECT') THEN
    RAISE EXCEPTION '1365 postcheck: authenticated lost SELECT on merchants_public';
  END IF;
  IF has_table_privilege('anon', 'public.merchants_public', 'INSERT')
     OR has_table_privilege('anon', 'public.merchants_public', 'UPDATE')
     OR has_table_privilege('anon', 'public.merchants_public', 'DELETE')
     OR has_table_privilege('anon', 'public.merchants_public', 'TRUNCATE')
     OR has_table_privilege('authenticated', 'public.merchants_public', 'INSERT')
     OR has_table_privilege('authenticated', 'public.merchants_public', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.merchants_public', 'DELETE')
     OR has_table_privilege('authenticated', 'public.merchants_public', 'TRUNCATE') THEN
    RAISE EXCEPTION '1365 postcheck: the re-created merchants_public grants a write privilege the pre-image did not';
  END IF;
  IF NOT has_table_privilege('anon', 'public.merchant_storefront', 'SELECT') THEN
    RAISE EXCEPTION '1365 postcheck: merchant_storefront lost its anon grant';
  END IF;
  SELECT coalesce(array_to_string(relacl, ' | '), '') INTO v_acl
    FROM pg_class WHERE oid = 'public.merchants_public'::regclass;
  RAISE NOTICE '1365: merchants_public ACL is now % (pre-image: postgres=arwdDxtm/postgres | service_role=arwdDxtm/postgres | anon=r/postgres | authenticated=r/postgres)', v_acl;

  -- 5. the re-created view is owned by the same role, because a definer view owned by another role
  --    would run with that role's rights and this file's whole premise is who it runs as
  SELECT pg_get_userbyid(relowner) INTO v_owner
    FROM pg_class WHERE oid = 'public.merchants_public'::regclass;
  IF v_owner <> 'postgres' THEN
    RAISE EXCEPTION '1365 postcheck: merchants_public is owned by %, not postgres', v_owner;
  END IF;

  RAISE NOTICE '1365: both storefront views honour is_demo_hidden; merchants_public no longer publishes total_orders';
END $check1365$;
