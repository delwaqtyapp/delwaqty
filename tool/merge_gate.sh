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
  if [ "$MUTANT" = "loose_verdict" ]; then
    # The mutant: a VERDICT line anywhere in the body counts, which is what reading the fields out of
    # the whole body amounted to. It is here so that the opening rule has a case that goes red.
    first=$(printf '%s\n' "$1" | grep -m1 -E '^[[:space:]]*VERDICT:' || true)
  else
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
  fi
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

# go_rows <comments.json> -> one line per GO verdict: lane \t at \t head \t digest \t produced.
# A verdict is a comment whose OPENING lines are the verdict block, and verdict_of is the only thing
# that decides it. Reading these fields out of the whole body instead counted a verdict REQUEST that
# quotes the template as a GO from a lane called "<lane>" - a lane that then had to re-sign a diff
# nobody had read. Two places that each decide what a verdict is will always disagree eventually.
go_rows() {
  local total idx body lane at ch dg prod
  if [ "$MUTANT" = "template_counts" ]; then
    jq -r '
      .[] | select(.body|test("(?m)^VERDICT:\\s*GO"))
          | [ ((try (.body|capture("(?m)^APPROVED BY:[ ]*(?<a>.+)$").a) catch "") | ascii_downcase | gsub("\\s+";" ")),
              (.at // 0),
              ((try (.body|capture("(?m)^HEAD:[ ]*(?<h>\\S+)").h) catch "") // ""),
              ((try (.body|capture("(?m)^DIFF:[ ]*(?<x>\\S+)").x) catch "") // ""),
              ((try (.body|capture("(?m)^PRODUCED BY:[ ]*(?<p>.+)$").p) catch "") // "") ]
      | @tsv' "$1" 2>/dev/null
    return 0
  fi
  total=$(jq 'length' "$1")
  for ((idx=0; idx<total; idx++)); do
    body=$(jq -r --argjson i "$idx" '.[$i].body // ""' "$1")
    [ "$(verdict_of "$body")" = GO ] || continue
    lane=$(norm "$(field_of "$body" "APPROVED BY")")
    at=$(jq -r --argjson i "$idx" '.[$i].at // 0' "$1")
    ch=$(field_of "$body" "HEAD" | tr -d ' ')
    dg=$(field_of "$body" "DIFF" | tr -d ' ')
    prod=$(field_of "$body" "PRODUCED BY")
    printf '%s\t%s\t%s\t%s\t%s\n' "$lane" "$at" "$ch" "$dg" "$prod"
  done
}

# produced_of <comments.json> <head> -> PRODUCED BY of the GOs that name THIS head, joined.
# A verdict names the head it was issued on. An older GO at an older head may name a different
# producing lane, and reading it here made two correct verdicts on the same head look like a
# disagreement: every lane that reposts after a rebase trips this, which is every lane.
produced_of() {  # produced_of <comments.json> <head> [diff-digest]
  local filter=1 supersede=1 digest=${3:-}
  [ "$MUTANT" = "no_head_scope" ] && filter=0
  [ "$MUTANT" = "no_supersede" ] && supersede=0
  [ "$MUTANT" = "no_digest" ] && digest=""
  # A lane that reposts at the same head has corrected itself: its latest GO at that head wins over
  # its earlier ones, the same way its latest HOLD answers an earlier GO. Two DIFFERENT lanes naming
  # different producers is a real disagreement and still refuses - the group is by lane, not by head.
  go_rows "$1" | awk -F'\t' -v head="$2" -v digest="$digest" -v filter="$filter" -v sup="$supersede" '
    { lane=$1; at=$2+0; h=$3; dg=$4; p=$5
      if (filter==1 && !(h==head || (digest!="" && dg==digest))) next
      if (sup==1) { if (!(lane in bat) || at>=bat[lane]) { bat[lane]=at; bp[lane]=p } }
      else print p }
    END { if (sup==1) for (l in bp) print bp[l] }' | sort -u | awk 'BEGIN{ORS=""} NR>1{print " | "} {print}'
}

# go_count_at <comments.json> <head> [diff-digest] -> how many GO verdicts name this change.
# The conclusion the required check carries is chosen by a GO count, so that count has to come from
# the same place every other verdict decision comes from: go_rows. Read out of the whole body, a
# verdict REQUEST that quotes the template counted as a GO, and a head with nothing but a request was
# refused correctly and then posted `failure` - a red that sits on that head for good, which is the
# exact state conclusion_after's own comment says must never happen. Two places that each decide what
# a verdict is will always disagree; this is the second place, and it now asks the first one.
go_count_at() {
  go_rows "$1" | awk -F'\t' -v head="$2" -v digest="${3:-}" '($3==head) || (digest!="" && $4==digest)' | wc -l | tr -d ' '
}

field_of() {  # field_of <body> <FIELD NAME> -> value on the comment's own opening lines
  printf '%s\n' "$1" | awk '
    /^[[:space:]]*```/ { f = !f; next }
    f == 1 { next }
    /^[[:space:]]*>/ { next }
    { print }' | sed -n "s/^${2}:[[:space:]]*//p" | head -1
}

# --- the logic, over three fixture files -------------------------------------
# pr.json      { "head": "<sha>", "files": ["path", ...], "rpc_hits": [{file,rpc}], "base_touched": [path] }
# comments.json [{ "author": "login", "body": "HEAD: ...\nVERDICT: ...\n...", "at": 1 }]
# checks.json  [{ "name": "...", "status": "completed", "conclusion": "success", "app": "github-actions" }]
gate() {
  local dir=$1 produced=$2 approved=${3:-}
  local head; head=$(jq -r .head "$dir/pr.json")
  local digest; digest=$(jq -r '.diff_digest // ""' "$dir/pr.json")
  [ "$MUTANT" = "no_digest" ] && digest=""
  # A verdict names the change the reviewer read. That is the head, or - when the head has moved
  # only because the base branch was merged in - the digest of the PR's own diff, which a merge
  # from the base that touches none of its files leaves identical.
  names_change() {
    local b=$1 ch dg
    ch=$(field_of "$b" "HEAD" | tr -d ' ')
    dg=$(field_of "$b" "DIFF" | tr -d ' ')
    [ -n "$ch" ] && [ "$ch" = "$head" ] && return 0
    [ -n "$dg" ] && [ -n "$digest" ] && [ "$dg" = "$digest" ] && return 0
    return 1
  }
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
    case "$v" in
      GO) names_change "$body" && [ -n "$lane" ] && go_lanes+=("$lane") ;;
      HOLD) hold_lanes+=("$lane|$(jq -r --argjson i "$idx" '.[$i].at // 0' "$dir/comments.json")") ;;
      NOGO) echo "REFUSED: a lane posted VERDICT: NO-GO, which approves nothing"; fails=$((fails+1)) ;;
      *) ;;
    esac
  done

  local stale; stale=$(stale_of "$dir/comments.json" "$digest")
  if [ -n "$stale" ]; then
    # A digest is only comparable if both sides computed it from the same base. A verdict made
    # against a stale base names a different change, and saying which base this gate used is the
    # difference between a refusal a lane can act on and one it has to guess at.
    local mbs; mbs=$(jq -r '.merge_base // ""' "$dir/pr.json")
    echo "REFUSED: a verdict names a change that is not this one - lane(s) ${stale} last signed a different diff, so the reviewer read something else. This gate computed the digest from merge base ${mbs:-unknown} to head $head; a verdict made against an older base names a different change."
    fails=$((fails+1))
  fi

  local distinct=() d
  for l in "${go_lanes[@]:-}"; do [ -n "$l" ] && ! grep -qx "$l" <<<"$(printf '%s\n' "${distinct[@]:-}")" && distinct+=("$l"); done
  local nonproducing=()
  for d in "${distinct[@]:-}"; do [ -n "$d" ] && [ "$d" != "$pnorm" ] && nonproducing+=("$d"); done

  local rpc_rows=(); mapfile -t rpc_rows < <(jq -r '(.rpc_hits // [])[] | "\(.file)|\(.rpc)"' "$dir/pr.json" | sed '/^$/d')
  local money=0
  if [ "$MUTANT" != "no_money_paths" ] && is_money "${files[@]}"; then money=1; fi
  if [ "$MUTANT" != "no_rpc_rule" ] && [ "${#rpc_rows[@]}" -gt 0 ]; then money=1; fi
  # The mutant the money rule needs in the other direction: every diff is money. A case that says
  # "this non-money diff is not refused for money reasons" proves nothing unless there is a run in
  # which the money rule would have refused it, and this is that run.
  [ "$MUTANT" = "money_always" ] && money=1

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
      [ "${#nonproducing[@]}" -gt 0 ] || NOVERDICT=1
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
      echo "REFUSED: no GO naming the head from a lane other than the producing lane ($produced)"
      fails=$((fails+1))
      NOVERDICT=1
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
      answer=$(jq -r --argjson at "$hat" --arg lane "$hlane" --arg head "$head" '
        [ .[] | select((.at // 0) > $at) | (.body // "") as $b
          | select(($b|test("(?m)^VERDICT:\\s*GO")) or ($b|test("(?m)^HEAD:.*\\nVERDICT:\\s*GO")))
          | select(($b|test("(?m)^APPROVED BY:\\s*" + ($lane|gsub(" "; " ")) ; "i")))
          | select($b|contains($head)) ] | length' "$dir/comments.json")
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

  run_case "a money PR with only a code GO" 2 "$tmp/money.json" "CI lane" "" "$tmp/a.json" "" "needs two distinct APPROVED BY values"
  run_case "b money PR with security and code GOs" 0 "$tmp/money.json" "CI lane" "" "$tmp/b.json" "" "GATE PASS"
  run_case "c non-money PR with one code GO" 0 "$tmp/code.json" "CI lane" "" "$tmp/a.json" "" "GATE PASS"
  run_case "d security HOLD answered by a code GO" 2 "$tmp/money.json" "CI lane" "" "$tmp/d.json" "" "posted a HOLD"
  run_case "e security HOLD answered by its own GO at this head" 0 "$tmp/money.json" "CI lane" "" "$tmp/e.json" "" "GATE PASS"
  # A head with no verdict naming it is neutral, not refused: nothing has been judged, and a
  # failure here would sit on the head for good. 4 is the code the caller maps to neutral.
  run_case "f verdict naming another head is nothing to judge, and exits 4" 4 "$tmp/code.json" "CI lane" "" "$tmp/f.json" "" "no GO naming the head"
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
  # The non-money twin. q alone cannot test the verdict-shape rule: its diff is money, so the
  # money rule refuses it whatever the fenced block is read as, and the mutants run proved it -
  # loosening the verdict rule left q green. This case has the same shape and no second rule that
  # can refuse it, so the verdict-shape rule is the only thing between it and a pass.
  w "$(cmt "Reviewed. For reference the other lane wrote:

\`\`\`
HEAD: $head
VERDICT: GO
APPROVED BY: code reviewer
PRODUCED BY: CI lane
\`\`\`" 2)" > "$tmp/q_twin.json"
  run_case "q2 a fenced verdict on a non-money diff is not a verdict" 4 "$tmp/code.json" "CI lane" "" "$tmp/q_twin.json" "" "no GO naming the head"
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
  run_case "z2 the security lane posts GO twice on a money PR" 2 "$tmp/money.json" "CI lane" "" "$tmp/dup.json" "" "needs two distinct APPROVED BY values"
  w "$(cmt "$(body "$head" GO 'Security  Reviewer' 'CI lane')" 2)" "$(cmt "$(body "$head" GO 'security reviewer' 'CI lane')" 3)" > "$tmp/dup2.json"
  run_case "z3 the same lane written with different spacing and case is still one lane" 2 "$tmp/money.json" "CI lane" "" "$tmp/dup2.json" "" "needs two distinct APPROVED BY values"
  # A rebase moves the head. The GO at the old head named a different producing lane, and reading it
  # alongside the new head's GO made the gate refuse two verdicts that agree about this head.
  w "$(cmt "$(body "$head" GO 'code reviewer' 'cashier lane')" 2)" \
    "$(cmt "$(body "$other" GO 'security reviewer' 'review lane')" 1)" > "$tmp/heads.json"
  local pv; pv=$(produced_of "$tmp/heads.json" "$head")
  if [ "$pv" = "cashier lane" ]; then pass=$((pass+1)); echo "PASS  z4 an older head's GO does not vote on PRODUCED BY (got: $pv)"
  else failn=$((failn+1)); echo "FAIL  z4 an older head's GO does not vote on PRODUCED BY (got: ${pv:-nothing})"; fi
  run_case "z5 a GO at an older head with another PRODUCED BY beside a GO at this head" 0 "$tmp/code.json" "cashier lane" "" "$tmp/heads.json" "" "GATE PASS"

  # A lane correcting its own GO at the same head: the later one is the lane's verdict, not a second
  # opinion, and a lane that reposts with the right PRODUCED BY must not be refused by its own earlier
  # comment. Two lanes disagreeing is a different case and still refuses (z7).
  w "$(cmt "$(body "$head" GO 'code reviewer' 'review lane')" 1)" \
    "$(cmt "$(body "$head" GO 'code reviewer' 'cashier lane')" 3)" > "$tmp/super.json"
  local spv; spv=$(produced_of "$tmp/super.json" "$head")
  if [ "$spv" = "cashier lane" ]; then pass=$((pass+1)); echo "PASS  z6 a lane's later GO at the same head replaces its earlier one (got: $spv)"
  else failn=$((failn+1)); echo "FAIL  z6 a lane's later GO at the same head replaces its earlier one (got: ${spv:-nothing})"; fi
  run_case "z6b that pair, run through the whole gate, passes" 0 "$tmp/code.json" "cashier lane" "" "$tmp/super.json" "" "GATE PASS"
  w "$(cmt "$(body "$head" GO 'code reviewer' 'review lane')" 1)" \
    "$(cmt "$(body "$head" GO 'security reviewer' 'cashier lane')" 3)" > "$tmp/twolane.json"
  local tpv; tpv=$(produced_of "$tmp/twolane.json" "$head")
  if [ "$tpv" = "cashier lane | review lane" ]; then pass=$((pass+1)); echo "PASS  z7 two lanes at the same head still disagree (got: $tpv)"
  else failn=$((failn+1)); echo "FAIL  z7 two lanes at the same head still disagree (got: ${tpv:-nothing})"; fi

  # A verdict that names the PR's own diff survives a merge from the base branch that touches none
  # of its files; a verdict that names a diff which is no longer this one does not. The second is the
  # dangerous direction, so it gets its own case and its own sentence.
  printf '{"head":"%s","files":["lib/features/cart/presentation/cart_page.dart"],"diff_digest":"d1"}' "$head" > "$tmp/digest.json"
  printf '{"head":"%s","files":["lib/features/cart/presentation/cart_page.dart"],"diff_digest":"d2"}' "$head" > "$tmp/digest2.json"
  w "$(cmt "HEAD: $other
VERDICT: GO
APPROVED BY: code reviewer
PRODUCED BY: CI lane
DIFF: d1" 2)" > "$tmp/diffgo.json"
  run_case "ze a verdict by diff digest holds across a merge that did not touch this diff" 0 "$tmp/digest.json" "CI lane" "" "$tmp/diffgo.json" "" "GATE PASS"
  run_case "zf a verdict naming a diff that is no longer this one is refused" 2 "$tmp/digest2.json" "CI lane" "" "$tmp/diffgo.json" "" "names a change that is not this one"

  # The dangerous direction is not a hash collision, it is a digest computed from a different base:
  # a stale origin/master, a fork point. Then two verdicts about the same change disagree, or a valid
  # one is refused, and the lane cannot tell why unless the gate says which base it used.
  printf '{"head":"%s","files":["lib/features/cart/presentation/cart_page.dart"],"diff_digest":"d2","merge_base":"abcdef123456"}' "$head" > "$tmp/stalebase.json"
  run_case "zg a verdict whose digest was computed against a stale base is refused, and the gate names the base it used" 2 "$tmp/stalebase.json" "CI lane" "" "$tmp/diffgo.json" "" "merge base abcdef123456"

  # The construction the reviewer ran against the real gate(): the diff moves, both lanes re-sign,
  # and the old comments are still on the PR. Under a rule that counts every GO this PR is shut for
  # good; under the rule, only each lane's latest GO speaks.
  w "$(cmt "$(printf 'HEAD: %s\nVERDICT: GO\nAPPROVED BY: code reviewer\nPRODUCED BY: CI lane\nDIFF: d1' "$other")" 1)" \
    "$(cmt "$(printf 'HEAD: %s\nVERDICT: GO\nAPPROVED BY: security reviewer\nPRODUCED BY: CI lane\nDIFF: d1' "$other")" 2)" \
    "$(cmt "$(printf 'HEAD: %s\nVERDICT: GO\nAPPROVED BY: code reviewer\nPRODUCED BY: CI lane\nDIFF: d2' "$head")" 3)" \
    "$(cmt "$(printf 'HEAD: %s\nVERDICT: GO\nAPPROVED BY: security reviewer\nPRODUCED BY: CI lane\nDIFF: d2' "$head")" 4)" > "$tmp/resigned.json"
  run_case "zh both lanes re-sign a new digest, and the old GOs at the old one are still there" 0 "$tmp/digest2.json" "CI lane" "" "$tmp/resigned.json" "" "GATE PASS"
  w "$(cmt "$(printf 'HEAD: %s\nVERDICT: GO\nAPPROVED BY: code reviewer\nPRODUCED BY: CI lane\nDIFF: d2' "$head")" 3)" \
    "$(cmt "$(printf 'HEAD: %s\nVERDICT: GO\nAPPROVED BY: security reviewer\nPRODUCED BY: CI lane\nDIFF: d1' "$other")" 2)" > "$tmp/oneStale.json"
  run_case "zi one lane re-signs and the other still names the old diff" 2 "$tmp/digest2.json" "CI lane" "" "$tmp/oneStale.json" "" "security reviewer last signed a different diff"
  # A verdict REQUEST that quotes the template is not a verdict. The block it shows the reviewer
  # contains HEAD, VERDICT, APPROVED BY and DIFF lines, and reading them out of the whole body made
  # the request itself a GO from a lane called "<lane>". That is what this PR did to itself: the live
  # gate refused a head for a lane that had never reviewed anything.
  tmpl() { printf 'Verdict request at head %s.\n\nHEAD: %s\nVERDICT: GO\nAPPROVED BY: <lane>\nPRODUCED BY: cashier lane\nDIFF: %s' "$1" "$1" "$2"; }
  w "$(cmt "$(tmpl "$head" d1)" 2)" > "$tmp/tmpl_only.json"
  run_case "zk a request comment that quotes the verdict template is not a verdict" 4 "$tmp/code.json" "CI lane" "" "$tmp/tmpl_only.json" "" "no GO naming the head"
  w "$(cmt "$(printf 'HEAD: %s\nVERDICT: GO\nAPPROVED BY: code reviewer\nPRODUCED BY: CI lane\nDIFF: d2' "$head")" 3)" \
    "$(cmt "$(tmpl "$other" d1)" 2)" > "$tmp/tmpl_beside.json"
  run_case "zl a template quoted beside a real GO adds no lane that must re-sign" 0 "$tmp/digest2.json" "CI lane" "" "$tmp/tmpl_beside.json" "" "GATE PASS"
  # zk asks what the gate DID, not what the check SAID, so it stayed green while the check posted
  # `failure` for a head whose only comment was a verdict request. A test that asks only what the gate
  # did will pass while the check lies about it, so these two ask the conclusion itself: the count the
  # check is chosen by, and the conclusion that count produces, on the same refusal text.
  local tcnt tconc rcnt rconc
  printf 'NO VERDICT YET: no GO verdict names a producing lane at this head, so there is nothing to judge.\n' > "$tmp/nov.txt"
  tcnt=$(go_count_at "$tmp/tmpl_only.json" "$head" "")
  tconc=$(conclusion_after 2 "${tcnt:-1}" "$tmp/nov.txt")
  if [ "$tcnt" = 0 ] && [ "$tconc" = neutral ]; then pass=$((pass+1)); echo "PASS  zm a head whose only comment is a verdict request posts neutral, not failure (GOs at the head: $tcnt, conclusion: $tconc)"
  else failn=$((failn+1)); echo "FAIL  zm a head whose only comment is a verdict request posts neutral, not failure (GOs at the head: ${tcnt:-unset}, conclusion: ${tconc:-unset})"; fi
  # The control: the same refusal text, the same code, one real GO at this head. If this stays
  # neutral too, the count is not what is being read and the case above proves nothing.
  rcnt=$(go_count_at "$tmp/a.json" "$head" "")
  rconc=$(conclusion_after 2 "${rcnt:-1}" "$tmp/nov.txt")
  if [ "$rcnt" = 1 ] && [ "$rconc" = failure ]; then pass=$((pass+1)); echo "PASS  zn the same refusal with one real GO at the head still posts failure (GOs at the head: $rcnt, conclusion: $rconc)"
  else failn=$((failn+1)); echo "FAIL  zn the same refusal with one real GO at the head still posts failure (GOs at the head: ${rcnt:-unset}, conclusion: ${rconc:-unset})"; fi
  # The refusal has to be reachable from the live path: produced_of runs first, and if it finds
  # nothing the live gate returns "no verdict yet" before gate() ever runs. That made the sentence
  # above unreachable in exactly the case it was written for, so the live path is checked here for
  # calling the same test first - a source guard, because the self-test cannot run live().
  local livebody stale_pos nov_pos
  livebody=$(awk '/^live\(\) \{/{f=1} f{print} f&&/^\}$/{exit}' "${BASH_SOURCE[0]:-$0}")
  stale_pos=$(printf '%s\n' "$livebody" | grep -n "stale_of" | head -1 | cut -d: -f1)
  nov_pos=$(printf '%s\n' "$livebody" | grep -n "NO VERDICT YET" | head -1 | cut -d: -f1)
  if [ -n "$stale_pos" ] && [ -n "$nov_pos" ] && [ "$stale_pos" -lt "$nov_pos" ]; then pass=$((pass+1)); echo "PASS  zj the live path tests for a stale verdict before it says there is nothing to judge"
  else failn=$((failn+1)); echo "FAIL  zj the live path tests for a stale verdict before it says there is nothing to judge (stale_of at ${stale_pos:-nowhere}, NO VERDICT YET at ${nov_pos:-nowhere})"; fi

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
  # The conclusion the check carries has to come from the same place the gate's answer does, or the
  # job that posts it starts deciding for itself again. These three are the live states seen today.
  local dz; dz=$(mktemp -d)
  printf 'REFUSED: no GO verdict states PRODUCED BY, so the gate cannot tell\n' > "$dz/nogo.txt"
  printf 'REFUSED: a money-path change needs two distinct APPROVED BY values\n' > "$dz/ref.txt"
  local c1 c2 c3
  c1=$(conclusion_after 2 0 "$dz/nogo.txt"); c2=$(conclusion_after 2 2 "$dz/nogo.txt"); c3=$(conclusion_after 2 2 "$dz/ref.txt")
  rm -rf "$dz"
  if [ "$c1" = neutral ] && [ "$c2" = failure ] && [ "$c3" = failure ]; then pass=$((pass+1)); echo "PASS  zd a refusal with no GO at the head is neutral, the same refusal with a GO is failure (got: $c1 $c2 $c3)"
  else failn=$((failn+1)); echo "FAIL  zd a refusal with no GO at the head is neutral, the same refusal with a GO is failure (got: $c1 $c2 $c3)"; fi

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
  mutate no_head_scope z4
  mutate no_supersede z6
  mutate no_digest ze
  mutate stale_every_go zh
  mutate template_counts zl zm
  mutate money_always q2
  # zk, not q and not q2. q's diff is money, so the money rule refuses it and the claim that the
  # verdict-shape rule protects it was false. q2 is the non-money twin built to carry that claim,
  # and it does not carry it either: measured 2026-12-09, under this mutant q2 still exits 4 with
  # "no GO naming the head", because the mutant widens which line is read as the VERDICT and the
  # HEAD line inside the fence is still not read - so the twin stays green and proves nothing about
  # this rule. It stays as a case (a fenced verdict is not a verdict) but not as the red case.
  mutate loose_verdict zk
  echo "mutations: $([ "$rc" = 0 ] && echo 'every rule has a red case' || echo 'A RULE HAS NO RED CASE')"
  return $rc
}

# --- live mode ---------------------------------------------------------------
# Reads the API and writes the same three fixture files the self-test writes, so the code that
# runs in CI is the code the cases exercise.
api() { curl -sS -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" "$@"; }

conclusion_for() {
  # The conclusion a required context may carry for this outcome. Nothing to judge yet (4) and
  # could not judge (3) are neutral: neutral does not satisfy a required check, so the merge stays
  # blocked, but it is not a failure that sits on the head forever.
  case "$1" in
    0) echo success ;;
    3|4) echo neutral ;;
    *) echo failure ;;
  esac
}

# stale_of <comments.json> <digest> -> the lanes whose latest GO names a different diff, or nothing.
# Per lane, because a lane that re-signs has corrected itself; only its latest GO speaks for it. Old
# comments are correct when written and cannot be deleted in practice, so counting every GO would
# shut a PR for good the moment its diff moved and both lanes re-signed - the loop this change
# exists to end, reintroduced as a permanent block.
stale_of() {
  [ -n "${2:-}" ] || return 0
  [ "$MUTANT" = "no_digest" ] && return 0
  local group=1
  [ "$MUTANT" = "stale_every_go" ] && group=0
  go_rows "$1" | awk -F'\t' -v d="$2" -v group="$group" '
    { lane=$1; at=$2+0; dg=$4
      if (group==1) { if (!(lane in bat) || at>=bat[lane]) { bat[lane]=at; bd[lane]=dg } }
      else if (dg != "" && dg != d) bad[lane]=1 }
    END { if (group==1) for (l in bd) if (bd[l] != "" && bd[l] != d) bad[l]=1
          for (l in bad) print l }' | sort -u | awk 'BEGIN{ORS=""} NR>1{print ", "} {print}'
}

# post_check <repo> <head> <conclusion> <summary-file>
# One check run per head, updated in place - a second check run under the same name is the thing
# that could never be cleared. Both the pull_request job and the comment job call this, so a verdict
# comment refreshes the required context itself instead of waiting for someone to push.
post_check() {
  local api="https://api.github.com/repos/$1" head=$2 concl=$3 file=$4
  if [ "${POST_CHECK:-}" = "dry" ]; then
    echo "would post verdict-lanes $concl at $head"
    return 0
  fi
  : "${TOKEN:?posting a check needs GITHUB_TOKEN (or TOKEN)}"
  local existing
  existing=$(api "$api/commits/$head/check-runs?check_name=verdict-lanes&filter=all&per_page=100" \
    | jq -r '[.check_runs[]? | select(.name=="verdict-lanes" and (.app.slug=="github-actions"))] | sort_by(.started_at) | last | .id // empty')
  local summary; summary=$(head -c 60000 "$file")
  local resp
  if [ -n "$existing" ]; then
    jq -n --arg c "$concl" --arg t "$summary" '{conclusion:$c, output:{title:("merge gate: " + $c), summary:$t}}' > "$file.check.json"
    resp=$(api -X PATCH "$api/check-runs/$existing" -d @"$file.check.json")
    # A refused write that says nothing is worse than no write: the gate would read green while the
    # required context still said whatever it said before.
    if [ "$(printf '%s' "$resp" | jq -r '.id // empty')" != "$existing" ]; then
      echo "REFUSED: the check run could not be updated: $(printf '%s' "$resp" | jq -r '.message // . | tostring' | head -c 300)"
      return 2
    fi
    echo "verdict-lanes $existing updated to $concl at $head"
  else
    jq -n --arg c "$concl" --arg t "$summary" --arg h "$head" \
      '{name:"verdict-lanes", head_sha:$h, status:"completed", conclusion:$c, output:{title:("merge gate: " + $c), summary:$t}}' > "$file.check.json"
    resp=$(api -X POST "$api/check-runs" -d @"$file.check.json")
    if [ -z "$(printf '%s' "$resp" | jq -r '.id // empty')" ]; then
      echo "REFUSED: the check run could not be posted: $(printf '%s' "$resp" | jq -r '.message // . | tostring' | head -c 300)"
      return 2
    fi
    echo "verdict-lanes posted as $concl at $head"
  fi
}

# conclusion_after <rc> <go-at-head-count> <gate text file> -> the conclusion the required context
# may carry. Nothing to judge yet is neutral (it does not satisfy a required check, so the merge
# stays blocked, but it is not a failure that sits on the head for good); anything else is the gate's
# answer. The GO count is asked here, not taken from the exit code, because the gate runs from the
# base branch and that copy can be older than the message this reads.
conclusion_after() {
  case "$1" in
    0) echo success ;;
    3|4) echo neutral ;;
    *) if [ "${2:-1}" = 0 ] && grep -qE "no GO verdict states PRODUCED BY|no GO naming the head|NO VERDICT YET" "${3:-/dev/null}"; then
         echo neutral
       else
         echo failure
       fi ;;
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

  # The digest of the PR's OWN change: every file it touches, its status, and its patch, from the
  # merge base to the head. A merge from the base branch that touches none of those leaves this
  # identical, which is the whole point - a reviewer read this diff, and this is still this diff.
  local digest
  # The blob sha is in the hash because `patch` is ABSENT for binaries and for diffs too large to
  # return: with only the patch text, two file lists differing in a binary's bytes hash the same,
  # and a force-push that swaps a binary would keep a verdict about the old bytes.
  digest=$(jq -r '[ .[] | {f:.filename, s:.status, h:(.sha // ""), p:(.patch // "")} ] | sort_by(.f) | @json' "$dir/files.json" \
    | sha256sum | cut -d' ' -f1)

  jq -n --arg h "$head" --argjson m "${mergeable:-null}" --slurpfile hits "$dir/rpc_hits.json" \
     --slurpfile fl "$dir/files.json" --argjson bt "${touched:-[]}" --arg d "$digest" --arg mb "${mb:-}" \
     '{head:$h, mergeable:$m, files:[$fl[0][].filename], rpc_hits:($hits[0] // []), base_touched:$bt, diff_digest:$d, merge_base:$mb}' > "$dir/pr.json"

  api "$api/issues/$n/comments?per_page=100" |
    jq --arg login "$VERDICT_LOGIN" '[ .[] | select(.user.login == $login) | {author:.user.login, body:(.body // ""), at:(.created_at|fromdateiso8601)} ]' \
    > "$dir/comments.json"

  api "$api/commits/$head/check-runs?per_page=100" |
    jq '[.check_runs[] | {name, status, conclusion, completed_at, app: (.app.slug // "none")}]' > "$dir/checks.json"

  local produced
  produced=$(produced_of "$dir/comments.json" "$head" "$(jq -r '.diff_digest // ""' "$dir/pr.json")")
  echo "head: $head"
  echo "produced by (read from the verdict text, not authenticated): ${produced:-not stated}"
  if [ -z "$produced" ]; then
    # A lane whose latest GO names a different diff is a refusal, not "nothing to judge". Without
    # this, the stale sentence in gate() was unreachable from the live path: no GO matched, so this
    # returned "no verdict yet" and gate() never ran.
    local stale_lanes
    stale_lanes=$(stale_of "$dir/comments.json" "$(jq -r '.diff_digest // ""' "$dir/pr.json")")
    if [ -n "$stale_lanes" ]; then
      echo "REFUSED: a verdict names a change that is not this one - lane(s) $stale_lanes last signed a different diff. This gate computed the digest from merge base ${mb:-unknown} to head $head."
      echo "NOT MERGEABLE: 1 refusal(s)"
      rm -rf "$dir"; return 2
    fi
    echo "NO VERDICT YET: no GO verdict names a producing lane at this head, so there is nothing to judge. This is not a refusal - it is a head nobody has reviewed yet, and the verdicts are a response to the run that just happened."
    return 4
  fi
  case "$produced" in *" | "*) echo "REFUSED: the GO verdicts disagree about PRODUCED BY: $produced"; echo "NOT MERGEABLE: 1 refusal(s)"; return 2 ;; esac
  if [ "${mergeable:-null}" = "false" ]; then echo "REFUSED: GitHub reports the pull request as not mergeable"; echo "NOT MERGEABLE: 1 refusal(s)"; return 2; fi

  local rc out; out=$(mktemp)
  gate "$dir" "$produced" > "$out" 2>&1; rc=$?
  cat "$out"
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    { echo "## merge gate: #$n at \`$head\`"; echo '```'; cat "$out"; echo '```'; } >> "$GITHUB_STEP_SUMMARY"
  fi
  if [ -n "${POST_CHECK:-}" ]; then
    # 1, not 0, when the file cannot be read: an unreadable comment list must not turn a refusal
    # into a neutral by making the count look like "nobody signed this".
    local has=1
    [ -r "$dir/comments.json" ] && has=$(go_count_at "$dir/comments.json" "$head" "$digest")
    post_check "$repo" "$head" "$(conclusion_after "$rc" "${has:-1}" "$out")" "$out"
  fi
  rm -rf "$dir"
  return $rc
}

# print_diff <pr> <repo>: the head and the digest of the PR's own change, so a verdict can name the
# change it read rather than the sha of a commit that a base-branch merge will replace.
print_diff() {
  local n=$1 repo=$2 api="https://api.github.com/repos/$2" head files digest page=1 pg all=""
  : "${TOKEN:?reading a diff needs GITHUB_TOKEN (or TOKEN)}"
  head=$(api "$api/pulls/$n" | jq -r '.head.sha // empty')
  [ -n "$head" ] || { echo "could not read the head of #$n"; return 2; }
  while :; do
    pg=$(api "$api/pulls/$n/files?per_page=100&page=$page")
    [ "$(printf '%s' "$pg" | jq 'length' 2>/dev/null || echo 0)" -gt 0 ] || break
    all="$all$pg"
    [ "$(printf '%s' "$pg" | jq 'length')" -lt 100 ] && break
    page=$((page+1)); [ "$page" -gt 30 ] && break
  done
  files=$(printf '%s' "$all" | jq -s 'add // []')
  digest=$(printf '%s' "$files" | jq -r '[ .[] | {f:.filename, s:.status, h:(.sha // ""), p:(.patch // "")} ] | sort_by(.f) | @json' | sha256sum | cut -d' ' -f1)
  local mb
  mb=$(api "$api/compare/$(api "$api/pulls/$n" | jq -r '.base.sha')...$head" | jq -r '.merge_base_commit.sha // empty')
  echo "HEAD: $head"
  echo "BASE: ${mb:-unknown}"
  echo "DIFF: $digest"
}

case "${1:-}" in
  --self-test)
    if [ "${2:-}" = "--mutants" ]; then mutations; exit $?; fi
    self_test; exit $? ;;
  --pr)
    shift; PRN=$1; shift; REPO=${GITHUB_REPOSITORY:-}
    while [ $# -gt 0 ]; do case "$1" in
      --repo) REPO=$2; shift 2 ;;
      --post-check) [ -n "${POST_CHECK:-}" ] || POST_CHECK=1; shift ;;
      *) shift ;; esac; done
    live "$PRN" "$REPO"; exit $? ;;
  --diff)
    shift; DPRN=$1; shift; DREPO=${GITHUB_REPOSITORY:-}
    while [ $# -gt 0 ]; do case "$1" in --repo) DREPO=$2; shift 2 ;; *) shift ;; esac; done
    print_diff "$DPRN" "$DREPO"; exit $? ;;
  "") echo "usage: merge_gate.sh --pr N --repo owner/name [--post-check] | --diff N --repo owner/name | --self-test [--mutants]" >&2; exit 2 ;;
  *) echo "merge_gate.sh: merge-side mode is not wired; use --pr N or --self-test" >&2; exit 9 ;;
esac
