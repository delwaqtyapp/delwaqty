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
   wall makes a teardown fail. At 48c8386d, 18 tables are walls and seven raise only
   conditionally: `cashier_audit_log`, `cashier_devices`, `cashier_entitlements`,
   `merchant_staff`, `platform_settings`, `service_providers`, `spatial_ref_sys`.
3. **It sits in a transaction that rolls back**, so removing it cannot leak fixtures into
   the next file. Drop this and the removal turns a cleanup problem into a fixture leak.

Under the three conditions the tree at 48c8386d holds zero. Three files have a delete of a
wall table after their last assertion - 1405 at lines 566, 569 and 590, 395 at line 140,
400 at line 20 - and all three sit outside any transaction, two of them in the exclusion
table and not run in CI. #2086 was the one real instance of the shape, and it was found by
a person reading a file, not by a sweep.

## Reporting

The reporting half is part of the rule: give the count and the thing it counts in one
phrase, "34 DELETE statements against guarded tables", never a bare number that the next
reader carries into a decision as "34 defects".

## What enforces it

Nothing in this tree, and no check should be built for it: a checker can count statements,
and the question here is what a count means. R18 is the same failure one step earlier - a
tool answering a narrower question than the one asked - and R16 is the same family, a rule
about what evidence proves.
