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

Every commit from any agent must carry an `Agent: <agent-name>` trailer
in the standard git trailer format, in the footer after a blank line:

```
sprint N: <description>

Agent: <agent-name>
```

The trailer names the agent that made the commit, inside the commit
object, so it survives rebase and merge and the Merge Guard can say who
made each commit. Human commits do not need the trailer; agent commits
without one are not merged. The sprint helper takes the agent name as
its second argument — `scripts/sprint_commit.sh "<description>"
<agent-name>` — and adds the trailer itself.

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

### After a merge, the branch is closed

A merged PR's branch is closed: a push to it still succeeds and still reports the new head, and the commit lands nowhere. Ask the forge before you push, not after:

```
curl -s "https://api.github.com/repos/delwaqtyapp/delwaqty/pulls/<number>" | jq -r '.merged'
```

`true` means stop. Branch off `master`, carry the change there, and say in the body what it is and why it is late. The push is the quiet one: it prints a new head, the PR page keeps showing the old one, and nothing warns you that the commit is stranded.

`tool/refuse_push_to_merged_branch.sh` makes that check and exits 2 when the branch is merged, so a push script can call it instead of remembering. It exits 3 when it cannot read the answer, and 3 is a refusal too: a check that cannot tell "nothing to check" from "the check did not run" must never pass.

It compares the head branch name across every pull request in the repository, open and closed, including ones opened from a fork, and pages through all of them; the first version asked the API for one owner's head and one page, which silently missed both a fork's PR and an older merged one. What it still cannot prove, it says by exiting 3 rather than 0: a fork PR whose branch was renamed before it merged, or a repository that has grown past 2000 pull requests.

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

## Merging a pull request

Every merge goes through `tool/merge_pr.sh`, not through the merge button and not through a
hand-written API call:

    tool/merge_pr.sh --pr 1432 --dry-run     # prove both checks at the current head
    tool/merge_pr.sh --pr 1432

It makes two checks immediately before merging, and refuses on either.

1. The required contexts on `master` match `tool/required_contexts_baseline.txt`. This is read at
   the moment of merging, because the window it exists for leaves no other trace: #1411 merged on
   2026-12-09 with `verdict-lanes` removed from the required list and put back seconds later, and
   the protection read before and after that window is identical.
2. `tool/merge_gate.sh` passes at the head being merged. That is where the verdict rules live -
   verdicts naming that exact head, the producing lane, and the security lane by name on money
   paths - and this script does not re-implement any of them.

The merge pins the head sha, so a push that lands between the checks and the merge makes the API
refuse instead of merging something nobody gated. Afterwards it reads back the PR's `merged` field
and the base branch ref, because a 200 from the merge endpoint is not the same claim as "merged".

Changing the baseline is a commit, not a settings change: run
`python3 tool/check_required_contexts.py --record`, read the diff, and commit it with the reason.
A context that disappears from the live list is a refusal, because it means a check that is
supposed to block a merge is not being enforced. A context that appears live but is absent from
the baseline is also a refusal: a new required check changes what every open PR must satisfy, and
that should be a commit rather than a setting someone flipped.

A hold on merges is a file, `tool/MERGE_HOLD`, not a message. It carries an owner, a reason and a
date, and while it exists `tool/merge_pr.sh` refuses and prints all three. Imposing a hold is a
commit and lifting it is a commit, so both are visible in the history. This exists because on
2026-12-09 a hold was relayed into one lane's conversation and a merge from another lane went
through it: a hold that a merge cannot read is not a hold.

Do not order anything by a check run's `completed_at`. The merge gate updates one check run in
place per head, so a conclusion can change while `completed_at` keeps the time the run first
finished - on 2026-12-09 `verdict-lanes` read `completed_at 13:24:37Z` with a conclusion that
flipped much later. Order by `started_at` or by the run id, and when the question is "was the
verdict posted before the merge", use the verdict comment's own `created_at`.

The check needs a token with admin read on the repository, which the Actions `GITHUB_TOKEN` does
not have - the protection endpoint returns 403 to it. That is why this lives in the merge path
rather than in a workflow job: a job that cannot read the protection would report either a
permanent red or a green that means nothing. Do not "fix" that by adding an admin-read token to
the repository's secrets. This repository is public, a long-lived admin token in it is exactly the
class of credential the 2026-12-09 secret scan found in the history, and the merge-path version is
the better check anyway: the token that merges is the token that reads, so there is no gap between
what the check saw and what the merge did.

## Reading a CI job log or golden-failures artifact

CI-log access is per-agent: the credential lives with the agent / CI team
— neither Abqar nor the keeper has one. Anything needing a CI log is the
agent's job to go fetch, and they deliver the READING (the findings), not
a link Abqar cannot open. The job-log and artifact endpoints return a 302
to a pre-signed URL, and the `gh.py` helper refuses redirects by design —
so request with the credential, capture the 302 `Location` header (do not
follow it), then download from the signed URL with plain `urllib` (no auth).

- Job log: `GET /repos/delwaqtyapp/delwaqty/actions/jobs/{job_id}/logs`
- Artifact zip: `GET /repos/delwaqtyapp/delwaqty/actions/artifacts/{artifact_id}/zip`
- Helper: `~/workspace/gh_download.py <api-path> <out-path>` (uses
  `add_surrogate_to_request` from the custom-connector-setup bin).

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

## Anchor patches

A patch migration does not rewrite a whole function. It reads the body it means to change, finds the text it edits, and rewrites around that match. The pattern here is 603, 649, 658, 676 and 744, and 603 is the fullest example at seven checks: `pg_get_functiondef(...)` into a text variable, a count of the anchor, then `EXECUTE replace(v_def, v_anchor, v_insert || v_anchor)`.

**The anchor must occur exactly once.** Zero matches means the body is not the one you wrote against. Two matches means the patch cannot tell which one you meant. Both refuse, and the count is why the check looks odd:

```sql
IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
  RAISE EXCEPTION 'aborted: anchor not found exactly once in <function> - reconcile drift before patching';
END IF;
```

**Anchor on something that does not move**: a full statement, a signature with its argument list, a grant line with its grantee. Not a comment, not a fragment picked because it was easy to copy, and not a line a later migration rewrites. The anchor is matched against the body as it stands when your file runs, which is not the body you were looking at when you wrote it.

**When it does not match, the migration raises, and what the raise leaves behind depends on how it was run.** `supabase db start` wraps the batch (744's header says so), so a raise there takes the batch with it. Hand-run it the way CI runs it:

```bash
psql -v ON_ERROR_STOP=1 -f supabase/migrations/NNN_your_migration.sql
```

Without `ON_ERROR_STOP` psql prints the raise and then runs the rest of the file anyway, so the migration reports a failure and still applies every statement after it - a half-applied file and an error that scrolled past. With the flag the file stops at the raise. Neither one undoes what already ran, because a hand-run `psql -f` has no wrapper and every statement before the raise is already committed. Design for the worse of the two: put every anchor check in one block at the top of the file, before the first `CREATE`, `ALTER` or `INSERT`, so a mismatch cannot leave half a migration applied. A file whose checks are scattered through it is a file that can be half applied.

**A second run must be a no-op.** Mark what you inserted and return early when the marker is already in the body, or the re-run either patches twice or fails on the anchor it has already consumed:

```sql
IF position('/* 744 R1 */' in v_def) > 0 THEN
  RETURN; -- already applied
END IF;
```

**The postcheck proves the new body is the one you meant**, not that the old text is gone. Re-read the definition after the replace and assert your marker or your new predicate is present:

```sql
v_def := pg_get_functiondef(to_regprocedure('public.grant_admin_permission(uuid,text,uuid)'));
IF position('/* 744 R1 */' in v_def) = 0 THEN
  RAISE EXCEPTION '744 postcheck failed for grant_admin_permission (R1)';
END IF;
```

Absence of the old line is not proof of anything: a different change could have removed it, and a body that never had it passes that check too. The old line is the thing you changed; the new line is the thing you meant, so assert that one.

## Revoking, dropping or renaming because nothing uses it

A migration that removes access to something because nothing uses it has to prove that from the tree, not say it in a comment. A comment is a claim about the snapshot the author was looking at, and the tree keeps moving: two PRs merged a minute apart can each be right alone and wrong together.

This happened. 880 revoked EXECUTE on `is_supervisor_of` from `authenticated`, with a comment saying no policy used it and no client called it. 876 landed a minute later with policies that call `is_supervisor_of` inline, and 880 runs after 876, so the revoke won: every read of the two admin tables by a signed-in non-owner would have failed with permission denied instead of returning no rows. Neither PR caught it; the audit of the merged tree did.

So the migration asks the tree, in the three places the tree answers.

**1. What Postgres records as depending on the object.** `pg_depend` matches by object id, so it finds a policy, a view, a trigger, a column default or a check constraint however the reference is spelled:

```sql
-- a function: nothing is excluded, because everything that depends on it is a user
SELECT d.classid::regclass::text AS dependent, d.refobjsubid AS column_number
  FROM pg_depend d
 WHERE d.refobjid = 'public.is_supervisor_of(uuid,uuid)'::regprocedure;

-- a table: exclude only what leaves with the table, and keep the row type when
-- something is typed as it
SELECT d.classid::regclass::text AS dependent, d.refobjsubid AS column_number
  FROM pg_depend d
 WHERE d.refobjid = 'public.admin_permission_grants'::regclass
   AND NOT (d.classid = 'pg_class'::regclass
            AND (d.deptype = 'a'
                 OR EXISTS (SELECT 1 FROM pg_index i
                             WHERE i.indexrelid = d.objid AND i.indrelid = d.refobjid)))
   AND NOT (d.classid = 'pg_constraint'::regclass
            AND EXISTS (SELECT 1 FROM pg_constraint c
                         WHERE c.oid = d.objid AND c.conrelid = d.refobjid))
   AND d.classid <> 'pg_attrdef'::regclass
   AND (d.deptype <> 'i'
        OR (d.classid = 'pg_type'::regclass AND d.refobjsubid = 0
            AND EXISTS (SELECT 1 FROM pg_depend rd
                         WHERE rd.refobjid IN (d.objid,
                                 (SELECT t.typarray FROM pg_type t WHERE t.oid = d.objid))
                           AND rd.deptype <> 'i')));

-- one column of it: no exclusions at all
SELECT d.classid::regclass::text AS dependent
  FROM pg_depend d
 WHERE d.refobjid = 'public.admin_permission_grants'::regclass
   AND d.refobjsubid = <attnum>;
```

For one column, take the second query as it stands: a standalone unique index on that column is a `pg_class` row with that `refobjsubid`, so carrying the table's index exclusion into a column check hides the index and its uniqueness with it. The index exclusion is also scoped to indexes on the table being checked - `i.indrelid = d.refobjid` - because an index on another table can depend on this one through a `regclass` constant in its predicate, and that index leaves with the other table, not with this one.

A table's own column defaults and the sequences it owns are the same kind of row: `DEFAULT 1` leaves a `pg_attrdef` dependency on the table, and `OWNED BY` leaves a `pg_class` row with `deptype = 'a'`. Neither survives the table, so neither is a user, and a query that keeps them reports dependents for a table nobody reads. Measured: on a table with a `serial` primary key and one `DEFAULT 1`, the query without those two exclusions returned four rows for a table with no external user at all. A default that *calls a function* is a different dependency - it points at the function, not at the table - so excluding `pg_attrdef` here hides no caller.

A `pg_type` row with `refobjsubid = 0` means something is typed as this table's row type - another table's column of the composite type, for instance - and the row itself is a pointer rather than the user. The array type is the case that hides: a column of type `public.admin_permission_grants[]` depends on `_admin_permission_grants`, which depends on the row type only internally, so a check that follows the row type's own dependents alone reports nothing while `DROP ... CASCADE` takes the column. Follow the row type and its array type before the drop:

```sql
SELECT d.classid::regclass::text AS dependent, d.refobjsubid AS column_number
  FROM pg_depend d
 WHERE d.refobjid IN (SELECT t.oid FROM pg_type t
                       WHERE t.typrelid = 'public.admin_permission_grants'::regclass
                      UNION
                      SELECT t.typarray FROM pg_type t
                       WHERE t.typrelid = 'public.admin_permission_grants'::regclass);
```

Nothing is excluded for a function, and that matters in both directions. An index whose expression or predicate calls the function is recorded as a `pg_class` row, and a domain default that calls it is a `pg_type` row with `refobjsubid = 0`; a blanket `classid <> 'pg_class'` or a `pg_type` exclusion hides both, and the revoke then goes through against a real user. For a table, the only things excluded are the table's own indexes, its own constraints, its own column defaults and the sequences it owns, because those leave with the table; an index on some *other* table that reads this one stays in the result, and so does a foreign key pointing at it. A policy appears as `pg_policy`, a view as `pg_rewrite`.

**2. What function bodies mention.** A function body is only text to Postgres, so nothing records that one function calls another or reads a table. Match `pg_proc.prosrc` instead, case-insensitively, over every name the thing goes by:

```sql
DO $$
DECLARE
  v_dep text;
  v_body text;
  -- Exactly the object being removed, and nothing else. A wider list raises
  -- falsely: 'permission' matches _valid_permission's own p_permission, so a
  -- function revoke with no callers left would still be refused.
  v_names text[] := ARRAY['is_supervisor_of'];
  -- Set this only when the target IS the function, never when it is a table the
  -- function reads: if that function is the only reader, excluding it hides it.
  v_target_fn oid := 'public.is_supervisor_of(uuid,uuid)'::regprocedure;
BEGIN
  SELECT d.classid::regclass::text INTO v_dep
    FROM pg_depend d
   WHERE d.refobjid = v_target_fn
   LIMIT 1;
  SELECT p.oid::regprocedure::text INTO v_body
    FROM pg_proc p
   WHERE p.oid <> v_target_fn
     AND EXISTS (SELECT 1 FROM unnest(v_names) n WHERE p.prosrc ILIKE '%' || n || '%')
   LIMIT 1;
  IF v_dep IS NOT NULL THEN
    RAISE EXCEPTION 'refusing to revoke: a % depends on it', v_dep;
  END IF;
  IF v_body IS NOT NULL THEN
    RAISE EXCEPTION 'refusing to revoke: % mentions it', v_body;
  END IF;
END $$;
```

`ILIKE` is not decoration. SQL does not care about case, so a body calling `IS_SUPERVISOR_OF` is the same call; a case-sensitive `LIKE` misses it, which is exactly what a review of the first version of this section caught. The name list is exactly the object being removed, and what you put in it changes with the target: for a table revoke it is the table plus the column names its readers would use, and the function exclusion above comes out. A list that mixes a function with the table it reads raises falsely, because a common word like `permission` appears in bodies that never touch either.

**3. What the client calls.** A function with no policy and no function caller can still be reached from the app through an RPC, so search the client tree before the revoke:

```bash
git grep -n -i -E 'is_supervisor_of|admin_permission_grants' -- lib pos supabase/functions
```

For a column rename or drop, add the column name as well as the table: a query can name `permission` without naming `admin_permission_grants` anywhere on the same line, so a table-only pattern misses it.

A clean grep is not a proof, and the section says so rather than implying safety: a name built from strings at the call site, a call made by another service or another repository, and an RPC reached through a generic dispatcher that never spells the name are all outside it.

**What all three still miss.** A name assembled at runtime in SQL: `EXECUTE 'SELECT probe.is_super' || 'visor_of(...)'` passes every check above. That is acceptable only because it is written down here. A revoke that needs more certainty than these three give is a revoke for a second pair of eyes, not a longer regex.

Tested against a real Postgres 14 and this tree, in the states that matter: a policy present (raises, naming `pg_policy`), only a view left (raises, naming `pg_rewrite`), only a calling function left (raises, naming the caller), a caller that spells the name in upper case (raises only with `ILIKE`; the `LIKE` version returned nothing), a body that reads only the table, a body that reads only a column, everything removed (no error, and the revoke goes through), and a name assembled at runtime (no error, the miss described above).

## Enforcement in one function is not enforcement while another predicate authorizes beside it

A denial, a revoke or a scope check that lives in one function protects only the callers that ask that function. Anything that can answer the same question another way - a second predicate, a helper that reads the table directly, an RPC that checks the grant row instead of the permission - keeps working. The rule looks enforced because the path you tested is closed.

**A denial or a revoke must live in every predicate that can authorize, or in the one predicate every authorizer consults.** When you add one, find the others by reading bodies, not comments, and either wire them to the same predicate or name them in the test with the reason they are exempt.

This happened. 876 added `admin_permission_denials` and enforced it inside `has_permission`, so every RPC that asked `has_permission` honoured the owner's denial. `start_live_share` in 803 authorizes on `public._has_explicit_grant(auth.uid(), 'MEMBER_VIEW_LOCATION', ...)` alone, and that predicate reads `admin_permission_grants` and knew nothing about denials: an admin the owner had denied `MEMBER_VIEW_LOCATION` still minted a live-share token. Nothing in the diff was wrong. The enforcement was placed where one of the two authorizers could not see it.

It is the same defect as the revoke above, from the other side: there the revoke was right and a caller moved; here the caller was right and the enforcement sat in the wrong predicate. Both are answered the same way - ask the tree which paths can decide this, then make each of them consult one answer:

```sql
CREATE OR REPLACE FUNCTION public._admin_denied(p_admin_id uuid, p_permission text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT EXISTS (SELECT 1 FROM public.admin_permission_denials d
                  WHERE d.admin_id = p_admin_id AND d.permission = p_permission);
$f$;
```

And a test that fails when a new authorizer forgets it:

```sql
SELECT is(
  (SELECT coalesce(array_agg(p.proname::text ORDER BY p.proname), ARRAY[]::text[])
     FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.prokind = 'f'
      AND position('admin_permission_grants' in pg_get_functiondef(p.oid)) > 0
      AND position('_admin_denied' in pg_get_functiondef(p.oid)) = 0),
  -- the readers you reviewed and decided do not decide access, named one by one:
  -- the first two return what was granted and decide nothing; the third mentions
  -- the table name only as an activity_logs resource filter and reads no row of it
  ARRAY['admin_effective_permissions', 'get_admin_audit_history', 'get_admin_permissions'],
  'every grant-table reader either consults the denial predicate or is on this reviewed list');
```

The array is the reviewed exemption list, not a list of the authorizers. That is the difference that matters: a list of authorizers lets a new reader that nobody classified pass the test, which is how `admin_has_row_permission` was missed. This way the only way to add a grant-table reader is to name it here and say why it does not decide access.

**Assert the branch, not the mention.** A tree assertion that greps a function body for the name of the right predicate is not an assertion that the behaviour is right. `admin_has_row_permission` called `has_permission` on two of its branches and authorized straight off `admin_permission_grants` on the third, the unresolved-row branch, so a denied admin still passed row policies that use it - and the first version of the assertion above excused the function for mentioning `has_permission` somewhere in its body. Assert the branch: name each authorizing function and require the denial predicate in the body, then add a behavioural case per branch, because only a call proves which branch answered. The tree assertion catches the function that forgets; the behavioural cases catch the function that remembers on one path and forgets on another.

A function that reads the table but only reports it - `admin_effective_permissions` returns what was granted and decides nothing - is named in that list as reviewed and left alone. The test is what forces the next reader to be classified instead of assumed.

**A revoke can also undo itself, with nobody touching it.** A function that is dropped and recreated comes back with the default `PUBLIC` EXECUTE and no `proacl` row, so a revoke that was applied correctly earlier is silently reversed by any later drop-and-recreate of the same function. Three rules follow: a migration that drops and recreates a function owes the revoke in the same file; it owes the grants back as well, because the drop took the old ones with it and the default is not always `PUBLIC` EXECUTE - this repository revokes the defaults from `PUBLIC`, `anon` and `authenticated` at the top of `000_baseline.sql` and grants `EXECUTE` to `postgres` and `service_role` instead, so a recreate that does not restore the grant leaves a legitimate caller unable to reach the function; and an audit that asserts "this is not callable" reads the ACL after the fact instead of trusting that the revoke happened earlier. Migration 879 is the pattern: revoke from `PUBLIC, anon`, then `GRANT EXECUTE ... TO authenticated, postgres, service_role`. This was found the same night, from the cashier work: 424's ACL matrix caught one guard still client-callable, and every one of those guards carries a baseline `GRANT EXECUTE TO authenticated` from `000_baseline.sql` that 424a had revoked.

## A loop that takes a second lock is not one statement

`FOR ... IN SELECT ... FOR UPDATE LOOP` does not lock the rows the query matches. It locks one batch of them, runs the body for each row in that batch, and only when the batch is used up does it fetch and lock the next one. Measured on PostgreSQL 16.2, inside the body of the first row of a 120-row loop, rows 1 to 10 were locked and row 11 was free; the same boundary held on a 5,000-row table; and a `FETCH 50` from an equivalent cursor on the same database did lock 50 rows, so the batch is a property of the fetch, not of the query. The number has changed between PostgreSQL releases, 50 is the figure usually quoted, and neither is a contract. Build the argument on the fact that the batch is smaller than the set, not on a particular value.

**The rule.** A function that must take two locks per row either locks the whole set in one statement before it takes any of the second locks, or it is a deadlock waiting for the first row of the second batch. Take the first lock over the whole set above the loop - `PERFORM 1 FROM public.obligations WHERE ... ORDER BY id FOR UPDATE;` - and then the body may take the second lock in any order it likes, because this transaction already holds every row of the first set.

The deadlock is not a lock-order mistake, which is why reading the order does not find it. While the body of a row in the first batch waits on the second lock, this transaction holds the first lock on every row of that batch. Any other session that holds the second lock and wants a row in the first batch is now waiting on this transaction while this transaction waits on it. Below the batch size the whole set is locked before the body of the first row runs, so the same code is correct, and the diff looks right at any size a person reads.

**A test for such a function needs more rows than the batch.** Measured on the same build: a 10-row loop against a 10-row batch had all ten rows locked before the body of the first row ran, so the two shapes are indistinguishable and the test passes for the wrong reason. Size the fixture above the largest batch you have measured, not above the number you read about.

This happened. `captain_confirm_remittance_qr` loops over the remittances to settle with `FOR UPDATE`, settles each one, and takes a lock on the insurance account row inside the loop. It deadlocked against a session that held the insurance account row and wanted a remittance the loop had already locked. The two locks were taken in the documented order, in a body that does one row correctly: the loop, not the body, was the thing that was not one statement.

## Migration numbers

One allocator: the CI team. A number is claimed by a pushed migration file on an open PR, not by an intention, a branch name or a message.

Before choosing a number, list what is already claimed:

```bash
# every migration file claimed by an open PR; needs GITHUB_TOKEN
page=1
while :; do
  prs=$(curl -s -H "Authorization: Bearer $GITHUB_TOKEN" \
    "https://api.github.com/repos/delwaqtyapp/delwaqty/pulls?state=open&per_page=100&page=$page")
  for n in $(printf '%s' "$prs" | jq -r '.[].number'); do
    fpage=1
    while :; do
      files=$(curl -s -H "Authorization: Bearer $GITHUB_TOKEN" \
        "https://api.github.com/repos/delwaqtyapp/delwaqty/pulls/$n/files?per_page=100&page=$fpage")
      printf '%s' "$files" | jq -r --arg n "$n" \
        '.[] | select(.filename|test("^supabase/migrations/[0-9]")) | "\($n) \(.filename)"'
      [ "$(printf '%s' "$files" | jq 'length')" -lt 100 ] && break
      fpage=$((fpage+1)); [ "$fpage" -gt 10 ] && break
    done
  done
  [ "$(printf '%s' "$prs" | jq 'length')" -lt 100 ] && break
  page=$((page+1)); [ "$page" -gt 20 ] && break
done
```

Both loops page until a short page, so the listing is complete up to 2000 open PRs and 1000 changed files per PR. Past either cap it is silently short, which is the failure that looks like good news: if you ever see either cap, the number comes from the guard's job rather than from this command.

**The issues API has a window; one issue does not.** `gh issue list` returns 100 per page, so a body read off a listing is only as good as the window it came from - on 2026-12-10 two reads lost a body to that window. Read one issue by its number instead:

```bash
gh issue view <number> --repo delwaqtyapp/delwaqty --json number,title,state,author,createdAt,labels,body
```

That is a direct read of that issue: no window, no pagination, and it is the stable form. The same holds for one pull request (`gh pr view <number>`). The caps above apply to listings, never to a by-number read.

**A field that does not exist is not `false`.** `gh pr view --json merged` does not exist - the tool fails and lists the fields it has (`mergedAt`, `mergedBy`, `mergeCommit`, `state`). The boolean `merged` exists only on the REST representation, where a merged pull request reports `"state": "closed"` **and** `"merged": true`. So a payload showing `state: closed` together with `merged: false` cannot be that pull request's own REST object. A reader that treats a missing or stale field as `false` turns "I could not tell you" into "no". Read the pair (`state`, `mergedAt`) or read ancestry (`git merge-base --is-ancestor <head> origin/master`), and when a field lookup fails, report the failed read rather than a value.

**The keeper assigns the number before any file is named.** `docs/MIGRATION_NUMBERS.md` is the reserved list: it carries a row for every number from 1002 up, with the lane, the file or branch, and the state. Ask the keeper for a number and it allocates one; then name your file after the number you were given. A PR that adds a migration carries its ledger row.

A number once reserved is held until it lands or is released. Do not work out "the highest number on live master plus one" yourself, and do not renumber at merge time: master's visible top is not the top of the reserved list, because a reservation is not a file yet, and on 2026-12-10 two lanes working from that rule picked 1314 within a minute of each other. The merge-time-renumber sentence that stood here has been removed for that reason, and must not be restored as a tidy-up: a number is allocated by a person, not by an absence in the tree.

If two files do meet at one number, the lane that arrived second renames its own file to the number the keeper allocates, in its own PR - the merge never does it. `tool/check_number_free.py` refuses a pull request that names a number the ledger does not record for it. `tool/check_migration_numbers.py` refuses two files under one number inside one tree, and deliberately does not fire on a number below master's high-water mark, because a single tree cannot see another branch's claim. `tool/check_ledger_merge_coverage.py` refuses a ledger row that was dropped or renumbered on the way to master.

### Taking a pre-image pin

A pin must come from the body the applier runs, not from a file. Two things make the file text something else. The tree may not create the function at all: if there is no `create or replace function` for the name anywhere in `supabase/migrations`, the file cannot contain the body and the pin must come from the applied chain, full stop. And a later migration may splice the body the tree does have: where a later file touches the function, the applied body is longer than any file says, and a `create or replace` in the tree does not help, because the pin has to match the last thing that touched it, not the last thing that created it. `cancel_order` on 2026-12-10 is the worked case - `503_admin_order_hardening.sql` is the last file in the tree that writes it, `652_thread_region_into_permission_checks.sql` splices a region check into both of its permission branches, and the applied body is 4490 characters where 503's text is 4312, 178 apart, with two `/* 652 */` markers inside the body as the evidence.

A pin also asserts the body at the position the migration runs, not the body at master. A migration in the middle of the chain pins what the chain leaves just before it, and later migrations legitimately change that body, so comparing every pin in the tree against master's chain reports mismatches that are correct and expected. Only a patch cut at master's head is answerable against master's chain.

A pin also has an owner: only a pin written on an added line of a patch is that patch's to satisfy. A pin that already sits in the tree belongs to the migration that carries it and is judged at that position. The worked case, 2026-12-10: a pin of `captain_report_customer_refused` at md5 `39ef09af` length 6068 stands at line 624 of `1234_order_refund_invariant.sql`, and its own exception text names 1229 as the pinner. It is correct at 1229's position, irrelevant at master's, and it was reported as a defect in a patch that does not contain the string at all.

So build a database from the chain and read the pin out of it:

    psql "$DB" -X -qAt -c "select md5(prosrc), length(prosrc) from pg_proc where oid = 'public.cancel_order(uuid,text)'::regprocedure"
    psql "$DB" -X -qAt -c "select pg_get_functiondef('public.cancel_order(uuid,text)'::regprocedure)" > cancel_order.def
    sha256sum cancel_order.def

Record the md5, the length and the sha256 of the definition file in the migration header, and give the definition file to whoever reviews the pin. A pin taken from a file is a guess about the database; a pin taken from the database is a fact about it. When the two disagree the database wins, and the disagreement is worth reporting on its own, because it means a splice is doing something a static read cannot see.

### The number decides what has already run

On a PR branch, that branch's migrations and master's are applied together, in numeric order. A migration's number therefore decides which files have run before it, and an anchor has to exist at that point, not merely on the author's branch.

This is a correctness rule, not a preference, and it has already cost a night. A migration numbered 888 rewrote the poster's rate lines, and master's 894 anchors on the line that 749 leaves. On the branch, 888 ran before 894, the anchor was gone, and the job failed with `894: poster anchor not found exactly once`. Master's CI is green on the same 894, because nothing runs between 887 and 894 there.

So write an anchor against the body as it will exist at that migration's own position in the sequence. The anchor-patch pattern (649, 658, 676, 744) aborts unless its anchor occurs exactly once, and that check runs against the tree as it stands when the file runs. Renumbering a migration can change whether it applies at all, and a green local run says nothing about it, because local has no master.

### Getting a number without asking anyone

There is no list of allocations held in advance, and an allocation is not a thing anyone holds: a number is claimed by a pushed migration file on an open PR, and it is assigned at merge.

So the whole procedure is the one above - master's highest number plus one, skipping what the listing shows as claimed by open PRs - and `tool/check_migration_numbers.py` is the check that a tree does not carry two files on one number. That check cannot see an open PR that has not pushed its file yet, which is why the listing is the part that needs a token.

Without a token you can still get the number itself, from git alone:

```bash
python3 tool/check_migration_numbers.py --next-free          # reads origin/master
python3 tool/check_migration_numbers.py --next-free HEAD     # or any ref you have fetched
```

It prints the highest number on that ref and the next free one. It cannot see a file an open PR has not pushed, so treat what it prints as free as of that ref and nothing more.

If you cannot run the listing, do not guess and do not wait for a promise: take master's highest plus one, and say in the PR body which number you took and that it is provisional, because the merge is where it becomes real. A number below master's high-water is not a reservation, it is a file that will never run.

This section used to point at a pinned issue that recorded allocations. On 2026-12-07 that issue said the next free number was 914 while master's highest was 1115: it had drifted 201 numbers, and a lane trusting it would have taken a number that could never run. A hand-maintained authority drifts; the tree does not.

## Reporting Issues

Use GitHub Issues with:
- Clear title
- Steps to reproduce
- Expected vs actual behavior
- Screenshots if applicable
