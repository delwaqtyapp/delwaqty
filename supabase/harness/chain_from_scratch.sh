#!/usr/bin/env bash
# Does the migration chain build a database from scratch on a named target?
#
# THE TARGET THIS TEST IS ABOUT, stated first because a test that does not name its target gets
# cited later for a claim it never made:
#
#   a PostgreSQL with the eight extension binaries available, the Supabase platform schemas
#   (`auth`, `storage`, `vault`) already present, the platform roles (`postgres`, `anon`,
#   `authenticated`, `service_role`) already present, an applying role allowed to CREATE EXTENSION,
#   and the session search_path set to `public` WITHOUT `extensions`.
#
# That last clause is the point. Supabase's own roles carry `search_path="$user", public, extensions`,
# which is why an unqualified `gen_random_bytes` at 340_cashier_core.sql:156 resolves on the platform
# and would not on a fresh target. Running with `public` only is the honest shape; adding `extensions`
# to make the chain pass is running the test in the environment that hides the defect.
#
# EXIT CODES: 0 the chain applied; 1 the chain stopped, the stop is printed by file and line;
#             2 the target cannot host the chain and the missing pieces are named. 2 is never "clean".
set -uo pipefail

: "${PGHOST:=127.0.0.1}"; : "${PGPORT:=5432}"; : "${PGUSER:=postgres}"; : "${PGDATABASE:=chain_from_scratch}"
export PGHOST PGPORT PGUSER PGDATABASE

MIGRATIONS="${MIGRATIONS:-$(cd "$(dirname "$0")/../.." && pwd)/supabase/migrations}"
psql_q() { psql -q -X -v ON_ERROR_STOP=1 "$@"; }

# SELFTEST bypasses the target gate so the apply loop itself can be exercised. It is a self-test and
# says so on every line of its output; it must never be used to make a real run pass.
if [ "${CHAIN_TEST_SELFTEST:-0}" = "1" ]; then
  echo "SELFTEST: target checks skipped, the apply loop only - this proves the loop, not the chain"
else
echo "target: host=$PGHOST port=$PGPORT user=$PGUSER db=$PGDATABASE"
echo "chain:  $MIGRATIONS"

# ---- 1. the target must be able to host the chain, or the test refuses -----------------------
missing=()
for r in postgres anon authenticated service_role; do
  psql_q -tAc "select 1 from pg_roles where rolname='$r'" | grep -q 1 || missing+=("role $r (platform)")
done
for s in auth storage vault; do
  psql_q -tAc "select 1 from pg_namespace where nspname='$s'" | grep -q 1 || missing+=("schema $s (platform)")
done
avail=$(psql_q -tAc "select string_agg(name,',' order by name) from pg_available_extensions
        where name in ('postgis','pg_trgm','uuid-ossp','pgcrypto','pg_net','pg_stat_statements','supabase_vault','pg_cron')")
for e in postgis pg_trgm uuid-ossp pgcrypto pg_net pg_stat_statements supabase_vault pg_cron; do
  case ",$avail," in *",$e,"*) ;; *) missing+=("extension binary $e (platform, or stock for postgis/pg_trgm/pgcrypto/uuid-ossp)") ;; esac
done
psql_q -tAc "select rolsuper from pg_roles where rolname=current_user" | grep -q t \
  || missing+=("superuser on the applying role (platform) - CREATE EXTENSION postgis and pg_cron need it")

if [ ${#missing[@]} -ne 0 ]; then
  echo "REFUSED (exit 2): this target cannot host the chain. Missing, with who provides each:" >&2
  printf '  - %s\n' "${missing[@]}" >&2
  echo "A bare PostgreSQL is not this target and cannot be made into it by this test: the chain" >&2
  echo "assumes the Supabase platform schemas and extension binaries and never creates them." >&2
  echo "The one target that can host it: a hosted Supabase project, or the Supabase CLI local stack." >&2
  exit 2
fi

fi

# ---- 2. apply in numeric order, with search_path deliberately WITHOUT extensions --------------
export PGOPTIONS="-c search_path=public"
# Print the path the server actually gave this session, so a reader can see the defect was exposed
# rather than assume it. If this line ever reads more than "public", the run proves nothing.
echo "search_path: PGOPTIONS=$PGOPTIONS, server reports '$(psql_q -tAc 'show search_path' 2>/dev/null | tr -d ' ')'"
count=0
for f in $(ls "$MIGRATIONS"/*.sql | sort -t/ -k1); do
  base=$(basename "$f")
  case "$base" in [0-9]*) ;; *) continue ;; esac
  count=$((count+1))
  if ! out=$(psql_q -f "$f" 2>&1); then
    echo "STOPPED at $base: $((count-1)) files applied before it, this one failed:" >&2
    printf '%s\n' "$out" | sed -n '1,6p' >&2
    if [ "$base" = "340_cashier_core.sql" ] && printf '%s' "$out" | grep -q 'gen_random_bytes'; then
      echo "KNOWN DEFECT: the unqualified DEFAULT at 340_cashier_core.sql:156. pgcrypto lives in the" >&2
      echo "'extensions' schema, which is not on this search_path. Fix forward by qualifying it:" >&2
      echo "  ALTER TABLE public._cashier_keys ALTER COLUMN license_hmac_key" >&2
      echo "    SET DEFAULT encode(extensions.gen_random_bytes(32), 'hex');" >&2
    fi
    exit 1
  fi
done

echo "OK: $count migrations applied in numeric order on the target above, search_path=public only"
exit 0
