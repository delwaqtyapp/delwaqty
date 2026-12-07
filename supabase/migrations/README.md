# Migrations

Rules for a file in this directory. Read this before adding one.

## A migration that writes to rows it did not create must say which case it is in

A top-level `UPDATE` or `DELETE`, or one inside a `DO` block, that targets a table
the same file does not create is a claim about data that already exists. On a
database built by the whole chain the claim usually holds, because a lower-numbered
file seeded the row. On a database built from a partial set - a restore, a registry
with a gap, production - it may not, and there are only three honest outcomes:

| case | what the file does when the row is absent | declaration |
| --- | --- | --- |
| **asserts** | fails loudly, naming what it expected | `-- row-assumption: asserts` |
| **guarded** | detects the absence and takes a named other path | `-- row-assumption: guarded: <why>` |
| **inert** | changes nothing, and that is correct | `-- row-assumption: inert: <why>` |

The declaration goes in the comment block immediately above the statement, and
`guarded` and `inert` need a reason: the reason is what a reviewer reads.

**The case to eliminate is the fourth: a statement that says nothing.** A `UPDATE`
that matches no row reports success, so it is indistinguishable from a fix that ran.
On a database where the rows were absent, that is a wrong number that looks like a
right one.

Three examples already in the tree, all correct and all different:
`638_cashier_plan_prices_6_and_12_months.sql` asserts both plans are in the catalog;
`673_multi_store_cart.sql` raises a `NOTICE` and skips when there are no merchants at
all; `514_kom_el_nour_single_unit.sql` returns early when the region it splits is
absent.

## The check

`tool/check_row_assumptions.py` enforces the declaration. It blanks `CREATE FUNCTION`
bodies first, because a body runs when called rather than when applied, then finds
every line-anchored `UPDATE` or `DELETE` against a table the file does not create and
requires a declaration above it.

    python3 tool/check_row_assumptions.py --self-test
    python3 tool/check_row_assumptions.py --baseline tool/row_assumptions_baseline.txt

It refuses an empty file list rather than passing on nothing, and it only counts a
declaration in a comment line - a declaration inside a string literal is text the
migration prints, not a claim it makes.

`tool/row_assumptions_baseline.txt` holds the writes that predate the check, so the
check can be run without a red build. **Shrink it**: when you touch a file, declare
its assumptions and lower or remove its line. A baseline that only grows means the
check has stopped working.

## The snapshot, 2026-12-07

99 undeclared writes in 49 files across 33 tables: 21 touch money tables, 68 touch
user data, and 10 touch neither. The money ones are in
`379`, `454`, `455`, `500`, `554`, `590`, `606`, `607`, `610`, `637`, `638`, `876`,
`892`, `906`, `907`, `909` and `985`.

What that snapshot does not tell you, and this is the part that decides how urgent
each one is: a silent write inside a migration production has already applied is
invisible for ever, because the migration will not run again and there is no record
of whether it changed anything. One inside a migration production has not applied can
still be checked before it runs. Production's registry settles which is which:
everything at or below 877 has a row there except the numbers in
`tool/prod_gap_skip_list.txt`, and everything above 877 has not been applied at all.

Two counts are in circulation for this, 99 and 78, and neither is wrong. 78 is the
analytic pass: 45 files, 78 statements, hand-read, and it excluded writes inside
`DO` blocks because it walked statements rather than lines. 99 is what the check
finds, and it counts `DO`-block writes (606's two `UPDATE`s are inside `$a606$`),
plus files like 638 and 985 that assert their assumption in code but carry no
declaration comment, because the convention did not exist when they were written.
The two will not converge until the baseline is empty, at which point the number
that matters is zero.

This is a dated snapshot, not a standing count. Re-run the check rather than reading
the numbers above as current.
