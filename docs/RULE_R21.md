# R21: a count of statements is not a count of defects

A sweep that greps for a statement and counts its hits has measured the tree, not the
defect. On 2026-12-22 two such counts reached the merge-gate lane as if they were defect
lists. The first was relayed from another lane's parser: 34 DELETE statements in 27 files
against tables whose trigger refuses deletes. The second was derived here, on the tree at
48c8386d, and came out larger - 35 files and 43 statements - because it kept two guard
tests the relayed list had dropped and found six files the relayed list never had. A
28-file removal was authorised on the second count. Reading all 28 files found no defect
at all.

What the 28 were, from the files rather than from the list: probes that assert the guard
refuses (855, 470, 471, 442); setup that simulates a state the test needs (393 and 1383
delete the `platform_settings` singleton as the backend; 418, 477, 610, 649, 658, 661,
`admin_review_payout_557_regression` and `user_roles_554_regression` delete a grant so the
next lines can assert FORBIDDEN; 528, 532, 630 and 609 reset a payment path or a balance);
and fixture resets between sections of one file (749 says in its own text that the whole
file is one transaction that rolls back at the end, and still deletes between sections
because the next section needs a clean state; 865's "fixture teardown" creates the
tombstone its assertion is about).

## The three conditions

A teardown is a defect only when all three hold.

1. **It sits after the file's last assertion**, so nothing downstream depends on it.
   Without this you count probes and resets, because a delete the next lines read is the
   test.
2. **The table's trigger raises on every delete** - the RAISE not inside an IF. A guard
   that raises only when some condition holds is one a teardown can satisfy its way past,
   by setting a role or a flag; a trigger that raises on every delete is a wall. Only the
   wall makes a teardown fail. `products` is the case to hold onto: its guard,
   `products_delete_guard` (`1239_pos_stock_batches.sql:688-698`), raises inside
   `IF EXISTS` on `pos_stock_moves`, so a teardown satisfies its way past it by deleting a
   product that has no movements - which is exactly the case this condition exists to
   exclude.
   This document prints no count of walls and conditional guards, because no command in
   the tree produces one reliably: it depends on whether a table with two triggers counts
   once or twice, on guards created somewhere a search for `CREATE TRIGGER` cannot read,
   and on which of two definitions of a function wins. A number a reader cannot re-run is a
   number a reader has to trust, and this document exists because that is not evidence.
   What such a command would need: every trigger whose timing includes `DELETE`, the
   function each one executes, and whether that function's first `RAISE` sits inside an
   open `IF`.
3. **It sits in a transaction that rolls back**, so removing it cannot leak fixtures into
   the next file. Drop this and the removal turns a cleanup problem into a fixture leak.

Under the three conditions the tree holds zero at the heads this rule was written against,
and the one real instance of the shape was #2086 - found by a person reading a file, not by
a sweep. Its cleanup stopped deleting its two fixture users, because that delete failed on
`audit_log_actor_fkey` and the audit row is written by the thing under test; the rows then
had to stay, and a test two files away counted every `public.users` row with role `owner`
and asserted the notice count that followed. A sweep for deletes would have called that
file clean, because the delete was gone - and the defect was in what replaced it. That is
the shape this rule is for: a count measures a statement, and the defect lives in the
arrangement around it.

## Reporting

The reporting half is part of the rule: give the count and the thing it counts in one
phrase, "34 DELETE statements against guarded tables", never a bare number that the next
reader carries into a decision as "34 defects".

## What enforces it

Nothing in this tree, and no check should be built for it: a checker can count statements,
and the question here is what a count means. R18 is the same failure one step earlier - a
tool answering a narrower question than the one asked - and R16 is the same family, a rule
about what evidence proves.
