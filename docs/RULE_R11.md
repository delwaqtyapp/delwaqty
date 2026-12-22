# R11: a money-path migration does not read ROW_COUNT

`GET DIAGNOSTICS ... = ROW_COUNT` describes the last SQL statement executed, not the
statement you are looking at. One statement in between, and the number belongs to
something else. Nothing errors. The number then feeds a branch that decides whether
money moved.

The row in section 0 of `AGENTS.md` names the check. This file is the reasoning behind
it, and the numbers, which were measured rather than estimated at this head on 2026-12-08.
They move as migrations land: the step prints them on every run, so the run is the number
and this file records what it said that day. The tool and its baseline arrive with the
same change as this file, so there is no base at which these numbers can be reproduced by
running it: a checkout of the base has 447 migration files and no `check_money_rowcount.py`.

## It fixes nothing today

Zero of the fourteen sites in scope have anything between the DML and the read. Every
one of them is immediately after its statement. This ban is purely preventive.

That belongs in the rule rather than out of it. The alternative reading is worse than
the admission: a rule that implies it is repairing a live bug gets defended as if it
were, and the first person who looks and finds no bug deletes it.

## The two populations, and why there are two

The check counts two different things and prints both.

**In scope: fourteen sites in thirteen files.** A `GET DIAGNOSTICS` statement in a
migration whose name matches the money pattern. These are the sites where a wrong
count costs money, and the rule bans them. They sit in
`tool/check_money_rowcount_baseline.txt` with an exact count and a reason each, and the
baseline only shrinks as they are converted.

**Spliced: ten sites in two files.** A `GET DIAGNOSTICS` inside a string literal,
anywhere under `supabase/migrations`, in a file whose name says nothing about money.
This repo patches live function bodies by splicing text, so that is how a new
occurrence actually arrives, and a check over parsed statements would be green for
exactly that case. `609_platform_review_residuals.sql` installs two function bodies
that carry a `ROW_COUNT` read, and `1001_return_stock_rowcount.sql` searches a function
definition for the line before patching it. Both are reviewed, baselined, and frozen at
their present count. Neither is renamed: renaming them would change what those
migrations do, and a rule that forces a behaviour change to satisfy a lint is worse
than the defect it removes.

**Out of scope: 129 statements across 39 of 448 migration files at this head.** The step
prints this number on every run. The rule covers fourteen of a hundred and twenty-nine
sites at that head, and the output says so instead of letting the un-banned population go
quiet.

## What replaces it

- `RETURNING col INTO` where the DML touches at most one row and only the hit matters.
  Eight of the fourteen are that shape.
- `INTO STRICT` where exactly one row is the contract, so zero or two raise instead of
  leaving a stale value in the target. `985_pos_credit_sale.sql` is that shape.
- A data-modifying CTE where the count is the point. Four of the fourteen are
  multi-row counts: `343_cashier_pro.sql` and `378_cashier_pro_enforcement.sql` over a
  `UPDATE ... FROM drug_catalog` by barcode, `487_payments_followups.sql` over a
  `UPDATE` of every pending notification, and `569_merchant_settlement_model_per_merchant.sql`
  over `WHERE id = ANY(v_ids)`.

`RETURNING ... INTO` cannot stand in for a count at all. PostgreSQL documents it
plainly (PL/pgSQL 41.5.3): without `STRICT` the target takes the first row and every row
after it is discarded, and with `STRICT` anything other than exactly one row raises.
So for the four multi-row sites the CTE is the only substitution that keeps the number.

## Why the check reads raw text

A statement-only check would be green for the one route that matters, because the
splice happens inside a string. So the check tokenizes: dollar quotes are transparent,
because here they hold `DO` blocks and function bodies, which is code; single quotes are
opaque, because they hold the text a migration splices. Comments are counted and then
ignored, since they are neither executed nor spliced.

## For whoever writes the next money migration

A data-modifying CTE,

```sql
WITH hit AS (UPDATE ... RETURNING 1)
SELECT count(*) INTO v_n FROM hit;
```

removes the gap by construction instead of asking you to remember an ordering. There is
exactly one use of it in the repo today.
