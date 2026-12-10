#!/usr/bin/env bash
# decision_gate.sh - is this change allowed?
#
# This answers "allowed", never "right". The review lanes answer right.
#
# Inputs, all optional except the body:
#   --body <file>     the pull request body
#   --root <dir>      the checkout the register and the owner-only list are read from (default .)
#   --changed <file>  one changed path per line
#
# Output: one RESULT: line, one WHY: line on a refusal. Exit 0 allowed, 1 refused, 2 misuse.
#
# The register is read from the BASE branch on purpose. A gate that read it from the pull
# request's own head could be talked into permission by the change it is judging.

set -uo pipefail

BODY=""; ROOT="."; CHANGED=""
while [ $# -gt 0 ]; do
  case "$1" in
    --body) BODY="${2:-}"; shift 2 ;;
    --root) ROOT="${2:-}"; shift 2 ;;
    --changed) CHANGED="${2:-}"; shift 2 ;;
    *) echo "decision_gate: unknown argument $1" >&2; exit 2 ;;
  esac
done
[ -n "$BODY" ] || { echo "decision_gate: --body is required" >&2; exit 2; }
[ -f "$BODY" ] || { echo "decision_gate: no such body file: $BODY" >&2; exit 2; }

REG="$ROOT/docs/decision-register.md"
LIST="$ROOT/tool/owner-only-paths.txt"

refuse() { printf 'RESULT: %s\nWHY: %s\n' "$1" "$2"; exit 1; }

[ -f "$REG" ] || refuse "UNVERIFIED" "no docs/decision-register.md at this base, so no decision can be cited"

# --- the cited decision -----------------------------------------------------
# Two shapes. D-<n> for entries written after this gate lands; otherwise the entry's own
# heading as it already stands, because the register's rule is that an entry is never edited
# and adding a number to an old heading would be exactly that edit.
decision=$(sed -n 's/^[[:space:]>*-]*Decision:[[:space:]]*//p' "$BODY" | head -1 | sed 's/[[:space:]]*$//')
[ -n "$decision" ] || refuse "UNVERIFIED" "no live decision cited: put 'Decision: <id>' in the body, or ask the decision team and cite the answer"

n=$(awk -v id="$decision" 'index($0, "## " id) == 1 {n++} END {print n + 0}' "$REG")
[ "$n" -eq 0 ] && refuse "UNVERIFIED" "no entry in docs/decision-register.md starts with '## $decision' - cite a live entry's heading"
[ "$n" -gt 1 ] && refuse "UNVERIFIED" "'## $decision' matches $n entries - add the words that tell them apart"

entry=$(awk -v id="$decision" 'index($0, "## " id) == 1 {on=1; next} on && /^## / {exit} on {print}' "$REG")
if grep -qiE 'superseded by D-[0-9]+' <<<"$entry"; then
  refuse "UNVERIFIED" "$decision is marked superseded - cite the entry that replaced it"
fi

# --- owner-only paths -------------------------------------------------------
# A missing list is a normal state, not a failure: the base predates the file, which is true of
# every base older than the pull request that adds it. It is treated as empty and said out loud
# in the result line, so a base without the list is visible rather than silently permissive.
owner_note="none"
if [ -f "$LIST" ]; then
  if [ -n "$CHANGED" ] && [ -f "$CHANGED" ]; then
    hits=""
    while IFS= read -r pat; do
      [ -z "$pat" ] && continue
      case "$pat" in \#*) continue ;; esac
      while IFS= read -r f; do
        [ -z "$f" ] && continue
        # shellcheck disable=SC2254
        case "$f" in $pat) hits="$hits$f"$'\n' ;; esac
      done < "$CHANGED"
    done < "$LIST"
    if [ -n "$hits" ]; then
      owner_note="yes"
      fp=$(sed -n 's/^[[:space:]>*-]*Owner-approval:[[:space:]]*\([0-9a-f]\{12\}\).*/\1/p' "$BODY" | head -1)
      [ -n "$fp" ] || refuse "UNVERIFIED OWNER APPROVAL" "owner-only path touched and no 'Owner-approval: <fingerprint>' in the body (12 hex characters, as the cited entry carries it). Paths: $(tr '\n' ' ' <<<"$hits")"
      grep -qF "$fp" <<<"$entry" || refuse "UNVERIFIED OWNER APPROVAL" "$fp does not appear in $decision - the entry must carry the fingerprint it rests on"
      grep -qiE "^\- \*\*Owner verification:\*\*.*Main confirmed.*$fp.*on [0-9]" <<<"$entry" \
        || refuse "UNVERIFIED OWNER APPROVAL" "$fp has not been verified by Main yet - the entry needs '- **Owner verification:** Main confirmed the message $fp on <date>'"
    fi
  fi
else
  owner_note="list absent on this base"
fi

printf 'RESULT: ALLOWED\n'
printf 'DECISION: %s\n' "$decision"
printf 'OWNER-ONLY PATHS: %s\n' "$owner_note"
exit 0
