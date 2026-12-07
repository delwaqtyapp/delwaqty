# Restore proof — procedure, state, and what the bundle is missing

Written 2026-12-07 19:43 EET, corrected 19:56 EET after review (PR #1234).
Scratch DB: `delwaqty_bkproof` on staging project `adcgqoccrgauqdoplsgg`, owner `replay_runner`.

## The two defects this procedure exists to record

1. **The search_path and the per-database extensions are prerequisites a restore
   cannot skip.** A fresh `CREATE DATABASE` has no extensions, and the replay role's
   search_path was `"$user", public` — missing `extensions`, which Supabase sets for
   `postgres`. Without both, every statement that calls a pgcrypto- or
   unaccent-class helper fails at creation time and the objects that depend on it
   fail with it. Fixed permanently with
   `ALTER ROLE replay_runner SET search_path = "$user", public, extensions`.
2. **The failure is silent.** A fresh database built **242 of the bundle's 245 public
   tables** (243 rows in `pg_class`, counting PostGIS's `spatial_ref_sys`) and looked
   like it had converged. The three that never got created, and why:
   - `_cashier_keys` — its DEFAULT calls `gen_random_bytes` (pgcrypto, in the
     `extensions` schema, unreachable on the replay role's search_path);
   - `chat_rooms` — its DEFAULT calls `next_chat_reference`, a function that itself
     failed to create for the same reason;
   - `drug_catalog` — calls `cashier_normalize_text`, same cause.
   Nothing in the bundle is wrong. The database was never equipped, and each failure
   appears once in a log nobody reads and leaves no trace in a table count that is
   "close". That is the whole argument for proving a restore by counting rather than
   by a script exiting zero.

## The denominator, stated once

Production has **246** tables in `public`. The bundle's `shape.sql` carries **245**
`CREATE TABLE` statements: `spatial_ref_sys` is PostGIS's and is created by the
extension, not by the dump. So the target is **245 dump-carried tables present, plus
`spatial_ref_sys` from the extension = 246 rows in `pg_class`**, and every one of the
245 must be present. A count of 246 that is missing one dump table and carrying
`spatial_ref_sys` in its place is the 242-of-245 defect again.

## Order (this order; the earlier version of this file had it wrong)

Auth comes **before** the first shape pass, not after it. Why: the 48
`REFERENCES auth.users` constraints are part of the shape, so with auth absent every
pass finishes without them and still looks converged — the same silent-partial shape
as defect 2. Building auth first makes one pass converge, and leaves the second pass
as a verification pass that must report zero errors rather than a repair pass whose
errors are expected.

1. **Extensions and search_path.** `create schema if not exists extensions`, then
   pgcrypto (extensions), uuid-ossp (extensions), pg_net (extensions), pg_trgm
   (public), postgis (public). Then
   `ALTER ROLE replay_runner SET search_path = "$user", public, extensions`.
   `pg_cron`, `pg_stat_statements` and `supabase_vault` are platform-owned.
2. **Auth schema and its 27 tables**, built from the bundle's auth JSON, before any
   public object. This is what the 48 foreign keys need.
3. **Shape pass 1**, statements 0 to 9,048 (`rebuild.py`, resumable from the position
   file passed to it). The runner is self-contained: its statement splitter is in the
   file (dollar-quote, string and comment aware — a line-based split cuts through
   function bodies), and the position and error files are arguments, not fixed temp
   paths. It prints and checks its target the same way step 5 does.
4. **Shape pass 2 from statement 0.** Every statement is harmless on repeat
   ("already exists"), so this is a verification pass: it must report **zero** errors.
   Any error here is a real residual.
5. **Data load** from the CSVs and auth JSON (`tool/restore/restore_proof.py` phase 2).

   > **NEVER POINT THIS STEP AT PRODUCTION.** It turns `FORCE ROW LEVEL SECURITY`
   > off, drops and re-adds the cyclic foreign keys, and disables the guard triggers
   > `trg_chat_ensure_room_active` and `trg_service_bookings_guard`. On the live
   > database that leaves production with RLS not forced, foreign keys missing until
   > the re-add succeeds, and two guard triggers off — and if the re-add or the
   > trigger restore errors, it does so silently, exactly like the 242-of-245
   > failure. It is a scratch-database step, full stop.
   >
   > The script enforces what a warning cannot: every run prints the target
   > (`declared_ref`, host, role, database) before it changes anything, and refuses to
   > start if the declared ref is production, if the project API does not answer for
   > that ref, or if the database it is connected to does not exist in that project.
   > The ref is declared rather than read from the server, because Supavisor strips
   > the tenant from `current_user` and `cluster_name` is `main`; it is bound by the
   > project-scoped token and by the database lookup. A warning is read once; a
   > script runs every time.

6. **Counts.** 245 of 245 dump-carried public tables plus `spatial_ref_sys` (246
   rows), 27 of 27 auth tables, per-table row equality (not totals — loading with
   triggers enabled inserts a real `notifications` row), then the named residual.
7. **Then** the bundle preamble (the prerequisites above, in the bundle with its own
   header saying `shape.sql` alone is not a restore), then the migration-hole map.

## State at 19:56 EET
Shape pass at statement 7,200 of 9,048. Measured: 246 of 246 public tables present,
301 public foreign keys, 184 triggers, 35 policies. The remaining errors are all
`GRANT EXECUTE` on functions that failed to create in the first attempt, before
extensions existed; pass 2 in this corrected order removes that class.

## Files this procedure is made of
- `rebuild.py` — the shape runner (steps 1, 3, 4). Resumable; self-contained.
- `restore_proof.py` — phase 1 create-and-shape, phase 2 data load, per-table counts.
- `threestep.py` — the earlier three-step rehearsal harness; kept because the record
  refers to it, not required by `rebuild.py` any more.
- The bundle: `shape.sql`, one CSV per public table, one JSON per auth table,
  `manifest.json` with row counts and sha256 per file.
- Secrets are not in any of these files; they come from the vault paths recorded in
  the run reports.

## What is missing, in one sentence
The restore has all its parts and no runner: every input exists (bundle, CSVs, auth
JSON, load logic that already produced 27/27 auth tables and 2,095 rows once), and
what is missing is the thing that runs these steps in this order.
