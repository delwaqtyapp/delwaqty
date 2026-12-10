#!/usr/bin/env bash
# Owner check: does a stored production dump open with the owner's private key, and does it parse?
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
set -uo pipefail
PINNED="${PINNED_OWNER_RECIPIENT:-age1tzgt5uaf49d4j4e7y0tfsyr6ttpdlcm6mk25u0q5p4h52zakjaqqurdfcp}"
DIR="${1:?usage: owner_dump_check.sh DUMP_DIR KEY_FILE}"
KEY="${2:?usage: owner_dump_check.sh DUMP_DIR KEY_FILE}"
fail() { echo "RESULT: FAIL - $*"; exit 1; }
command -v age >/dev/null || fail "age is not installed"
[ -r "$KEY" ] || fail "cannot read the key file $KEY"
if command -v sha256sum >/dev/null; then H="sha256sum"; else H="shasum -a 256"; fi

# 1. The key in this file is the private half of the pinned owner recipient.
PUB=$(age-keygen -y "$KEY" 2>/dev/null) || fail "that file is not an age key"
echo "public key derived from your key file: $PUB"
[ "$PUB" = "$PINNED" ] || fail "that is not the pinned owner key ($PINNED); no stored dump was encrypted to it"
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
T=$(mktemp) || fail "cannot make a temp file"
trap 'rm -f "$T" "${C:-}"' EXIT
age -d -i "$KEY" -o "$T" "prod_${S}.dump.age" 2>/dev/null || fail "the dump did not decrypt with this key"
[ "$(head -c 5 "$T")" = PGDMP ] || fail "it decrypted, but the result is not a pg_dump custom-format archive"
echo "step 3 ok: decrypted $(wc -c < "$T" | tr -d ' ') bytes, pg_dump header present, plaintext sha256 $($H < "$T" | cut -d' ' -f1)"
C=$(mktemp)
age -d -i "$KEY" -o "$C" "prod_${S}.counts.age" 2>/dev/null || fail "the counts file did not decrypt"
NT=$(awk -F'\t' 'NF>=2 {n++} END {print n+0}' "$C")
[ "$NT" -ge 1 ] || fail "the counts file decrypted but lists no tables in the expected 'table<TAB>count' form"
echo "counts file: $NT tables, $(awk -F'\t' '{s+=$2} END {print s+0}' "$C") rows in total, as captured at dump time"

# 4. Optional: the archive parses, and it holds data for every table the counts file lists.
PGR="${PG_RESTORE:-pg_restore}"
if command -v "$PGR" >/dev/null; then
  if LIST=$("$PGR" --list "$T" 2>&1); then
    TD=$(printf '%s\n' "$LIST" | awk '/ TABLE DATA / {n++} END {print n+0}')
    [ "$TD" = "$NT" ] || fail "the archive holds data for $TD tables but the counts file lists $NT"
    echo "step 4 ok: pg_restore parses the archive; $TD tables with data, equal to the counts file"
    echo "RESULT: PASS (key, ciphertext, decrypt, parse). This is not a restore."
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
