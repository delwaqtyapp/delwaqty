# Contributing to Delwaqty

## Branch Naming

Use descriptive names with prefixes:

| Prefix | Usage |
|--------|-------|
| `feature/` | New features |
| `fix/` | Bug fixes |
| `refactor/` | Code refactoring |
| `docs/` | Documentation |
| `test/` | Test additions |
| `chore/` | Maintenance |

Examples:
- `feature/expense-export`
- `fix/login-redirect`
- `docs/api-setup`

## Commit Messages

Follow sprint-based format:

```
sprint N: <description>
```

- Use imperative mood ("add" not "added")
- Keep description under 72 characters
- Reference issues: `sprint 5: add login (#42)`

## Pull Request Process

1. **Create branch** from `master`:
   ```
   git checkout -b feature/my-feature master
   ```

2. **Make changes** and run tests:
   ```
   flutter test
   flutter analyze
   ```

3. **Commit** with standard message:
   ```
   sprint N: <description>
   ```

4. **Push** and open PR:
   ```
   git push -u origin feature/my-feature
   ```

5. **Fill PR template** completely

6. **Wait for CI** to pass (analyze + test)

7. **Request review** from maintainer

8. **Merge** after approval

### Folding one branch into another

Merge the other branch's **current tip**, never a remote-tracking ref you have not just fetched:

```
git fetch origin <branch>
git rev-parse origin/<branch>     # compare this with the head the forge reports
git merge origin/<branch>
```

A stale `origin/<branch>` merges an older state and still reports success. It also moves the merge base, so afterwards the two branches look integrated and the commits you missed are invisible in the log. This has already happened here: `1f3064ba` on `w896-delivery-code` says it merged `w894-handoff-settlement`, but it merged that branch at `284f7584`, two commits behind its tip. The two commits it missed, the handoff producer and the insurance release, never arrived, and the branch looked folded for hours.

After every fold, check what the merge actually did:

```
git diff <first-parent> HEAD --stat                 # empty output means the merge carried no content
git log --oneline <merged-tip>..origin/<branch>     # must be empty: nothing left behind
```

The second command is the one that matters. A merge that reports success only says the two commits now share a history. It does not say the other branch had nothing more to give. A fold is finished when that range is empty, the tree builds, and the head is reported to whoever asked for it.

Several `DO` blocks are one transaction only if something wrapped them. The runner does: it applies the file with `--single-transaction`, so the blocks commit together or not at all. Without that wrapper - a file applied with psql directly - each block runs in autocommit and commits on its own, so a script that removes something and then restores it can commit the removal before the restore runs, and a failure in the second half leaves nothing to go back to.

Write the file as one `DO` block and do not depend on how it is invoked. One block is atomic for the statements inside it, under the runner and under plain psql alike; `ON_ERROR_STOP` alone does not make it atomic, it only stops at the first error, with everything before it already committed. Do not wrap it in `BEGIN`/`COMMIT` instead: these files are run with psql `\i` from inside a transaction, by the tests and possibly by an operator, and a `COMMIT` in the file would end the caller's transaction and commit their work. This is not a corner case - 39 files in `supabase/rollback` are more than one `DO` block today.

A rollback restores first and drops last. A file that drops a function and then patches a body has committed its drops by the time the patch fails, so a failed rollback leaves the system with less than it started with - and a rollback fails at the moment you most need the system intact.

One ordering is the exception, and only when a function's return type changes. `CREATE OR REPLACE` cannot change a return type, so the only way back is `DROP FUNCTION` and then `CREATE FUNCTION`, and that pair drops first. It is allowed to, on one condition: the `DROP` and the `CREATE` go inside the same `DO` block, as two `EXECUTE`s, so the pair is one step and a `CREATE` that fails puts the old function back. A `DROP` at the top of the file with the `CREATE` below it is not that exception - under plain psql the `DROP` commits on its own, and a failed `CREATE` leaves the function gone with nothing to restore it. `supabase/rollback/659_get_merchant_deliveries_safe_columns_rollback.sql` is the worked example: 659 changed the return type from `record` to `SETOF rides`, so its rollback drops and recreates inside one block. Its postcheck proves the pre-state came back, not that some desired end state is present: those are different claims, and only the first says the rollback worked. If a rollback cannot be made safe from its own file - because a later migration's patch has to be undone before it can run - it refuses loudly and names the file that has to run first, rather than half-succeeding.

## Code Standards

- Follow `analysis_options.yaml` rules
- No `// ignore:` comments without justification
- Max line length: 120 characters
- Document public APIs

## Environment Setup

```bash
cp .env.example .env
# Fill in credentials
flutter pub get
flutter run
```

## pgTAP tests

`supabase/tests` is a gate, not a folder of scripts. The `pgTAP RLS negative tests` job runs the files listed in `.github/workflows/ci.yml` with `ON_ERROR_STOP=1` and stops at the first failure. A new test file is registered in that list in the same PR that adds it, in numeric order.

Fixtures, in the order that has bitten us:

- **Build the world, then assert on it.** A fixture guard that checks a row before the insert that creates it proves the fixture's own ordering, not the product. `_is_active_admin_uid` reads `admin_management.is_active`, so it has to run after that row exists.
- **`auth.users` has a `handle_new_user` trigger** that creates the `public.users` row as `'customer'`. An `INSERT ... ON CONFLICT DO NOTHING` therefore never sets a role: set it with an explicit `UPDATE`, and assert the helper agrees before any case runs.
- **An explicit grant is not a default.** `_default_admin_permissions()` includes ADMIN_ASSIGN, ADMIN_REGION_ASSIGN and others, so `has_permission()` answers true for every active admin. Anything that must be the owner's decision tests an `admin_permission_grants` row instead, and a delegating fixture needs the grant itself: ADMIN_CREATE to create an admin (649), ADMIN_REGION_ASSIGN to reconfigure one (767's `_admin_exec_region` branch).
- **Alias against the variable names in scope.** Inside a `DO` block, a subquery alias that matches a declared variable is ambiguous at compile time: `column reference "c" is ambiguous`, because `c` is also the block's text variable. Name the set-returning function's output something the block does not declare.
- **A compile error has no RAISE chain.** When the job dies with no message, read the `psql:<file>:<line>` error and the SQL error text: the file never ran, so there is nothing to find in a RAISE. A RAISE chain means the file ran and a case failed, and the chain names the function that raised.
- **A green that stops early is not a green.** The job aborts at the first failure, so compare the last test file the log names against the last entry in the `-f` list before calling a run green.

## Rollbacks

A rollback is proven only through `scripts/run_rollback.sh`, because plain psql prints a guard's error, keeps going, and the DDL after the guard still runs - the file looks like it refused and the object is gone anyway.

    ROLLBACK_DB_URL='postgresql://user@host:5432/dbname' \
      scripts/run_rollback.sh supabase/rollback/449_customer_surface_hardening_rollback.sql

The runner applies the file with `ON_ERROR_STOP=1` and `--single-transaction`, so a raise aborts the whole file and nothing commits, and it fails the run on an `ERROR` line even when psql exits 0.

**Running a rollback by hand is unsupported.** No rollback file carries its own `BEGIN`/`COMMIT`, so a file applied by hand outside the runner has no all-or-nothing behaviour at all.

Plain psql does not stop at the error either: unless `ON_ERROR_STOP` is set it runs the statements after a failed one, and it exits **0** for a script that contained an error. Checked on 14.13 - a file whose first statement raises still ran the `CREATE` and `INSERT` below it, and psql reported success. So a hand run of a rollback whose guard refuses can apply the DDL under the guard and still look like it worked. A rollback that continues after an error is worse than one that stops, because the one that stops tells you where you are.

Any scripted rollback needs `ON_ERROR_STOP=1`. On its own it stops psql at the first error and makes it exit 3, but it does not make the file atomic: without `--single-transaction` the statements before the error have already committed. The runner sets both, which is why it is the only supported path, and it is the only one that refuses the files that would defeat it.

Before connecting it refuses:
- a path that resolves outside `supabase/rollback`, including `../` and a symlink pointing out, or a file that is not `.sql`;
- a top-level `COMMIT`, `ROLLBACK`, `END` or `ABORT`, and a top-level `BEGIN` that is not a named exception in `tool/check_rollback_file.py`;
- a psql meta-command: `\set ON_ERROR_STOP off` turns the stop off, and `\i` runs a file the check never sees;
- an empty file, or a run with no explicit `ROLLBACK_DB_URL` naming both a host and a database.

What it does not claim: a nonzero exit means the outcome is **unknown**, not that nothing committed. psql returns nonzero for a lost connection as readily as for a failed statement. When that happens, look at what is actually in the database before running the file again.

## Reporting Issues

Use GitHub Issues with:
- Clear title
- Steps to reproduce
- Expected vs actual behavior
- Screenshots if applicable
