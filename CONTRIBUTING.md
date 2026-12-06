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

## Reporting Issues

Use GitHub Issues with:
- Clear title
- Steps to reproduce
- Expected vs actual behavior
- Screenshots if applicable

## Reading a CI job log

Job logs are readable with the token this repository already uses: a classic PAT with the `repo` and `workflow` scopes (fine-grained equivalent: Contents read and Actions read). The endpoint does not return the log. It returns a 302 to a pre-signed Azure blob URL, and the signature is in the URL. That redirect is where every failure here comes from.

| What the client does | What it gets |
| --- | --- |
| Sends the token, follows the redirect, forwards `Authorization` | **401** from Azure, `InvalidAuthenticationInfo` |
| Sends no token | **403** from GitHub, `Must have admin rights to Repository` - misleading, and not a permission problem |
| Exports `TOKEN` but leaves it empty | **401** from GitHub, `Bad credentials` - the header is sent with nothing after `Bearer`, so this is not the 403 row above |
| Sends the token, then fetches the redirect target with no `Authorization` header | **200**, the log |
| Asks for the log of a job that started seconds ago | **404** `BlobNotFound` - the blob is not written yet, not forbidden |

The third row is the recipe. Both `curl` calls are checked, because neither failure announces itself: a first call that errors has no `Location` to follow, and a second call without `--fail` writes Azure's XML error document into `job.log` and exits 0 - an error page that reads like a log.

Two variables have to be set first. `TOKEN` is the classic PAT above; read it at the prompt rather than typing it into the command, so it stays out of your shell history:

```bash
read -rsp 'GitHub token: ' TOKEN; echo
export TOKEN
```

`JOB_ID` is the number after `/job/` in the URL of the job you are reading. A job URL looks like `.../actions/runs/1234567890/job/3456789012`: the run id is `1234567890` and the job id is `3456789012`. The two are not interchangeable, and passing the run id returns 404. If you have only the run id, `GET /actions/runs/<run id>/jobs` lists every job with its `id` and `name`.

```bash
JOB_ID=3456789012
```

Then the download. The whole block runs in a subshell, so an `exit 1` from either check ends the recipe instead of the terminal you pasted it into:

```bash
(
  headers=$(mktemp)
  trap 'rm -f "$headers"' EXIT
  status=$(curl -sS -o /dev/null -D "$headers" -w '%{http_code}' \
    -H "Authorization: Bearer $TOKEN" \
    "https://api.github.com/repos/delwaqtyapp/delwaqty/actions/jobs/$JOB_ID/logs")
  if [ "$status" != "302" ]; then
    echo "no log redirect: HTTP $status" >&2      # 403: no token, or a job id this token cannot see
    exit 1
  fi
  loc=$(awk 'tolower($1)=="location:"{print $2}' "$headers" | tr -d '\r')
  [ -n "$loc" ] || { echo "302 with no Location header" >&2; exit 1; }
  curl -sS --fail "$loc" -o job.log               # no Authorization header: the URL is already signed
)
```

`job.log` is written in whatever directory you ran the block from. Both checks print to stderr and stop before the download, so a failure never leaves a half-written log behind.

`--fail` is not decoration: without it a 404 `BlobNotFound` body lands in `job.log` and `curl` exits 0.

`curl -L` does the same thing correctly, because it does not forward a custom `Authorization` header to a different host on a redirect (it would with `--location-trusted`); `gh api .../logs` works too. A client that forwards the header across the redirect, or that sends no token at all, produces exactly the two errors above.

Both errors read like a permissions problem and neither is one. The token is a classic PAT owned by the `delwaqtyapp` user with `repo` and `workflow` scopes and admin on this repository. Nothing needs to be granted for a log to be read; the request just has to be made in two steps.


One thing to know before comparing two job logs: a `pull_request` run checks out the merge of master with the PR, so its file counts describe the PR's tree and not master's - two pgTAP jobs that disagree by one file are usually one test file that one of the PRs adds. In the pgTAP job the file count is accounted for twice, so it can be checked: the count line splits files that never run (excluded, each with its reason printed) from files that run and are expected to fail (quarantined), which is 270 = 33 quarantined + 237 passing on master today. The closing line splits those 237 again - 20 carry a TAP plan and 217 assert by raising - so "237 passed" is not 237 files of counted assertions.