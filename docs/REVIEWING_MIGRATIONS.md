# Reviewing a migration that replaces a function or a policy

Three rules, each learned from a defect that passed a review on this repo and was found later by someone else.

They apply to any file under `supabase/migrations/` that re-emits a function body, rewrites a policy, or changes a table another migration already constrains.

## 1. Work backwards from the newest migration that touched the same object

A replacement body has to satisfy the invariants that exist **now**, not the ones its pre-image had.

Before reading the new body, list every later migration that touches the same function, policy or table, and read those first. Then read the replacement and ask whether it still satisfies each of them.

What this catches: a replacement `admin_review_payout` that does not write the authority column migration 971 added and requires at approval time. The replacement was correct against 610's body, which is what it replaced, and wrong against the schema it lands in. Nobody reading the diff alone can see it, because the requirement is not in the diff.

The reverse question is worth asking in the same pass: does the new body still do everything the **old** body did that nothing later re-established? A replacement is a rewrite, and a rewrite drops things silently.

## 2. A population split in one function means every other writer on that table gets the same question

If one function in the change distinguishes two kinds of row - "written before X" and "written after X", "debited at approval" and "debited at payment" - that split exists everywhere the same table is written. Go and check the others.

What this catches: a reversal that correctly decides between pre- and post-migration rows from the ledger, sitting in the same file as a paid path that debits unconditionally. The reversal's correctness was read as a strength and became the reason nobody asked the same question one function over. The split was stated in the file, in prose, by the author.

Treat a well-handled split as a map of where the old data shape still lives, not as evidence that the file is careful.

## 3. A comment asserting equivalence to another function is a claim to diff, never a fact to cite

`-- same region gate as the review` is a hypothesis until the two expressions have been compared.

What this catches: a payment path that reads the merchant's **member** region - which the member can change - while the approval path records and reads a **verified authority** region, with a comment claiming they are the same gate. The permission check did match, which is what made the claim look verified. The region expression did not.

Diff the two expressions. Check the same property, not the same shape.

## What pin-and-hash review cannot tell you

Pinning a body by md5 proves the file installs what it says it installs. Pinning a rollback proves it restores what the database held. **Neither says anything about whether the new body satisfies an invariant added after the body it replaced.** Those are different questions, and a review built entirely from hashes answers only the first.

Use the hashes to establish that you are reading the code you think you are reading. Then review the code.

## Two more that came up the same week

- **A guard whose condition can never be true.** A branch that reads as live coverage and is unreachable - `IF v_q IS NULL` after `SELECT COALESCE(x,'') INTO v_q`, or a flag set on a path a check above it has already refused. When a check is added, find the code it makes dead and say so.
- **A guard whose message names a remedy that cannot apply.** An operator who follows the instruction, changes nothing, and gets the same refusal has no exit. If a repair is scoped more narrowly than the count that triggered it, the message must say which rows it will not touch and what to do about those.

## A body pin is not an attributes pin

`md5(prosrc)` proves the function's text and nothing else. It says nothing about `prosecdef`, `proconfig` (so a `SET search_path` can be dropped or added), `proowner`, or the grants on the object. A rollback can restore a function's body exactly and leave it running as a different kind of object, and that fails in the direction that looks safe: the pin matches, the test passes, and the function now executes with different privileges or a different search path than it had before.

So a body pin is accompanied by an attributes assertion - `prosecdef`, `proconfig`, `proowner` - and by the grants, checked **in the rollback as well as in the migration**. A check that can only see one property of the thing it is guarding is a check that can pass while the thing changes underneath it.

The same caution applies to the tree-to-tree pins the CI lane runs. They are exact about text and blind about attributes: a pin comparing a migration's body against the body the same tree installs catches a text edit and does not catch a function that has changed from `SECURITY DEFINER` to invoker, or lost its pinned `search_path`.

## Scope

This guide is about how to read a migration. It says nothing about whether a migration should be applied: that stays with the owner and the applier.
