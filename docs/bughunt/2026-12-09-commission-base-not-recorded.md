# The commission base is not recorded per row — 2026-12-09

Method: static reading of the migration chain on `master` at `1240a1b4`, plus the
files on the branch that retires the 5% setting (`fix/1287-retire-delivery-commission-pct`).
No database was touched, nothing was applied, and no production figure appears here:
I have no production access, and this file does not need one to be true.

This is a finding, not a proposal. Nothing below is a migration, and the one change it
describes must not be built until the base question it hangs on is answered.

---

## F1 — `gross_amount` carries at least five different quantities under one name, and the row does not say which

`platform_commissions` (`000_baseline.sql:122`) is one table for every commission the
platform takes:

```
gross_amount numeric(12,2) NOT NULL
commission_rate numeric(5,2) NOT NULL
commission_amount numeric(12,2) NOT NULL
net_amount numeric(12,2) NOT NULL
reference_type text NOT NULL   -- CHECK IN ('order','order_driver','ride','service_booking','pos_sale')
```

The only thing distinguishing which quantity `gross_amount` holds is `reference_type`,
and `reference_type` is a label for the *subject* of the commission, not for its base.
Two writers I read:

- `595_settlement_fail_loud.sql:334-338`, `_record_delivery_earnings`: `v_gross :=
  COALESCE(o.delivery_fee, 0)` then `v_commission := calculate_commission(v_gross, v_rate)`,
  written with `reference_type = 'order_driver'`. The base is the **delivery fee**.
- `749_settlement_fix.sql:2021-2024`, `_749_post_remittance_commissions`: `v_mc :=
  round(p_goods_total * v_mr / 100, 2)`, and the settle path passes the goods obligation's
  amount. The base is the **goods total**.

**What I did not read:** the writers for `ride`, `service_booking` and `pos_sale`. Their
`gross_amount` meaning is therefore unstated here, not implied. That gap is the finding in
miniature: to describe this table's contents you have to read five functions, and nothing
in the table shortens that.

`commission_rates` has the same shape of gap on the rate side. It stores
`(scope, entity_type, rate_pct)` (`749_settlement_fix.sql:4240-4245` seeds platform driver 7
and merchant 3) and says nothing about what `rate_pct` applies to. The pairing of a rate to
a base lives only in whichever function does the multiplication.

So the accurate statement is not "no column declares the base". It is: **nobody can tell
from a row what its `gross_amount` means.** A report that sums `commission_amount` across
`reference_type` is summing five quantities computed on five bases, and it will look
consistent the whole time.

## F2 — a base change inside one `reference_type` is invisible, and a derived column would make it wrong and confident

This is the argument the rest of the file hangs on.

The live question is whether the captain's commission moves from the delivery fee to the
order value. Both readings write `reference_type = 'order_driver'`. After the change, a row
from before and a row from after carry the same label, the same columns, and different
meanings. Nothing in the row distinguishes them, and no amount of care at write time can
retroactively label the old ones.

The obvious shortcut, deriving the base from `reference_type`, is worse than no column at
all. A derived column cannot express a change of base inside one `reference_type`; it would
relabel every historical `order_driver` row as the new base. That is a wrong number wearing
the authority of a schema constraint, and it would be discovered only by someone
recomputing a settled commission by hand and finding a discrepancy nobody can explain.

**Therefore the base must be a per-row fact written at the time of the row, or it does not
exist.** There is no third option that survives a base change.

## F3 — the cheapest column that makes a historical row self-describing, and what it costs

One text column on `platform_commissions`, not a second amount. `gross_amount` already
carries the number; a second amount column would be the same number twice and would drift
from the first. What is missing is the name of the thing:

```sql
ALTER TABLE public.platform_commissions ADD COLUMN base_kind text;
-- backfill per reference_type, then:
ALTER TABLE public.platform_commissions ALTER COLUMN base_kind SET NOT NULL;
ALTER TABLE public.platform_commissions ADD CONSTRAINT platform_commissions_base_kind_check
  CHECK (base_kind IN ('delivery_fee','accepted_quote','order_value','goods_total',
                       'ride_fare','sale_total','unrecorded'));
COMMENT ON COLUMN public.platform_commissions.base_kind IS
  'gross_amount is the amount this names. The pair is the record; neither alone is.';
```

Cost, sized rather than estimated:

- One column, added nullable, then `NOT NULL` after a backfill. No table rewrite.
- One backfill `UPDATE` over the table, with the shape 1286 uses: a `RAISE NOTICE` naming
  the count it touched, and an explicit statement that a zero match is a finding about the
  mapping rather than a clean result. Rows the mapping cannot place go to `'unrecorded'`,
  never to a guess. **This is the house shape for every backfill**, because a backfill that
  says nothing is indistinguishable from one that did nothing.
- The mapping is known for two of the five `reference_type` values and unknown for three
  (F1), so the first step of the change is reading those three writers, not writing SQL.
- Every live writer gains one explicit `base_kind`. The tree holds 16
  `INSERT INTO public.platform_commissions` statements across 10 migration files, and later
  files replace earlier bodies, so the live set is smaller than 16 — but I have not
  enumerated it, and enumerating it is part of the work rather than a claim made here.
- One `CHECK`. **`'unrecorded'` stays in the vocabulary after the backfill**, because a
  constraint that cannot express "unknown" pushes the next writer to pick a value that
  looks plausible, and a plausible wrong base is exactly the failure this column exists to
  prevent.
- Row count for the backfill: not known here. It is the one number that decides whether this
  is a small change or a maintenance window, and it has to come from a lane with production
  access, read-only.

What it buys: "what did we take on the old base, and what would the new base have taken"
becomes one query over rows that recorded their own base, instead of a recomputation against
`orders` that may have been edited since. Without the column that question cannot be answered
at all, only estimated.

## F4 — the same defect, already retired: a rate in the schema with no reader and no note

`merchant_wallet_settings.delivery_commission_pct numeric(5,2) NOT NULL DEFAULT 5`
(`533_merchant_commission_wallet.sql:16`) drove a 5% commission on the accepted delivery
quote until 749 removed the leg (`749_settlement_fix.sql:3909`, with a postcheck at
`:4553` that raises if the leg is ever posted again). The column outlived the charge by
months, kept its `DEFAULT 5`, stayed writable through `owner_update_wallet_settings`, and
was asserted as "the default" by its own test. Nothing charged it, and that is the hazard:
a reader looking for where the 5% lives finds a column that defaults to 5.

It is retired by the branch named at the top of this file (rename to
`retired_delivery_commission_pct`, `NOT NULL` and `DEFAULT` dropped, a comment recording
why, the owner RPC refusing the key by name, the getter withholding it).

The generalisation worth keeping: **a rate or a base that lives in the schema after the code
stopped reading it is a live-looking number with no owner.** Removing the charge is not
retiring the setting.

---

## What would make this file wrong

- If a lane with production access reports that some column already records the base per
  row, F1 and F3 are wrong and this file should be corrected by a later entry, not edited.
- If the owner keeps the delivery fee as the captain's base, the vocabulary narrows and F3
  is a one-value change rather than a change with a history in it. The argument in F2 still
  holds; it is the reason the column is worth having before the next base change, not after.
