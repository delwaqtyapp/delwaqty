# The rollback standard

A rollback is not the migration read backwards. It is a second program, written
against a database the forward file has already changed, and it runs when
something is already wrong. These five rules are what a rollback has to satisfy
before it is written, and `tool/check_rollback_file.py` enforces the parts of
them a file can be read for.

Decided 2026-12-10. Every rule below is here because a rollback on this
repository failed in that exact way.

## 1. A function is reversed by restoring a full known-good body, never by surgery

`CREATE OR REPLACE FUNCTION` with the whole body, taken from the migration that
last defined it. Not `EXECUTE replace(<installed body>, ...)`, not a patch of
anchored fragments, not a count of how many times a marker appears.

The failure this exists for is the quiet one. A rollback that patches the live
body by anchor has three behaviours when the anchor is not found: raise, skip,
or guess. A skip is the dangerous one, because the file continues and does the
rest of its work anyway. A skipped function patch followed by a `DROP COLUMN`
leaves a function whose body names a column that no longer exists; plpgsql does
not resolve names at creation time, so the `CREATE OR REPLACE` succeeds, the
drop succeeds, and the database holds a function that compiles and fails on
first use. Nothing announces it.

`566`'s rollback is the shape to recognise: it reads `pg_get_functiondef`, greps
for the comment `-- 566: a key is mandatory`, and `EXECUTE replace(...)`s it
out, then greps again to see whether it worked. It is correct exactly as long as
that comment is worded that way, and nothing detects when it stops being.

**Checked as:** `surgery` (executes a modified copy of an installed body) and
`fragment-guard` (tests a fragment of an installed body with `position`,
`strpos`, or the `length(x) - length(replace(...))` count).

## 2. It carries a drift pin

Before it replaces anything, it asserts that the body it is replacing is the one
it expected.

A rollback is correct when it is written and wrong by the time anyone runs it,
because the function it reverses gets edited afterwards. Without a pin, the
rollback reverses the wrong thing and reports success. `1305`'s rollback restored
`admin_set_user_role(uuid,text)` with the **new** body instead of `534`'s, so it
would have handed a role change to any admin the appointment matrix admits,
wider than what it was putting back, silently.

**Checked as:** `no-pin`.

## 3. It asserts the shape of what it restored

Contains the guard it must have, and does not contain the one it must not.

`1305` now does exactly this: the restored `admin_set_user_role` must contain
`_is_owner_uid` and must not contain `_assert_may_appoint`. An assertion on the
result cannot pass on the wrong body, which is what makes it stronger than a pin
on the input.

**Checked as:** `no-shape-assert` - a file that restores and then asserts
nothing about what it restored. A checker can see that an assertion exists; only
a reviewer can see that it asserts the right thing.

## 4. Every rollback file gets one execution in CI

Apply, rollback, reapply, and a mismatch is a red rather than a HOLD somebody
remembers to check.

This is the only rule on the list that is about reality rather than about a
file. `1289`'s rollback had two independent anchor defects in twelve lines of the
same region, each hiding the other, in a file that had never been executed once;
running it found a third, and all three fell within ninety minutes. A rollback
with four clean answers and no execution is a rollback nobody has ever seen work.

**Not checked here.** This is a separate child of its own. Until it exists, the
answer to "was this rollback ever run" is still no, and the checker's green tick
does not mean otherwise.

## 5. It pins both bodies, not one

A pin on the body it replaces cannot tell "this is what my migration wrote" from
"something patched it afterwards". With a one-sided pin, a rollback restores the
pre-image, silently un-applies a later change, and reports success, because the
md5 matched the body it pinned.

So: pin the body it replaces **and** the body it installs. The postcheck compares
the installed body against both. The restore path refuses when the installed body
matches neither, because that is the case where it is neither applied nor clean
and the rollback does not know what it is looking at.

This is the precheck rule applied in the other direction: a precondition that
can only see one side of a change is a precondition that cannot tell a changed
database from an unchanged one.

**Checked as:** `one-sided-pin` (one pin) and `pin-not-both-ways` (both pins
present, but no comparison against them after the restore).

## What the checker cannot see

- Whether the restored body is the *right* known-good body. A full
  `CREATE OR REPLACE` of the wrong text passes every rule here. Rule 4 is what
  catches it.
- Whether a shape assertion asserts the right thing, rather than merely existing.
- Which of several overloads a reverse has to drop. Check by name and argument
  list, not by the name alone.
- Whether a value a patch writes twice and a reader reads once is the right one.
  That is a money bug, and it is found by reading two replacement texts against
  each other.

## How the existing corpus is handled

`tool/rollback_shape_baseline.txt` lists every file written before this standard,
one line per file and finding class with the exact number of sites. The check is
red on all of them and the list is the work queue: a line comes out in the same
change that converts the file, and a line whose count moves in either direction
fails until it is edited. A file that is not listed fails outright.

The order the queue is worked in is stated rather than left to whoever is free,
because a batch of eight rollback rewrites is unreviewable and an unreviewable
rollback rewrite is how you get a rollback that looks fixed and is not. One file
per change, in this order:

1. `708_cash_settlement_after_collection_rollback.sql` - cash settlement
2. `749_settlement_fix_rollback.sql` - settlement
3. `851_wallet_accounting_rollback.sql` - wallet accounting
4. `907_insurance_reassign_ledger_and_release_rollback.sql` - insurance reassign
5. `908_insurance_consume_charges_holder_rollback.sql` - insurance consume
6. `1256_qr_shortfall_insurance_closed_rollback.sql` - QR shortfall
7. `1286_carried_shortfall_not_payable_by_code_rollback.sql` - carried shortfall
8. `1289_obligation_closure_attribution_rollback.sql` - obligation closure

That is deliberately not an exemption. The count is printed on every run, so the
queue is visible to anyone reading a green CI log, and it can only get shorter.
