# Pilot gate — mandatory pre-push check for every SQL PR (DT-19(a)/(d))

**Status:** process doc. **Owner:** standing pilot owner (to be named by the
restructure; the fidelity proof was built by coordinator `5b813573`).
**Pilot:** `~/workspace/pg-pilot/` — PostgreSQL 17.12 on this VM (port 54322,
pinned to CI's `supabase/postgres:17.12.0.000`).

## Why

PR #611 (migration 749) burned **21 CI rounds** because each defect was
found one at a time by a ~10-minute CI cycle. The pilot reproduces CI's
pgTAP result **exactly in ~50 seconds** — fidelity proof complete 09:29 EET
2026-12-05 on head `356c944`: **85 ok assertions, exactly one `not ok`**
(the LESSON-026 ride-reuse defect, `23505`, `inline_code_block line 671`),
identical error signature and source line to CI job `145575296661`; all 154
non-749 files pass locally. Full proof: `REPORT.md`. The pilot catches the
whole defect class locally before a single CI round is spent.

## Scope — which PRs must run it

**MANDATORY** for any PR that adds or changes **any file under
`supabase/migrations/` or `supabase/tests/`** — new migration + test,
migration-only change, test-only change, or a PR updating pre-existing test
files (the LESSON-015 class). Also **re-run after every re-anchor that
changes SQL files**; the proof artifact must name the new head sha.

**NOT required** for PRs with no file under `supabase/migrations/` or
`supabase/tests/` (Dart-only, workflow-only, docs-only). A coordinator may
still run it voluntarily.

## Prerequisites

- Runs **on this VM only** (the pilot lives here). Full cycle **~50 s**
  (migrations ~31 s, pgTAP ~15 s). Peak **~366 MB sum-RSS**; data dir
  173–189 MB.
- **Never run two pilot cycles concurrently.** One Postgres instance, one
  port (54322), one database. If the pilot is busy, wait — do not start a
  second instance.

## Procedure (exact)

### 0. Refresh the pilot tree to the target base

- Read the live master sha via `gh.py` (`GET
  /repos/delwaqtyapp/delwaqty/branches/master`).
- Refresh `supabase/migrations/` and `supabase/tests/` from **live master**.
  ⚠️ `scripts/fetch_master.py` **hardcodes `REF = '45c8c582'`** (stale since
  #612 merged; master is now `b19ade92`). Update its REF to the live master
  sha first, or fetch by explicit ref — never trust its output while the REF
  is stale.
- Overlay the PR head's new/changed SQL files, fetched **by blob SHA via
  `gh.py`** from the PR head. Never hand-copy, never edit a file in place
  inside the pilot tree.

### 1. Test order

If the PR adds a **new test file**, insert it into `logs/test_order.json`
at the position matching the ci.yml test-list line the PR adds (same
relative order as ci.yml — the file after whose line the PR's new line
sits). If the PR only changes existing files, `test_order.json` is
unchanged. (`run_pgtap.sh` builds its runner from this file; a wrong order
is a wrong run.)

### 2. SHA-verify the tree — mandatory, refuse on failure

Every file under `supabase/migrations/` and `supabase/tests/` must match
the blob SHA of the **target head** (files the PR adds/changes) or of
**live master** (everything else). Compute a file's blob SHA with
`git hash-object <file>` (GitHub blob SHA = `sha1("blob <len>\0" +
content)`) and compare against the master tree listing and the PR head
blob SHAs from the contents API.

**Any mismatch, missing file, or extra file = REFUSE TO RUN.** Re-fetch and
re-verify. A stale file produces a convincing-looking wrong verdict — the
proof caught exactly this (village-base test files + a newer 29-section 749
draft) by a full blob-SHA audit. A single `verify_tree.sh` script
automating this audit is **owed** (REPORT.md condition 1); until it exists,
run the audit by hand with `gh.py` + `git hash-object`.

### 3. Run the full cycle

```sh
cd ~/workspace/pg-pilot
./scripts/reset_db.sh        # drop/create DB + extensions + bootstrap
./scripts/run_migrations.sh  # all migrations, lexicographic, stops on first failure
./scripts/run_pgtap.sh       # 155 files in ci.yml order, logs to logs/pgtap.log
```

Each command must exit 0. **Always the full cycle, never a partial re-run**
— migrations are stateful; a pgtap-only re-run after a migration edit is
meaningless. `run_migrations.sh` stops on the first failing file and names
it; `run_pgtap.sh` prints the `ok lines:` / `not ok lines:` counts and
`RESULT: PASS` / `RESULT: FAIL`.

### 4. Pass criteria

- `run_migrations.sh` prints `ALL MIGRATIONS APPLIED: N files` (exit 0),
  **AND**
- `run_pgtap.sh` prints `RESULT: PASS` with **`not ok lines: 0`**.

Any `not ok` line is a FAIL — including the `# Looks like you failed` /
`# Looks like you planned` lines, which the runner counts as `not ok`.
Record the `ok lines:` count too.

## Proof artifact — what to record

Copy `logs/pgtap.log` and `logs/migrate.log` to the PR's work record as:

```
pilot-pgtap-<pr>-<head7>-<YYYYMMDD-HHMM>.log
pilot-migrate-<pr>-<head7>-<YYYYMMDD-HHMM>.log
```

and record in the PR record (same place the scan-suite report goes):

- head sha + base sha the run was on
- `ok` count, `not ok` count, `RESULT`
- the two log paths

The **Gate 1 request cites the artifact** (head sha + counts + log path).
An artifact naming a **different head does NOT cover this head** — a
re-anchor or a new head commit needs a fresh pilot run.

## On failure

Fix the package files locally, re-fetch the fixed blobs into the pilot
tree, re-verify SHAs, re-run the **full cycle**. **Do NOT upload the head,
do NOT open the PR, do NOT burn a CI round on a defect the pilot caught.**
Repeat until `RESULT: PASS`.

## On pilot/CI disagreement

**CI is the authority.** A disagreement on the same head (pilot green /
CI red, or pilot red / CI green) means the **bootstrap has a parity gap**
— report it to the pilot owner with both logs. **Never edit a migration or
test to make the pilot pass.** The bootstrap
(`scripts/00_pilot_bootstrap.sql`) is the single source of image parity:
parity fixes replicate the upstream image behaviour verbatim
(`supabase/postgres` init, `supabase/auth` GoTrue functions,
`supabase/storage` RLS). The four gaps fixed for the proof are the template
for diagnosing the next one: run, find the first diverging file, identify
the image behaviour it depends on, replicate it verbatim from the upstream
repo.

## What the pilot does NOT do

It does not merge, publish, apply to prod, or replace CI. **A green pilot
run is necessary, never sufficient.** Gate 2 still requires green CI on the
exact head + 3 GOs by head sha + the merge-time re-check.

## Maintenance

The pilot owner keeps the bootstrap current, owns `verify_tree.sh`, and
**re-proves fidelity whenever the CI image tag changes**
(`supabase/postgres` version) **or the bootstrap changes** — a fresh
proof run against a known CI result (same method as `REPORT.md`).

## Known gaps (owed, not blocking)

1. `verify_tree.sh` does not exist yet — the SHA audit is manual until it
   lands.
2. `fetch_master.py` hardcodes `REF = '45c8c582'` (stale) — must be
   parameterized / updated to live master before use.
3. `logs/test_order.json` must be hand-edited when a PR adds a test — a
   script rebuilding it from ci.yml order is owed.
