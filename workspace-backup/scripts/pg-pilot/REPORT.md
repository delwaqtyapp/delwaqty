# pg-pilot — Local Postgres feasibility report (DT-19(a))

**Date:** 2026-12-05 EET (spike started ~06:47, proof completed ~09:40)
**Head under test:** PR #611 `w749-settlement-fix` @ `356c944` (base master `45c8c582`)
**CI reference:** `~/workspace/reanchor-611-r19/ci-pgtap-356c944.log` (job `145575296661`)

## Verdict: WORKS — fidelity proven, recommend as mandatory pre-CI gate

A minimal PostgreSQL 17.12 runs on this build VM, applies all 363 Delwaqty
migrations, and reproduces CI's pgTAP result **exactly**: 85 ok assertions,
exactly one failure — the 749 settlement test dying on the LESSON-026
ride-reuse defect — with the identical error signature and the identical
source line as CI. Nothing else diverges. The pilot is a faithful local
screen; CI stays the authority.

## Fidelity proof

### Negative proof — the known CI failure, reproduced locally

| | CI (job 145575296661) | Local pilot |
|---|---|---|
| Result | 1 `not ok` (749 only) | 1 `not ok` (749 only) |
| Error | `23505: duplicate key value violates unique constraint "rides_one_active_delivery_per_order"` | identical |
| Location | `inline_code_block line 671`, `INSERT INTO public.rides … 'searching'` | identical, line 671 |
| Order id | `016bc960-…` (random per run) | `cfbc264c-…` (random per run) |
| psql exit | 0 (pgTAP failure does not abort; CI greps the log) | 0, same |
| Files after 749 (681/704/744) | ran, passed | ran, passed |

Local log: `logs/pgtap.log` (4,468 lines vs CI's 4,430 — same shape;
the delta is the random-UUID echo length). `ok` assertion count: **85 local
vs 85 CI** (after correcting a regex artefact that counted CI's `not ok`
line as an `ok` line). No other file fails locally.

### Positive proof — the known-green package passes

All 154 non-749 files pass locally, including the redteam negative-RLS suite
(29/29), the delivery-proof suites (531/537/544), and the 708 cash-settlement
suite. The pre-existing suite is green except for the one defect CI also
fails on. (The round-20 fixed 749 test does not exist yet — the nineteenth-fix
coordinator was still running at proof time; re-running the pilot against
its head is the next step, not part of this proof.)

## What it took — four CI-parity gaps found and fixed in the bootstrap

All fixes are in `scripts/00_pilot_bootstrap.sql` (the Supabase-image
replica), **none** by editing a migration or a test. Each was a real
divergence between "bare Postgres + Delwaqty migrations" and "the
`supabase/postgres` image + GoTrue + Storage that CI actually runs":

1. **Stock Supabase default privileges missing.** The image grants
   `anon`/`authenticated` ALL on new tables (for the `postgres` role);
   without them, baseline tables were born with no `anon` SELECT grant, so
   the redteam test died with `42501 permission denied for table
   admin_management` while CI returns 0 rows (RLS filters). Fixed by
   replicating verbatim `supabase/postgres` init
   `00000000000000-initial-schema.sql` (fetched via gh.py). The baseline
   preamble strips only the FUNCTION EXECUTE defaults, exactly as in CI.
2. **`auth.uid()`/`role()`/`email()` were the stale 2017 init versions**
   (claim-GUC only). GoTrue superseded them (migration
   `20220224000811_update_auth_functions.up.sql`, fetched from
   `supabase/auth`): each coalesces the claim GUC with
   `request.jwt.claims` JSON. Without the coalesce, `tests.authenticate_as`
   (which sets only the claims JSON) left `auth.uid()` NULL and the redteam
   file failed 4/29 locally while passing in CI.
3. **RLS disabled on `storage.objects` / `storage.buckets`.** The Storage
   service enables it (`supabase/storage` 0002 + 0007, fetched); the postgres
   init scripts do not. Without RLS the storage policies never applied and
   any authenticated role could write any proof object (531/537/544 failed
   locally, passed in CI). Also fixed `storage.foldername` to the verbatim
   Storage definition (all segments except the last) and added
   `storage.filename` / `storage.extension`.
4. **Stale test files in the pilot tree.** The 5 changed tests
   (442/449/521/531/`user_roles_554`) were the village-base versions, not
   master's — the 531 one predated the 708 cash gate, so it failed on
   "earnings not once". Worse, the 749 test overlaid from
   `delwaqty-settlement-fix/build/` was a *newer* 29-section draft
   (184,143 B, with a syntax error at its end), not head `356c944`'s
   1-test version (169,376 B). Both were caught by a full blob-SHA audit
   against master `45c8c582` and head `356c944` and replaced. **Lesson for
   the gate: the pilot must SHA-verify every file against the target head
   before running; a stale file produces a convincing-looking wrong result.**

Other earlier gaps (already in the bootstrap before this session): pg_cron
policies pre-created by PGDG pg_cron, `supabase_admin` role missing,
search_path for pgcrypto, `psql -1` per-file transactions (ON COMMIT DROP
temp tables), `supabase_vault` no-op shim (zero `vault.*` calls in the repo).

## Resource cost (measured 2026-12-05)

| | |
|---|---|
| Postgres version | 17.12-1.pgdg24.04+1 (pinned to CI's `supabase/postgres:17.12.0.000`) |
| Server idle footprint | ~141 MB sum-RSS (postmaster + 7 bg processes; includes the 64 MB shared_buffers counted in each process's RSS, so true unique is lower) |
| Peak sum-RSS, full reset+migrate+pgtap cycle | ~366 MB (same double-counting caveat; `/proc/*/smaps` is permission-denied on this VM, so PSS could not be measured) |
| Data dir | 173–189 MB on disk |
| Wall time | migrations ~31 s; pgTAP run ~15 s; full cycle ~50 s |
| VM | 7,934 MB RAM; ~880–995 MB available during runs; ~470 MB swap already in use system-wide (pre-existing pressure, not caused by the pilot) |
| Disk | 150 GB volume, ~120 GB free |

The peak fits the ~351–690 MB envelope, but only just on the RSS-sum
measure — and the VM is already swapping before the pilot starts. Treat
366 MB as a conservative upper bound (shared-memory double count), not as
free headroom.

## Can it become a mandatory pre-CI gate?

**Yes, with three conditions:**

1. **SHA-verify the tree before every run.** A small script (already
   feasible: compare every `supabase/migrations/*` and `supabase/tests/*`
   blob SHA against the target head via the GitHub API) must refuse to run
   on a stale or mixed tree. The two stale-file incidents above prove a
   wrong tree gives a wrong verdict silently.
2. **Keep the bootstrap as the single source of image parity.** Every
   future divergence between local and CI is a bootstrap gap (image init,
   GoTrue, or Storage), never a reason to edit a migration or test for the
   pilot. The four gaps above are the template for diagnosing the next one:
   run, find the first diverging file, identify the image behaviour it
   depends on, replicate it verbatim from the upstream repo.
3. **Keep CI as the authority.** The pilot is a pre-CI screen: it catches
   the defect class that cost 19 CI rounds on #611 (a test-only bug visible
   in seconds locally instead of a full CI cycle). It must not merge,
   publish, or apply anything; a green local run is necessary, never
   sufficient, for CI.

**Recommended gate:** `reset_db.sh && run_migrations.sh && run_pgtap.sh`
must exit with zero `not ok` lines before a PR is pushed / CI is awaited.
Runtime ~50 s. The runner already greps for `not ok` and reports PASS/FAIL.

## Reproduce

```sh
cd ~/workspace/pg-pilot
./scripts/reset_db.sh        # drop/create DB + extensions + bootstrap
./scripts/run_migrations.sh  # 363 files, ~31 s
./scripts/run_pgtap.sh       # 155 files incl. 749, ~15 s; logs/pgtap.log
```

Expected on head `356c944`: `RESULT: FAIL`, exactly one `not ok` (749,
23505 `rides_one_active_delivery_per_order`, line 671). Any other `not ok`
means the tree or the bootstrap drifted — check SHAs first.

## Paths

- Pilot root: `~/workspace/pg-pilot/` (`data/`, `logs/`, `scripts/`, `supabase/`)
- Bootstrap (all parity fixes): `scripts/00_pilot_bootstrap.sql`
- Runners: `scripts/reset_db.sh`, `scripts/run_migrations.sh`, `scripts/run_pgtap.sh`
- Proof log: `logs/pgtap.log` (this run); CI reference `~/workspace/reanchor-611-r19/ci-pgtap-356c944.log`
- Upstream sources fetched for the fixes: `scripts/supabase_00000000000000-initial-schema.sql`,
  `scripts/supabase_storage_0002-schema.sql` (Storage 0002 + 0007 RLS note in bootstrap)
- Test order (155 files, 749 at position 151): `logs/test_order.json`
