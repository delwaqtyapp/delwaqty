-- Run after 968. Fixtures rolled back. pgTAP: 13 assertions, one ok per rule.
-- A  the guard is actually installed (without this the rest passes vacuously)
-- B  an active shop cannot be INSERTed without both coordinates
-- C  a pending shop with no coordinates is still allowed, and still editable
-- D  that pending shop cannot be pushed live without coordinates
-- E  with coordinates it can go live
-- F  once live it cannot lose either coordinate
-- G  the whole table satisfies the invariant
-- H  the region resolver answers from the coordinates, not from the owner
-- I  a shop with no coordinates resolves to NULL, not to somebody's preference
-- J  the demotion step is idempotent - a second run moves nothing
BEGIN;

SELECT plan(13);

CREATE TEMP TABLE t968 (id uuid);

-- A
SELECT ok(
  EXISTS (SELECT 1 FROM pg_trigger
           WHERE tgname = 'trg_merchants_require_coordinates' AND NOT tgisinternal),
  '968A: trg_merchants_require_coordinates exists - without it every assertion below passes for the wrong reason');
SELECT ok(
  to_regprocedure('public.merchants_require_coordinates_to_go_live()') IS NOT NULL,
  '968A2: merchants_require_coordinates_to_go_live() exists');

-- B
SELECT throws_ok(
  $t$ INSERT INTO public.merchants (name, status) VALUES ('zz968 insert no coords', 'active') $t$,
  '23514', NULL,
  '968B: an active shop with no coordinates is refused on INSERT');

-- C
SELECT lives_ok(
  $t$ WITH ins AS (
        INSERT INTO public.merchants (name, status) VALUES ('zz968 pending', 'pending') RETURNING id
      )
      INSERT INTO t968 (id) SELECT id FROM ins $t$,
  '968C: a pending shop with no coordinates is still allowed');
SELECT lives_ok(
  $t$ UPDATE public.merchants SET name = 'zz968 pending renamed' WHERE id = (SELECT id FROM t968) $t$,
  '968C2: and it can still be edited while it is not live');

-- D
SELECT throws_ok(
  $t$ UPDATE public.merchants SET status = 'active' WHERE id = (SELECT id FROM t968) $t$,
  '23514', NULL,
  '968D: a shop with no coordinates cannot be pushed to active');

-- E
SELECT lives_ok(
  $t$ UPDATE public.merchants
         SET latitude = 30.0444, longitude = 31.2357, status = 'active'
       WHERE id = (SELECT id FROM t968) $t$,
  '968E: with coordinates the same shop can go live');

-- F
SELECT throws_ok(
  $t$ UPDATE public.merchants SET latitude = NULL WHERE id = (SELECT id FROM t968) $t$,
  '23514', NULL,
  '968F: a live shop cannot lose its latitude');
SELECT throws_ok(
  $t$ UPDATE public.merchants SET longitude = NULL WHERE id = (SELECT id FROM t968) $t$,
  '23514', NULL,
  '968F2: a live shop cannot lose its longitude');

-- G
SELECT ok(
  (SELECT count(*) FROM public.merchants
    WHERE status = 'active' AND (latitude IS NULL OR longitude IS NULL)) = 0,
  '968G: no active shop in the table lacks coordinates');

-- H
SELECT ok(
  public._merchant_region_id((SELECT id FROM t968))
    IS NOT DISTINCT FROM public._point_region_id(30.0444, 31.2357),
  '968H: the merchant region resolver answers from the shop coordinates (_merchant_region_id = _point_region_id)');

-- I
CREATE TEMP TABLE t968_regionless AS
  WITH ins AS (
    INSERT INTO public.merchants (name, status) VALUES ('zz968 regionless', 'pending') RETURNING id
  )
  SELECT id FROM ins;
SELECT ok(
  public._merchant_region_id((SELECT id FROM t968_regionless)) IS NULL,
  '968I: a shop with no coordinates resolves to NULL rather than to a person''s region preference');

-- J
CREATE TEMP TABLE t968_moved AS
  WITH moved AS (
    UPDATE public.merchants SET status = 'pending'
     WHERE status = 'active' AND (latitude IS NULL OR longitude IS NULL)
    RETURNING 1
  )
  SELECT count(*) AS n FROM moved;
SELECT ok(
  (SELECT n FROM t968_moved) = 0,
  '968J: re-running the demotion moves nothing - the data step is idempotent');

SELECT * FROM finish();
ROLLBACK;
