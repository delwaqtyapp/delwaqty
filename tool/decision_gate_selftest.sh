#!/usr/bin/env bash
# decision_gate_selftest.sh - the gate's own cases, run before the gate judges anything.
#
# A check whose first real run is against a live pull request fails in a way that looks like a
# broken PR rather than a broken check. So the gate proves itself first, on fixtures, every run.
#
# Each case names what it is testing and the RESULT line it must produce. The missing-list case
# is here because the very first base this gate ever runs against predates the file.

set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GATE="$HERE/decision_gate.sh"
[ -x "$GATE" ] || { echo "selftest: $GATE is not executable" >&2; exit 2; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
pass=0; fail=0

# --- fixtures ---------------------------------------------------------------
mkdir -p "$TMP/base/docs" "$TMP/base/tool"
cat > "$TMP/base/docs/decision-register.md" <<'REG'
# Decision register

## 10 Dec 09:00. The decision team decides the work
- **Decision:** test fixture.
- **Owner verification:** Main confirmed the message `37e408ce43aa` on 10 Dec 2026.

---

## 9 Dec 20:04. A gap with no decider
- **Decision:** test fixture.

---

## D-13. An old ruling, replaced
- **Decision:** test fixture.
- **Superseded by D-12:** replaced.

---

## D-14. A claim with an id and no verification
- **Decision:** test fixture.
- **Owner-approval:** `deadbeef1234`

---

## 6 Dec 15:53. One of three
- **Decision:** test fixture.

---

## 6 Dec 15:53. Two of three
- **Decision:** test fixture.
REG
cat > "$TMP/base/tool/owner-only-paths.txt" <<'LIST'
# fixture
supabase/migrations/*wallet*
LIST
mkdir -p "$TMP/nolist/docs"
cp "$TMP/base/docs/decision-register.md" "$TMP/nolist/docs/"

printf 'supabase/migrations/1296_wallet_x.sql\n' > "$TMP/changed-owner.txt"
printf 'lib/x.dart\n'                     > "$TMP/changed-code.txt"

body() { printf '%s\n' "$1" > "$TMP/body.txt"; printf '%s' "$TMP/body.txt"; }

# --- cases ------------------------------------------------------------------
case_run() { # name, expected RESULT, root, body text, changed file
  local name="$1" want="$2" root="$3" text="$4" changed="$5" b out got
  b=$(body "$text")
  out=$(bash "$GATE" --body "$b" --root "$root" --changed "$TMP/$changed" 2>&1)
  got=$(printf '%s' "$out" | sed -n 's/^RESULT: //p' | head -1)
  if [ "$got" = "$want" ]; then
    pass=$((pass + 1)); printf 'PASS  %s\n' "$name"
  else
    fail=$((fail + 1)); printf 'FAIL  %s\n      want %s, got %s\n' "$name" "$want" "${got:-<none>}"
    printf '%s\n' "$out" | sed 's/^/      /'
  fi
}

W='Decision: 10 Dec 09:00. The decision team decides the work'
case_run "no decision cited"                  "UNVERIFIED"                 "$TMP/base" ""                                   changed-code.txt
case_run "a live heading is cited"            "ALLOWED"                    "$TMP/base" "$W"                                 changed-code.txt
case_run "a heading prefix matching 2 entries" "UNVERIFIED"                "$TMP/base" "Decision: 6 Dec 15:53"             changed-code.txt
case_run "an id that is not on the register"  "UNVERIFIED"                 "$TMP/base" "Decision: D-999"                     changed-code.txt
case_run "a superseded entry"                 "UNVERIFIED"                 "$TMP/base" "Decision: D-13"                      changed-code.txt
case_run "a gap entry with no decider"        "ALLOWED"                    "$TMP/base" "Decision: 9 Dec 20:04. A gap with no decider" changed-code.txt
case_run "owner path, verified fingerprint"   "ALLOWED"                    "$TMP/base" "$W
Owner-approval: 37e408ce43aa"                                                                                                     changed-owner.txt
case_run "owner path, wrong fingerprint"      "UNVERIFIED OWNER APPROVAL"  "$TMP/base" "$W
Owner-approval: deadbeef9999"                                                                                                     changed-owner.txt
case_run "owner path, no approval"            "UNVERIFIED OWNER APPROVAL"  "$TMP/base" "$W"                                 changed-owner.txt
case_run "owner path, entry not verified"     "UNVERIFIED OWNER APPROVAL"  "$TMP/base" "Decision: D-14
Owner-approval: deadbeef1234"                                                                                                     changed-owner.txt
case_run "no owner-only list on this base"    "ALLOWED"                    "$TMP/nolist" "$W"                               changed-owner.txt

# The missing-list case must also say so, rather than being silently permissive.
b=$(body "$W")
if bash "$GATE" --body "$b" --root "$TMP/nolist" --changed "$TMP/changed-owner.txt" 2>&1 | grep -q 'OWNER-ONLY PATHS: list absent'; then
  pass=$((pass + 1)); printf 'PASS  missing list is named in the result\n'
else
  fail=$((fail + 1)); printf 'FAIL  missing list is named in the result\n'
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
