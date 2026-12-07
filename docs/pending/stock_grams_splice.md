# Stock grams: the exact splice, waiting on a number

This is not a migration. It is the change to cut from `cashier_sync_push`'s body once
the merger assigns a number, written down so the number is the only thing missing.

The body to recut is **1115's** (`supabase/migrations/1115_cashier_sync_push_shift_resolution.sql`),
the same way 1129 was recut from it: take the body, change only the stock arm, and pin
the body it replaces.

## What changes, inside the per-item stock loop

Today (1115):

```sql
SELECT p.stock_quantity INTO v_prev_stock FROM public.products p
 WHERE p.id = v_prod AND p.merchant_id = p_merchant_id
 FOR UPDATE OF p;
IF v_prev_stock IS NOT NULL THEN
  v_applied := LEAST(v_prev_stock, v_qty);
  UPDATE public.products
     SET stock_quantity = GREATEST(0, stock_quantity - v_qty::int), updated_at = now()
   WHERE id = v_prod AND merchant_id = p_merchant_id;
```

After:

```sql
SELECT p.stock_quantity, p.base_unit_kind, p.stock_grams
  INTO v_prev_stock, v_kind, v_prev_grams
  FROM public.products p
 WHERE p.id = v_prod AND p.merchant_id = p_merchant_id
 FOR UPDATE OF p;

IF v_kind = 'weight' THEN
  -- The line is in kilos and grams is the unit of record (ADR-206). Round once,
  -- here, and record exactly what was applied.
  v_grams := round(v_qty * 1000)::int;
  v_applied := LEAST(COALESCE(v_prev_grams, 0), v_grams);
  UPDATE public.products
     SET stock_grams = GREATEST(0, COALESCE(stock_grams, 0) - v_grams), updated_at = now()
   WHERE id = v_prod AND merchant_id = p_merchant_id;
ELSIF v_prev_stock IS NOT NULL THEN
  v_applied := LEAST(v_prev_stock, v_qty);
  UPDATE public.products
     SET stock_quantity = GREATEST(0, stock_quantity - v_qty::int), updated_at = now()
   WHERE id = v_prod AND merchant_id = p_merchant_id;
END IF;
```

`v_applied` goes into `pos_stock_moves` unchanged, and for a weight line it is now in
grams, which is the unit the column it mirrors is in. The move log and the column agree.

## What else the migration has to carry

1. **Backfill** `stock_grams` from `stock_quantity * 1000` for products whose
   `base_unit_kind = 'weight'`, with a `RAISE NOTICE` naming the count converted. A
   product of any other kind keeps `stock_grams` NULL: it has no gram weight.
2. **The void path.** A void restores from `pos_stock_moves.qty`, which is now grams for
   weight lines. The restore arm has to put grams back into `stock_grams` and pieces back
   into `stock_quantity` on the same branch, or a voided kilo sale restores into the wrong
   column.
3. **A test per branch**: a 0.5 kg line moves 500 g and leaves `stock_quantity` alone; a
   2.5 kg line moves 2500 g; a 3-piece line moves 3 and leaves `stock_grams` alone; and
   the half-kilo case is asserted on `pos_stock_moves` too, so the log and the column are
   checked together rather than separately.
4. **A negative**: with the old body installed, the half-kilo case must fail - it moves
   1 piece instead of 500 g. That is what proves the test is about the change.

## Still missing

- The number.
- The recut body itself, which is 1115 plus these three arms. It is a mechanical recut,
  not a rewrite, and it must be diffed against 1115 first: anything outside the stock arm
  that moves means the recut was taken from the wrong body.
