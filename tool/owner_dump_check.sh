#!/usr/bin/env bash
# Owner check: does a stored production dump open with the owner's private key, and is its
# content readable end to end?
#
# RUN THIS ON THE OWNER'S OWN DEVICE. The private key never leaves it: this script reads the key
# file locally, prints no part of it, and sends nothing anywhere. Paste the OUTPUT (not the key)
# back. See docs/backup-owner-check.md for what a pass proves and what it does not.
#
# Usage: tool/owner_dump_check.sh DUMP_DIR KEY_FILE
#   DUMP_DIR  holds prod_<stamp>.dump.age, prod_<stamp>.counts.age and prod_<stamp>.sha256
#             (an unzipped "prod-dump-encrypted" artifact, or the three objects from R2)
#   KEY_FILE  the age private key file (the one made with age-keygen)
# Needs: age. Optional: pg_restore from a PostgreSQL 17 client, for the parse check.
#
# Environment overrides:
#   PINNED_OWNER_RECIPIENT  the public key the dump was encrypted to. Set it after a key
#                           rotation; the default is the recipient pinned in the workflow today.
#   PG_RESTORE              path to the pg_restore binary (used by the tests).
#   TMPDIR                  where the decrypted files go for the duration of the run.
set -uo pipefail
PINNED="${PINNED_OWNER_RECIPIENT:-age1tzgt5uaf49d4j4e7y0tfsyr6ttpdlcm6mk25u0q5p4h52zakjaqqurdfcp}"
DIR="${1:?usage: owner_dump_check.sh DUMP_DIR KEY_FILE}"
KEY="${2:?usage: owner_dump_check.sh DUMP_DIR KEY_FILE}"
fail() { echo "RESULT: FAIL - $*"; exit 1; }
command -v age >/dev/null || fail "age is not installed"
# The key path is resolved before anything changes directory: a relative path means relative to
# where you ran this, not to DUMP_DIR.
case "$KEY" in /*) ;; *) KEY="$PWD/$KEY" ;; esac
[ -r "$KEY" ] || fail "cannot read the key file $KEY"
if command -v sha256sum >/dev/null; then H="sha256sum"; else H="shasum -a 256"; fi

# Decrypted files live in one private directory that is named in the output, so an interrupted run
# leaves nothing the owner cannot find. The EXIT trap removes it on a normal exit and on
# SIGINT/SIGHUP/SIGTERM; only a kill -9 or a power loss can leave it behind.
WORK=$(mktemp -d "${TMPDIR:-/tmp}/owner-dump-check.XXXXXX") || fail "cannot make a temp directory"
cleanup() { rm -rf "$WORK"; }
trap cleanup EXIT
trap 'cleanup; exit 130' INT HUP TERM
echo "temp files for this run: $WORK (removed when the script exits)"

# 1. The key in this file is the private half of the recipient the dump was encrypted to.
PUB=$(age-keygen -y "$KEY" 2>/dev/null) || fail "that file is not an age key"
echo "public key derived from your key file: $PUB"
if [ "$PUB" != "$PINNED" ]; then
  fail "your key file derives $PUB, but this check is pinned to $PINNED. Either it is not the owner key, or the recipient was rotated: set PINNED_OWNER_RECIPIENT to the key this dump was encrypted to (see the run book)."
fi
echo "step 1 ok: your key file is the private half of the pinned owner key"

# 2. Exactly one dump in the folder; the ciphertext matches the hash recorded when it was written.
cd "$DIR" 2>/dev/null || fail "cannot open the folder $DIR"
n=$(ls prod_*.dump.age 2>/dev/null | wc -l | tr -d ' ')
[ "$n" = 1 ] || fail "expected exactly one prod_*.dump.age here, found $n"
S=$(ls prod_*.dump.age); S=${S#prod_}; S=${S%.dump.age}
echo "dump: $S"
$H -c "prod_${S}.sha256" || fail "ciphertext does not match the sha256 recorded at dump time (a damaged or incomplete download)"
echo "step 2 ok: ciphertext matches the recorded sha256"

# 3. Decrypt with the key. Only a holder of the matching key can get past this line.
T="$WORK/dump"
C="$WORK/counts.tsv"
age -d -i "$KEY" -o "$T" "prod_${S}.dump.age" 2>/dev/null || fail "the dump did not decrypt with this key"
[ "$(head -c 5 "$T")" = PGDMP ] || fail "it decrypted, but the result is not a pg_dump custom-format archive"
echo "step 3 ok: decrypted $(wc -c < "$T" | tr -d ' ') bytes, pg_dump header present, plaintext sha256 $($H < "$T" | cut -d' ' -f1)"
age -d -i "$KEY" -o "$C" "prod_${S}.counts.age" 2>/dev/null || fail "the counts file did not decrypt"
NT=$(awk -F'\t' 'NF>=2 {n++} END {print n+0}' "$C")
[ "$NT" -ge 1 ] || fail "the counts file decrypted but lists no tables in the expected 'table<TAB>count' form"
echo "counts file: $NT tables, $(awk -F'\t' '{s+=$2} END {print s+0}' "$C") rows in total, as captured at dump time"

# 4. Optional, with a PostgreSQL 17 pg_restore: the archive is listed, its data is read through to
#    the end, and the tables it holds data for are exactly the tables the counts file names.
#    Three separate things, because each one can fail while the others pass:
#      --list  reads the table of contents only, and lists clean on an archive whose data is
#              truncated or corrupt;
#      -f /dev/null  decompresses every data block and writes the SQL nowhere, which is what
#              proves the payload is readable;
#      the identity comparison names the tables, where comparing counts only says two numbers
#      agree. Row counts inside the archive are not compared: that needs a real restore.
PGR="${PG_RESTORE:-pg_restore}"
if command -v "$PGR" >/dev/null; then
  if LIST=$("$PGR" --list "$T" 2>&1); then
    printf '%s\n' "$LIST" | awk '/^[0-9]+; [0-9]+ [0-9]+ TABLE DATA /{sub(/^[0-9]+; [0-9]+ [0-9]+ TABLE DATA /,""); sub(/ [^ ]+$/,""); sub(/ /,"."); print}' | sort > "$WORK/archive.tables"
    awk -F'\t' 'NF>=2 {print "public." $1}' "$C" | sort > "$WORK/counts.tables"
    MISSING=$(comm -23 "$WORK/counts.tables" "$WORK/archive.tables")
    EXTRA=$(comm -13 "$WORK/counts.tables" "$WORK/archive.tables")
    if [ -n "$MISSING" ] || [ -n "$EXTRA" ]; then
      fail "the tables do not match. In the counts file but not in the archive: $(printf '%s' "${MISSING:-none}" | tr '\n' ' '). In the archive but not in the counts file: $(printf '%s' "${EXTRA:-none}" | tr '\n' ' ')"
    fi
    if ! OUT=$("$PGR" --file=/dev/null "$T" 2>&1); then
      fail "pg_restore lists the archive, but cannot read its data through to the end: $(printf '%s' "$OUT" | head -1)"
    fi
    echo "step 4 ok: pg_restore lists the archive, reads every data block through to the end, and its TABLE DATA entries are exactly the $NT tables the counts file names. Row counts inside the archive are not compared."
    echo "RESULT: PASS (key, ciphertext, decrypt, parse, table identity). This is not a restore."
  else
    case "$LIST" in
      *"unsupported version"*)
        echo "step 4 skipped: your pg_restore is too old to read this archive (it needs the PostgreSQL 17 client). That is your tool, not the backup."
        echo "RESULT: PASS (key, ciphertext, decrypt). Parse not checked. This is not a restore."
        exit 0 ;;
      *) fail "decrypt passed, but pg_restore cannot read the archive: $(printf '%s' "$LIST" | head -1)" ;;
    esac
  fi
else
  echo "step 4 skipped: pg_restore is not installed (PostgreSQL 17 client tools)"
  echo "RESULT: PASS (key, ciphertext, decrypt). Parse not checked. This is not a restore."
fi
