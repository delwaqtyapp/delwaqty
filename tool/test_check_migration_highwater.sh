#!/usr/bin/env bash
# The high-water guard's own test: it must fail when it cannot read its input.
#
# tool/check_migration_highwater.sh used to be inline YAML whose diff call ended in
# `|| true`. A git failure then produced empty output, the script read that as "this PR
# adds no migration", and the job exited 0. That is a guard that passes by failing, and
# the whole point of this check is to be a required context: a required check that can be
# made to pass by breaking its input certifies every change downstream of it.
#
# Each case below drives the script with a stub git, so the failure paths are exercised
# without needing a broken repository.
set -uo pipefail
cd "$(dirname "$0")/.."

guard="tool/check_migration_highwater.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
rc=0
failures=0

make_stub() {
  # $1 is the behaviour the stub git should show for this case.
  cat > "$tmp/git" <<STUB
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$tmp/args.log"
mode="$1"
case "\$mode:\$1" in
  lstree-fail:ls-tree) exit 128 ;;
  diff-fail:diff) exit 128 ;;
esac
case "\$mode:\$1" in
  ok-low:ls-tree|ok-above:ls-tree|empty:ls-tree|diff-fail:ls-tree) printf '%s\n' 'supabase/migrations/1022_admin_payout_caps.sql' ;;
esac
case "\$mode:\$1" in
  ok-low:diff) printf '%s\n' 'supabase/migrations/1000_low.sql' ;;
  ok-above:diff) printf '%s\n' 'supabase/migrations/1096_ok.sql' ;;
  empty:diff) : ;;
esac
exit 0
STUB
  chmod +x "$tmp/git"
  : > "$tmp/args.log"
}

expect_fail() {
  # $1 label, $2 mode, $3 substring the output must contain
  local label="$1" mode="$2" want="$3" out status
  make_stub "$mode"
  out="$(GIT="$tmp/git" BASE=base000 HEAD=head000 bash "$guard" 2>&1)"
  status=$?
  if [ "$status" -eq 0 ]; then
    echo "FAIL $label: guard exited 0, it must refuse"
    failures=$((failures + 1))
    return
  fi
  case "$out" in
    *"$want"*) echo "ok $label (exit $status)" ;;
    *) echo "FAIL $label: exit $status but the output does not say '$want'"
       printf '%s\n' "$out" | sed 's/^/    /'
       failures=$((failures + 1)) ;;
  esac
}

expect_pass() {
  # $1 label, $2 mode, $3 substring the output must contain
  local label="$1" mode="$2" want="$3" out status
  make_stub "$mode"
  out="$(GIT="$tmp/git" BASE=base000 HEAD=head000 bash "$guard" 2>&1)"
  status=$?
  if [ "$status" -ne 0 ]; then
    echo "FAIL $label: guard exited $status, it must pass"
    printf '%s\n' "$out" | sed 's/^/    /'
    failures=$((failures + 1))
    return
  fi
  case "$out" in
    *"$want"*) echo "ok $label" ;;
    *) echo "FAIL $label: passed but the output does not say '$want'"
       printf '%s\n' "$out" | sed 's/^/    /'
       failures=$((failures + 1)) ;;
  esac
}

# The two cases that were silently green before this test existed.
expect_fail "git diff cannot enumerate the PR"        diff-fail   "could not enumerate the migrations this PR adds"
expect_fail "git ls-tree cannot read the base tree"   lstree-fail "could not list the base tree's migrations"

# The guard still has to do its job.
expect_fail "a migration at the base tree's highest"  ok-low      "is numbered 1000, at or below the tree's highest (1022)"
expect_pass "a migration above the base tree's highest" ok-above  "is numbered 1096, above 1022"
expect_pass "a PR that adds no migration"             empty       "this PR adds no migration file"

# And the pathspec has to stay limited to .sql, or a README added beside the migrations is
# read as a migration and the job errors on its name. tool/check_migration_numbers.py
# applies the same filter at scan().
if grep -q ":(glob)supabase/migrations/\*\.sql" "$tmp/args.log"; then
  echo "ok the diff pathspec is limited to *.sql under supabase/migrations/"
else
  echo "FAIL the diff pathspec is not limited to *.sql; the stub saw:"
  sed 's/^/    /' "$tmp/args.log"
  failures=$((failures + 1))
fi

if [ "$failures" -ne 0 ]; then
  echo "highwater guard self-test: $failures case(s) failed"
  exit 1
fi
echo "highwater guard self-test: all cases passed"
exit 0
