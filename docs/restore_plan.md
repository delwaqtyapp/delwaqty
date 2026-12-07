# Restore proof — state and next steps

## Where it stands (2026-12-07 19:43 EET)
Scratch DB: `delwaqty_bkproof` on staging project `adcgqoccrgauqdoplsgg`, owner `replay_runner`.
Rebuild driven by `/tmp/rebuild.py [budget_seconds] [reset]`, resumable from `/tmp/rb_pos.txt`.

Measured at pos 3000 of 9048 shape statements: tables 246, policies 35, triggers 95,
public FKs 301, functions 1442 (includes extension functions).

## The two defects found tonight
1. **search_path.** A fresh `CREATE DATABASE` has no extensions and the replay role's
   search_path was `"$user", public` — missing `extensions`, which Supabase sets for
   `postgres`. Fixed permanently with
   `ALTER ROLE replay_runner SET search_path = "$user", public, extensions`.
   Without it, every statement calling pgcrypto/unaccent-class helpers fails at
   creation time and the dependent tables fail silently. Measured: a fresh
   database built **242 of the bundle's 245 public tables** (243 rows in pg_class
   including PostGIS's spatial_ref_sys) and looked like it had converged.
   The three that never got created: `_cashier_keys` (DEFAULT calls
   gen_random_bytes), `chat_rooms` (DEFAULT calls next_chat_reference),
   `drug_catalog` (calls cashier_normalize_text) - each dependency missing only
   because of the search_path, not because of the bundle.
2. **Extensions are per-database.** The bundle's shape.sql carries no
   `CREATE EXTENSION`. Must run first:
   `create schema if not exists extensions` then pgcrypto (extensions),
   uuid-ossp (extensions), pg_net (extensions), pg_trgm (public), postgis (public).
   pg_cron / pg_stat_statements / supabase_vault are platform-owned.

## Next steps, in order
1. `python3 /tmp/rebuild.py 95` repeatedly until `rb_pos.txt` == 9048.
2. **Second full pass** `echo 0 > /tmp/rb_pos.txt; python3 /tmp/rebuild.py 95` — every
   statement is idempotent-or-harmless on repeat ("already exists"), and this pass
   repairs the functions that failed in the very first attempt before extensions
   existed. Errors on pass 2 are the real residual.
3. Auth ahead of the FKs: create `auth` schema + 27 tables from the bundle's auth JSON
   before the shape's 48 `REFERENCES auth.users` constraints can succeed. They failed
   on every pass so far with `schema "auth" does not exist`.
4. Data load: `/tmp/restore_proof.py` phase 2 logic (FORCE RLS off, cyclic FKs
   dropped/re-added, guard triggers off/restored). Load with triggers enabled inserts
   a real `notifications` row — check per table, not totals.
5. Counts: 246/246 public tables, 27/27 auth, per-table row equality, then the residual.
6. Then: put the prerequisites into the bundle as a preamble with a header saying
   shape.sql alone is not a restore (Main's instruction).
7. Then the migration-hole map (Main's order: after the restore).
