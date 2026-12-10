-- 1340_merchant_inventory_page.sql
-- A paged, searchable inventory read, so product 1,001 is reachable rather than only
-- announced.
--
-- The defect this closes: cashier_inventory_board returns the merchant's whole stock set
-- in one jsonb aggregate. It does not truncate - a single jsonb row is not subject to
-- PostgREST max_rows - so a merchant with 4,000 tracked products receives all 4,000, and
-- that is exactly why the board cannot be paged, cannot be searched server-side, and grows
-- with the catalogue. On the catalogue side the same shape of read IS cut at 1000 rows with
-- no error; the products screen now says so in words (1382). This function is the read that
-- makes neither of those the end of the story.
--
-- Why one jsonb row rather than a set-returning function: a set is what gets silently
-- capped. A single aggregate row cannot be, so this read can never come back short without
-- saying so - and it does say so, because `total` is the count of rows that match the
-- search, not the count that fit on the page. The screen can then write "3 of 412 matching"
-- from facts rather than from the length of the list it happens to hold.
--
-- Ordering is (stock_quantity, id). The id is not decoration: stock ties are the common case
-- on a stock board, and a page boundary inside a tie moves between requests when the sort
-- has no tiebreaker, so a merchant scrolling sees one product twice and never sees another.
-- The catalogue pager, when it comes, needs (created_at, id) for the same reason and gets
-- its own number.
--
-- The limit is clamped here, deliberately, at 200. Ruling on this migration: a test asserts
-- what the function actually does rather than what it was meant to do, so the clamp is part
-- of the contract and the pgTAP file asserts it. Nothing downstream caps this read, because
-- it returns one row.
--
-- Search is a substring match on name, name_ar and barcode, which is the rule the client
-- search already applies to the loaded list (1382). Both sides agree at every page size, so
-- turning paging on does not change what a query finds. The barcode predicate is not
-- index-friendly by design: a leading wildcard cannot use a btree index, and a barcode is
-- short enough that the scan cost is bounded by the merchant's own rows.
--
-- `total` counts inventory rows - products that track stock - not the merchant's catalogue.
-- A product with a NULL stock_quantity has no stock row on any screen and is not in this
-- read; get_my_products_count remains the catalogue figure, and 1382's notice uses it.
--
-- No base-table grant is added here and none is needed: the function is SECURITY DEFINER
-- behind the same ownership guard the board uses, and only `authenticated` may execute it.
-- get_my_products is untouched - 451 pins the md5 of that body
-- (a22571561696459d78af4b54a486613f) and this file does not go near it.


CREATE OR REPLACE FUNCTION public.merchant_inventory_page(
  p_merchant_id uuid,
  p_limit integer DEFAULT 50,
  p_offset integer DEFAULT 0,
  p_search text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  -- The clamp is the contract: at least one row, never more than 200 in one page.
  v_limit integer := LEAST(GREATEST(COALESCE(p_limit, 50), 1), 200);
  v_offset integer := GREATEST(COALESCE(p_offset, 0), 0);
  v_search text := NULLIF(btrim(COALESCE(p_search, '')), '');
BEGIN
  IF v_uid IS NULL OR NOT (public.is_admin() OR public.is_merchant_owner(p_merchant_id)) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  RETURN (
    WITH matched AS (
      SELECT p.id,
             p.name,
             p.name_ar,
             p.barcode,
             p.image_url,
             p.price,
             p.is_available,
             p.shelf_qty,
             p.store_qty,
             COALESCE(p.stock_quantity, 0) AS total,
             COALESCE(p.reorder_level, 3) AS reorder_level,
             p.lead_time_days,
             p.tracks_expiry,
             CASE WHEN COALESCE(p.stock_quantity, 0) <= 0 THEN 'empty'
                  ELSE 'ok' END AS stock_state
        FROM public.products p
       WHERE p.merchant_id = p_merchant_id
         AND p.stock_quantity IS NOT NULL
         AND (v_search IS NULL
              OR p.name ILIKE '%' || v_search || '%'
              OR p.name_ar ILIKE '%' || v_search || '%'
              OR p.barcode ILIKE '%' || v_search || '%')
    ), page AS (
      SELECT m.*, count(*) OVER () AS matched_count
        FROM matched m
       ORDER BY m.total ASC, m.id
       LIMIT v_limit OFFSET v_offset
    )
    SELECT jsonb_build_object(
      'ok', true,
      'generated_at', now(),
      'limit', v_limit,
      'offset', v_offset,
      'search', v_search,
      -- Rows that match the search, not rows on this page. A page past the end has no
      -- window row to read it from, so it is counted directly rather than reported as 0.
      'total', COALESCE(
        (SELECT pg.matched_count FROM page pg LIMIT 1),
        (SELECT count(*) FROM matched)
      ),
      'items', COALESCE((
        SELECT jsonb_agg(
                 jsonb_build_object(
                   -- The keys stockItemFromBoardRow reads, unchanged, so the client's
                   -- board mapping works on this payload without a second shape.
                   'id', pg.id,
                   'name', pg.name,
                   'name_ar', pg.name_ar,
                   'barcode', pg.barcode,
                   'image_url', pg.image_url,
                   'price', pg.price,
                   'is_available', pg.is_available,
                   'total', pg.total,
                   'reorder_level', pg.reorder_level,
                   'shelf', pg.shelf_qty,
                   'store', pg.store_qty,
                   'stock_state', pg.stock_state,
                   'lead_time_days', pg.lead_time_days,
                   'tracks_expiry', pg.tracks_expiry
                 ) ORDER BY pg.total ASC, pg.id)
          FROM page pg
      ), '[]'::jsonb)
    )
  );
END;
$function$;

COMMENT ON FUNCTION public.merchant_inventory_page(uuid, integer, integer, text) IS
  'One page of a merchant''s stock rows, ordered by (stock_quantity, id), with the count of rows matching the search. Returns a single jsonb row so no row cap can shorten it silently. p_limit is clamped to 1..200.';

REVOKE ALL ON FUNCTION public.merchant_inventory_page(uuid, integer, integer, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.merchant_inventory_page(uuid, integer, integer, text) TO authenticated;
