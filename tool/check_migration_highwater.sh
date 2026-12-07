#!/usr/bin/env bash
# Refuse a migration numbered at or below the highest number in the base tree.
#
# A file at or below that number is never applied by any route: tool/apply_migration.py
# refuses it, the chain runner refuses it, and `supabase db push` skips it without
# --include-all. A green build on such a file is a green build on something that cannot
# ship, which is how 175 open branches came to carry work that can never land.
#
# This script exists as a script rather than as inline YAML so the two failure modes can
# be tested. The first is a git call that fails: the check must refuse, because a guard
# that reports "no migration" when it could not read the diff passes by failing, and a
# required check that can be made to pass by breaking its input certifies everything
# downstream of it. The second is the pathspec: only `.sql` files under
# supabase/migrations/ are migrations, which is the filter tool/check_migration_numbers.py
# applies at scan(). Without it, a README or a .txt added beside the migrations is read as
# a migration and the job errors on its name.
#
# Exit 0 only when the diff was enumerated and every added migration is above the base
# tree's highest.
#
# GIT may be overridden so tool/test_check_migration_highwater.sh can drive the failure
# paths with a stub. BASE and HEAD are the pull request's base and head shas.
set -euo pipefail

GIT="${GIT:-git}"
BASE="${BASE:-}"
HEAD="${HEAD:-}"
if [ -z "$BASE" ] || [ -z "$HEAD" ]; then
  echo "::error::BASE and HEAD must both be set to the pull request's base and head shas"
  exit 1
fi

if ! base_tree="$("$GIT" ls-tree --name-only "$BASE" -- supabase/migrations/)"; then
  echo "::error::could not list the base tree's migrations: git ls-tree exited non-zero for $BASE. Refusing rather than continuing, because a guard that cannot see its input cannot certify anything."
  exit 1
fi

highest="$(printf '%s\n' "$base_tree" | sed 's|.*/||' | grep -oE '^[0-9]+' | sort -n | tail -1 || true)"
if [ -z "$highest" ]; then
  echo "::error::could not read any migration number from the base tree ($BASE)"
  exit 1
fi
echo "highest migration number in the base tree: $highest"

# The pathspec is quoted so git applies it, not the shell, and it is limited to *.sql for
# the reason in the header. --no-renames keeps a rename from being read as an addition of
# the new name only.
if ! added="$("$GIT" diff --name-only --no-renames --diff-filter=A "$BASE...$HEAD" -- ':(glob)supabase/migrations/*.sql')"; then
  echo "::error::could not enumerate the migrations this PR adds: git diff exited non-zero for $BASE...$HEAD. Refusing rather than reporting 'no migration', because a guard that passes when it cannot see its input certifies everything downstream of it."
  exit 1
fi

if [ -z "$added" ]; then
  echo "this PR adds no migration file"
  exit 0
fi

fail=0
while IFS= read -r f; do
  [ -n "$f" ] || continue
  num="$(basename "$f" | grep -oE '^[0-9]+' || true)"
  if [ -z "$num" ]; then
    echo "::error::$f has no number in its filename"
    fail=1
    continue
  fi
  if [ "$((10#$num))" -le "$((10#$highest))" ]; then
    echo "::error::$f is numbered $num, at or below the tree's highest ($highest). A migration numbered at or below the highest number in the tree is never applied by any route - the applier refuses it, the chain runner refuses it, and db push skips it - so a green build on it is a green build on something that cannot ship. Renumber it above $highest."
    fail=1
  else
    echo "ok: $f is numbered $num, above $highest"
  fi
done <<< "$added"
exit "$fail"
