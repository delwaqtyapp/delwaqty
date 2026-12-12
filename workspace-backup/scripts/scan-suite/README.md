# delwaqty-scan-suite — one canonical scan suite (DT-19(c))

Consolidates the 14 scan scripts that were scattered across
`~/workspace/reanchor-611-r*/` (rounds r6–r20) into **one suite with one
entry point**, covering every defect class **LESSON-010…030** for the 749
settlement-fix package (PR #611). **0 FAILs required.** (LESSON-027 is a
process lesson with no file scan; LESSON-028's scan lives in
`~/workspace/reanchor-611-r21/scan_lesson028.py` — run it alongside the
suite until it is consolidated here.)

## Entry point

```bash
python3 ~/workspace/delwaqty-scan-suite/run_all_scans.py
```

Exit 0 iff TOTAL FAIL == 0. Writes the report artifact to `reports/`:
`scan-report-pr611-<head7>-<YYYYMMDD-HHMM>.md` (+ `.json`) — the file
Gate 1 attaches to the PR.

Options:

```bash
python3 run_all_scans.py [--sql PATH] [--test PATH] [--rollback PATH]
  [--updated PATH ...] [--pr N] [--package {local,head}]
  [--out-dir DIR] [--only LESSON[,LESSON...]] [--refresh]
```

- `--package local` (default): scan the local build package
  (`~/workspace/delwaqty-settlement-fix/build` + the 5 updated test files)
  — the newest work.
- `--package head`: fetch the PR head's 8 files into `live/package/` and
  scan those instead.
- `--only 013,015`: run a subset (by lesson number).
- `--refresh`: re-fetch cached blobs (015 test cache / head package).

## What it checks

| Lesson | Scan | What it pins |
|---|---|---|
| 010 | `scan_lesson010.py` | no `CREATE POLICY IF NOT EXISTS` / `ADD CONSTRAINT IF NOT EXISTS` |
| 011 | `scan_fwdref.py`, `scan_fwdref2.py` | no forward reference in LANGUAGE sql functions |
| 012 | `scan_index_volatility.py` | no non-IMMUTABLE function in an index |
| 013 | `scan_lesson013.py` | every 749 anchor occurs exactly once in the live effective body (rebuilt from the migration cache, incl. the 609 patch) |
| 014 | `scan_raise.py` | every RAISE format string has matching parameters |
| 015 | `scan_lesson015.py` | every pre-existing test that references a patched function is updated on the PR or allowlisted with a reason |
| 016 | `check_fixture_schema.py` | test fixtures supply every required column |
| 017 | `scan_insert_counts.py` | INSERT column/value counts match |
| 018 | `scan_extension_funcs.py` | extension functions are schema-qualified or the search_path covers them |
| 019 | `verify_pdispatch_pair.py` | P-DISPATCH v_r3 (SQL) == c_r3 (rollback) round-trip |
| 020 | `scan_rpc_contracts.py` | proof paths start with the caller uid; every jsonb PERFORM is followed by a check |
| 021 | `scan_preconditions.py` | RPC call sites have the expected caller role |
| 022 | `scan_returning_types.py` | RETURNING types match the target columns |
| 023 | `scan_admin_toggle.py` | admin-actor preconditions seeded; insurance-consuming payouts enforce the toggle |
| 024 | `scan_lesson024.py` | settle/remittance call sites |
| 025 | `scan_cleanup_order.py` | test cleanup deletes in dependency order |
| 026 | `scan_lesson026.py` | no ride reuse in test fixtures (one active ride per order) |
| 029 | `scan_lesson029.py` | no `ORDER BY created_at ... LIMIT 1` latest-row selection in the test; no unescaped apostrophe in lives_ok descriptions; lives_ok count == plan(N) |
| 030 | `scan_lesson030.py` | every `merchant_stop_remittance` call's ORDER GENERATION has a preceding `order_direct_payments` INSERT (generation-aware, LESSON-036); every `captain_confirm_remittance_qr` call has a preceding INSERT in the block |
| 031 | `scan_lesson031.py` | no strict-form `IF NOT v_rejected THEN RAISE` assertion wraps a JSON-returning RPC that never raises (assert the returned code instead) |

`verify_head.py` (r20, 139 checks) is **not** part of the suite — it is
round-specific (hardcodes blobs/line numbers).

## How it works

- The runner is the **single pass/fail authority**: several scans always
  exit 0, so the runner parses each scan's FAIL count from its stdout
  (see the per-scan parsers in `run_all_scans.py`) and exits 0 iff the
  total is 0. A scan that crashes (no parseable FAIL line, traceback,
  unexpected non-zero exit, timeout) counts as a FAIL.
- **Startup check**: the live master sha must equal the cached master
  tree (`reanchor-611-r10/trees/master_tree_full.json`). If master moved,
  the runner aborts with a clear message instead of scanning stale files.
- **Package identity**: the report records the PR head/base, the master
  sha, and the git blob sha of every scanned file. If the local SQL /
  rollback differ from the PR head (unpushed work), the report says so
  prominently.
- The 8 PR files scanned: `749_settlement_fix.sql`,
  `749_settlement_fix_test.sql`, `749_settlement_fix_rollback.sql`, and
  the 5 updated tests (395, 533, 604, 708, settlement_system_regression).

## Layout

```
delwaqty-scan-suite/
  run_all_scans.py        # ONE entry point
  README.md               # this file
  scans/                  # 15 canonical scans + scanlib.py + 3 new scans
    SOURCES.md5           # md5s of the verbatim r20 originals (provenance)
    scanlib.py            # shared helpers (patch-block parser, prosrc, gh)
    scan_lesson010.py     # NEW: LESSON-010 (no standalone scan existed)
    scan_lesson013.py     # NEW: LESSON-013 (general anchor freshness)
    scan_lesson015.py     # NEW: LESSON-015 (pre-existing tests)
  manifests/
    015-unaffected.json   # allowlist: 8 unchanged tests, each with a
                          # verified reason (see below)
  live/
    tests/                # test blobs cached by sha (015)
    package/              # PR-head files, when --package head is used
  reports/                # report artifacts (md + json per run)
  parameterize.py         # one-off: hardcoded paths -> SCAN_* env vars
  verify_identical.py     # one-off: canonical vs r20 output comparison
```

## Provenance of the canonical scans

The 15 scans were copied **verbatim** from `reanchor-611-r20/` (latest
versions; `verify_anchors2.py` only existed in r9 and is not a scan),
then minimally parameterized: each hardcoded absolute path became
`os.environ.get('SCAN_<NAME>', '<original>')` (see `parameterize.py`).
`verify_identical.py` proved all 15 produce **byte-identical stdout +
exit code** vs their r20 originals on the current package. No scan logic
was rewritten — except the two fixes below, which fixed false positives
the consolidation run itself exposed (both verified against the live
package before landing):

- **LESSON-020 `scan_rpc_contracts.py`** — the coverage window stopped
  at the next PERFORM, but the test checks setup+review *chains* with
  one state assertion after the chain (e.g. topup_request, then
  owner_review, then a balance assertion that fails if either call
  silently returned ok:false). The window is now 25 lines without
  stopping at the next PERFORM. All 11 flagged PERFORMs were verified
  to have a RAISE/ASSERT 9–21 lines later.
- **LESSON-023 `scan_admin_toggle.py`** — the admin/role seeds were
  pinned to absolute test lines (57/58/59); the fixture grew by 10
  lines and the seeds moved to 67/68/69 while still preceding every
  caller. The check now requires the seeds to exist exactly once each
  and to precede the first auth caller — the actual invariant.

`SOURCES.md5` records the verbatim r20 hashes; the two fixed files
therefore differ from it (by design — see above).

## The 015 allowlist (`manifests/015-unaffected.json`)

8 pre-existing tests reference a function 749 patches but are UNCHANGED
on the PR — each was individually verified to assert none of the changed
behavior (reasons + verifier recorded per entry; the verification used
the 749-patched effective bodies reconstructed by `scan_lesson013`,
including the 609 patch, plus the 749 replacement texts):

- **590** — prosrc assertions (get_commission_rate calls) still present
  in the patched body.
- **609** — functiondef assertions (ON CONFLICT backstops + early
  return) still present in the patched bodies.
- **614** — start_trip called only for a suspended captain; the
  `driver_not_operational` gate sits before the changed code.
- **616** — N4 (rate 3 / amount 3.00 on subtotal 100) still holds; the
  removed 5% leg was a driver row the test never counts.
- **706** — start_trip with wrong OTP (OTP fallback unchanged);
  dispatch rides are all `card`, so the cash-only gate passes.
- **delivery_earnings_regression** — order is `instapay` (non-cash);
  the cash-only 749 changes do not apply.
- **driver_lifecycle_regression** — start_trip invalid/locked/valid OTP
  outcomes unchanged (token check falls through to the OTP check).
- **incident_redispatch_regression** — order is `instapay`; redispatch
  + start_trip unchanged.

A new referencing file must be updated on the PR or explicitly
allowlisted with a reason — the scan fails closed.

## Known limitations

- **013** reconstructs effective bodies from the migration cache
  (`reanchor-611-r10/live/migrations`, 576 files). It understands the
  749/708 (`$q$`), 706 (E-string) and 609 (`v_oid` + conditional
  `IF position(...)`) patch dialects; a new dialect needs a parser
  update. Migration numbers are not unique (2, 3, 32, 424 exist twice —
  `migrations/` + `migrations_archive/`); both files are processed in
  (number, basename) order.
- **013** expects exactly 17 anchors in the 749 SQL; adding/removing a
  patch block requires updating the expectation in the scan.
- **015** fetches test blobs from the GitHub API on first run (~248
  files, then cached by sha); it needs the master tree JSON to be
  current (the runner's startup check enforces this).
- **016** needs the GitHub token (via `dynamic_credentials`) and reads
  the migration cache; it writes `fixture_schema_check.json` next to
  the cache root.
- The suite scans the **package files**, not the live database: it
  cannot catch drift between the migration files and the applied DB
  state (that is what the DB-side pgTAP run is for).
