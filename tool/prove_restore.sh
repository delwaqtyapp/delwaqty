#!/usr/bin/env bash
# Prove that tonight's dump opens and restores, with a key that exists only in this job.
#
# Called by nightly-pg-dump.yml after the dump is written, in the SAME job that generated the
# per-run age keypair, so the private half never crosses a job boundary and is never a secret,
# an artifact, or a file on disk (it lives on tmpfs and is shredded by the workflow's last step).
#
# WHAT A PASS MEANS: this run's .dump.age opened with this run's key, restored into a throwaway
# database, every table count captured at dump time matched, and a money function returned a real
# wallet's stored balance. WHAT IT DOES NOT MEAN: it says nothing about any earlier dump. An
# earlier dump was encrypted to a different key set, and this proof cannot open it.
#
# Usage: tool/prove_restore.sh DUMP_DIR RUN_KEY_FILE
# Environment: PGHOST PGPORT PGUSER PGPASSWORD PGDATABASE point at the THROWAWAY target.
#   THROWAWAY_NONCE      REQUIRED. A value this run wrote into the target database itself, and the
#                        only assertion here that a production host cannot satisfy by accident. The
#                        script reads it back OUT of the target and refuses unless it matches. A
#                        host check that asks "is this not production" is satisfied by every
#                        production host whose name nobody thought of; this asks "is this the
#                        database this run marked", which a production database answers no to.
#   PGBIN                directory holding pg_restore and psql (default /usr/lib/postgresql/17/bin)
#   EXPECTED_AUTH_FKS    foreign keys into auth.users the dump carries (default 14)
#   TARGET_NETS          networks the target's server address must fall in (default loopback and the
#                        private ranges: a service container reached through a published port is seen
#                        by the server as the Docker bridge gateway, e.g. 172.17.0.1, not 127.0.0.1)
#   AGE_RECIPIENT        the owner's pinned public key (required)
#   RECIPIENTS_FILE      the recipients the dump step passed to age, one per line, owner first (required)
#   RECIPIENT_STANZAS    X25519 stanzas the header must carry (default 2: owner + this run)
set -euo pipefail
umask 077

DIR="${1:?usage: prove_restore.sh DUMP_DIR RUN_KEY_FILE}"
KEY="${2:?usage: prove_restore.sh DUMP_DIR RUN_KEY_FILE}"
PGBIN="${PGBIN:-/usr/lib/postgresql/17/bin}"
EXPECTED_AUTH_FKS="${EXPECTED_AUTH_FKS:-14}"
TARGET_NETS="${TARGET_NETS:-127.0.0.0/8 ::1/128 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16}"
OWNER="${AGE_RECIPIENT:?AGE_RECIPIENT (the owner key) is required}"
RECFILE="${RECIPIENTS_FILE:?RECIPIENTS_FILE is required}"
STANZAS_WANT="${RECIPIENT_STANZAS:-2}"
NONCE="${THROWAWAY_NONCE:?THROWAWAY_NONCE is required: a value this run wrote into the target database, which the script reads back out of it}"
[ "${#NONCE}" -ge 16 ] || { echo "refusing: THROWAWAY_NONCE is shorter than 16 characters, so it is not a value a production host could only fail to have by not being the target. Use a fresh random value per run." >&2; exit 1; }

# 0. WHICH DATABASE THIS IS, ASKED FIRST AND ASKED OF THE DATABASE. The nonce is read back OUT of the
#    target: this run wrote it there before calling, and a database that does not carry it is refused
#    whatever its host is called and whatever network it sits on. This runs before anything is
#    decrypted or restored, because the question is not "may I create objects here" but "is this the
#    database this run marked", and a production host answers no.
marker=$(psql -At -v ON_ERROR_STOP=1 -c "select coalesce((select v from proof_marker.nonce limit 1),'')" 2>/dev/null || true)
if [ "$marker" != "$NONCE" ]; then
  echo "refusing: the target does not carry the throwaway marker this run wrote (proof_marker.nonce). Objects are only created on a target this run marked as throwaway, so a production database is refused by default rather than by not matching a host pattern. Write the marker on the throwaway target and pass the same value in THROWAWAY_NONCE." >&2
  exit 1
fi
echo "target marker: present and equal to this run's nonce"
export PATH="$PGBIN:$PATH"

[ -s "$KEY" ] || { echo "refusing: the run key file is missing or empty; nothing was proved" >&2; exit 1; }
n=$(ls "$DIR"/prod_*.dump.age 2>/dev/null | wc -l | tr -d ' ')
[ "$n" = 1 ] || { echo "refusing: expected exactly one prod_*.dump.age in $DIR, found $n" >&2; exit 1; }
DUMPAGE=$(ls "$DIR"/prod_*.dump.age)
STAMP=$(basename "$DUMPAGE" .dump.age); STAMP=${STAMP#prod_}
COUNTSAGE="$DIR/prod_${STAMP}.counts.age"
[ -s "$COUNTSAGE" ] || { echo "refusing: $COUNTSAGE is missing" >&2; exit 1; }

# 1. The header must name the recipients this file says it does. A dump encrypted to fewer keys
#    than intended is the silent failure; age drops what it did not understand.
for f in "$DUMPAGE" "$COUNTSAGE"; do
  got=$(LC_ALL=C awk '/^---/ {exit} /^-> X25519/ {c++} END {print c+0}' "$f")
  if [ "$got" != "$STANZAS_WANT" ]; then
    echo "refusing: $(basename "$f") carries $got X25519 recipient stanza(s), expected $STANZAS_WANT (the owner key and this run's key)" >&2
    exit 1
  fi
done
echo "header: $STANZAS_WANT recipient stanzas on both files"
# WHAT THIS CAN AND CANNOT SHOW ABOUT THE OWNER. An age X25519 stanza carries an ephemeral share, not
# the recipient's key, so no one without the owner's private key can test that a header opens for him;
# that is age's design, and only his own decrypt (the owner check) proves it. What is checked here is
# that the recipient list the dump step handed to age has the pinned owner key FIRST, the per-run key
# second and nothing else, and that its length equals the stanza count in both headers.
[ -s "$RECFILE" ] || { echo "refusing: the recipients file $RECFILE is missing, so the owner's presence is unchecked" >&2; exit 1; }
first=$(sed -n 1p "$RECFILE"); nrec=$(grep -c . "$RECFILE")
if [ "$first" != "$OWNER" ]; then
  echo "refusing: the first recipient the dump was encrypted to is not the pinned owner key" >&2; exit 1
fi
if [ "$nrec" != "$STANZAS_WANT" ]; then
  echo "refusing: the dump step encrypted to $nrec recipient(s), expected $STANZAS_WANT (owner, then this run's key)" >&2; exit 1
fi
if [ "$(sed -n 2p "$RECFILE")" = "$OWNER" ]; then
  echo "refusing: the second recipient repeats the owner key; that is one reader, not two" >&2; exit 1
fi
echo "recipients: owner key first, then this run's key (the owner's decrypt is the proof it opens for him; this is the list age was given)"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
# 2. Decrypt with the in-job key only. If this fails the dump is not openable by this run's key.
age -d -i "$KEY" -o "$WORK/dump" "$DUMPAGE"
age -d -i "$KEY" -o "$WORK/counts.tsv" "$COUNTSAGE"
[ -s "$WORK/dump" ] && [ -s "$WORK/counts.tsv" ] || { echo "refusing: decrypted output is empty" >&2; exit 1; }
pg_restore --list "$WORK/dump" > "$WORK/list.txt"
echo "decrypted; counts file lists $(wc -l < "$WORK/counts.tsv" | tr -d ' ') tables"

# 3. The host and network checks, kept as a second line behind the marker assertion above: a
#    database can only reach this point having already proved it carries this run's nonce.
case "${PGHOST:-}" in
  *supabase.co*|*supabase.com*) echo "refusing: PGHOST is ${PGHOST}, a Supabase host. This script creates objects and only ever does that on the runner." >&2; exit 1 ;;
esac
addr=$(psql -At -v ON_ERROR_STOP=1 -c 'select coalesce(host(inet_server_addr()), $$none$$)')
db=$(psql -At -v ON_ERROR_STOP=1 -c 'select current_database()')
nets=$(printf "'%s'," $TARGET_NETS); nets=${nets%,}
inside=$(psql -At -v ON_ERROR_STOP=1 -c "select coalesce(inet_server_addr() <<= any(array[${nets}]::inet[]), false)")
if [ "$inside" != "t" ]; then
  echo "refusing: the target's server address is ${addr}, outside loopback and the private ranges (${TARGET_NETS}). This script creates objects and only ever does that on the runner." >&2; exit 1
fi
if [ "$db" != "postgres" ]; then
  echo "refusing: the target database is '${db}', not 'postgres'" >&2; exit 1
fi
echo "target: server address ${addr} (private or loopback), database postgres"

# 4. Restore with --exit-on-error. Two list entries are removed by name and each removal is
#    counted: the CREATE SCHEMA public the target already has, and the foreign keys into
#    auth.users (the dump is --schema=public and carries no auth rows to validate them against).
TOTAL=$(wc -l < "$WORK/list.txt")
awk '!/ SCHEMA - public /' "$WORK/list.txt" > "$WORK/list.noschema"
DROPPED=$((TOTAL - $(wc -l < "$WORK/list.noschema")))
if [ "$DROPPED" -ne 1 ]; then
  echo "refusing: expected to drop exactly 1 list entry (SCHEMA - public), dropped $DROPPED of $TOTAL. The dump's shape changed." >&2; exit 1
fi
# pg_restore --list names an FK as "FK CONSTRAINT public <table> <name>" and does NOT say what it
# references, so the foreign keys into auth.users are found in the dump's SQL, then dropped from the
# list by (table, constraint name). Matching the list text for "auth.users" finds none, ever.
pg_restore --no-owner -f "$WORK/dump.sql" "$WORK/dump"
awk '/^ALTER TABLE (ONLY )?public\./ {t=$NF; sub(/^public\./,"",t); gsub(/"/,"",t)}
     /ADD CONSTRAINT .* FOREIGN KEY .* REFERENCES auth\.users[(]/ {for(i=1;i<=NF;i++) if($i=="CONSTRAINT") {c=$(i+1); gsub(/"/,"",c); print t "\t" c}}' \
  "$WORK/dump.sql" | sort -u > "$WORK/auth_fks.tsv"
FK=$(wc -l < "$WORK/auth_fks.tsv" | tr -d ' ')
awk -F'\t' 'NR==FNR {drop[$1 "\t" $2]=1; next}
     / FK CONSTRAINT public / {n=split($0,a," "); for(i=1;i<=n;i++) if(a[i]=="public" && a[i-1]=="CONSTRAINT" && a[i-2]=="FK") {if ((a[i+1] "\t" a[i+2]) in drop) {next}}}
     {print}' "$WORK/auth_fks.tsv" "$WORK/list.noschema" > "$WORK/list.filtered"
GONE=$(( $(wc -l < "$WORK/list.noschema") - $(wc -l < "$WORK/list.filtered") ))
# THE MEASUREMENT IS PRINTED BEFORE ANY REFUSAL. EXPECTED_AUTH_FKS is a constant that was carried
# over from a proof that had never run; if the real number differs, this run must hand over the
# real number and the names, not just go red. Set the constant from this output.
{
  echo "auth.users foreign keys found in the dump's SQL: $FK (expected $EXPECTED_AUTH_FKS)"
  echo "list entries removed for them: $GONE"
  echo "the foreign keys found (table, constraint):"
  sed 's/^/  /' "$WORK/auth_fks.tsv"
}
if [ "$FK" -ne "$EXPECTED_AUTH_FKS" ]; then
  echo "refusing: found $FK foreign keys into auth.users, expected $EXPECTED_AUTH_FKS. The measured number is above; set EXPECTED_AUTH_FKS from it if the dump is right." >&2; exit 1
fi
if [ "$GONE" -ne "$FK" ]; then
  echo "refusing: found $FK foreign keys into auth.users in the dump but removed $GONE list entries; the list and the SQL disagree" >&2; exit 1
fi
pg_restore --no-owner --exit-on-error -L "$WORK/list.filtered" -d postgres "$WORK/dump"
echo "pg_restore exit 0 ($FK auth.users foreign keys dropped; cross-schema integrity not proved)"

# 5. Every count captured at dump time, plus no uncounted table.
fail=0; checked=0
declare -A seen=()
while IFS=$'\t' read -r t c; do
  [ -z "${t:-}" ] && continue
  seen["$t"]=1
  if ! got=$(psql -At -v ON_ERROR_STOP=1 -c "select count(*) from public.\"$t\";" 2>"$WORK/err"); then
    echo "COUNT QUERY FAILED: $t (counts say $c rows): $(tr '\n' ' ' < "$WORK/err")"; fail=1; continue
  fi
  if [ "$got" != "$c" ]; then echo "COUNT MISMATCH: $t dump=$c restored=$got"; fail=1; fi
  checked=$((checked+1))
done < "$WORK/counts.tsv"
[ "$checked" -gt 0 ] || { echo "REFUSED: the counts file held no rows, so this proved nothing"; exit 1; }
for t in $(psql -At -v ON_ERROR_STOP=1 -c "select c.relname from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relkind='r' order by 1"); do
  [ -n "${seen[$t]:-}" ] || { echo "UNCOUNTED TABLE: restored public.$t is not in the counts file"; fail=1; }
done
[ "$fail" -eq 0 ] || { echo "RESTORE PROOF FAILED"; exit 1; }
echo "counts match: $checked tables, no uncounted table"

# 6. A money function must return a real wallet's stored balance. NO BALANCE IS EVER PRINTED, on
#    success or failure: a CI log is not a place for one customer's money. The comparison is done in
#    SQL, as numbers, so 42.5 and 42.50 are equal, and only the verdict and the subject's hash are shown.
row=$(psql -At -F$'\t' -v ON_ERROR_STOP=1 -c "select user_id::text, coalesce(balance,0)::text from public.wallets where user_id is not null order by coalesce(balance,0) desc limit 1")
[ -n "${row:-}" ] || { echo "refusing: public.wallets holds no row with a user_id; an empty table is not a proof of the money chain" >&2; exit 1; }
uid=${row%%$'\t'*}; want=${row##*$'\t'}
h=$(printf '%s' "$uid" | sha256sum | cut -c1-12)
got=$(psql -At -v ON_ERROR_STOP=1 -c "
  select set_config('request.jwt.claim.sub','${uid}',false) is not null;
  select set_config('request.jwt.claims','{\"sub\":\"${uid}\",\"role\":\"authenticated\"}',false) is not null;
  select coalesce((public.get_my_financial_summary()->>'balance')::numeric,-1)::text;")
ans=$(printf '%s\n' "$got" | tail -1)
same=$(psql -At -v ON_ERROR_STOP=1 -c "select (${want}::numeric = ${ans}::numeric)::text")
if [ "$same" != "true" ]; then
  echo "refusing: the money function's answer differed from the stored balance for the subject with sha256=${h}. Neither value is printed; read the restored database on the runner to see them." >&2; exit 1
fi
echo "balance matched: yes (subject sha256=${h})"
echo "RESTORE PROOF PASSED for ${STAMP}: this run's dump only; no earlier dump is proved by this"
