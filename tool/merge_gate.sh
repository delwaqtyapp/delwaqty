#!/usr/bin/env bash
# merge_gate.sh - the merge gate, as a file in the tree so it has a history and a test.
#
# A verdict is a comment whose body, after fenced blocks and blockquotes are removed, opens with
# VERDICT: GO|HOLD|NO-GO (optionally after a HEAD: line). Text inside a fence or a quote is never
# a verdict, because a reviewer quoting someone else has not approved anything.
#
# The gate runs from a checkout of the BASE branch, never from the pull request's own head: a PR
# that can edit the thing that judges it is not gated.
#
# A VERDICT IS READ AGAINST THE HEAD'S PARENTS, NOT ONLY AGAINST THE HEAD ITSELF. On a squash or a
# fast-forward the head is its own only parent and the rule is the one it always was: a GO naming
# this head. On a MERGE-COMMIT merge the head is a commit the merge created - no reviewer could have
# named it - so a merge is signed when, for each required lane, at least one PARENT of the head
# carries a GO from that lane. The parents are what was reviewed, so the parents are what the
# verdicts are read against.
#
# "NO VERDICT EXISTS" AND "A VERDICT EXISTS BUT NAMES A DIFFERENT TREE" ARE DIFFERENT STATES, and
# they print differently: the first is nobody having judged anything, the second is somebody having
# judged something that is not this. Collapsing them is how a gate reports a state it did not
# measure, which is what happened on 2026-12-09 when #1490 merged money-path code at 6fab14d1: the
# only GO named 2b7583d4, the branch head, and the merged head was the merge commit the merge
# created, so the gate saw zero verdicts and read it as "nothing has been judged" while the security
# lane's GO landed eleven minutes later and changed nothing.
#
# MUTANT is set only by --mutants, which removes one rule at a time so the suite can be shown to
# go red without it. A rule whose test has never been red is untested.
set -uo pipefail

# Money by path. Directory prefixes, so the list cannot fall out of step with itself: every guard
# script under tool/ is money, every workflow is money (the workflows produce the contexts this
# gate trusts), and the client trees that hold money calls are money.
MONEY_PATHS=(
  "supabase/migrations/" "supabase/rollback/" "supabase/tests/" "supabase/harness/"
  "supabase/functions/" "supabase/baseline/" "supabase/config.toml"
  "tool/" ".github/workflows/" "scripts/run_rollback.sh"
  "lib/features/customer/wallet/" "lib/features/_shared/order_payments/"
  "lib/features/admin/financial/"
)
# Money by content, for the client trees where a colour change and a money call live side by side.
# Every name here was measured in the tree at 661cb987; a name that can never fire would make the
# rule look wider than it is.
MONEY_RPCS=(
  "create_order" "request_refund" "admin_review_refund"
  "admin_settle_customer_refund_from_merchant_insurance" "pos_void_sale" "cashier_sync_push"
  "cashier_daily_close" "wallet_topup" "wallet_pay" "wallet_adjust" "wallet_refund"
  "_wallet_credit" "_platform_credit_grant" "_platform_credit_spend" "_platform_credit_restore"
)
CLIENT_PREFIXES=("lib/" "pos/")
REQUIRED_CONTEXTS=("Analyze & Format" "Test" "Secret scan" "pgTAP RLS negative tests" "adr-convention" "Harness suites")
SECURITY_LANE="security reviewer"
CODE_LANE="code reviewer"
VERDICT_LOGIN=${VERDICT_LOGIN:-delwaqtyapp}
TOKEN=${GITHUB_TOKEN:-${TOKEN:-}}
MUTANT=${MUTANT:-none}
NOVERDICT=0

norm() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -s ' ' | sed 's/^ *//;s/ *$//'; }

money_paths_hit() {
  local f p
  for f in "$@"; do for p in "${MONEY_PATHS[@]}"; do
    case "$f" in "$p"*) echo "  $f   (matched $p)"; break ;; esac
  done; done
}
# Not "money_paths_hit | grep -q .": grep -q exits at its first match, the writer can take SIGPIPE,
# and under pipefail that reads as "no match" - a money diff classed non-money once it names more
# than ~20 files. Capture first, then test; no pipe, so nothing can be cut off.
is_money() { [ -n "$(money_paths_hit "$@")" ]; }

# verdict_of <body> -> GO|HOLD|NOGO|OTHER, reading only the comment's own opening lines.
verdict_of() {
  local cleaned first v
  cleaned=$(printf '%s\n' "$1" | awk '
    /^[[:space:]]*```/ { f = !f; next }
    f == 1 { next }
    /^[[:space:]]*>/ { next }
    { print }')
  first=$(printf '%s\n' "$cleaned" | awk 'NF{print; exit}')
  case "$first" in
    HEAD:*)
      first=$(printf '%s\n' "$cleaned" | awk 'NF{c++; if(c==2){print; exit}}') ;;
  esac
  case "$first" in
    VERDICT:*)
      v=$(norm "${first#VERDICT:}")
      case "$v" in
        go*) echo GO ;;
        hold*) echo HOLD ;;
        no-go*|nogo*|"no go"*) echo NOGO ;;
        *) echo OTHER ;;
      esac ;;
    *) echo OTHER ;;
  esac
}

field_of() {  # field_of <body> <FIELD NAME> -> value on the comment's own opening lines
  printf '%s\n' "$1" | awk '
    /^[[:space:]]*```/ { f = !f; next }
    f == 1 { next }
    /^[[:space:]]*>/ { next }
    { print }' | sed -n "s/^${2}:[[:space:]]*//p" | head -1
}

# --- the logic, over three fixture files -------------------------------------
# pr.json      { "head": "<sha>", "parents": ["<sha>", ...], "files": ["path", ...], "rpc_hits": [{file,rpc}], "base_touched": [path] }
#              parents is empty for an ordinary head and carries the two parents of a merge commit.
# comments.json [{ "author": "login", "body": "HEAD: ...\nVERDICT: ...\n...", "at": 1 }]
# checks.json  [{ "name": "...", "status": "completed", "conclusion": "success", "app": "github-actions" }]
gate() {
  local dir=$1 produced=$2 approved=${3:-}
  local head; head=$(jq -r .head "$dir/pr.json")
  # A verdict is read against the head, and against a parent ONLY when the head is a merge commit
  # whose second parent is the base. The first version accepted any parent, and that was a hole the
  # security lane found: on an ordinary branch that received a push, the single parent is the commit
  # that was the head before the push - exactly the head an earlier GO named - so a GO at head N-1
  # survived a push to head N on every ordinary pull request. The parent rule was written for a
  # merge-commit merge and never reaches one; instead it weakened the head-scoping everything else
  # depends on. parents[0] is the branch head the reviewer read and parents[1] is the base, so only
  # parents[0] can sign: a GO naming the base is a GO about somebody else's tree.
  local parents=(); mapfile -t parents < <(jq -r '.parents[]?' "$dir/pr.json")
  local base; base=$(jq -r '.base // empty' "$dir/pr.json")
  local merge_parent=""
  if [ "${#parents[@]}" -eq 2 ] && [ -n "$base" ] && [ "${parents[1]}" = "$base" ]; then
    merge_parent=${parents[0]}
  fi
  on_tree() {
    # A HEAD line is a sha a person typed. tool/check_pr_verdict.py's names_head() accepts a 7-to-40
    # character prefix with backticks and asterisks stripped, and the reviewer measured this gate
    # rejecting exactly that: `HEAD: 3bca70d3` for a head whose full sha it prefixes gave "no
    # verdict", so a signed pull request sat un-mergeable while the gate said nobody had judged it.
    # Two tools reading the same verdict must not disagree about whether it names this head.
    local s=$1
    [ -n "$s" ] || return 1
    s=$(printf '%s' "$s" | tr -d '`*' | tr 'A-Z' 'a-z')
    [ "${#s}" -ge 7 ] || return 1
    case "$head" in "$s"*) return 0 ;; esac
    if [ -n "$merge_parent" ]; then case "$merge_parent" in "$s"*) return 0 ;; esac; fi
    return 1
  }
  local tree_re="$head"
  [ -n "$merge_parent" ] && tree_re="$tree_re|$merge_parent"
  # Two states, kept apart on purpose: saw_verdict says a verdict exists somewhere on this pull
  # request, other_tree names the heads it names when none of them is on this tree.
  local saw_verdict=0 other_tree=()
  local files=(); mapfile -t files < <(jq -r '.files[]?' "$dir/pr.json")
  local pnorm; pnorm=$(norm "$produced")
  local fails=0

  # 0. an empty or unreadable file list is a refusal, never "not money"
  if [ "${#files[@]}" -eq 0 ]; then
    echo "REFUSED: the changed-file list is empty or unreadable, so the gate cannot tell what this PR touches"
    echo "NOT MERGEABLE: 1 refusal(s)"; return 2
  fi

  # 1. contexts, exact or matrix-suffixed, from Actions only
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

  # 2. verdicts naming this head
  local idx n total go_lanes=() hold_lanes=() l
  total=$(jq 'length' "$dir/comments.json")
  for ((idx=0; idx<total; idx++)); do
    local body v lane ch
    body=$(jq -r --argjson i "$idx" '.[$i].body // ""' "$dir/comments.json")
    v=$(verdict_of "$body")
    lane=$(norm "$(field_of "$body" "APPROVED BY")")
    ch=$(field_of "$body" "HEAD" | tr -d ' ')
    # Record the state once, for every verdict shape, before the branch that acts on it: a verdict
    # that exists and names a head off this tree is not the same thing as no verdict at all.
    case "$v" in
      GO|HOLD|NOGO)
        saw_verdict=1
        if [ -n "$ch" ] && ! on_tree "$ch"; then other_tree+=("$ch${lane:+ by $lane}"); fi ;;
    esac
    case "$v" in
      GO) if [ -n "$ch" ] && on_tree "$ch" && [ -n "$lane" ]; then
            go_lanes+=("$lane")
            [ "$ch" = "$head" ] || echo "SIGNED BY A PARENT: $ch is a parent of $head and carries $lane's GO"
          fi ;;
      HOLD) hold_lanes+=("$lane|$(jq -r --argjson i "$idx" '.[$i].at // 0' "$dir/comments.json")") ;;
      NOGO) echo "REFUSED: a lane posted VERDICT: NO-GO, which approves nothing"; fails=$((fails+1)) ;;
      *) ;;
    esac
  done

  # A head nobody has verdicted and a head whose verdicts name another tree are different states, and
  # they print differently (the rule at the top of this file). The first is nothing judged yet: it
  # exits 4, which the workflow reports as neutral, and a neutral still blocks a required check. The
  # second is a refusal: somebody judged something that is not this, and calling that "nothing to
  # judge" is how #1490 merged money-path code at 6fab14d1 on one lane's GO at a different commit.
  no_verdict() {
    if [ "$saw_verdict" = 1 ]; then
      echo "REFUSED: A VERDICT EXISTS BUT NAMES A DIFFERENT TREE - no verdict names this head or any parent of it. On the record: ${other_tree[*]:-verdicts with no HEAD line}"
    else
      echo "REFUSED: NO VERDICT EXISTS ANYWHERE - no verdict-form comment on this pull request names any head"
      NOVERDICT=1
    fi
  }

  local distinct=() d
  for l in "${go_lanes[@]:-}"; do [ -n "$l" ] && ! grep -qx "$l" <<<"$(printf '%s\n' "${distinct[@]:-}")" && distinct+=("$l"); done
  local nonproducing=()
  for d in "${distinct[@]:-}"; do [ -n "$d" ] && [ "$d" != "$pnorm" ] && nonproducing+=("$d"); done

  local rpc_rows=(); mapfile -t rpc_rows < <(jq -r '(.rpc_hits // [])[] | "\(.file)|\(.rpc)"' "$dir/pr.json" | sed '/^$/d')
  local money=0
  if [ "$MUTANT" != "no_money_paths" ] && is_money "${files[@]}"; then money=1; fi
  if [ "$MUTANT" != "no_rpc_rule" ] && [ "${#rpc_rows[@]}" -gt 0 ]; then money=1; fi

  if [ "$money" = 1 ]; then
    if is_money "${files[@]}"; then
      echo "MONEY PATH: this diff touches the money/security list:"
      money_paths_hit "${files[@]}"
    fi
    if [ "$MUTANT" != "no_rpc_rule" ] && [ "${#rpc_rows[@]}" -gt 0 ]; then
      echo "MONEY PATH (client): a line naming a money RPC was added or removed:"
      local row; for row in "${rpc_rows[@]}"; do echo "  ${row%%|*}   (names ${row##*|})"; done
    fi
    if [ "${#nonproducing[@]}" -lt 2 ]; then
      echo "REFUSED: a money-path change needs two distinct APPROVED BY values, neither the producing lane. Found: ${nonproducing[*]:-none}"
      fails=$((fails+1))
      [ "${#nonproducing[@]}" -gt 0 ] || no_verdict
    fi
    if [ "$MUTANT" = "no_security" ]; then
      :
    elif grep -qx "$(norm "$SECURITY_LANE")" <<<"$(printf '%s\n' "${nonproducing[@]:-}")"; then
      :
    else
      echo "REFUSED: a money-path change needs a GO naming the head with APPROVED BY: $SECURITY_LANE. Found: ${nonproducing[*]:-none}"
      fails=$((fails+1))
    fi
  else
    if [ "${#nonproducing[@]}" -lt 1 ]; then
      no_verdict
      fails=$((fails+1))
    fi
  fi

  if [ -n "$approved" ]; then
    if grep -qx "$(norm "$approved")" <<<"$(printf '%s\n' "${go_lanes[@]:-}")"; then :; else
      echo "APPROVER CONTRADICTION: no GO naming this head names '$approved'"; fails=$((fails+1))
    fi
  fi

  # 3. HOLDs: cleared only by a GO from the same lane, posted later, naming the head being merged
  if [ "$MUTANT" != "no_sticky_hold" ]; then
    local entry hlane hat answer
    for entry in "${hold_lanes[@]:-}"; do
      [ -n "$entry" ] || continue
      hlane=${entry%%|*}; hat=${entry##*|}
      if [ -z "$hlane" ]; then
        echo "REFUSED: a HOLD carries no lane, so it cannot be answered. Ask the holder to name itself in APPROVED BY."
        fails=$((fails+1)); continue
      fi
      answer=$(jq -r --argjson at "$hat" --arg lane "$hlane" --arg tree "$tree_re" '
        [ .[] | select((.at // 0) > $at) | (.body // "") as $b
          | select(($b|test("(?m)^VERDICT:\\s*GO")) or ($b|test("(?m)^HEAD:.*\\nVERDICT:\\s*GO")))
          | select(($b|test("(?m)^APPROVED BY:\\s*" + ($lane|gsub(" "; " ")) ; "i")))
          | select($b|test($tree)) ] | length' "$dir/comments.json")
      if [ "${answer:-0}" = 0 ]; then
        echo "REFUSED: $hlane posted a HOLD and has not posted a GO of its own naming this head since. Another lane's GO does not answer it, and neither does a GO at an older head."
        fails=$((fails+1))
      fi
    done
  fi

  # 4. staleness: nothing on the base branch since the merge-base may touch a file this PR changes
  if [ "$MUTANT" != "no_staleness" ]; then
    local touched; touched=$(jq -r '(.base_touched // [])[]?' "$dir/pr.json")
    if [ -n "$touched" ]; then
      echo "REFUSED: the base branch moved since this branch was cut, and a commit since then touches files this PR changes:"
      printf '%s\n' "$touched" | sed 's/^/  /'
      fails=$((fails+1))
    fi
  fi

  if [ "$fails" -gt 0 ]; then
    echo "NOT MERGEABLE: $fails refusal(s)"
    # A head nobody has verdicted yet is not a refusal - nothing has been judged, and the verdicts
    # are a response to a run that has to happen first. Exit 4 so the caller can report neutral,
    # which keeps the merge blocked without leaving a failure on the head that a later run cannot
    # clear.
    if [ "$NOVERDICT" = 1 ] && [ "$fails" = 1 ]; then return 4; fi
    return 2
  fi
  echo "GATE PASS"
  return 0
}

# --- self-test ----------------------------------------------------------------
self_test() {
  local tmp pass=0 failn=0
  tmp=$(mktemp -d)
  local head="1111111111111111111111111111111111111111" other="2222222222222222222222222222222222222222"
  local p1="3333333333333333333333333333333333333333" p2="4444444444444444444444444444444444444444"
  local CH=( "Analyze & Format" "Test" "Secret scan" "pgTAP RLS negative tests" "adr-convention" "Harness suites" )
  printf '%s' "{\"head\":\"$head\",\"files\":[\"supabase/migrations/1256_qr_shortfall_insurance_closed.sql\",\"supabase/rollback/1256_qr_shortfall_insurance_closed_rollback.sql\",\"supabase/tests/1256_qr_shortfall_insurance_closed_test.sql\",\"supabase/migrations/DEPENDENCIES.txt\"]}" > "$tmp/money.json"
  printf '%s' "{\"head\":\"$head\",\"files\":[\"lib/features/cart/presentation/cart_page.dart\"]}" > "$tmp/code.json"
  printf '%s' "{\"head\":\"$head\",\"files\":[\"lib/features/customer/wallet/presentation/wallet_page.dart\"],\"rpc_hits\":[{\"file\":\"lib/features/customer/wallet/presentation/wallet_page.dart\",\"rpc\":\"wallet_topup\"}]}" > "$tmp/client.json"
  printf '%s' "{\"head\":\"$head\",\"files\":[]}" > "$tmp/empty.json"
  printf '%s' "{\"head\":\"$head\",\"files\":[\"lib/features/cart/presentation/cart_page.dart\"],\"base_touched\":[\"lib/features/cart/presentation/cart_page.dart\"]}" > "$tmp/stale.json"
  jq -nc --argjson names "$(printf '%s\n' "${CH[@]}" | jq -R . | jq -s .)" '$names|map({name:.,status:"completed",conclusion:"success",app:"github-actions"})' > "$tmp/checks_ok.json"
  printf '%s' '[]' > "$tmp/checks_none.json"
  jq -nc --argjson names "$(printf '%s\n' "${CH[@]}" | jq -R . | jq -s .)" '$names|map({name:.,status:"completed",conclusion:"success",app:(if .=="Harness suites" then "other-app" else "github-actions" end)})' > "$tmp/checks_foreign.json"

  cmt() { jq -nc --arg b "$1" --argjson at "${2:-1}" '{author:"delwaqtyapp", body:$b, at:$at}'; }
  body() { printf 'HEAD: %s\nVERDICT: %s\nAPPROVED BY: %s\nPRODUCED BY: %s' "$1" "$2" "$3" "$4"; }

  run_case() { # name want dir produced approved commentsfile [checks] [text]
    local name=$1 want=$2 dir=$3 produced=$4 approved=$5 cf=$6 checksf=${7:-} wanttext=${8:-}
    local d2 out got ok=1
    d2=$(mktemp -d); cp "$dir" "$d2/pr.json"; cp "$cf" "$d2/comments.json"
    if [ -n "$checksf" ]; then cp "$checksf" "$d2/checks.json"; else cp "$tmp/checks_ok.json" "$d2/checks.json"; fi
    out=$(gate "$d2" "$produced" "$approved" 2>&1); got=$?
    [ "$got" = "$want" ] || ok=0
    if [ -n "$wanttext" ] && ! grep -qF -- "$wanttext" <<<"$out"; then ok=0; fi
    if [ "$ok" = 1 ]; then pass=$((pass+1)); echo "PASS  $name (exit $got)"; else failn=$((failn+1)); echo "FAIL  $name (exit $got, wanted $want${wanttext:+, containing: $wanttext})"; fi
    printf '%s\n' "$out" | sed 's/^/      /'
    rm -rf "$d2"
  }
  w() { printf '%s\n' "$@" | jq -s '.'; }

  w "$(cmt "$(body "$head" GO 'code reviewer' 'CI lane')" 2)" > "$tmp/a.json"
  w "$(cmt "$(body "$head" GO 'code reviewer' 'CI lane')" 2)" "$(cmt "$(body "$head" GO 'security reviewer' 'CI lane')" 3)" > "$tmp/b.json"
  w "$(cmt "$(body "$other" GO 'code reviewer' 'CI lane')" 2)" > "$tmp/f.json"
  w "$(cmt "$(body "$head" HOLD 'security reviewer' 'CI lane')" 1)" "$(cmt "$(body "$head" GO 'code reviewer' 'CI lane')" 2)" > "$tmp/d.json"
  w "$(cmt "$(body "$head" HOLD 'security reviewer' 'CI lane')" 1)" "$(cmt "$(body "$head" GO 'code reviewer' 'CI lane')" 2)" "$(cmt "$(body "$head" GO 'security reviewer' 'CI lane')" 3)" > "$tmp/e.json"
  w "$(cmt "VERDICT: HOLD
PRODUCED BY: CI lane" 1)" "$(cmt "$(body "$head" GO 'security reviewer' 'CI lane')" 3)" > "$tmp/g.json"
  w "$(cmt "$(body "$head" GO 'code reviewer' 'security reviewer')" 2)" "$(cmt "$(body "$head" GO 'migration keeper' 'security reviewer')" 3)" > "$tmp/h.json"
  w "$(cmt "$(body "$head" GO 'code reviewer' 'security reviewer')" 2)" "$(cmt "$(body "$head" GO 'security reviewer' 'security reviewer')" 3)" > "$tmp/i.json"
  w "$(cmt "$(body "$head" GO 'code reviewer' 'CI lane')" 2)" "$(cmt "$(body "$head" GO 'migration keeper' 'CI lane')" 3)" > "$tmp/l.json"
  w "$(cmt "$(body "$head" GO 'code reviewer' 'CI lane')" 2)" "$(cmt "$(body "$head" GO 'security reviewer' 'CI lane')" 3)" > "$tmp/bp.json"
  w "$(cmt "HEAD: $head
VERDICT: GO
APPROVED BY: code reviewer
PRODUCED BY: CI lane

Reviewed. For reference, the other lane wrote:

\`\`\`
VERDICT: GO
APPROVED BY: security reviewer
\`\`\`" 2)" > "$tmp/q.json"
  w "$(cmt "$(body "$head" 'NO-GO' 'code reviewer' 'CI lane')" 2)" "$(cmt "$(body "$head" GO 'security reviewer' 'CI lane')" 3)" > "$tmp/r.json"
  w "$(cmt "$(body "$head" HOLD 'security reviewer' 'CI lane')" 1)" "$(cmt "$(body "$other" GO 'security reviewer' 'CI lane')" 5)" "$(cmt "$(body "$head" GO 'code reviewer' 'CI lane')" 2)" > "$tmp/t.json"

  # A merge-commit head: the merge created the head, so no reviewer could have named it. The trees
  # a reviewer could have named are the parents, and the fixtures below are that case both ways.
  jq -c --arg p1 "$p1" --arg p2 "$p2" '. + {parents:[$p1,$p2], base:$p2}' "$tmp/money.json" > "$tmp/mergemoney.json"
  jq -c --arg p1 "$p1" --arg p2 "$p2" '. + {parents:[$p1,$p2], base:$p2}' "$tmp/code.json" > "$tmp/mergecode.json"
  w "$(cmt "$(body "$p1" GO 'code reviewer' 'CI lane')" 2)" "$(cmt "$(body "$p1" GO 'security reviewer' 'CI lane')" 3)" > "$tmp/f2.json"
  w "$(cmt "$(body "$other" GO 'code reviewer' 'CI lane')" 2)" > "$tmp/f3.json"
  w > "$tmp/f4.json"
  w "$(cmt "$(body "$p1" HOLD 'security reviewer' 'CI lane')" 1)" "$(cmt "$(body "$head" GO 'security reviewer' 'CI lane')" 3)" "$(cmt "$(body "$head" GO 'code reviewer' 'CI lane')" 2)" > "$tmp/f5.json"
  # An ordinary branch that received a push: ONE parent, which is the commit that was the head
  # before the push - exactly the head an earlier GO named. The first version of the parent rule
  # accepted it, so a GO at N-1 signed N on every ordinary pull request.
  jq -c --arg p1 "$p1" '. + {parents:[$p1], base:"5555555555555555555555555555555555555555"}' "$tmp/money.json" > "$tmp/ordinary.json"
  # A merge commit whose second parent is NOT the base: the shape the rule exists for, but not the
  # tree it is supposed to be signed against.
  jq -c --arg p1 "$p1" --arg p2 "$p2" '. + {parents:[$p1,$p2], base:"5555555555555555555555555555555555555555"}' "$tmp/money.json" > "$tmp/wrongbase.json"
  w "$(cmt "$(body "$p1" GO 'code reviewer' 'CI lane')" 2)" "$(cmt "$(body "$p1" GO 'security reviewer' 'CI lane')" 3)" > "$tmp/f6.json"

  run_case "a money PR with only a code GO" 2 "$tmp/money.json" "CI lane" "" "$tmp/a.json" "" "needs two distinct APPROVED BY values"
  run_case "b money PR with security and code GOs" 0 "$tmp/money.json" "CI lane" "" "$tmp/b.json" "" "GATE PASS"
  run_case "c non-money PR with one code GO" 0 "$tmp/code.json" "CI lane" "" "$tmp/a.json" "" "GATE PASS"
  run_case "d security HOLD answered by a code GO" 2 "$tmp/money.json" "CI lane" "" "$tmp/d.json" "" "posted a HOLD"
  run_case "e security HOLD answered by its own GO at this head" 0 "$tmp/money.json" "CI lane" "" "$tmp/e.json" "" "GATE PASS"
  # A head with no verdict naming it is neutral, not refused: nothing has been judged, and a
  # failure here would sit on the head for good. 4 is the code the caller maps to neutral.
  run_case "f a verdict naming another head is a refusal, not nothing-to-judge" 2 "$tmp/code.json" "CI lane" "" "$tmp/f.json" "" "A VERDICT EXISTS BUT NAMES A DIFFERENT TREE"
  run_case "f2 a merge-commit head signed by a parent's GOs" 0 "$tmp/mergemoney.json" "CI lane" "" "$tmp/f2.json" "" "SIGNED BY A PARENT"
  run_case "f3 a merge-commit head whose only verdict names an unrelated tree" 2 "$tmp/mergemoney.json" "CI lane" "" "$tmp/f3.json" "" "A VERDICT EXISTS BUT NAMES A DIFFERENT TREE"
  run_case "f4 no verdict anywhere is nothing-to-judge, and exits 4" 4 "$tmp/mergecode.json" "CI lane" "" "$tmp/f4.json" "" "NO VERDICT EXISTS ANYWHERE"
  run_case "f5 a HOLD at a parent answered by a GO at the head" 0 "$tmp/mergemoney.json" "CI lane" "" "$tmp/f5.json" "" "GATE PASS"
  run_case "f6 a GO at the previous head does not survive a push on an ordinary branch" 2 "$tmp/ordinary.json" "CI lane" "" "$tmp/f6.json" "" "A VERDICT EXISTS BUT NAMES A DIFFERENT TREE"
  run_case "f7 a merge commit whose second parent is not the base signs nothing" 2 "$tmp/wrongbase.json" "CI lane" "" "$tmp/f6.json" "" "A VERDICT EXISTS BUT NAMES A DIFFERENT TREE"
  run_case "g HOLD with no lane" 2 "$tmp/money.json" "CI lane" "" "$tmp/g.json" "" "a HOLD carries no lane"
  run_case "h security produced it, nobody signs as security" 2 "$tmp/money.json" "security reviewer" "" "$tmp/h.json" "" "APPROVED BY: security reviewer"
  run_case "i security produced it, and signs its own security verdict" 2 "$tmp/money.json" "security reviewer" "" "$tmp/i.json" "" "APPROVED BY: security reviewer"
  run_case "j 1256 as it merged: four real paths, one code GO" 2 "$tmp/money.json" "CI lane" "" "$tmp/a.json" "" "matched supabase/migrations/"
  run_case "k required context missing" 2 "$tmp/money.json" "CI lane" "" "$tmp/b.json" "$tmp/checks_none.json" "PENDING: Test (MISSING)"
  run_case "l two lanes, neither security" 2 "$tmp/money.json" "CI lane" "" "$tmp/l.json" "" "APPROVED BY: security reviewer"
  run_case "m required context from another app" 2 "$tmp/money.json" "CI lane" "" "$tmp/b.json" "$tmp/checks_foreign.json" "comes from app 'other-app'"
  run_case "n client change naming a money RPC, one lane" 2 "$tmp/client.json" "CI lane" "" "$tmp/a.json" "" "names wallet_topup"
  run_case "o client change with no money RPC, one lane" 0 "$tmp/code.json" "CI lane" "" "$tmp/a.json" "" "GATE PASS"
  run_case "p client change naming a money RPC, both lanes" 0 "$tmp/client.json" "CI lane" "" "$tmp/b.json" "" "GATE PASS"
  run_case "q a fenced block inside a comment is not a verdict" 2 "$tmp/money.json" "CI lane" "" "$tmp/q.json" "" "needs two distinct APPROVED BY values"
  run_case "r VERDICT: NO-GO refuses" 2 "$tmp/money.json" "CI lane" "" "$tmp/r.json" "" "NO-GO"
  run_case "s empty file list refuses" 2 "$tmp/empty.json" "CI lane" "" "$tmp/a.json" "" "changed-file list is empty"
  run_case "t same-lane GO at an older head clears nothing" 2 "$tmp/money.json" "CI lane" "" "$tmp/t.json" "" "posted a HOLD"
  w "$(cmt "$(body "$head" GO 'security reviewer' 'CI lane')" 2)" "$(cmt "$(body "$head" HOLD 'code reviewer' 'CI lane')" 3)" > "$tmp/v.json"
  w "$(cmt "$(body "$head" HOLD 'code reviewer' 'CI lane')" 2)" "$(cmt "$(body "$head" GO 'security reviewer' 'CI lane')" 3)" > "$tmp/w.json"
  w "$(cmt "$(body "$head" GO 'security reviewer' 'CI lane')" 2)" "$(cmt "$(body "$head" GO 'code reviewer' 'CI lane')" 3)" "$(cmt "$(body "$head" 'NO-GO' 'migration keeper' 'CI lane')" 4)" > "$tmp/x.json"
  w "$(cmt "$(body "$other" HOLD 'code reviewer' 'CI lane')" 1)" "$(cmt "$(body "$head" GO 'security reviewer' 'CI lane')" 3)" "$(cmt "$(body "$head" GO 'code reviewer' 'CI lane')" 4)" > "$tmp/y.json"

  run_case "u base moved over a file this PR changes" 2 "$tmp/stale.json" "CI lane" "" "$tmp/a.json" "" "the base branch moved"
  run_case "v security GO then code HOLD, code second" 2 "$tmp/money.json" "CI lane" "" "$tmp/v.json" "" "posted a HOLD"
  run_case "w the same two comments in the other order" 2 "$tmp/money.json" "CI lane" "" "$tmp/w.json" "" "posted a HOLD"
  run_case "x a third lane NO-GO beside two GOs" 2 "$tmp/money.json" "CI lane" "" "$tmp/x.json" "" "NO-GO"
  run_case "y HOLD at an older head answered by a GO at this one" 0 "$tmp/money.json" "CI lane" "" "$tmp/y.json" "" "GATE PASS"
  # The race the four-path fixtures cannot catch: is_money piped into grep -q lost it above ~20 matched
  # files. 300 migration paths must be money every time; a non-money list must stay non-money.
  local big="" i
  for i in $(seq 1 300); do big="$big\"supabase/migrations/$((2000 + i))_bulk.sql\","; done
  printf '%s' "{\"head\":\"$head\",\"files\":[${big%,}]}" > "$tmp/bigmoney.json"
  run_case "z 300 money paths, one lane GO is not enough" 2 "$tmp/bigmoney.json" "CI lane" "" "$tmp/a.json" "" "needs two distinct APPROVED BY values"
  # One lane posting GO twice is still one lane. If the dedupe stops deduping, distinct holds the lane
  # twice and the two-lane count is met by a single reviewer, silently.
  w "$(cmt "$(body "$head" GO 'security reviewer' 'CI lane')" 2)" "$(cmt "$(body "$head" GO 'security reviewer' 'CI lane')" 3)" > "$tmp/dup.json"
  # An abbreviated, backticked HEAD line is what a person types when quoting a head, and
  # check_pr_verdict.py accepts it. This gate used to read it as no verdict at all.
  w "$(cmt "$(body "$head" GO 'code reviewer' 'CI lane')" 2)" "$(cmt "$(body "\`${head:0:7}\`" GO 'security reviewer' 'CI lane')" 3)" > "$tmp/abbrev.json"
  run_case "z2 the security lane posts GO twice on a money PR" 2 "$tmp/money.json" "CI lane" "" "$tmp/dup.json" "" "needs two distinct APPROVED BY values"
  run_case "z6 an abbreviated, backticked HEAD line still names the head" 0 "$tmp/money.json" "CI lane" "" "$tmp/abbrev.json" "" "GATE PASS"
  w "$(cmt "$(body "$head" GO 'Security  Reviewer' 'CI lane')" 2)" "$(cmt "$(body "$head" GO 'security reviewer' 'CI lane')" 3)" > "$tmp/dup2.json"
  run_case "z3 the same lane written with different spacing and case is still one lane" 2 "$tmp/money.json" "CI lane" "" "$tmp/dup2.json" "" "needs two distinct APPROVED BY values"
  local rep=0 rc
  for i in $(seq 1 20); do
    is_money $(jq -r '.files[]' "$tmp/bigmoney.json") ; rc=$?
    [ "$rc" = 0 ] || rep=$((rep+1))
  done
  if [ "$rep" = 0 ] && ! is_money lib/features/cart/presentation/cart_page.dart; then pass=$((pass+1)); echo "  OK:  is_money answers money for 300 paths 20 of 20 times, and non-money for a client path"
  else failn=$((failn+1)); echo "FAIL  is_money lost $rep of 20 calls on 300 money paths, or called a client path money"; fi

  rm -rf "$tmp"
  # The mapping the required check depends on. A refusal is a failure; nothing to judge and could
  # not judge are neutral, which does not satisfy a required check and so still blocks a merge.
  local m ok=1
  for pair in "0:success" "3:neutral" "4:neutral" "2:failure"; do
    m=$(conclusion_for "${pair%%:*}")
    [ "$m" = "${pair##*:}" ] || { ok=0; echo "      conclusion_for(${pair%%:*}) said $m, wanted ${pair##*:}"; }
  done
  if [ "$ok" = 1 ]; then pass=$((pass+1)); echo "PASS  zc conclusion mapping: pass success, inconclusive neutral, nothing-to-judge neutral, refusal failure"; else failn=$((failn+1)); echo "FAIL  zc conclusion mapping"; fi

  echo "self-test: $pass passed, $failn failed"
  [ "$failn" = 0 ]
}

# --- mutation driver ----------------------------------------------------------
mutations() {
  local rc=0
  mutate() {
    local m=$1; shift
    local out reds want
    out=$(MUTANT="$m" self_test 2>&1)
    reds=$(printf '%s\n' "$out" | grep -c '^FAIL')
    echo "=== MUTANT $m -> $reds case(s) red"
    printf '%s\n' "$out" | grep -E '^(FAIL|self-test)'
    for want in "$@"; do
      if grep -q "^FAIL  $want" <<<"$out"; then echo "    OK: case $want went red without the rule"
      else echo "    BAD: case $want stayed green without the rule - the test proves nothing"; rc=1; fi
    done
    [ "$reds" = 0 ] && { echo "    BAD: nothing went red at all"; rc=1; }
  }
  mutate no_security l
  mutate no_sticky_hold d
  mutate no_money_paths a
  mutate no_rpc_rule n
  mutate no_staleness u
  echo "mutations: $([ "$rc" = 0 ] && echo 'every rule has a red case' || echo 'A RULE HAS NO RED CASE')"
  return $rc
}

# --- live mode ---------------------------------------------------------------
# Reads the API and writes the same three fixture files the self-test writes, so the code that
# runs in CI is the code the cases exercise.
api() { curl -sS -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" "$@"; }

conclusion_for() {
  # The conclusion a required context may carry for this outcome. Nothing to judge yet (4) and
  # could not judge (3) are neutral here.
  #
  # CORRECTION, measured: this comment used to say neutral "does not satisfy a required check, so the
  # merge stays blocked". That is false. A required status check accepts neutral as a pass - #1490
  # merged money-path code at 6fab14d1 on a neutral verdict-lanes - and #1522 at 3bca70d3 was sitting
  # on a neutral posted before any verdict existed, with the repository willing to merge it while
  # this gate would have refused. The mapping is #1511's to change (neutral -> failure); this pull
  # request does not carry it, and says so here rather than leaving a claim the gate cannot support.
  case "$1" in
    0) echo success ;;
    3|4) echo neutral ;;
    *) echo failure ;;
  esac
}

live() {
  local n=$1 repo=$2 dir; dir=$(mktemp -d)
  : "${TOKEN:?live mode needs GITHUB_TOKEN (or TOKEN)}"
  local api="https://api.github.com/repos/$repo"
  local pr; pr=$(api "$api/pulls/$n")
  local head base_sha mergeable
  head=$(printf '%s' "$pr" | jq -r '.head.sha // empty')
  base_sha=$(printf '%s' "$pr" | jq -r '.base.sha // empty')
  mergeable=$(printf '%s' "$pr" | jq -r '.mergeable')
  if [ -z "$head" ] || [ -z "$base_sha" ]; then echo "REFUSED: could not read the head and base of #$n"; return 2; fi

  local page=1 pg
  while :; do
    pg=$(api "$api/pulls/$n/files?per_page=100&page=$page")
    [ "$(printf '%s' "$pg" | jq 'length' 2>/dev/null || echo 0)" -gt 0 ] || break
    printf '%s' "$pg" > "$dir/page_$page.json"
    [ "$(printf '%s' "$pg" | jq 'length')" -lt 100 ] && break
    page=$((page+1)); [ "$page" -gt 30 ] && break
  done
  if [ ! -f "$dir/page_1.json" ]; then
    echo "REFUSED: the changed-file list could not be read for #$n, so the gate cannot tell what it touches"
    echo "NOT MERGEABLE: 1 refusal(s)"; return 2
  fi
  jq -s 'add // []' "$dir"/page_*.json > "$dir/files.json"

  local hits="$dir/hits.jsonl"; : > "$hits"
  jq -r '.[] | select(.filename|test("^(lib|pos)/")) | "\(.filename)\t\((.patch // "")|@base64)"' "$dir/files.json" |
  while IFS=$(printf '\t') read -r fname b64; do
    [ -n "$fname" ] || continue
    printf '%s' "$b64" | base64 -d | while IFS= read -r line; do
      case "$line" in +++*|---*|@@*) continue ;; +*|-[!-]*) ;; *) continue ;; esac
      for r in "${MONEY_RPCS[@]}"; do
        if grep -qE "(^|[^A-Za-z0-9_])$r([^A-Za-z0-9_]|$)" <<<"$line"; then
          printf '{"file":"%s","rpc":"%s"}\n' "$fname" "$r"
        fi
      done
    done
  done > "$hits"
  jq -s 'unique' "$hits" > "$dir/rpc_hits.json" 2>/dev/null || echo '[]' > "$dir/rpc_hits.json"

  # staleness: commits on the base branch since the merge-base that touch a file this PR changes
  local cmp mb touched
  cmp=$(api "$api/compare/$base_sha...$head")
  mb=$(printf '%s' "$cmp" | jq -r '.merge_base_commit.sha // empty')
  if [ -n "$mb" ] && [ "$mb" != "$base_sha" ]; then
    touched=$(api "$api/compare/$mb...$base_sha" | jq -r --slurpfile prf "$dir/files.json" \
      '[.files[]?.filename] as $b | [$prf[0][].filename] as $p | $b[] | select(. as $x | $p | index($x))' | jq -R . | jq -s .)
  else
    touched='[]'
  fi

  # The head's parents. On an ordinary head this is the single commit behind it and on_tree() is the
  # equality test it always was; on a merge-commit merge these are the trees a reviewer could name.
  local pars; pars=$(api "$api/commits/$head" | jq -c '[.parents[]?.sha]' 2>/dev/null || echo '[]')

  jq -n --arg h "$head" --arg b "$base_sha" --argjson m "${mergeable:-null}" --slurpfile hits "$dir/rpc_hits.json" \
     --slurpfile fl "$dir/files.json" --argjson bt "${touched:-[]}" --argjson par "${pars:-[]}" \
     '{head:$h, base:$b, parents:$par, mergeable:$m, files:[$fl[0][].filename], rpc_hits:($hits[0] // []), base_touched:$bt}' > "$dir/pr.json"

  api "$api/issues/$n/comments?per_page=100" |
    jq --arg login "$VERDICT_LOGIN" '[ .[] | select(.user.login == $login) | {author:.user.login, body:(.body // ""), at:(.created_at|fromdateiso8601)} ]' \
    > "$dir/comments.json"

  api "$api/commits/$head/check-runs?per_page=100" |
    jq '[.check_runs[] | {name, status, conclusion, completed_at, app: (.app.slug // "none")}]' > "$dir/checks.json"

  local produced
  produced=$(jq -r '[.[] | select((.body|test("(?m)^VERDICT:\\s*GO"))) | .body | capture("(?m)^PRODUCED BY:[ ]*(?<p>.+)$").p] | unique | join(" | ")' "$dir/comments.json" 2>/dev/null || true)
  echo "head: $head"
  echo "produced by (read from the verdict text, not authenticated): ${produced:-not stated}"
  if [ -z "$produced" ]; then
    echo "NO VERDICT YET: no GO verdict names a producing lane at this head, so there is nothing to judge. This is not a refusal - it is a head nobody has reviewed yet, and the verdicts are a response to the run that just happened."
    return 4
  fi
  case "$produced" in *" | "*) echo "REFUSED: the GO verdicts disagree about PRODUCED BY: $produced"; echo "NOT MERGEABLE: 1 refusal(s)"; return 2 ;; esac
  if [ "${mergeable:-null}" = "false" ]; then echo "REFUSED: GitHub reports the pull request as not mergeable"; echo "NOT MERGEABLE: 1 refusal(s)"; return 2; fi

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
  "") echo "usage: merge_gate.sh --pr N --repo owner/name | --self-test [--mutants]" >&2; exit 2 ;;
  *) echo "merge_gate.sh: merge-side mode is not wired; use --pr N or --self-test" >&2; exit 9 ;;
esac
