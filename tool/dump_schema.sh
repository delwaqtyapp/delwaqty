#!/usr/bin/env bash
# Temporary: dump the local stack's schema and its migration registry, for the
# parity job that compares a CLI-built database with a chain-built one. Deleted with
# the workflow that calls it.
#
# pg_dump comes from inside the database container, not from the runner: the runner's
# client is older than the server, and a version-mismatched pg_dump refuses to run
# rather than producing a dump that would look like a diff.
#
# Usage: tool/dump_schema.sh <label>

set -euo pipefail

label="${1:?label}"
container="supabase_db_$(basename "$PWD")"

docker exec "$container" pg_dump -U postgres -d postgres --schema-only --no-owner \
  > "schema-$label.sql"

# Comment lines carry the server version and a dump timestamp, not the schema.
# \restrict and \unrestrict carry a random token psql generates per dump, so they
# differ between two dumps of the same database and would read as a schema diff.
grep -vE '^--|^\\(un)?restrict ' "schema-$label.sql" > "schema-$label.trimmed.sql" || true
wc -l < "schema-$label.trimmed.sql" > "schema-$label.lines"

docker exec "$container" psql -U postgres -d postgres -At \
  -c "select count(*) from supabase_migrations.schema_migrations;" \
  > "registry-$label.count"

lines=$(cat "schema-$label.lines")
rows=$(cat "registry-$label.count")
echo "dumped $label: $lines schema lines, $rows registry rows"
