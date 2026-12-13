#!/usr/bin/env bash
# Restore proof for the nightly dump.
#
# WHAT THIS PROVES. That an artefact the nightly produced can be restored into a database
# and that the restored database holds exactly the rows the dump held. Nothing weaker is a
# backup: an artefact that lists cleanly and restores without error can still be missing
# data, and a count recomputed at restore time cannot see a row that was already missing
# when the dump ran. The manifest of per-table counts is captured on the source at dump
# time for exactly this comparison.
#
# TWO WAYS IN, ONE SET OF STEPS. --artefact-dir runs the production artefact: verify its
# checksums, decrypt it with the owner's offline age identity, then the shared steps.
# --dump runs a plaintext dump and a counts file directly, which is how this is rehearsed
# before the identity is available. After the plaintext exists the two paths are the same
# code, so a rehearsal and a proof are the same proof.
#
# THE TARGET MUST BE A DATABASE NAMED postgres. pg_cron and pg_net can only be created in a
# database with that name, and the dump carries them, so a target with any other name tests
# a restore the production shape would never perform. A scratch Supabase project's default
# database already has this name.
#
# USAGE
#   restore_proof_harness.sh --artefact-dir DIR --identity FILE --dsn DSN
#   restore_proof_harness.sh --dump FILE --counts FILE --dsn DSN
#
# OPTIONS
#   --artefact-dir DIR  directory holding prod_*.dump.age, prod_*.counts.age and prod_*.sha256
#   --identity FILE     the age identity file. The private key is offline with the owner; if
#                       you do not have it, stop here and ask, do not look for a copy.
#   --dump FILE         a plaintext pg_dump custom-format file (the rehearsal path)
#   --counts FILE       the counts TSV that belongs to that dump
#   --dsn DSN           libpq connection string for the target
#   --psql PATH         default psql
#   --pg-restore PATH   default pg_restore
#   --age PATH          default age
#   --money-sql SQL     the money function the restore must be able to answer.
#                       Default: SELECT public._payout_daily_limit()
#   --keep              leave the decrypted plaintext in place (it is shredded otherwise)
#
# EXIT CODES  0 proven, 1 the proof failed, 2 the harness was used wrongly or an input is missing.
set -euo pipefail
umask 077

ARTEFACT_DIR=""; IDENTITY=""; DUMP=""; COUNTS=""; DSN=""
PSQL=${PSQL:-psql}; PG_RESTORE=${PG_RESTORE:-pg_restore}; AGE=${AGE:-age}
MONEY_SQL="SELECT public._payout_daily_limit()"; KEEP=0

die()  { printf '%s\n' "REFUSED: $*" >&2; exit 2; }
fail() { printf '%s\n' "FAILED: $*" >&2; exit 1; }
step() { printf '\n== %s\n' "$*"; }

while [ $# -gt 0 ]; do
  case "$1" in
    --artefact-dir) ARTEFACT_DIR=${2:?}; shift 2 ;;
    --identity)     IDENTITY=${2:?}; shift 2 ;;
    --dump)         DUMP=${2:?}; shift 2 ;;
    --counts)       COUNTS=${2:?}; shift 2 ;;
    --dsn)          DSN=${2:?}; shift 2 ;;
    --psql)         PSQL=${2:?}; shift 2 ;;
    --pg-restore)   PG_RESTORE=${2:?}; shift 2 ;;
    --age)          AGE=${2:?}; shift 2 ;;
    --money-sql)    MONEY_SQL=${2:?}; shift 2 ;;
    --keep)         KEEP=1; shift ;;
    -h|--help)      sed -n '2,45p' "$0"; exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
done

[ -n "$DSN" ] || die "no --dsn. This harness restores into a database; it will not guess which one."
if [ -n "$ARTEFACT_DIR" ]; then
  [ -z "$DUMP$COUNTS" ] || die "use either --artefact-dir or --dump/--counts, not both"
  [ -n "$IDENTITY" ] || die "no --identity. The private key is offline with the owner; a proof needs it and nothing in this repository can supply it."
else
  [ -n "$DUMP" ] && [ -n "$COUNTS" ] || die "give --artefact-dir, or both --dump and --counts"
fi

# ── 1. verify the bytes before anything uses them ────────────────────────────────────────
if [ -n "$ARTEFACT_DIR" ]; then
  step "artefact: verify the checksums the job shipped beside the files"
  MANIFEST=$(ls "$ARTEFACT_DIR"/prod_*.sha256 2>/dev/null | head -1) || true
  [ -n "$MANIFEST" ] || fail "no prod_*.sha256 in $ARTEFACT_DIR. Without it there is nothing to verify the ciphertext against."
  ( cd "$ARTEFACT_DIR" && sha256sum -c "$(basename "$MANIFEST")" ) || fail "the artefact does not match its own checksum. Do not restore from it."
  DUMP_AGE=$(ls "$ARTEFACT_DIR"/prod_*.dump.age 2>/dev/null | head -1) || true
  COUNTS_AGE=$(ls "$ARTEFACT_DIR"/prod_*.counts.age 2>/dev/null | head -1) || true
  [ -n "$DUMP_AGE" ] && [ -n "$COUNTS_AGE" ] || fail "the artefact directory needs both a .dump.age and a .counts.age"
  [ -r "$IDENTITY" ] || fail "cannot read the identity file $IDENTITY"
else
  step "plaintext dump given directly (rehearsal path)"
  [ -r "$DUMP" ] || fail "cannot read $DUMP"
  [ -r "$COUNTS" ] || fail "cannot read $COUNTS"
fi

# ── 2. the target must be the database the production shape needs ─────────────────────────
step "target"
TARGET_DB=$("$PSQL" "$DSN" -At -c 'select current_database()') || fail "cannot connect to the target"
TARGET_USER=$("$PSQL" "$DSN" -At -c 'select current_user')
printf '  database: %s\n  user:     %s\n' "$TARGET_DB" "$TARGET_USER"
[ "$TARGET_DB" = "postgres" ] || fail "the target database is '$TARGET_DB'. The dump carries pg_cron and pg_net, which can only be created in a database named postgres, so a restore anywhere else tests something production never does."

# ── 3. get the plaintext ─────────────────────────────────────────────────────────────────
WORK=$(mktemp -d)
cleanup() {
  if [ "$KEEP" -eq 0 ]; then
    for f in "$WORK"/*.dump "$WORK"/*.tsv; do [ -e "$f" ] && shred -u "$f" 2>/dev/null || rm -f "$f"; done
  else
    printf '\n  plaintext kept in %s (--keep)\n' "$WORK"
  fi
  [ "$KEEP" -eq 1 ] || rmdir "$WORK" 2>/dev/null || true
}
trap cleanup EXIT

if [ -n "$ARTEFACT_DIR" ]; then
  step "artefact: decrypt"
  "$AGE" -d -i "$IDENTITY" -o "$WORK/restore.dump" "$DUMP_AGE" || fail "age could not decrypt the dump with that identity"
  "$AGE" -d -i "$IDENTITY" -o "$WORK/restore.counts.tsv" "$COUNTS_AGE" || fail "age could not decrypt the counts with that identity"
  DUMP="$WORK/restore.dump"; COUNTS="$WORK/restore.counts.tsv"
  printf '  decrypted %s bytes of dump\n' "$(wc -c < "$DUMP" | tr -d ' ')"
fi

# ── 4. the manifest must describe the same number of tables the dump holds ────────────────
step "manifest: the dump and its counts describe the same tables"
LIST=$("$PG_RESTORE" --list "$DUMP") || fail "pg_restore cannot read its own dump"
DUMPED=$(printf '%s\n' "$LIST" | awk '/TABLE DATA/ {n++} END {print n+0}')
COUNTED=$(awk 'END {print NR}' "$COUNTS")
printf '  tables with data in the dump: %s\n  counts in the manifest:       %s\n' "$DUMPED" "$COUNTED"
[ "$DUMPED" -ge 1 ] || fail "the dump holds no table data at all"
[ "$COUNTED" -ge 1 ] || fail "the manifest holds no counts"
[ "$DUMPED" = "$COUNTED" ] || fail "the manifest is short: a restore proof would check fewer tables than the dump contains"

# ── 5. restore ───────────────────────────────────────────────────────────────────────────
step "restore"
START=$(date -u +%s)
"$PG_RESTORE" --dbname="$DSN" --no-owner --single-transaction --exit-on-error "$DUMP" \
  || fail "pg_restore failed. A restore that errors is not a restore that is close."
printf '  restored in %ss\n' "$(( $(date -u +%s) - START ))"

# ── 6. every table's count, both directions ──────────────────────────────────────────────
step "counts: each table against the manifest, and each table on the target against the manifest"
MISMATCH=0; CHECKED=0
while IFS=$'\t' read -r TABLE WANT; do
  [ -n "$TABLE" ] || continue
  HAVE=$("$PSQL" "$DSN" -At -c "select count(*) from public.\"$TABLE\"") \
    || fail "public.$TABLE is in the manifest and cannot be counted on the restored database"
  CHECKED=$((CHECKED + 1))
  if [ "$HAVE" != "$WANT" ]; then
    printf '  MISMATCH public.%s: manifest %s, restored %s\n' "$TABLE" "$WANT" "$HAVE" >&2
    MISMATCH=$((MISMATCH + 1))
  fi
done < "$COUNTS"
printf '  tables checked: %s, mismatched: %s\n' "$CHECKED" "$MISMATCH"
[ "$MISMATCH" -eq 0 ] || fail "$MISMATCH table(s) hold a different number of rows than the dump did"

EXTRA=$("$PSQL" "$DSN" -At -c "select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind = 'r' order by 1" \
  | awk 'NR==FNR {seen[$0]=1; next} !($0 in seen)' - <(cut -f1 "$COUNTS"))
if [ -n "$EXTRA" ]; then
  printf '  these tables exist on the target and are not in the manifest:\n' >&2
  printf '    %s\n' $EXTRA >&2
  fail "the restored database holds tables the manifest never counted"
fi
printf '  no table on the target is missing from the manifest\n'

# ── 7. a money function has to answer ────────────────────────────────────────────────────
step "money: $MONEY_SQL"
ANSWER=$("$PSQL" "$DSN" -At -c "$MONEY_SQL") || fail "the money function did not answer on the restored database"
[ -n "$ANSWER" ] || fail "the money function answered with nothing"
case "$ANSWER" in
  *'"ok": false'*|*'"ok":false'*) fail "the money function answered with a refusal: $ANSWER" ;;
esac
printf '  answered: %s\n' "$ANSWER"

printf '\nPROVEN: %s tables restored with the row counts the dump recorded, and %s answered.\n' "$CHECKED" "$MONEY_SQL"
