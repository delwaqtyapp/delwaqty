# Stock grams: the exact splice, for number 1142

Not a migration yet. This is the change to cut as **1142** from `cashier_sync_push`'s
body, written down so that nothing but the cut is missing.

The body to recut is **1115's** (`supabase/migrations/1115_cashier_sync_push_shift_resolution.sql`),
the same way 1129 was recut from it: take the body, change only the stock arm, and pin the
body it replaces.

## The defect this is for

`stock_quantity` is integer pieces. The push decrements it with
`GREATEST(0, stock_quantity - v_qty::int)`, and casting numeric to int **rounds**, so a
weight line moves the wrong number of pieces: 0.4 kg moves 0, 0.5 kg moves 1, 1.4 kg moves
1, 2.5 kg moves 3. Meanwhile `v_applied` is numeric and goes into `pos_stock_moves`
unchanged, so the same sale records `-0.5` in the move log while the column loses 1. Two
records of one event that cannot reconcile for any fractional line.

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

## The coupling that is not visible from the push alone

For a weight line `v_applied` becomes **grams**, and `v_applied` is what gets stamped on
the sale line as `stock_applied`. Three other bodies read that stamp and add it back into
`stock_quantity`, which is integer pieces:

- `_pos_void_core` (last defined in **985**): both restore arms write `stock_quantity` -
  the one that walks `pos_stock_moves.restore_qty` and the one that falls back to the
  line's `stock_applied`.
- `cashier_return_sale` (last defined in **999**): restores `(v_row->>'restore')::int`
  into `stock_quantity`.
- `cashier_return_undo` (last defined in **984**): mirrors a return back out of
  `stock_quantity`.

So if 1142 moves the push to grams and nothing else, a voided half-kilo sale restores
**500 into `stock_quantity`** - five hundred pieces back onto a shelf that never held
them - and the return path does the same on the way back. That is silent and worse than
the defect being fixed, which is why every one of those arms branches on the product's
`base_unit_kind` in the same commit, or the migration does not land.

The same body also carries the inventory-set arm (`SET stock_quantity = v_qty::int`): a
count of 2.5 kg for a weight product has to write `stock_grams = 2500`, not 3.

## What else the migration carries

1. **Backfill** `stock_grams` from `stock_quantity * 1000` for products whose
   `base_unit_kind = 'weight'`, with a `RAISE NOTICE` naming the count converted. A
   product of any other kind keeps `stock_grams` NULL: it has no gram weight.
2. **A header naming every writer it touches**, because this stops being a one-function
   change the moment `stock_applied` changes unit.

## Tests, and which one is proven to fail against the old body

1. push: a 0.5 kg line leaves `stock_grams` 500 lower and `stock_quantity` untouched, and
   `pos_stock_moves.qty` for that line is -500.
2. push: a 2.5 kg line moves 2500 g.
3. push: a 3-piece line moves 3 from `stock_quantity` and leaves `stock_grams` NULL.
4. **void: a voided 0.5 kg sale puts 500 back into `stock_grams` and leaves
   `stock_quantity` alone.** This is the one to prove by mutation against the old bodies:
   with 1115's push and 985's void core installed, the same sale takes 1 piece out of
   `stock_quantity`, the void puts 0.5 back into `stock_quantity` (rounded to 1), and
   `stock_grams` never moves at all. The assertion has to name the column, not the row
   count, or it passes for the wrong reason.
5. return: the same shape through `cashier_return_sale`, and the undo back out.
6. negative: install the old push body over the new one and case 1 must fail.

## Still missing

- The recut body itself: 1115 plus these arms. It is a mechanical recut, not a rewrite,
  and it must be diffed against 1115 first - anything outside the stock arm that moves
  means the recut was taken from the wrong body.
- Whether the sync payload should carry grams as well as kilos. That reaches the client
  contract and is not settled here.

## Settled on 8 December, after the first draft of this document

**Do not change the meaning of `stock_applied`.** A field whose meaning changes with its
value is the same disease as two columns for one quantity: the reader who does not know
will be right for pieces and wrong for grams, with nothing in the payload to tell them
apart. So the stamp becomes the applied amount **plus its unit**, and every reader takes
the unit instead of assuming one.

- The push stamps `stock_applied` (the number it stamps today) and `stock_applied_unit`
  (`'kg'` or `'piece'`).
- The count-adjustment arm has no line to carry a unit, so it reads the product's
  `base_unit_kind`: a count of 2.5 kg writes `stock_grams = 2500`, never 3.
- `pos_stock_moves` gets no unit column. Its rows carry `product_id`, so a reader joins the
  product's `base_unit_kind`; a stored unit could disagree with the kind after a product
  changes kind, which is a second source for one fact.

**The returns path is part of this, not a follow-up.** `cashier_return_sale` (999) computes
a cumulative target from the line's applied amount and **truncates** the difference against
what `pos_return_lines.stock_restored` already records. The trunc is deliberate and argued
in that file: understating the shelf costs a sale, overstating it promises goods that are
not there. Under kilos `trunc(0.5)` is `0`, so a returned half-kilo line would restore
nothing at all - the goods come back and the shelf never learns. `cashier_return_undo`
(984) mirrors the same arithmetic and inherits it.

So `pos_return_lines` names its unit beside `stock_restored` (`stock_restored_unit`),
because without it there is no correct trunc for both kinds, and the undo reads that column
back to decide what to reverse.

**The test has to fail against the tree as it stands.** With 1115 and 985 unchanged,
`stock_grams` never moves while `stock_quantity` takes the piece round trip, so an
assertion that counts rows passes on the broken code. Every case below names the column.

**The trunc stays, and its comment gets rewritten.** The trunc is not the bug: applying it
in the piece domain is. In grams `trunc(500)` is `500` and the residue is under a gram, so
the argument in that file survives and gets stronger - trunc is safe here because the unit
is small enough that the remainder is negligible, not because understating a shelf is an
acceptable trade. The comment as written justifies the trunc by a cost argument that only
held for pieces, and the next person will read it and apply it somewhere it does not hold.
It changes in the same commit as the unit.
