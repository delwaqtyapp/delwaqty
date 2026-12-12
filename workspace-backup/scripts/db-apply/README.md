# Scripted DB Apply — Delwaqty prod

Applies merged migrations to prod (Supabase `bttnlkmwhorjamzemwda`) via
`psql`, replacing the ~29-minute manual dashboard path. Follows the 676
pattern exactly: one transaction per migration (BEGIN + file + ledger
INSERT + COMMIT), file fetched verbatim from live master, blob-sha
verified, live verification after each apply. Stops on the first failure;
nothing is half-applied.

## Files

| File | What it is |
|---|---|
| `scripted_apply.py` | The apply script (Python stdlib + `psql` subprocess). |
| `scripted_apply.log` | Append-only run log (created on first run; never contains the password). |
| `README.md` | This file. |

## Target

- host `db.bttnlkmwhorjamzemwda.supabase.co`, port `5432`
- user `postgres`, database `postgres`

## Password — how it is supplied

The password is **never stored, never written to any file/log/output**.

- **Option A (interactive):** run the script and type the password at the
  prompt (no echo). `DB password for postgres@... (never stored, never logged):`
- **Option B (env var):** `PGPASSWORD='...' python3 scripted_apply.py ...`
  (the password lives only in that command's environment).

The password is passed to `psql` only via the `PGPASSWORD` env var of the
`psql` subprocess. It is never a command-line argument and never logged.

**The stored (vault) DB password CANNOT be used by this script.** Verified
2026-12-05: website logins are not retrievable as surrogates from this
sandbox (`authd` returns HTTP 403 — "credentials are not available to the
sandbox"), and Postgres SCRAM auth cannot be proxied by a surrogate string
anyway. Whoever holds the DB password must supply it at runtime (Option A
or B above).

## Modes

```bash
# 1. Connection test only — this IS the password verification.
python3 scripted_apply.py --test-connection
#   "PASSWORD OK"        -> connected; the password works.
#   "PASSWORD WRONG"     -> password authentication failed; fix it, retry.
#   "CONNECTION ERROR"   -> could not reach the DB (see Blockers below).
#   Exit 0 = OK, 1 = wrong, 2 = network/other error.

# 2. Dry run — fetch + resolve + sha-verify + parse only.
python3 scripted_apply.py --dry-run 749 691
#   No DB connection, no password needed, nothing applied.
#   Prints what WOULD be applied.

# 3. Apply migrations (numbers or full filenames, in the given order).
python3 scripted_apply.py 749 691 692
python3 scripted_apply.py 749_settlement_fix.sql
#   Prompts once for confirmation ("Proceed? [y/N]") unless --yes.
#   Non-interactive runs MUST pass --yes.

# 4. Apply without the confirmation prompt.
python3 scripted_apply.py --yes 749
```

Exit codes: `0` success (all applied + verified, or connection OK);
`1` password wrong / apply or verification failure (first failure stops);
`2` usage error / network error / GitHub fetch error / refused migration.

## Safety (all enforced, none optional)

- **Banned numbers refused:** 694–697, 699, 701–703 (never assigned,
  never merge/apply — LESSON-008 "Free != allowed").
- **Already-applied skipped:** a migration already in the ledger is
  reported `ALREADY-APPLIED` and never re-applied.
- **Master-only files:** the file is fetched from live master
  (`raw.githubusercontent.com/delwaqtyapp/delwaqty/master/...`) only.
  No local file is ever substituted. Its git blob sha is compared against
  the GitHub API sha; a mismatch aborts.
- **Unmerged migrations refused:** a number with no file on live master
  (e.g. 749 while PR #611 is still open) is refused — "Is it merged?"
- **No transaction control in files:** a file containing a top-level
  `BEGIN;` / `COMMIT;` / `ROLLBACK;` is refused. (PL/pgSQL block `BEGIN`s
  inside `DO $$ ... $$` / function bodies are fine and are ignored.)
- **One transaction per migration:** `psql ON_ERROR_STOP=1`, so any error
  rolls the whole migration back; the script stops at the first failure.
- **Verification after each apply:** ledger row present + key objects
  verified (built-in object maps for 704, 726, 744, 749; ledger-only +
  an explicit note for anything else — run that package's own
  verification queries to confirm its objects).

## What was verified (2026-12-05, this VM)

- Script compiles; `--dry-run` fetches + sha-verifies all 7 already-applied
  migrations (681/687/690/706/708/726/744) against live master — all pass.
- 749 correctly refused (not on master yet — PR #611 still open).
- Banned-number, transaction-control, and already-applied logic unit-tested.
- `--test-connection` with a dummy password reaches the network but the
  connection is **blocked before authentication** (see Blockers).

## Blockers — read before running an apply

### 1. Direct database connections are turned OFF for this VM (the blocker)
A raw-socket probe to the DB host returns, verbatim:

> `muse: Database connections is turned off for this assistant. To allow
> it, ask the user to open Muse settings -> Permissions -> Direct network
> protocols and switch databases from Deny to Ask.`

So `psql` from this VM never reaches Postgres at all — the sandbox egress
intercepts the connection. **The DB password has therefore NOT been
verified yet** (not "wrong" — never tested; the connection dies before
authentication). The script's `--test-connection` reports this as
`CONNECTION ERROR` with a hint.

**To unblock (owner action, in Muse settings):**
Settings → Permissions → Direct network protocols → switch `databases`
from **Deny** to **Ask**. Then re-run:
`python3 scripted_apply.py --test-connection`
— that run will genuinely verify the password (`PASSWORD OK` / `PASSWORD WRONG`).

**Alternative (no settings change):** run the script from a machine whose
network allows direct Postgres connections (e.g. the owner's PC with
`psql` installed), supplying the password there at runtime.

### 2. Stored password cannot drive a script (by design)
See "Password" above. The owner (or DB holder) supplies the password at
runtime for every apply run. This is a property of the vault/sandbox, not
of the password itself.

## After the blockers clear

1. `python3 scripted_apply.py --test-connection` → expect `PASSWORD OK`.
2. `python3 scripted_apply.py --dry-run <numbers>` → expect all "Ready".
3. `python3 scripted_apply.py --yes <numbers>` (or interactive) → applies
   in order, verifies each, stops on first failure.
4. Apply order is the caller's responsibility (numeric order, respecting
   each package's dependencies — e.g. 749 after #611 merges; 752 after
   the 704-repair merges; 754 after H2/745 merges + applies).
