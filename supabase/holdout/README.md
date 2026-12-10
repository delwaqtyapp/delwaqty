# Holdout: the 1261 anon-grant change, re-cut and waiting for a number

`pr1261-rebased` was asked for as a branch that already existed. It did not exist on the remote
(`ls-remote` returns nothing for that name) and it did not exist in any of the seven worktrees on the
machine that produced this branch, so there was nothing to push. This is the re-cut, made from the
only 1261 work that is visible: `refs/heads/ci/1261-anon-revoke` at `c26a32026`, whose one relevant
commit adds two files numbered 1261.

## Why it is not in `supabase/migrations/`

Master's high-water is 1314. A file numbered 1261 cannot be applied on top of that: the apply
refuses a number below the recorded top, and it refuses permanently. Naming it `NNNN_pending` is not
an escape either - `tool/check_migration_filenames.py` refuses a name that does not match
`^([0-9]+)_(.*)\.sql$`, and it is right to: the Supabase CLI skips such a file with a printed
"skipping" line while the CI job still concludes success, so a migration that never ran would look
green.

So the change waits for a number from the keeper, and the number is the only thing missing.

## What the patch contains, and what is already shut on master

The original change revokes anon on two tables. On master today:

- `448:687` revokes INSERT, UPDATE, DELETE, TRUNCATE and TRIGGER on `admin_users` from anon.
- `448:704` does the same on `driver_obligations`.
- `879:42` revokes SELECT on `driver_obligations` from authenticated and anon.

Nothing on master revokes SELECT on `admin_users` from anon. So the surviving change is that one
revoke; the `driver_obligations` half is already closed, and the test asserts it as a control rather
than re-revoking it.

## How to land it

Apply the patch on a fresh cut of master, rename both files to the keeper's number, run
`python3 tool/check_migration_filenames.py`, `tool/check_rollback_coverage.py` and the rest of the
seven checkers, and add the rollback file the chain requires.

PRODUCED BY: money chain lane
