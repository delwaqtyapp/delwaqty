# check-all — one command, every local pre-push check

Runs **all** local pre-push checks for a PR in one command, in order,
with a clear PASS/FAIL/SKIPPED per check and a non-zero exit if any
check fails. Built 2026-12-05 (one-command check coordinator).

## Usage

```bash
./check-all.sh --pr 611 [--head SHA] [--package {local,head}]
    [--strict] [--skip-pilot] [--skip-dart] [--out-dir DIR]
    [--repo-root PATH]
```

- `--pr N` (required): the PR to check. The head sha is read live
  from the PR; `--head SHA` overrides it (the scan suite always tests
  the PR head — if `--head` differs, the summary says so).
- `--package {local,head}` (default `head`): which package the scan
  suite tests. `head` = the PR head's files (fetched from GitHub);
  `local` = the local build package
  (`~/workspace/delwaqty-settlement-fix/build`).
- `--strict`: refuse on ANY pilot-tree mismatch (no sync). Default:
  sync files the PR changed, refuse on tampered files (see below).
- `--skip-pilot`: skip the local Postgres pilot (e.g. the DB is down).
- `--skip-dart`: skip both Dart checks.
- `--repo-root PATH` (or `CHECK_ALL_REPO_ROOT` env): a local repo
  checkout for `flutter analyze`. Without it, analyze is SKIPPED.

Exit 0 iff no check FAILs. SKIPPED is not a failure.

## The checks (in order)

| # | Check | What it does | PASS |
|---|---|---|---|
| 0 | resolve-target | PR → head/base/changed files via GitHub API | always (records the target) |
| 1 | tree-verify | SHA-verify the pilot tree vs the head (see rule below); sync PR-changed files from the head; regenerate the pgTAP file order from the head's ci.yml | tree == head, no tampered files |
| 2 | scans | consolidated scan suite (DT-19(c)): `run_all_scans.py --pr N --package …` | TOTAL FAIL == 0 |
| 3 | pilot | local Postgres (DT-19(a)): `reset_db.sh && run_migrations.sh && run_pgtap.sh` | all three exit 0 (pgtap exits 1 on any "not ok") |
| 4 | dart-format | `dart format --output=none --set-exit-if-changed` on the PR's changed .dart files | all formatted |
| 5 | flutter-analyze | `flutter analyze` in the repo checkout | no issues |

## Tree-verify rule (pilot condition 1)

The pilot tree (`~/workspace/pg-pilot/supabase/`) must equal the target
head's tree for `supabase/migrations/`, `supabase/tests/`, and
`.github/workflows/ci.yml` — verified by git blob sha before anything
runs.

- A file the PR **changed** (head blob ≠ base blob) that differs
  locally is **stale**: it is synced from the head (the head is
  authoritative) and re-verified.
- A file the PR **did not change** that differs locally is
  **tampered**: FAIL, refuse. (A local edit to a file outside the PR
  means the tree is mixed — never run the pilot on it.)
- A file in the pilot tree that is in **neither** the head nor the base
  tree is an **orphan**: FAIL, refuse.
- A file the PR **added** that is missing from the pilot tree is
  synced in.
- `--strict` turns every mismatch into a refusal (no sync).

The pgTAP file order (`logs/test_order.json`) is regenerated from the
head's ci.yml on every run, so the pilot always runs the tests in the
head's CI order (749's position included).

## Artifacts

Each run writes to `runs/pr<PR>-<head7>-<stamp>/`:

- `SUMMARY.md` + `summary.json` — verdict + per-check table.
- `verify.json` — tree-verify detail (files checked, synced, tampered).
- `scans/` — the scan suite's own reports (md + json).
- `pilot/` — copies of `migrate.log`, `pgtap.log`, and the
  `test_order.json` used.
- `dart/` — the changed Dart files fetched from the head (when any).
- `tmp/` — scratch (TMPDIR is pointed here for every child process;
  /tmp is a 512M tmpfs).

## Notes and limitations

- **CI stays the authority.** A green local run is necessary, never
  sufficient, for CI green. This tool screens defects before they
  burn a CI round; it does not replace CI, the trio, or Gate 2.
- **The scan suite is 749-specific** (`run_all_scans.py` hardwires PR
  #611 and its 8 files). For other packages, run the suite's GENERIC
  scans directly (010, 011, 012, 014, 017, 018, 022, 025) — the
  check-all `scans` step will fail closed on a non-749 PR until the
  suite is parameterized. The pilot and Dart steps are package-generic.
- **`flutter analyze` needs a local repo checkout** with dependencies
  fetched (`.dart_tool/package_config.json` present). Without it, the
  step is SKIPPED with the reason — CI covers analyze. The VM's local
  flutter runs are also memory-constrained (CI is the authority).
- **The pilot resets the local DB** (`reset_db.sh` drops and recreates
  the throwaway `postgres` database on port 54322). It never touches
  prod. It needs the local Postgres server running.
- **Dart format runs on fetched files only** (the PR's changed .dart
  files from the head). It does not need a project checkout.
- Wall time for a full run on PR #611: ~2 min (scans ~15s, pilot
  ~50s, the rest is API fetch time).
