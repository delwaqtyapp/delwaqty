#!/usr/bin/env bash
# Adversarial test for the changed-area detector in ci.yml.
#
# The detector decides which jobs run from a list of changed paths. git quotes any path
# containing a non-ASCII byte, so `git diff --name-only` returns "lib/caf\303\251.dart"
# with the quotes still on. `^lib/` does not match that string, so the Dart change is
# classified as nothing at all - and the consequence before the fail-closed rule was
# four APK builds skipped for a real Dart change.
#
# Three runs, because one assertion cannot tell the failures apart:
#   1. the detector as it stands         -> android=true, file NOT unclassified
#      (it was seen and classified, which is what a filter matching looks like)
#   2. quotePath defect, fail-closed on  -> android=true, but the file IS unclassified
#      (the build runs only because nothing recognised the path)
#   3. quotePath defect, fail-closed off -> android=false
#      (the shipped consequence, reproduced so it cannot come back quietly)
set -uo pipefail

here=$(cd "$(dirname "$0")/.." && pwd)
wf="$here/.github/workflows/ci.yml"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Lift the detector's own text out of the workflow instead of copying it here, so this
# test cannot drift away from the thing it tests.
awk '/^      - id: d$/{f=1} f&&/^        run: \|$/{g=1;next} g&&/^          /{sub(/^          /,"");print;next} g{exit}' "$wf" > "$tmp/current.sh"
grep -q 'core.quotePath=false' "$tmp/current.sh" || { echo "FAIL: detector not found, or it lost the quotePath fix"; exit 1; }

python3 - "$tmp" <<'PY'
import sys
tmp = sys.argv[1]
s = open(f'{tmp}/current.sh').read()
new_line = 'files=$(git -c core.quotePath=false diff --name-only -z "origin/$BASE_REF...HEAD" | tr \'\\0\' \'\\n\')'
old_line = 'files=$(git diff --name-only "origin/$BASE_REF...HEAD")'
assert new_line in s, 'detector git line not found as written'
defect = s.replace(new_line, old_line, 1)
open(f'{tmp}/defect.sh', 'w').write(defect)
before = defect.replace('  a=true\n', '', 1)
assert before != defect, 'fail-closed android rule not found'
open(f'{tmp}/defect_nofailclosed.sh', 'w').write(before)
PY

repo="$tmp/repo"; mkdir -p "$repo"; cd "$repo"
git init -q -b main . && git config user.email t@example.com && git config user.name t
# Pin the quoting behaviour this test depends on, to the permissive value. Ambient
# global config must not decide whether the defect is visible, and the detector's own
# `-c core.quotePath=false` then has to win against a repo that quotes by default -
# which is the thing under test, not a setting inherited from whoever ran it.
git config core.quotePath true
mkdir -p lib && echo "void main(){}" > lib/main.dart && git add -A && git commit -qm base
git update-ref refs/remotes/origin/main HEAD
git checkout -q -b feature
printf 'void f(){}\n' > 'lib/café_widget.dart'
git add -A && git commit -qm 'dart change with a non-ASCII name'

run_detector() { # $1 script, $2 output file, $3 log file
  : > "$2"
  ( cd "$repo" && EVENT=pull_request BASE_REF=main GITHUB_OUTPUT="$2" bash "$1" >"$3" 2>&1 )
}

run_detector "$tmp/current.sh" "$tmp/o1" "$tmp/l1"
run_detector "$tmp/defect.sh" "$tmp/o2" "$tmp/l2"
run_detector "$tmp/defect_nofailclosed.sh" "$tmp/o3" "$tmp/l3"
android() { grep -E '^android=' "$1" | tail -1 | cut -d= -f2; }
# The detector echoes the file list itself, so the marker line is the only honest signal
# that the path reached the unclassified branch rather than merely appearing in the log.
unclass() { grep -q 'unclassified changed file(s)' "$1" && echo yes || echo no; }

a1=$(android "$tmp/o1"); u1=$(unclass "$tmp/l1")
a2=$(android "$tmp/o2"); u2=$(unclass "$tmp/l2")
a3=$(android "$tmp/o3")

echo "changed file: lib/café_widget.dart"
echo "  1 current detector, fail-closed on   android=$a1 unclassified=$u1"
echo "  2 quotePath defect, fail-closed on   android=$a2 unclassified=$u2"
echo "  3 quotePath defect, fail-closed off  android=$a3"

rc=0
if [ "$a1" = true ] && [ "$u1" = no ]; then :; else echo "FAIL 1: the detector did not classify the Dart change as lib/"; rc=1; fi
# Case 2 asserts both halves on purpose. android=true alone would pass for the wrong
# reason: it is true because the path fell through to the unclassified branch, and it
# would still be true if the fail-closed rule were removed and the real ^lib/ match
# started working again. The marker is what says which of the two happened.
if [ "$a2" = true ] && [ "$u2" = yes ]; then :; else echo "FAIL 2: the defect no longer hides the path, so this test proves nothing"; rc=1; fi
if [ "$a3" = false ]; then :; else echo "FAIL 3: the old form no longer skips the builds, so this test proves nothing"; rc=1; fi
[ $rc -eq 0 ] && echo "PASS: classified when read correctly, invisible when quoted, builds skipped when neither guard is there"
exit $rc
