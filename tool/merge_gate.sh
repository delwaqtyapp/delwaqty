#!/usr/bin/env bash
# merge_gate.sh - the merge gate, as a file in the tree so it has a history and a test.
#
# What it requires before a merge:
#   1. the required check contexts on the current head;
#   2. at least one verdict comment naming the head that says GO, whose APPROVED BY
#      is not the lane that produced the change;
#   3. for a money-path diff, at least two distinct APPROVED BY values, one of them
#      security reviewer - or, when security produced the change, two distinct lanes
#      one of which is code reviewer, and a printed waiver line;
#   4. no HOLD from a lane that has not since posted a GO of its own naming a later head.
#
# The money-path list is a literal array here on purpose: a rule kept in a file the
# gate does not read is how the charter came to describe a rule nothing enforced.
#
# Usage: tool/merge_gate.sh <pr> --produced-by "<lane>" [--approved-by "<lane>"]
#        tool/merge_gate.sh --self-test
set -uo pipefail

MONEY_PATHS=(
  "supabase/migrations/"
  "supabase/rollback/"
  "supabase/tests/"
  "supabase/harness/"
  "supabase/functions/"
  "tool/apply_migration.py"
  "tool/apply_migration_chain.py"
  "tool/check_migration_numbers.py"
  "tool/check_ledger_two_way.py"
  "scripts/run_rollback.sh"
  "docs/MIGRATION_NUMBERS.md"
)
REQUIRED_CONTEXTS=("Analyze & Format" "Test" "Secret scan" "pgTAP RLS negative tests" "adr-convention" "Harness suites")
SECURITY_LANE="security reviewer"
CODE_LANE="code reviewer"

norm() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -s ' ' | sed 's/^ *//;s/ *$//'; }

is_money() {   # is_money <changed-file>...
  local f p
  for f in "$@"; do
    for p in "${MONEY_PATHS[@]}"; do
      case "$f" in "$p"*) echo "$f"; return 0 ;; esac
    done
  done
  return 1
}

money_paths_hit() {   # prints every changed file that matched
  local f p
  for f in "$@"; do
    for p in "${MONEY_PATHS[@]}"; do
      case "$f" in "$p"*) echo "  $f   (matched $p)"; break ;; esac
    done
  done
}

# --- the logic, over three fixture files -------------------------------------
# pr.json      { "head": "<sha>", "files": ["path", ...] }
# comments.json [{ "lane": "...", "verdict": "GO|HOLD", "head": "<sha>", "at": 1 }]
# checks.json  [{ "name": "...", "status": "completed", "conclusion": "success" }]
gate() {
  local dir=$1 produced=$2 approved=${3:-} carry=${4:-}
  local head; head=$(jq -r .head "$dir/pr.json")
  mapfile -t files < <(jq -r '.files[]' "$dir/pr.json")
  local pnorm; pnorm=$(norm "$produced")
  local fails=0

  # 1. contexts
  local ctx missing=0
  for ctx in "${REQUIRED_CONTEXTS[@]}"; do
    local row; row=$(jq -r --arg n "$ctx" '[.[]|select(.name==$n)]|last|"\(.status)|\(.conclusion)"' "$dir/checks.json")
    case "$row" in
      completed\|success) ;;
      "null|null"|"")
        if [ "$ctx" = "Harness suites" ]; then
          local harness=0 f
          for f in "${files[@]}"; do case "$f" in supabase/*|.github/workflows/harness-suites.yml) harness=1 ;; esac; done
          if [ "$harness" = 0 ]; then echo "NOT APPLICABLE: Harness suites (no supabase path, workflow cannot start)"; continue; fi
        fi
        echo "PENDING: $ctx (MISSING)"; missing=1 ;;
      *) echo "PENDING: $ctx ($row)"; missing=1 ;;
    esac
  done
  [ "$missing" = 0 ] || fails=$((fails+1))

  # 2. verdicts naming the head
  local vhead=${carry:-$head}
  mapfile -t gos < <(jq -r --arg h "$vhead" '.[]|select(.verdict=="GO")|select(.head==$h)|.lane' "$dir/comments.json" | sed '/^$/d')
  local lanes=() l
  for l in "${gos[@]:-}"; do [ -n "$l" ] && lanes+=("$(norm "$l")"); done
  local distinct=() d
  for d in "${lanes[@]:-}"; do [ -n "$d" ] && ! printf '%s\n' "${distinct[@]:-}" | grep -qx "$d" && distinct+=("$d"); done

  local nonproducing=()
  for d in "${distinct[@]:-}"; do [ -n "$d" ] && [ "$d" != "$pnorm" ] && nonproducing+=("$d"); done

  local money=0
  if is_money "${files[@]}" >/dev/null; then money=1; fi

  if [ "$money" = 1 ]; then
    echo "MONEY PATH: this diff touches the money/security list:"
    money_paths_hit "${files[@]}"
    if [ "${#nonproducing[@]}" -lt 2 ]; then
      echo "REFUSED: a money-path change needs two distinct APPROVED BY values, neither the producing lane. Found: ${nonproducing[*]:-none}"
      fails=$((fails+1))
    fi
    if printf '%s\n' "${nonproducing[@]:-}" | grep -qx "$(norm "$SECURITY_LANE")"; then
      :
    elif [ "$pnorm" = "$(norm "$SECURITY_LANE")" ]; then
      if printf '%s\n' "${nonproducing[@]:-}" | grep -qx "$(norm "$CODE_LANE")"; then
        echo "WAIVER: the security lane produced this change, so the security verdict is waived; code reviewer approved instead. Printed so the waiver is on the record."
      else
        echo "REFUSED: security produced this change, so the second lane must be $CODE_LANE. Found: ${nonproducing[*]:-none}"
        fails=$((fails+1))
      fi
    else
      echo "REFUSED: a money-path change needs a GO naming the head with APPROVED BY: $SECURITY_LANE. Found: ${nonproducing[*]:-none}"
      fails=$((fails+1))
    fi
  else
    if [ "${#nonproducing[@]}" -lt 1 ]; then
      echo "REFUSED: no GO naming the head from a lane other than the producing lane ($produced)"
      fails=$((fails+1))
    fi
  fi

  if [ -n "$approved" ]; then
    if printf '%s\n' "${lanes[@]:-}" | grep -qx "$(norm "$approved")"; then :; else
      echo "APPROVER CONTRADICTION: the verdict does not name '$approved'"; fails=$((fails+1))
    fi
  fi

  # 3. sticky HOLDs, per lane
  local hold_lanes
  mapfile -t hold_lanes < <(jq -r '.[]|select(.verdict=="HOLD")|(.lane//"")' "$dir/comments.json" | sed '/^$/d')
  for l in "${hold_lanes[@]:-}"; do
    [ -n "$l" ] || continue
    local at answer
    at=$(jq -r --arg l "$l" '[.[]|select(.verdict=="HOLD")|select(.lane==$l)|.at]|max' "$dir/comments.json")
    answer=$(jq -r --arg l "$l" --argjson at "$at" '[.[]|select(.verdict=="GO")|select(.lane==$l)|select(.at>$at)]|length' "$dir/comments.json")
    if [ "${answer:-0}" = 0 ]; then
      echo "REFUSED: $l posted a HOLD and has not posted a GO since. Another lane's GO does not answer it."
      fails=$((fails+1))
    fi
  done
  local unnamed
  unnamed=$(jq -r '[.[]|select(.verdict=="HOLD")|select((.lane//"")=="")]|length' "$dir/comments.json")
  if [ "${unnamed:-0}" != 0 ]; then
    echo "REFUSED: a HOLD carries no lane, so it cannot be answered. Ask the holder to name itself in APPROVED BY."
    fails=$((fails+1))
  fi

  if [ "$fails" -gt 0 ]; then echo "NOT MERGEABLE: $fails refusal(s)"; return 2; fi
  echo "GATE PASS"
  return 0
}

# --- self-test ----------------------------------------------------------------
self_test() {
  local tmp rc=0 pass=0 failn=0
  tmp=$(mktemp -d)
  mkdir -p "$tmp"
  local head="1111111111111111111111111111111111111111"
  local other="2222222222222222222222222222222222222222"
  printf '%s' "{\"head\":\"$head\",\"files\":[\"supabase/migrations/1257_x.sql\"]}" > "$tmp/money_pr.json"
  printf '%s' "{\"head\":\"$head\",\"files\":[\"lib/features/x/y.dart\"]}" > "$tmp/code_pr.json"
  printf '%s' '[{"name":"Analyze & Format","status":"completed","conclusion":"success"},{"name":"Test","status":"completed","conclusion":"success"},{"name":"Secret scan","status":"completed","conclusion":"success"},{"name":"pgTAP RLS negative tests","status":"completed","conclusion":"success"},{"name":"adr-convention","status":"completed","conclusion":"success"},{"name":"Harness suites","status":"completed","conclusion":"success"}]' > "$tmp/checks_ok.json"
  printf '%s' '[]' > "$tmp/checks_missing.json"

  run_case() { # name expected_rc dir produced approved comments
    local name=$1 want=$2 dir=$3 produced=$4 approved=$5 comments=$6 checksf=${7:-}
    cp "$dir/pr.json" "$tmp/case_pr.json"
    printf '%s' "$comments" > "$tmp/case_comments.json"
    if [ -n "$checksf" ]; then cp "$checksf" "$tmp/case_checks.json"; else cp "$dir/checks.json" "$tmp/case_checks.json"; fi
    local d2; d2=$(mktemp -d); cp "$tmp/case_pr.json" "$d2/pr.json"; cp "$tmp/case_comments.json" "$d2/comments.json"; cp "$tmp/case_checks.json" "$d2/checks.json"
    local out got
    out=$(gate "$d2" "$produced" "$approved" 2>&1); got=$?
    if [ "$got" = "$want" ]; then pass=$((pass+1)); echo "PASS  $name (exit $got)"; else failn=$((failn+1)); echo "FAIL  $name (exit $got, wanted $want)"; fi
    printf '%s\n' "$out" | sed 's/^/      /'
    rm -rf "$d2"
  }
  mkd() { local d=$1; mkdir -p "$d"; cp "$tmp/$2" "$d/pr.json"; cp "$tmp/checks_ok.json" "$d/checks.json"; }

  local dm dc
  dm=$(mktemp -d); mkd "$dm" money_pr.json
  dc=$(mktemp -d); mkd "$dc" code_pr.json

  run_case "a money PR with only a code GO" 2 "$dm" "CI lane" "" \
    "[{\"lane\":\"code reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":2}]"
  run_case "b money PR with security and code GOs" 0 "$dm" "CI lane" "" \
    "[{\"lane\":\"code reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":2},{\"lane\":\"security reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":3}]"
  run_case "c non-money PR with one code GO" 0 "$dc" "CI lane" "" \
    "[{\"lane\":\"code reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":2}]"
  run_case "d security HOLD answered by a code GO" 2 "$dm" "CI lane" "" \
    "[{\"lane\":\"security reviewer\",\"verdict\":\"HOLD\",\"head\":\"$head\",\"at\":1},{\"lane\":\"code reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":2}]"
  run_case "e security HOLD answered by a security GO" 0 "$dm" "CI lane" "" \
    "[{\"lane\":\"security reviewer\",\"verdict\":\"HOLD\",\"head\":\"$head\",\"at\":1},{\"lane\":\"code reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":2},{\"lane\":\"security reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":3}]"
  run_case "f verdict naming another head" 2 "$dm" "CI lane" "" \
    "[{\"lane\":\"security reviewer\",\"verdict\":\"GO\",\"head\":\"$other\",\"at\":3},{\"lane\":\"code reviewer\",\"verdict\":\"GO\",\"head\":\"$other\",\"at\":2}]"
  run_case "g HOLD with no lane" 2 "$dm" "CI lane" "" \
    "[{\"lane\":\"\",\"verdict\":\"HOLD\",\"head\":\"$head\",\"at\":1},{\"lane\":\"security reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":3},{\"lane\":\"code reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":2}]"
  run_case "h security produced the change, code + third lane approve" 0 "$dm" "security reviewer" "" \
    "[{\"lane\":\"code reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":2},{\"lane\":\"migration keeper\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":3}]"
  run_case "i security produced, only one other lane" 2 "$dm" "security reviewer" "" \
    "[{\"lane\":\"code reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":2}]"
  run_case "j 1256 as it actually merged: one code GO on a money diff" 2 "$dm" "CI lane" "" \
    "[{\"lane\":\"code reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":2}]"
  run_case "k missing contexts" 2 "$dm" "CI lane" "" \
    "[{\"lane\":\"code reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":2},{\"lane\":\"security reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":3}]" \
    "$tmp/checks_missing.json"

  rm -rf "$tmp" "$dm" "$dc"
  echo "self-test: $pass passed, $failn failed"
  [ "$failn" = 0 ]
}

if [ "${1:-}" = "--self-test" ]; then self_test; exit $?; fi
echo "merge_gate.sh: live mode is not wired yet (fixtures only)" >&2
exit 9
