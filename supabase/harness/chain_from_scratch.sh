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
echo "target kind: ${target_kind:-unknown}"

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

# A platform-shaped target is either a hosted Supabase project or a local Supabase stack (CLI
# `supabase start`). Both have the schemas, the roles and the extension binaries; the difference that
# matters is that a local stack's `postgres` is a superuser, which is why the local stack is the one
# target that can prove the chain on a machine we control. A bare PostgreSQL is neither.
target_kind="bare"
if [ ${#missing[@]} -eq 0 ]; then
  if [ "$(psql_q -tAc "select 1 from pg_namespace where nspname='auth'")" = "1" ] \
     && [ "$(psql_q -tAc "select count(*) from pg_extension where extname in ('supabase_vault','pg_net','pg_cron')")" -ge 2 ]; then
    target_kind="platform-shaped (hosted Supabase or local stack)"
  fi
  if [ "$(psql_q -tAc "select rolsuper from pg_roles where rolname=current_user")" = "t" ]; then
    target_kind="$target_kind, superuser applying role (a local stack looks like this)"
  fi
fi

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
export PGOPTIONS="-c search_path=${CHAIN_TEST_PATH:-public}"   # CHAIN_TEST_PATH must carry no spaces: PGOPTIONS splits on them
sp=$(psql_q -tAc "select current_setting('search_path')")
echo "search_path in effect: $sp"
case "$sp" in
  *extensions*)
    echo "REFUSED (exit 2): search_path includes 'extensions' ($sp)." >&2
    echo "That is the platform's provisioning and it is what hides the 340 defect: the unqualified" >&2
    echo "gen_random_bytes resolves there and the chain goes green on the line this test exists for." >&2
    exit 2 ;;
esac
case "$sp" in
  public*) ;;
  *) echo "REFUSED (exit 2): search_path is '$sp', not 'public'. The assertion must see the path the chain runs under." >&2; exit 2 ;;
esac
nfiles=$(ls "$MIGRATIONS"/*.sql 2>/dev/null | wc -l)
if [ "$nfiles" -lt "${CHAIN_TEST_MIN_FILES:-400}" ]; then
  echo "REFUSED (exit 2): $MIGRATIONS holds $nfiles .sql files, fewer than the ${CHAIN_TEST_MIN_FILES:-400} expected." >&2
  echo "A chain directory that is wrong or empty would otherwise report 'OK: 0 migrations applied'," >&2
  echo "which is a clean answer from a check that read nothing." >&2
  exit 2
fi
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
