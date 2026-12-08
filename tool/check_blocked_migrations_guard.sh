#!/usr/bin/env bash
# Blocked-migrations guard: a file under the blocked directory must never also exist
# under supabase/migrations/, and no program under tool/ may read the blocked one.
# Both are ways the split can be undone by accident, and the day it happens is the day
# someone is in a hurry.
#
# supabase/superseded/ has the same shape of guard for the same reason.
#
# WHY THIS FILE IS NOT A LIST OF THREE PATHS ANY MORE. The first version named
# tool/apply_migration_chain.py, tool/check_sql_parse.py and tool/apply_migration.py
# inside `for f in ...; do [ -f "$f" ] || continue`, which meant a renamed walker was
# skipped and the script still printed `ok` and exited 0 - a check that reports clean
# because it never ran, in the one script whose job is to stop that class landing.
# Reproduced on 2026-12-08: with a reference to the blocked directory inside
# tool/apply_migration_chain.py the guard exits 1 and names the file; rename that same
# file, keep the reference, and it exits 0 with `blocked guard: ok`.
#
# AND WHY IT IS NOT A GLOB OF PYTHON FILES EITHER. The second version derived its
# population with `find tool -maxdepth 1 -name '*.py'`, which is a population chosen by
# reading extensions - the same act as choosing it by reading names, with a different
# property. Measured on 2026-12-08: tool/ holds 67 files, only 33 of them are top-level
# .py, four top-level shell scripts name supabase/migrations (this guard among them), and
# 12 more sit in subdirectories. A shell walker naming the blocked directory passed that
# version. So the population is now every file under tool/, at any depth, with any
# extension, whose CONTENT names supabase/migrations.
#
# THE TWO STATED LIMITS, neither of them an exemption by name:
#   * Binary files are skipped, because a text search over them is noise rather than
#     evidence. The count of skipped files is printed on every run, so a repository that
#     turned into binaries would show it.
#   * This guard is inside its own population, not outside it. It names
#     supabase/migrations in this header, so it is scanned like any other file, and it
#     passes because it never writes the blocked path whole: it builds that name from a
#     variable. Anyone else who must mention the directory should write `blocked/`
#     without the `supabase/` prefix, which is what this file does.
#
# THE RULE THIS FILE ANSWERS TO, and it is the reason for every count below: a guard prints
# its count, including zero, and it belongs inside its own population. If a guard can report
# clean without saying how many things it looked at, the clean means nothing.
#
# THE FIRST HALF IS INERT ON MASTER AND SAYS SO. The blocked directory does not exist in
# the trunk today, so the naming check runs on zero files. It prints that in those words
# instead of a bare `ok`, because "no duplicates found" and "nothing was looked at" are
# different sentences and only one of them is a fact about the split.
set -uo pipefail

# The self-test runs the script again from a temporary directory, so the path has to be
# absolute before anything changes directory: invoked as `bash tool/<name>.sh`, as CI
# does, a bare "$0" is relative and the re-run cannot find the file.
SELF_PATH="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"

MIGRATIONS_PATH="supabase/migrations"
BLOCKED_NAME=blocked
BLOCKED_PATH="supabase/$BLOCKED_NAME"
BLOCKED_PAT="supabase/$BLOCKED_NAME\|'$BLOCKED_NAME'\|\"$BLOCKED_NAME\""

rc=0
note() { printf 'blocked guard: %s\n' "$*"; }
fail() { printf 'blocked guard: %s\n' "$*"; rc=1; }

# A file with a NUL byte in its first 8 KiB is treated as binary. Counting bytes before
# and after deleting NULs avoids depending on grep's own binary heuristics, which skip the
# match instead of reporting it.
is_text() {
  local head_bytes stripped
  head_bytes="$(LC_ALL=C head -c 8192 -- "$1" 2>/dev/null | wc -c | tr -d ' ')"
  stripped="$(LC_ALL=C head -c 8192 -- "$1" 2>/dev/null | tr -d '\000' | wc -c | tr -d ' ')"
  [ "$head_bytes" = "$stripped" ]
}

check_tree() {
  local root="$1"
  local blocked_dir="$root/$BLOCKED_PATH"
  local migrations_dir="$root/$MIGRATIONS_PATH"
  rc=0

  # 1. No blocked file may share a name with a chain file.
  if [ -d "$blocked_dir" ]; then
    local n=0 dup=0 base links=0 list
    # A symlink is a second name for a file that can live anywhere, including inside
    # supabase/migrations/, so it is in the population rather than behind it: -type f alone
    # would omit it and the guard would report clean on a directory it had not fully read.
    # find's exit status is checked before the list is used: a partial list is not a count.
    list="$(mktemp)"
    if ! find "$blocked_dir" -maxdepth 1 -name '*.sql' \( -type f -o -type l \) -print > "$list" 2>/dev/null; then
      fail "find over the blocked directory failed, so its contents cannot be enumerated and the naming check cannot run"
      rm -f "$list"
      return "$rc"
    fi
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      n=$((n + 1))
      if [ -L "$f" ]; then
        links=$((links + 1))
        fail "$f is a symlink: the blocked directory is asserted to hold real files only, so that a name here means one file and not a pointer to another"
      fi
      base="$(basename "$f")"
      if [ -f "$migrations_dir/$base" ]; then
        fail "$base is in the blocked directory AND in supabase/migrations/ - one of them must go"
        dup=$((dup + 1))
      fi
    done < "$list"
    rm -f "$list"
    if [ "$n" -eq 0 ]; then
      note "the blocked directory exists and holds no .sql file: the naming check ran on zero files"
    elif [ "$dup" -eq 0 ]; then
      note "the naming check ran on $n blocked file(s), none of them also in supabase/migrations/"
    fi
  else
    note "the blocked directory is absent: the naming check ran on zero files and proves nothing about the split"
  fi

  # 2. No file under tool/ that names supabase/migrations may name the blocked one.
  # Readability is tested BEFORE the search, because grep silently skips a file it cannot
  # read: a walker made unreadable would otherwise drop out of the population and the
  # guard would report clean on a set it had just lost a member of.
  local scanned=0 binaries=0 walkers=0 self_walker=0 f list
  list="$(mktemp)"
  if ! find "$root/tool" \( -type f -o -type l \) -print > "$list" 2>/dev/null; then
    fail "find over tool/ failed, so the walker population is incomplete: a number whose provenance is a pipe that might have failed is not a number"
    rm -f "$list"
    return "$rc"
  fi
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    scanned=$((scanned + 1))
    if [ ! -r "$f" ]; then
      fail "$f cannot be read, so it cannot be checked for a reference to the blocked directory"
      continue
    fi
    if ! is_text "$f"; then
      binaries=$((binaries + 1))
      continue
    fi
    grep -q -- "$MIGRATIONS_PATH" "$f" 2>/dev/null || continue
    walkers=$((walkers + 1))
    # This guard names the migrations path in its own header, so it must not be the file that
    # satisfies "some walker exists": that check would then pass on the guard's own text after
    # a runner refactor removed the real usage. It stays in the population for the blocked-path
    # scan, and it does not count toward the population it asserts.
    if [ "$f" = "$SELF_PATH" ]; then self_walker=$((self_walker + 1)); fi
    if grep -n -- "$BLOCKED_PAT" "$f" >/dev/null 2>&1; then
      fail "$f names the blocked directory - the chain must not read it"
      grep -n -- "$BLOCKED_PAT" "$f" | sed 's/^/    /'
    fi
  done < "$list"
  rm -f "$list"

  local walkers_other=$((walkers - self_walker))
  if [ "$walkers_other" -le 0 ]; then
    fail "found no file under tool/ OTHER than this guard that names supabase/migrations (scanned $scanned, skipped $binaries as binary, $self_walker of the matches is this guard's own header): a check that examines nothing must not pass, and this guard's own text must not be what satisfies it"
  else
    note "checked $walkers program(s) that name supabase/migrations ($walkers_other of them something other than this guard), out of $scanned file(s) under tool/, $binaries skipped as binary"
  fi

  return "$rc"
}

self_test() {
  local fails=0 case_n=0
  run_case() {
    local name="$1" expect="$2" expect_text="$3" setup="$4"
    local tmp out got
    tmp="$(mktemp -d)"
    ( cd "$tmp" && eval "$setup" ) >/dev/null 2>&1
    out="$(cd "$tmp" && bash "$SELF_PATH" --repo-root "$tmp" 2>&1)"
    got=$?
    case_n=$((case_n + 1))
    if [ "$got" -ne "$expect" ] || ! printf '%s' "$out" | grep -qF -- "$expect_text"; then
      fails=$((fails + 1))
      printf 'self-test %s: FAILED (expected exit %d and text [%s], got exit %d)\n' "$name" "$expect" "$expect_text" "$got"
      printf '%s\n' "$out" | sed 's/^/    /'
    else
      printf 'self-test %s: ok\n' "$name"
    fi
    rm -rf "$tmp"
  }

  local mig='supabase/migrations'
  local blk="supabase/$BLOCKED_NAME"

  run_case "clean tree passes" 0 "checked 1 program(s)" \
    "mkdir -p tool supabase/migrations $blk
printf '%s\n' 'P = \"$mig\"' > tool/walk.py
: > supabase/migrations/1001_a.sql
: > $blk/1002_b.sql"

  run_case "a python walker naming the blocked path fails" 1 "names the blocked directory" \
    "mkdir -p tool supabase/migrations
printf '%s\n' 'P = \"$mig\"' 'B = \"$blk\"' > tool/walk.py"

  run_case "a RENAMED python walker naming it fails" 1 "names the blocked directory" \
    "mkdir -p tool supabase/migrations
printf '%s\n' 'P = \"$mig\"' 'B = \"$blk\"' > tool/walk_renamed.py"

  # The case the second version passed: a walker that is not a .py file.
  run_case "a SHELL walker naming the blocked path fails" 1 "names the blocked directory" \
    "mkdir -p tool supabase/migrations
printf '%s\n' 'M=\"$mig\"' 'B=\"$blk\"' > tool/check_something.sh"

  # The case the second version passed: a walker below tool/ rather than in it.
  run_case "a walker in a SUBDIRECTORY naming it fails" 1 "names the blocked directory" \
    "mkdir -p tool/sub supabase/migrations
printf '%s\n' 'P = \"$mig\"' 'B = \"$blk\"' > tool/sub/walk.py"

  run_case "a binary file is skipped and counted, not checked" 0 "1 skipped as binary" \
    "mkdir -p tool supabase/migrations
printf '%s\n' 'P = \"$mig\"' > tool/walk.py
printf 'M=$mig\000\000' > tool/blob.bin"

  run_case "a tree with no walker at all fails" 1 "found no file under tool/" \
    'mkdir -p tool supabase/migrations
printf "%s\n" "x = 1" > tool/unrelated.py'

  run_case "a blocked file sharing a name with a chain file fails" 1 "one of them must go" \
    "mkdir -p tool supabase/migrations $blk
printf '%s\n' 'P = \"$mig\"' > tool/walk.py
: > supabase/migrations/1001_a.sql
: > $blk/1001_a.sql"

  run_case "an absent blocked directory passes and says it looked at nothing" 0 "ran on zero files" \
    "mkdir -p tool supabase/migrations
printf '%s\n' 'P = \"$mig\"' > tool/walk.py
: > supabase/migrations/1001_a.sql"

  run_case "a SYMLINK in the blocked directory fails, rather than being omitted from the population" 1 "is a symlink" \
    "mkdir -p tool supabase/migrations $blk
printf '%s\n' 'P = \"$mig\"' > tool/walk.py
: > supabase/migrations/1001_a.sql
ln -s ../migrations/1001_a.sql $blk/1001_link.sql"

  run_case "an unreadable subtree under tool/ fails instead of yielding a partial count" 1 "find over tool/ failed" \
    "mkdir -p tool/sub/secret supabase/migrations
printf '%s\n' 'P = \"$mig\"' > tool/walk.py
chmod 000 tool/sub/secret"

  run_case "an unreadable walker fails instead of being skipped" 1 "cannot be read" \
    "mkdir -p tool supabase/migrations
printf '%s\n' 'P = \"$mig\"' > tool/walk.py
chmod 000 tool/walk.py"

  printf 'self-test: %d of %d cases wrong\n' "$fails" "$case_n"
  [ "$fails" -eq 0 ] || return 1
  printf 'self-test: %d cases ok\n' "$case_n"
}

main() {
  local root=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --self-test) self_test; exit $? ;;
      --repo-root) shift; root="${1:-}" ;;
      *) printf 'blocked guard: unknown argument %s\n' "$1" >&2; exit 2 ;;
    esac
    shift
  done
  if [ -z "$root" ]; then root="$(cd "$(dirname "$0")/.." && pwd)"; fi
  check_tree "$root"
  local status=$?
  if [ "$status" -eq 0 ]; then note "ok"; fi
  return "$status"
}

main "$@"
exit $?
