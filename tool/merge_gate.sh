#!/usr/bin/env bash
# merge_gate.sh - the merge gate, as a file in the tree so it has a history and a test.
#
# What it requires before a merge:
#   1. the required check contexts on the current head, each from the Actions app;
#   2. at least one verdict comment naming the head that says GO, whose APPROVED BY
#      is not the lane that produced the change;
#   3. for a money-path diff, at least two distinct APPROVED BY values, one of them
#      security reviewer - or, when security produced the change, two distinct lanes
#      one of which is code reviewer, and a printed waiver line;
#   4. no HOLD from a lane that has not since posted a GO of its own.
#
# The money-path list is a literal array here on purpose: a rule kept in a file the
# gate does not read is how the charter came to describe a rule nothing enforced.
#
# Two ways in, one logic path. `--pr N` reads the API and writes the same three
# fixture files the self-test writes, then runs gate(). That is deliberate: the
# cases below exercise the code that runs in CI, not a copy of it.
#
# Usage: tool/merge_gate.sh <pr> --produced-by "<lane>" [--approved-by "<lane>"]
#        tool/merge_gate.sh --pr N --repo owner/name
#        tool/merge_gate.sh --self-test [--mutants]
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
VERDICT_LOGIN=${VERDICT_LOGIN:-delwaqtyapp}
# MUTANT is only ever set by --mutants: each value removes one rule so the suite can
# be shown to go red without it. A rule whose test has never been red is untested.
MUTANT=${MUTANT:-none}

norm() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -s ' ' | sed 's/^ *//;s/ *$//'; }

money_paths_hit() {   # prints every changed file that matched the money list
  local f p
  for f in "$@"; do
    for p in "${MONEY_PATHS[@]}"; do
      case "$f" in "$p"*) echo "  $f   (matched $p)"; break ;; esac
    done
  done
}

is_money() { money_paths_hit "$@" | grep -q .; }

# --- the logic, over three fixture files -------------------------------------
# pr.json      { "head": "<sha>", "files": ["path", ...] }
# comments.json [{ "lane": "...", "produced": "...", "verdict": "GO|HOLD", "head": "<sha>", "at": 1 }]
# checks.json  [{ "name": "...", "status": "completed", "conclusion": "success", "app": "github-actions" }]
gate() {
  local dir=$1 produced=$2 approved=${3:-} carry=${4:-}
  local head; head=$(jq -r .head "$dir/pr.json")
  mapfile -t files < <(jq -r '.files[]' "$dir/pr.json")
  local pnorm; pnorm=$(norm "$produced")
  local fails=0

  # 1. contexts, by exact name or by name plus a matrix suffix, from Actions only
  local ctx missing=0
  for ctx in "${REQUIRED_CONTEXTS[@]}"; do
    local row st cc app
    row=$(jq -r --arg n "$ctx" '[.[]|select(.name==$n or (.name|startswith($n+" ")))]|sort_by(.completed_at//"")|last|"\(.status // "MISSING")|\(.conclusion // "-")|\(.app // "-")"' "$dir/checks.json")
    st=${row%%|*}; cc=${row#*|}; cc=${cc%%|*}; app=${row##*|}
    if [ "$app" != "-" ] && [ "$app" != "github-actions" ]; then
      echo "REFUSED: the required context '$ctx' comes from app '$app', not Actions, so it does not count"
      fails=$((fails+1)); continue
    fi
    case "$st|$cc" in
      completed\|success) ;;
      MISSING\|-)
        if [ "$ctx" = "Harness suites" ]; then
          local harness=0 f
          for f in "${files[@]}"; do case "$f" in supabase/*|.github/workflows/harness-suites.yml) harness=1 ;; esac; done
          if [ "$harness" = 0 ]; then echo "NOT APPLICABLE: Harness suites (no supabase path, workflow cannot start)"; continue; fi
        fi
        echo "PENDING: $ctx (MISSING)"; missing=1 ;;
      *) echo "PENDING: $ctx ($st|$cc)"; missing=1 ;;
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
  if [ "$MUTANT" != "no_money_paths" ] && is_money "${files[@]}"; then money=1; fi

  if [ "$money" = 1 ]; then
    echo "MONEY PATH: this diff touches the money/security list:"
    money_paths_hit "${files[@]}"
    if [ "${#nonproducing[@]}" -lt 2 ]; then
      echo "REFUSED: a money-path change needs two distinct APPROVED BY values, neither the producing lane. Found: ${nonproducing[*]:-none}"
      fails=$((fails+1))
    fi
    if [ "$MUTANT" = "no_security" ]; then
      :
    elif printf '%s\n' "${nonproducing[@]:-}" | grep -qx "$(norm "$SECURITY_LANE")"; then
      :
    elif [ "$pnorm" = "$(norm "$SECURITY_LANE")" ]; then
      [ "$MUTANT" = "no_waiver_line" ] || echo "WAIVER: the security lane produced this change, so the security verdict is waived; code reviewer approved instead. Printed so the waiver is on the record."
      if printf '%s\n' "${nonproducing[@]:-}" | grep -qx "$(norm "$CODE_LANE")"; then
        :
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
  if [ "$MUTANT" != "no_sticky_hold" ]; then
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
  fi

  if [ "$fails" -gt 0 ]; then echo "NOT MERGEABLE: $fails refusal(s)"; return 2; fi
  echo "GATE PASS"
  return 0
}

# --- self-test ----------------------------------------------------------------
self_test() {
  local tmp pass=0 failn=0
  tmp=$(mktemp -d)
  local head="1111111111111111111111111111111111111111"
  local other="2222222222222222222222222222222222222222"
  printf '%s' "{\"head\":\"$head\",\"files\":[\"supabase/migrations/1257_x.sql\"]}" > "$tmp/money_pr.json"
  printf '%s' "{\"head\":\"$head\",\"files\":[\"lib/features/x/y.dart\"]}" > "$tmp/code_pr.json"
  printf '%s' '[{"name":"Analyze & Format","status":"completed","conclusion":"success"},{"name":"Test","status":"completed","conclusion":"success"},{"name":"Secret scan","status":"completed","conclusion":"success"},{"name":"pgTAP RLS negative tests","status":"completed","conclusion":"success"},{"name":"adr-convention","status":"completed","conclusion":"success"},{"name":"Harness suites","status":"completed","conclusion":"success"}]' > "$tmp/checks_ok.json"
  printf '%s' '[]' > "$tmp/checks_missing.json"
  printf '%s' '[{"name":"Analyze & Format","status":"completed","conclusion":"success"},{"name":"Test","status":"completed","conclusion":"success"},{"name":"Secret scan","status":"completed","conclusion":"success"},{"name":"pgTAP RLS negative tests","status":"completed","conclusion":"success"},{"name":"adr-convention","status":"completed","conclusion":"success"},{"name":"Harness suites","status":"completed","conclusion":"success","app":"some-other-app"}]' > "$tmp/checks_foreign.json"

  # run_case <name> <want-exit> <dir> <produced> <approved> <comments-json> [checks-file] [must-contain]
  run_case() {
    local name=$1 want=$2 dir=$3 produced=$4 approved=$5 comments=$6 checksf=${7:-} wanttext=${8:-}
    local d2 out got
    d2=$(mktemp -d)
    cp "$dir/pr.json" "$d2/pr.json"
    printf '%s' "$comments" > "$d2/comments.json"
    if [ -n "$checksf" ]; then cp "$checksf" "$d2/checks.json"; else cp "$dir/checks.json" "$d2/checks.json"; fi
    out=$(gate "$d2" "$produced" "$approved" 2>&1); got=$?
    local ok=1
    [ "$got" = "$want" ] || ok=0
    if [ -n "$wanttext" ] && ! printf '%s' "$out" | grep -qF -- "$wanttext"; then ok=0; fi
    if [ "$ok" = 1 ]; then pass=$((pass+1)); echo "PASS  $name (exit $got)"; else failn=$((failn+1)); echo "FAIL  $name (exit $got, wanted $want${wanttext:+, output containing: $wanttext})"; fi
    printf '%s\n' "$out" | sed 's/^/      /'
    rm -rf "$d2"
  }
  mkd() { local d=$1; mkdir -p "$d"; cp "$tmp/$2" "$d/pr.json"; cp "$tmp/checks_ok.json" "$d/checks.json"; }

  local dm dc
  dm=$(mktemp -d); mkd "$dm" money_pr.json
  dc=$(mktemp -d); mkd "$dc" code_pr.json

  run_case "a money PR with only a code GO" 2 "$dm" "CI lane" "" \
    "[{\"lane\":\"code reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":2}]" "" \
    "needs two distinct APPROVED BY values"
  run_case "b money PR with security and code GOs" 0 "$dm" "CI lane" "" \
    "[{\"lane\":\"code reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":2},{\"lane\":\"security reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":3}]" "" \
    "GATE PASS"
  run_case "c non-money PR with one code GO" 0 "$dc" "CI lane" "" \
    "[{\"lane\":\"code reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":2}]" "" \
    "GATE PASS"
  run_case "d security HOLD answered by a code GO" 2 "$dm" "CI lane" "" \
    "[{\"lane\":\"security reviewer\",\"verdict\":\"HOLD\",\"head\":\"$head\",\"at\":1},{\"lane\":\"code reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":2}]" "" \
    "posted a HOLD and has not posted a GO since"
  run_case "e security HOLD answered by a security GO" 0 "$dm" "CI lane" "" \
    "[{\"lane\":\"security reviewer\",\"verdict\":\"HOLD\",\"head\":\"$head\",\"at\":1},{\"lane\":\"code reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":2},{\"lane\":\"security reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":3}]" "" \
    "GATE PASS"
  run_case "f verdict naming another head" 2 "$dc" "CI lane" "" \
    "[{\"lane\":\"security reviewer\",\"verdict\":\"GO\",\"head\":\"$other\",\"at\":3},{\"lane\":\"code reviewer\",\"verdict\":\"GO\",\"head\":\"$other\",\"at\":2}]" "" \
    "no GO naming the head from a lane other than the producing lane"
  run_case "g HOLD with no lane" 2 "$dm" "CI lane" "" \
    "[{\"lane\":\"\",\"verdict\":\"HOLD\",\"head\":\"$head\",\"at\":1},{\"lane\":\"security reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":3},{\"lane\":\"code reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":2}]" "" \
    "a HOLD carries no lane"
  run_case "h security produced the change, code + third lane approve" 0 "$dm" "security reviewer" "" \
    "[{\"lane\":\"code reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":2},{\"lane\":\"migration keeper\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":3}]" "" \
    "WAIVER: the security lane produced this change"
  run_case "i security produced, only one other lane" 2 "$dm" "security reviewer" "" \
    "[{\"lane\":\"code reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":2}]" "" \
    "needs two distinct APPROVED BY values"
  run_case "j 1256 as it actually merged: one code GO on a money diff" 2 "$dm" "CI lane" "" \
    "[{\"lane\":\"code reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":2}]" "" \
    "matched supabase/migrations/"
  run_case "k missing contexts" 2 "$dm" "CI lane" "" \
    "[{\"lane\":\"code reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":2},{\"lane\":\"security reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":3}]" \
    "$tmp/checks_missing.json" "PENDING: Test (MISSING)"
  run_case "l money PR with two lanes and no security verdict" 2 "$dm" "CI lane" "" \
    "[{\"lane\":\"code reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":2},{\"lane\":\"migration keeper\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":3}]" "" \
    "APPROVED BY: security reviewer"
  run_case "m required context from another app" 2 "$dm" "CI lane" "" \
    "[{\"lane\":\"code reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":2},{\"lane\":\"security reviewer\",\"verdict\":\"GO\",\"head\":\"$head\",\"at\":3}]" \
    "$tmp/checks_foreign.json" "comes from app 'some-other-app'"

  rm -rf "$tmp" "$dm" "$dc"
  echo "self-test: $pass passed, $failn failed"
  [ "$failn" = 0 ]
}

# --- mutation driver ----------------------------------------------------------
# Each mutant removes exactly one rule. The driver requires the named cases to go
# red, so a suite that passes for the wrong reason shows up as a missing red.
mutations() {
  local rc=0
  mutate() { # mutant, expected-red case prefix...
    local m=$1; shift
    local out
    out=$(MUTANT="$m" self_test 2>&1)
    local reds; reds=$(printf '%s\n' "$out" | grep -c '^FAIL')
    echo "=== MUTANT $m -> $reds case(s) red"
    printf '%s\n' "$out" | grep -E '^(FAIL|self-test)'
    local want
    for want in "$@"; do
      if printf '%s\n' "$out" | grep -q "^FAIL  $want"; then
        echo "    OK: case $want went red without the rule"
      else
        echo "    BAD: case $want stayed green without the rule - the test proves nothing"
        rc=1
      fi
    done
    if [ "$reds" = 0 ]; then echo "    BAD: nothing went red at all"; rc=1; fi
  }
  mutate no_security l
  mutate no_sticky_hold d
  mutate no_waiver_line h
  mutate no_money_paths a
  mutate no_money_paths j
  echo "mutations: $([ "$rc" = 0 ] && echo 'every rule has a red case' || echo 'A RULE HAS NO RED CASE')"
  return $rc
}

# --- live mode ---------------------------------------------------------------
# Reads the API and writes the same three fixture files the self-test writes, so
# the code that runs in CI is the code the cases above exercise.
api() { curl -sS -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" "$@"; }

live() {
  local n=$1 repo=$2 dir; dir=$(mktemp -d)
  : "${TOKEN:?live mode needs GITHUB_TOKEN}"
  local api="https://api.github.com/repos/$repo"
  local pr; pr=$(api "$api/pulls/$n") || return 3
  local head; head=$(printf '%s' "$pr" | jq -r .head.sha)
  local mergeable; mergeable=$(printf '%s' "$pr" | jq -r '.mergeable')
  [ -n "$head" ] && [ "$head" != null ] || { echo "REFUSED: could not read the head of #$n"; return 3; }

  local files=() page=1 chunk
  while :; do
    chunk=$(api "$api/pulls/$n/files?per_page=100&page=$page" | jq -r '.[].filename')
    [ -n "$chunk" ] || break
    mapfile -t -O "${#files[@]}" files < <(printf '%s\n' "$chunk")
    [ "$(printf '%s\n' "$chunk" | wc -l)" -lt 100 ] && break
    page=$((page+1)); [ "$page" -gt 30 ] && break
  done
  jq -n --arg h "$head" --argjson m "${mergeable:-null}" '{head:$h, mergeable:$m, files:($ARGS.positional)}' --args -- "${files[@]}" > "$dir/pr.json"

  api "$api/issues/$n/comments?per_page=100" | jq --arg login "$VERDICT_LOGIN" '
    [ .[] | select(.user.login == $login) | (.body) as $b |
      { lane: (try ($b|capture("(?m)^APPROVED BY:[ ]*(?<a>.+)$").a) catch ""),
        produced: (try ($b|capture("(?m)^PRODUCED BY:[ ]*(?<a>.+)$").a) catch ""),
        verdict: (if ($b|test("(?mi)^\\s*[*_>\\s-]*(VERDICT:\\s*HOLD|HOLD:|BLOCKING\\b)")) or ($b|test("(?i)(must not merge|do not merge)")) then "HOLD"
                  elif ($b|test("(?m)^\\s*\\**\\s*(GO\\b|VERDICT:\\s*GO)")) then "GO" else "OTHER" end),
        head: (try ($b|capture("(?m)^HEAD:[ ]*(?<h>[0-9a-f]{40})").h) catch ((($b|scan("[0-9a-f]{40}"))|first)//"")),
        at: (.created_at|fromdateiso8601) } ]
    | map(select(.verdict != "OTHER"))' > "$dir/comments.json"

  api "$api/commits/$head/check-runs?per_page=100" | jq '[.check_runs[] | {name, status, conclusion, completed_at, app: (.app.slug // "none")}]' > "$dir/checks.json"

  local produced
  produced=$(jq -r '[.[]|select(.verdict=="GO")|.produced]|map(select(.!=""))|unique|join(" | ")' "$dir/comments.json")
  echo "head: $head"
  echo "produced by (from the verdicts): ${produced:-not stated}"
  if [ -z "$produced" ]; then
    echo "REFUSED: no GO verdict states PRODUCED BY, so the gate cannot tell whether the approving lane produced the change"
    echo "NOT MERGEABLE: 1 refusal(s)"; return 2
  fi
  case "$produced" in *" | "*) echo "REFUSED: the GO verdicts disagree about PRODUCED BY: $produced"; echo "NOT MERGEABLE: 1 refusal(s)"; return 2 ;; esac
  if [ "${mergeable:-null}" = "false" ]; then echo "REFUSED: GitHub reports the PR as not mergeable"; echo "NOT MERGEABLE: 1 refusal(s)"; return 2; fi

  local rc; gate "$dir" "$produced"; rc=$?
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    { echo "## merge gate: #$n at \`$head\`"; echo '```'; gate "$dir" "$produced" 2>&1; echo '```'; } >> "$GITHUB_STEP_SUMMARY"
  fi
  rm -rf "$dir"
  return $rc
}

case "${1:-}" in
  --self-test)
    if [ "${2:-}" = "--mutants" ]; then mutations; exit $?; fi
    self_test; exit $? ;;
  --pr)
    shift; PRN=$1; shift; REPO=${GITHUB_REPOSITORY:-}
    while [ $# -gt 0 ]; do case "$1" in --repo) REPO=$2; shift 2 ;; *) shift ;; esac; done
    live "$PRN" "$REPO"; exit $? ;;
  "")
    echo "usage: merge_gate.sh <pr> --produced-by <lane> | --pr N --repo owner/name | --self-test [--mutants]" >&2; exit 2 ;;
  *)
    echo "merge_gate.sh: the merge-side mode (positional PR) is not wired yet; use --pr N or --self-test" >&2; exit 9 ;;
esac
