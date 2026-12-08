-- 1148, who funded a coupon is decided when the order is created and recorded on the order.
--
-- 1096 decided the merchant's commission base and the platform's coupon credit from the
-- coupon's funder, and asked that question of the live public.coupons row at five places:
--
--   * _record_order_settlement  merchant base        (1096 section 4)
--   * _record_order_settlement  platform coupon paid (1096 section 4b, inferred from the base)
--   * _record_delivery_earnings merchant base        (1096 section 5)
--   * _749_post_remittance_commissions platform coupon (1096 section 7, inferred from the base)
--   * _749_post_remittance_commissions fallback base (1096 section 7, the no-commission-row case)
--
-- 1096's own header records coupons.merchant_id as admin-editable, and its section 7 protects the
-- scan by reading the frozen base off platform_commissions. The places that WRITE that base have
-- nothing frozen to read yet, so between order creation and settlement a single admin edit to
-- coupons.merchant_id moves the merchant's commission and the platform's coupon credit, silently,
-- leaving no record that either moved. A money rule an admin edit can move with no trace is the
-- thing this file removes.
--
-- The funder is a fact about the order, fixed when the coupon was applied, so it is recorded on
-- the order, once, and every reader reads the record:
--
--   * orders.coupon_funder_merchant_id holds the coupon's merchant_id at creation. NULL with a
--     coupon means the platform funded it. NULL with no coupon means no coupon.
--   * a BEFORE INSERT OR UPDATE OF coupon_id trigger on public.orders stamps it, so the record
--     holds for every writer, including an order path that does not exist yet. orders.coupon_id
--     has exactly one writer today, create_order's INSERT (221:156-162), and nothing updates it.
--     The trigger covers the day that stops being true, and it does not fire on this file's own
--     backfill, which writes only the new column.
--   * public._order_platform_coupon, which 1096 created and nothing called, becomes the single
--     seam. Its contract is unchanged: 0 when there is no coupon or the shop funded it, the
--     coupon amount when the platform did.
--   * the two inferences (a frozen base at or above the subtotal means the platform funded it)
--     are replaced by the same read. An inference is a guess about a base. The column is the
--     record.
--
-- A MISSING COUPON ROW RAISES. NULL with a coupon is this file's encoding for "the platform
-- funded it", so a deleted coupon row defaulted to NULL would turn a shop-funded order into a
-- platform-funded one, the same silent wrong answer this file exists to stop, arriving through
-- the fix. The trigger raises and names the order and the coupon.
--
-- A CHECK keeps the pair honest: an order with no coupon has no funder.
--
-- On the backfill: it stamps today's coupon row on open orders. That is the best available
-- answer, and it is not necessarily what the funder was at creation, because no record of the
-- funder existed before this column. Orders that already carry a commission row are left NULL:
-- their bases are frozen in platform_commissions and this file does not invent a history for
-- them. An open order whose coupon row is gone raises, and the file changes nothing.
--
-- Order of application: this file reads the bodies 1096 writes, so 1096 must be applied first.
-- Every patch below is anchored string surgery on the body the target actually has: each anchor
-- must appear exactly once or the file refuses and changes nothing. Re-running it is a NOTICE,
-- not a second patch. No top-level BEGIN/COMMIT. Rollback at the end.

-- ─── 1. the record ───────────────────────────────────────────────────────────────────────
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS coupon_funder_merchant_id uuid;

COMMENT ON COLUMN public.orders.coupon_funder_merchant_id IS
  'The merchant who funded this order''s coupon, stamped from coupons.merchant_id when the order was created. NULL with a coupon means the platform funded it. Written by orders_stamp_coupon_funder, never by an application path.';

DO $ck$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.orders'::regclass
                    AND conname  = 'orders_coupon_funder_requires_coupon') THEN
    ALTER TABLE public.orders
      ADD CONSTRAINT orders_coupon_funder_requires_coupon
      CHECK (coupon_id IS NOT NULL OR coupon_funder_merchant_id IS NULL) NOT VALID;
  END IF;
END $ck$;

-- NOT VALID takes no long lock on a live table; the validation is its own pass.
DO $vk$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_constraint
              WHERE conrelid = 'public.orders'::regclass
                AND conname  = 'orders_coupon_funder_requires_coupon'
                AND NOT convalidated) THEN
    ALTER TABLE public.orders VALIDATE CONSTRAINT orders_coupon_funder_requires_coupon;
  END IF;
END $vk$;

-- ─── 2. the stamp ────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.orders_stamp_coupon_funder()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $ff$
DECLARE v_merchant uuid;
BEGIN
  IF NEW.coupon_id IS NULL THEN
    NEW.coupon_funder_merchant_id := NULL;
    RETURN NEW;
  END IF;

  SELECT c.merchant_id INTO v_merchant
    FROM public.coupons c
   WHERE c.id = NEW.coupon_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'order % references coupon %, which does not exist; refusing to record who funded it',
                    NEW.id, NEW.coupon_id
      USING ERRCODE = 'foreign_key_violation',
            HINT = 'NULL with a coupon means the platform funded it. A missing coupon row cannot be defaulted to that, because it would turn a shop-funded order into a platform-funded one.';
  END IF;

  NEW.coupon_funder_merchant_id := v_merchant;
  RETURN NEW;
END $ff$;
REVOKE ALL ON FUNCTION public.orders_stamp_coupon_funder() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS orders_stamp_coupon_funder ON public.orders;
CREATE TRIGGER orders_stamp_coupon_funder
  BEFORE INSERT OR UPDATE OF coupon_id ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public.orders_stamp_coupon_funder();

-- ─── 3. the seam reads the record ────────────────────────────────────────────────────────
-- Contract unchanged from 1096: 0 when there is no coupon or the shop funded it, the coupon
-- amount when the platform did. A missing order still returns NULL, and every call site
-- coalesces.
CREATE OR REPLACE FUNCTION public._order_platform_coupon(p_order uuid)
 RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT CASE WHEN o.coupon_id IS NOT NULL AND o.coupon_funder_merchant_id IS NULL
              THEN COALESCE(o.discount, 0) ELSE 0 END
    FROM public.orders o
   WHERE o.id = p_order;
$function$;
REVOKE ALL ON FUNCTION public._order_platform_coupon(uuid) FROM PUBLIC, anon, authenticated;

-- ─── 4. _record_order_settlement: the merchant base reads the record
-- An admin edit to coupons.merchant_id between creation and settlement moved this base.
DO $s4$
DECLARE v_defs text[]; v_def text; v_new text; v_cnt int;
  v_a constant text := $q$      -- 1096: a merchant-funded coupon means the shop set a lower
      -- price, so the platform charges its rate on what the customer actually paid for goods.
      -- A platform-funded coupon is the platform's own money, so the base stays the full
      -- goods value.
      v_gross := COALESCE(o.subtotal, 0);
      IF o.coupon_id IS NOT NULL AND COALESCE(o.discount, 0) > 0
         AND EXISTS (SELECT 1 FROM public.coupons c
                      WHERE c.id = o.coupon_id AND c.merchant_id IS NOT NULL) THEN$q$;
  v_r constant text := $q$      -- 1148: the funder is recorded on this order at creation, not asked of the coupon row
      -- at settlement. coupons.merchant_id is admin-editable, so asking the row let one edit
      -- move the merchant's base and the platform's coupon credit with no record that
      -- either had moved.
      v_gross := COALESCE(o.subtotal, 0);
      IF o.coupon_id IS NOT NULL AND COALESCE(o.discount, 0) > 0
         AND COALESCE(public._order_platform_coupon(o.id), 0) = 0 THEN$q$;
BEGIN
  SELECT array_agg(pg_get_functiondef(p.oid)) INTO v_defs
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = '_record_order_settlement';
  IF coalesce(array_length(v_defs, 1), 0) <> 1 THEN
    RAISE EXCEPTION '_record_order_settlement: % definitions in public, expected exactly 1; nothing changed',
                    coalesce(array_length(v_defs, 1), 0);
  END IF;
  v_def := v_defs[1];
  IF position(v_r in v_def) > 0 THEN
    RAISE NOTICE '1148: _record_order_settlement already patched';
    RETURN;
  END IF;
  v_cnt := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_cnt <> 1 THEN
    RAISE EXCEPTION '_record_order_settlement: anchor appears % times in _record_order_settlement, expected 1; nothing changed. 1096 must be applied first.', v_cnt;
  END IF;
  v_new := replace(v_def, v_a, v_r);
  EXECUTE v_new;
END $s4$;
-- ─── 5. _record_order_settlement: the platform coupon credit reads the record
-- This credit was inferred from the base equalling the subtotal; the record decides it.
DO $s5$
DECLARE v_defs text[]; v_def text; v_new text; v_cnt int;
  v_a constant text := $q$      -- 1096: the platform's coupon is paid to the shop here, at settlement, and not only
      -- at the remittance scan: a fully coupon-funded order has no goods obligation, so no
      -- token is issued for it and the scan never runs.
      IF COALESCE(v_gross, 0) >= COALESCE(o.subtotal, 0) AND COALESCE(o.discount, 0) > 0 THEN$q$;
  v_r constant text := $q$      -- 1148: the platform's coupon is paid to the shop here, at settlement, and not only
      -- at the remittance scan: a fully coupon-funded order has no goods obligation, so no
      -- token is issued for it and the scan never runs. Whether the platform funded it is
      -- read from this order's own record, not inferred from the base computed above.
      IF COALESCE(public._order_platform_coupon(o.id), 0) > 0 THEN$q$;
BEGIN
  SELECT array_agg(pg_get_functiondef(p.oid)) INTO v_defs
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = '_record_order_settlement';
  IF coalesce(array_length(v_defs, 1), 0) <> 1 THEN
    RAISE EXCEPTION '_record_order_settlement: % definitions in public, expected exactly 1; nothing changed',
                    coalesce(array_length(v_defs, 1), 0);
  END IF;
  v_def := v_defs[1];
  IF position(v_r in v_def) > 0 THEN
    RAISE NOTICE '1148: _record_order_settlement already patched';
    RETURN;
  END IF;
  v_cnt := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_cnt <> 1 THEN
    RAISE EXCEPTION '_record_order_settlement: anchor appears % times in _record_order_settlement, expected 1; nothing changed. 1096 must be applied first.', v_cnt;
  END IF;
  v_new := replace(v_def, v_a, v_r);
  EXECUTE v_new;
END $s5$;
-- ─── 6. _record_delivery_earnings: the merchant base reads the record
-- The cash path had the same exposure as section 1.
DO $s6$
DECLARE v_defs text[]; v_def text; v_new text; v_cnt int;
  v_a constant text := $q$        -- 1096: a merchant-funded coupon means the shop set a lower
        -- price; the platform charges its rate on what the customer actually paid for goods.
        v_gross := COALESCE(v_order.subtotal, 0);
        IF v_order.coupon_id IS NOT NULL AND COALESCE(v_order.discount, 0) > 0
           AND EXISTS (SELECT 1 FROM public.coupons c
                        WHERE c.id = v_order.coupon_id AND c.merchant_id IS NOT NULL) THEN$q$;
  v_r constant text := $q$        -- 1148: the funder is recorded on this order at creation, not asked of the coupon row
        -- at settlement, for the same reason as in _record_order_settlement.
        v_gross := COALESCE(v_order.subtotal, 0);
        IF v_order.coupon_id IS NOT NULL AND COALESCE(v_order.discount, 0) > 0
           AND COALESCE(public._order_platform_coupon(v_order.id), 0) = 0 THEN$q$;
BEGIN
  SELECT array_agg(pg_get_functiondef(p.oid)) INTO v_defs
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = '_record_delivery_earnings';
  IF coalesce(array_length(v_defs, 1), 0) <> 1 THEN
    RAISE EXCEPTION '_record_delivery_earnings: % definitions in public, expected exactly 1; nothing changed',
                    coalesce(array_length(v_defs, 1), 0);
  END IF;
  v_def := v_defs[1];
  IF position(v_r in v_def) > 0 THEN
    RAISE NOTICE '1148: _record_delivery_earnings already patched';
    RETURN;
  END IF;
  v_cnt := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_cnt <> 1 THEN
    RAISE EXCEPTION '_record_delivery_earnings: anchor appears % times in _record_delivery_earnings, expected 1; nothing changed. 1096 must be applied first.', v_cnt;
  END IF;
  v_new := replace(v_def, v_a, v_r);
  EXECUTE v_new;
END $s6$;
-- ─── 7. _749_post_remittance_commissions: the platform coupon reads the record
-- The scan inferred the funder from a frozen base; the record decides it.
DO $s7$
DECLARE v_defs text[]; v_def text; v_new text; v_cnt int;
  v_a constant text := $q$  -- 1096: the platform's coupon is money the platform owes the shop for goods nobody paid
  -- for, so it is paid here, above the zero-goods return. Who funded it is read from the
  -- frozen base on this order's commission row (a platform-funded base is the full
  -- subtotal) and the amount from orders.discount, because coupons.merchant_id is an
  -- admin-editable column: recomputing from it would let one edit after delivery turn a
  -- shop-funded coupon into a platform-funded one and pay the shop for its own discount.
  SELECT CASE WHEN COALESCE(pc.gross_amount, -1) >= COALESCE(o.subtotal, 0)
              THEN COALESCE(o.discount, 0) ELSE 0 END
    INTO v_pc
    FROM public.orders o
    LEFT JOIN public.platform_commissions pc
      ON pc.reference_type = 'order' AND pc.reference_id = o.id
   WHERE o.id = p_order;$q$;
  v_r constant text := $q$  -- 1148: the platform's coupon is money the platform owes the shop for goods nobody paid
  -- for, so it is paid here, above the zero-goods return. Who funded it is read from this
  -- order's own record, written when the order was created, and the amount from
  -- orders.discount. Neither moves when an admin edits coupons.merchant_id.
  SELECT COALESCE(public._order_platform_coupon(o.id), 0)
    INTO v_pc
    FROM public.orders o
   WHERE o.id = p_order;$q$;
BEGIN
  SELECT array_agg(pg_get_functiondef(p.oid)) INTO v_defs
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = '_749_post_remittance_commissions';
  IF coalesce(array_length(v_defs, 1), 0) <> 1 THEN
    RAISE EXCEPTION '_749_post_remittance_commissions: % definitions in public, expected exactly 1; nothing changed',
                    coalesce(array_length(v_defs, 1), 0);
  END IF;
  v_def := v_defs[1];
  IF position(v_r in v_def) > 0 THEN
    RAISE NOTICE '1148: _749_post_remittance_commissions already patched';
    RETURN;
  END IF;
  v_cnt := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_cnt <> 1 THEN
    RAISE EXCEPTION '_749_post_remittance_commissions: anchor appears % times in _749_post_remittance_commissions, expected 1; nothing changed. 1096 must be applied first.', v_cnt;
  END IF;
  v_new := replace(v_def, v_a, v_r);
  EXECUTE v_new;
END $s7$;
-- ─── 8. _749_post_remittance_commissions: the fallback base reads the record
-- An order with no delivery-time row read the live coupon row here.
DO $s8$
DECLARE v_defs text[]; v_def text; v_new text; v_cnt int;
  v_a constant text := $q$           + CASE WHEN EXISTS (SELECT 1 FROM public.coupons c
                                WHERE c.id = o.coupon_id AND c.merchant_id IS NULL)
                  THEN COALESCE(o.discount, 0) ELSE 0 END$q$;
  v_r constant text := $q$           + COALESCE(public._order_platform_coupon(o.id), 0)$q$;
BEGIN
  SELECT array_agg(pg_get_functiondef(p.oid)) INTO v_defs
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = '_749_post_remittance_commissions';
  IF coalesce(array_length(v_defs, 1), 0) <> 1 THEN
    RAISE EXCEPTION '_749_post_remittance_commissions: % definitions in public, expected exactly 1; nothing changed',
                    coalesce(array_length(v_defs, 1), 0);
  END IF;
  v_def := v_defs[1];
  IF position(v_r in v_def) > 0 THEN
    RAISE NOTICE '1148: _749_post_remittance_commissions already patched';
    RETURN;
  END IF;
  v_cnt := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_cnt <> 1 THEN
    RAISE EXCEPTION '_749_post_remittance_commissions: anchor appears % times in _749_post_remittance_commissions, expected 1; nothing changed. 1096 must be applied first.', v_cnt;
  END IF;
  v_new := replace(v_def, v_a, v_r);
  EXECUTE v_new;
END $s8$;

-- ─── 9. the backfill: two populations, two kinds of evidence ─────────────────────────────
--   open orders, no commission row yet: there is no frozen base to read, so the funder comes
--     from today's coupon row. That is the best available answer and it is not necessarily what
--     the funder was at creation, because no record of the funder existed before this column.
--     An open order whose coupon row is gone raises: it cannot be answered, and defaulting it to
--     NULL would say the platform funded it.
--
--   settled orders, a commission row exists: the base on that row was frozen when it was
--     computed, and it carries the answer. subtotal minus discount means the shop funded the
--     coupon and was charged on the discounted goods; subtotal means the platform funded it,
--     because a platform-funded coupon leaves the merchant base at the full goods value (1096
--     section 4). For a shop-funded row the shop is the order's own merchant: create_order
--     refuses a coupon whose merchant_id is not the order's merchant (221, COUPON_WRONG_MERCHANT),
--     so on any order create_order wrote, the shop that funded the coupon is orders.merchant_id,
--     and that value lives on the order rather than on the editable coupon row.
--
-- A settled order whose frozen base matches neither form is not guessed at, and neither is a
-- shop-funded order whose coupon row now names a different shop than the order's merchant, one
-- with no merchant to name, or an open order whose coupon row is gone. They are counted and the
-- file raises with the counts, so the decision is made with the numbers in hand.
DO $bf$
DECLARE
  v_open int := 0; v_shop int := 0; v_platform int := 0; v_inert int := 0;
  v_gone int := 0; v_odd int := 0; v_conflict int := 0; v_nomerch int := 0;
  v_detail jsonb;
BEGIN
  -- settled orders whose frozen base says the shop funded it: stamp the order's own merchant
  UPDATE public.orders o
     SET coupon_funder_merchant_id = o.merchant_id
   WHERE o.coupon_id IS NOT NULL
     AND o.coupon_funder_merchant_id IS NULL
     AND o.merchant_id IS NOT NULL
     AND coalesce(o.discount, 0) > 0
     AND EXISTS (SELECT 1 FROM public.platform_commissions pc
                  WHERE pc.reference_type = 'order' AND pc.reference_id = o.id
                    AND pc.gross_amount = coalesce(o.subtotal, 0) - coalesce(o.discount, 0))
     AND NOT EXISTS (SELECT 1 FROM public.coupons c
                      WHERE c.id = o.coupon_id
                        AND c.merchant_id IS NOT NULL
                        AND c.merchant_id <> o.merchant_id);
  GET DIAGNOSTICS v_shop = ROW_COUNT;

  -- open orders: no frozen base, so today's coupon row, with the caveat above
  UPDATE public.orders o
     SET coupon_funder_merchant_id = c.merchant_id
    FROM public.coupons c
   WHERE c.id = o.coupon_id
     AND o.coupon_funder_merchant_id IS NULL
     AND NOT EXISTS (SELECT 1 FROM public.platform_commissions pc
                      WHERE pc.reference_type = 'order' AND pc.reference_id = o.id);
  GET DIAGNOSTICS v_open = ROW_COUNT;

  -- what is left with a coupon and no funder, and why
  SELECT
    count(*) FILTER (WHERE has_pc AND coalesce(d, 0) = 0),
    count(*) FILTER (WHERE has_pc AND coalesce(d, 0) > 0
                       AND EXISTS (SELECT 1 FROM public.platform_commissions pc
                                    WHERE pc.reference_type = 'order' AND pc.reference_id = oid
                                      AND pc.gross_amount = coalesce(s, 0))),
    count(*) FILTER (WHERE has_pc AND coalesce(d, 0) > 0
                       AND NOT EXISTS (SELECT 1 FROM public.platform_commissions pc
                                        WHERE pc.reference_type = 'order' AND pc.reference_id = oid
                                          AND (pc.gross_amount = coalesce(s, 0)
                                               OR pc.gross_amount = coalesce(s, 0) - coalesce(d, 0)))),
    count(*) FILTER (WHERE has_pc AND coalesce(d, 0) > 0
                       AND EXISTS (SELECT 1 FROM public.platform_commissions pc
                                    WHERE pc.reference_type = 'order' AND pc.reference_id = oid
                                      AND pc.gross_amount = coalesce(s, 0) - coalesce(d, 0))
                       AND EXISTS (SELECT 1 FROM public.coupons c
                                    WHERE c.id = cid AND c.merchant_id IS NOT NULL AND c.merchant_id <> mid)),
    count(*) FILTER (WHERE has_pc AND coalesce(d, 0) > 0
                       AND EXISTS (SELECT 1 FROM public.platform_commissions pc
                                    WHERE pc.reference_type = 'order' AND pc.reference_id = oid
                                      AND pc.gross_amount = coalesce(s, 0) - coalesce(d, 0))
                       AND mid IS NULL),
    count(*) FILTER (WHERE NOT has_pc
                       AND NOT EXISTS (SELECT 1 FROM public.coupons c WHERE c.id = cid))
    INTO v_inert, v_platform, v_odd, v_conflict, v_nomerch, v_gone
    FROM (
      SELECT o.id AS oid, o.coupon_id AS cid, o.merchant_id AS mid,
             o.subtotal AS s, o.discount AS d,
             EXISTS (SELECT 1 FROM public.platform_commissions pc
                      WHERE pc.reference_type = 'order' AND pc.reference_id = o.id) AS has_pc
        FROM public.orders o
       WHERE o.coupon_id IS NOT NULL AND o.coupon_funder_merchant_id IS NULL
    ) q;

  IF v_odd + v_conflict + v_nomerch + v_gone > 0 THEN
    v_detail := jsonb_build_object(
      'settled_base_matches_neither_form', v_odd,
      'settled_shop_funded_but_coupon_names_another_merchant', v_conflict,
      'settled_shop_funded_but_order_has_no_merchant', v_nomerch,
      'open_order_with_no_coupon_row', v_gone);
    RAISE EXCEPTION 'cannot record who funded a coupon on % orders; nothing changed. %',
      v_odd + v_conflict + v_nomerch + v_gone, v_detail;
  END IF;

  RAISE NOTICE '1148: stamped % open orders from today''s coupon row (best available answer, not necessarily the funder at creation) and % settled orders from their frozen commission base. % settled orders are provably platform-funded and % carry a coupon with no discount, so their funder moves no money; both keep NULL, which is the platform-funded encoding.',
               v_open, v_shop, v_platform, v_inert;
END $bf$;

-- ─── 10. postchecks ──────────────────────────────────────────────────────────────────────
DO $pc$
DECLARE v_t text; v_ok boolean;
BEGIN
  SELECT format_type(a.atttypid, a.atttypmod) INTO v_t
    FROM pg_attribute a
   WHERE a.attrelid = 'public.orders'::regclass
     AND a.attname  = 'coupon_funder_merchant_id'
     AND NOT a.attisdropped;
  IF v_t IS DISTINCT FROM 'uuid' THEN
    RAISE EXCEPTION '1148: orders.coupon_funder_merchant_id is %, expected uuid', coalesce(v_t, 'missing');
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.orders'::regclass
                    AND conname  = 'orders_coupon_funder_requires_coupon'
                    AND contype  = 'c'
                    AND convalidated) THEN
    RAISE EXCEPTION '1148: orders_coupon_funder_requires_coupon is missing or not validated';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.orders'::regclass
                    AND tgname  = 'orders_stamp_coupon_funder'
                    AND tgenabled = 'O') THEN
    RAISE EXCEPTION '1148: trigger orders_stamp_coupon_funder is missing or disabled';
  END IF;

  -- the seam reads the column and no longer joins the coupon row
  SELECT bool_and(position('coupon_funder_merchant_id' in p.prosrc) > 0
                  AND position('JOIN public.coupons' in p.prosrc) = 0)
    INTO v_ok
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = '_order_platform_coupon';
  IF v_ok IS NOT TRUE THEN
    RAISE EXCEPTION '1148: _order_platform_coupon does not read the recorded funder';
  END IF;

  -- every patched body calls the seam
  IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
       WHERE n.nspname = 'public'
         AND p.proname IN ('_record_order_settlement', '_record_delivery_earnings',
                           '_749_post_remittance_commissions')
         AND position('public._order_platform_coupon(' in p.prosrc) > 0) <> 3 THEN
    RAISE EXCEPTION '1148: not all three money bodies call _order_platform_coupon';
  END IF;

  -- and none of them still asks the coupon row who funded it
  IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
       WHERE n.nspname = 'public'
         AND p.proname IN ('_record_order_settlement', '_record_delivery_earnings',
                           '_749_post_remittance_commissions')
         AND (position('c.merchant_id IS NOT NULL' in p.prosrc) > 0
              OR position('c.merchant_id IS NULL' in p.prosrc) > 0)) <> 0 THEN
    RAISE EXCEPTION '1148: a money body still asks the coupon row who funded it';
  END IF;

  -- the invariant the backfill exists to leave behind: no order with a coupon carries an
  -- ambiguous NULL. NULL with a coupon must mean platform-funded, provably.
  IF (SELECT count(*) FROM public.orders o
       WHERE o.coupon_id IS NOT NULL
         AND o.coupon_funder_merchant_id IS NULL
         AND NOT EXISTS (SELECT 1 FROM public.platform_commissions pc
                          WHERE pc.reference_type = 'order' AND pc.reference_id = o.id
                            AND pc.gross_amount = coalesce(o.subtotal, 0))
         AND NOT (NOT EXISTS (SELECT 1 FROM public.platform_commissions pc
                               WHERE pc.reference_type = 'order' AND pc.reference_id = o.id)
                  AND EXISTS (SELECT 1 FROM public.coupons c
                               WHERE c.id = o.coupon_id AND c.merchant_id IS NULL))) <> 0 THEN
    RAISE EXCEPTION '1148: an order with a coupon still carries an ambiguous NULL funder';
  END IF;

  -- each base block still reduces the base, which a patch that swallows the statement would drop
  IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
       WHERE n.nspname = 'public'
         AND ((p.proname = '_record_order_settlement'
               AND position('v_gross := GREATEST(v_gross - o.discount, 0);' in p.prosrc) > 0)
           OR (p.proname = '_record_delivery_earnings'
               AND position('v_gross := GREATEST(v_gross - v_order.discount, 0);' in p.prosrc) > 0))) <> 2 THEN
    RAISE EXCEPTION '1148: a merchant base block lost its reduction statement';
  END IF;
END $pc$;

-- ─── rollback ────────────────────────────────────────────────────────────────────────────
-- Restore the bodies first, so nothing reads a column that is about to be gone. For each of the
-- five surgery blocks, run the same DO with v_a and v_r swapped. Then restore the seam:
--
--   CREATE OR REPLACE FUNCTION public._order_platform_coupon(p_order uuid)
--    RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER
--    SET search_path TO 'public', 'pg_temp'
--   AS $function$
--     SELECT COALESCE(o.discount, 0)
--       FROM public.orders o
--       JOIN public.coupons c ON c.id = o.coupon_id
--      WHERE o.id = p_order AND c.merchant_id IS NULL;
--   $function$;
--
-- and then:
--
--   DROP TRIGGER IF EXISTS orders_stamp_coupon_funder ON public.orders;
--   DROP FUNCTION IF EXISTS public.orders_stamp_coupon_funder();
--   ALTER TABLE public.orders DROP CONSTRAINT IF EXISTS orders_coupon_funder_requires_coupon;
--   ALTER TABLE public.orders DROP COLUMN IF EXISTS coupon_funder_merchant_id;
--
-- Dropping the column discards the record of who funded each open order.
