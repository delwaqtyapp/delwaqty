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

### Commits made by an agent carry a trailer

Every commit an agent makes ends with a git trailer naming that agent, in
standard trailer format:

```
Agent: ui-fixer
```

Every commit in this repo is authored as "Elsayed Mohamed", because all the
agents work through one GitHub account, so nothing in the history says which
person or agent produced a commit. On 2026-12-06 three separate questions - a
closed PR, two merges and ten direct pushes - had to be answered by reading
agent transcripts and inferring, which is luck and effort rather than a record.
A trailer sits in the commit object, survives rebase and merge, and lets the
merge guard name who did what.

Separate accounts or signed commits would answer the same question better, and
that is a decision for the repo owner. The trailer costs nothing and does not
wait on it.

## Pull Request Process

1. **Create branch** from the real `master` head, not from a local ref that may
   be stale:
   ```bash
   git fetch origin +refs/heads/master:refs/remotes/origin/master
   git checkout -b feature/my-feature origin/master
   ```

   `git fetch origin master` can answer "Already up to date" against a frozen
   `refs/remotes/origin/master` and leave you cutting from a commit hundreds
   behind. A plain fetch that says "Already up to date" is not evidence of
   anything.

   The same trap catches a branch that has been force-pushed: `git fetch origin
   <branch>` does not move a remote-tracking ref whose history was rewritten, it
   silently keeps the old sha. So if you have ever fetched a force-pushed branch
   the ordinary way, your ref is stale and your reading of it was wrong, even
   though the command said nothing. That is what the `+refs/heads/...` above is
   for.

   Check the base against the API before you build on it:
   ```bash
   HEAD_SHA=$(curl -s https://api.github.com/repos/delwaqtyapp/delwaqty/branches/master | jq -r '.commit.sha // empty')
   if [ -z "$HEAD_SHA" ]; then
     echo "could not read master's head from the API (rate limited, or offline): check the base by hand before building on it" >&2
   else
     git merge-base --is-ancestor "$HEAD_SHA" HEAD ||
       ( echo "branch cut from a stale master: $HEAD_SHA is not an ancestor of HEAD" >&2; exit 1 )
   fi
   ```

   The `if` is not decoration: a rate-limited or failed lookup returns nothing,
   and an empty answer has to read as "could not check", never as "your branch
   is stale". The `( ... exit 1 )` is a subshell on purpose: it returns non-zero
   to whatever called it without closing an interactive shell, because a rule
   that kills someone's terminal is a rule they work around.

   This is not hypothetical: two branches were cut from a `master` ref frozen at
   `606f3bde`, their test registrations were written as `psql` flags instead of
   into `ci.yml`, and nothing ran. A branch cut from a stale ref is still
   MERGEABLE and can still be green.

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

## Reading an object's current behaviour

For any object's current behaviour, find the **highest-numbered migration that
contains the object's full definition**, read that, then apply every later edit
to it in order. Not "the highest migration that mentions it": 788 only edits
`create_order` in one statement, while its full definition is 526, so an agent
that stops at 788 has one statement and none of the body, and an agent that
starts at 221 is reading a version without the busy-store check. Not the first
file that looks canonical, and never `000_baseline`.

The baseline is not master. Three reviews got this wrong in one night: one read
221 for `create_order` when 526 already carried the busy-store check, one
restated the baseline's
`driver_documents_*` storage policies when 405 had already replaced their bare
`is_admin()` bypass with a region and permission gate, and one trusted a header
that claimed an idempotency the file did not have. In the storage case the
policies kept their names and only the predicate widened, so nothing failed and
every active admin got read and delete on drivers' identity papers.

Two commands answer it:

```bash
# the full definition: the highest-numbered file that DEFINES the object.
# Match the definition, not every mention of the name - a generic grep puts
# comments, callers and tests in the list, and `tail -5` then hides the file
# that actually defines it.
git grep -nE "CREATE (OR REPLACE )?FUNCTION public\.create_order" -- supabase/migrations | tail -5

# then every later edit to it, in numeric order, by searching the migration
# CONTENTS. Not the commit subjects: 672, 673 and 788 all edit create_order and
# none of their subject lines say so, so a log search reports no edits at all.
git grep -l "create_order" -- supabase/migrations | sed 's#.*/##' | sort -n

# storage policies: search for the POLICY NAME, not for the table it sits on.
# A policy keeps its name when only its predicate changes, and searching for
# driver_documents finds the table, not the policy 405 rewrote.
git grep -n "POLICY driver_documents" -- supabase/migrations | tail -5
```

## Migration numbers are assigned at merge, not in the PR

A migration's number is given at merge time, by whoever merges, in merge order:
the highest number on live master plus one, skipping numbers already claimed by
open PRs. Same rule as ADRs, for the same reason.

So a PR body that says "this is 820" is telling the reader what the file is
called today. It is not what the file will be called on master. The rename
happens as part of the merge, and the PR that lands second gets the next free
number.

The rename is not only the two filenames. Everything that refers to the
migration by name moves with it: its rollback file, its entry in
`tool/check_rollback_coverage.py`'s `ENFORCED` list, harness scripts and
fixtures, and any guard that names it. A rename that leaves a caller behind
fails at the worst possible moment - when someone runs the rollback, or when a
guard silently stops covering the migration it was written for.

Two open PRs claiming one number is not a conflict to resolve. It is the system
working: neither keeps the number, both are renumbered in the order they land,
and the two authors have nothing to negotiate.

The alternative does not work. Renumbering every open PR above master's current
high-water mark, today, does not settle anything: those PRs then collide with
each other, and master moves again while they wait. A batch renumber is the same
race with more cars in it. Number at merge, one at a time.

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
- **Inside a `DO` block, trust the message and not the line number.** `psql:<file>:<line>` points at the end of the `DO` statement, not at the `RAISE` that fired, so a 460-line test reports roughly line 440 for a failure on line 188. Read the message text to find the assertion, then grep for it.
- **A green that stops early is not a green.** The job aborts at the first failure, so compare the last test file the log names against the last entry in the `-f` list before calling a run green.
- **No run at all is not a CI outage.** On this repo a `pull_request`-triggered workflow cannot run for a PR that cannot merge: GitHub cannot build the merge ref, so the event never fires and the head has zero runs. A conflicted `ci.yml` cost the cashier team an hour of workflow-quota theories. Check `mergeable_state` first. Zero runs for a head with `clean` is a real CI problem; zero runs with `dirty` is just a conflicted PR.

## Reporting Issues

Use GitHub Issues with:
- Clear title
- Steps to reproduce
- Expected vs actual behavior
- Screenshots if applicable
