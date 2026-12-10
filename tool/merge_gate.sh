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

# The lane a producer string names, as one comparable key. The registry lists the strings verdicts
# have actually used, and one lane can appear under more than one of them: `ci lane`, `delwaqty CI`
# and `delwaqty-ci` are one lane. Comparing the raw strings made two verdicts that agree about who
# produced a change read as a disagreement - a head that was signed by both lanes in front of the
# owner was refused on a capital letter and a prefix. So the comparison is on this key, while what
# the verdicts actually said is still printed verbatim.
#
# One key per lane, whatever the spelling:
#   - case and runs of spaces are folded;
#   - a hyphen or an underscore is a space, so `delwaqty-bot` and `Delwaqty Bot` are one lane. This
#     was deliberately not done at first, on the argument that `cashier lane` and `cashier-lane` are
#     different strings. They are the same lane, and the argument had a cost nobody measured: a lane
#     could produce under one spelling and approve under the other, was not subtracted as the
#     producing lane, and counted as one of the two approvals a money path needs. Measured on
#     2026-12-10 at 7dcf2d14: PRODUCED BY `Delwaqty Bot` with APPROVED BY `delwaqty-bot` and the
#     security GO was GATE PASS. PRODUCED BY `Delwaqty CI` with APPROVED BY `Delwaqty CI` - the
#     identical string - was GATE PASS as well, because the producer key was norm() and the
#     approver key was this one, so one lane was two keys and signed its own change twice;
#   - a leading `delwaqty ` and a trailing ` lane` are dropped, so `Delwaqty DB lane` and `db` are
#     one lane, and `merge lane` and `Delwaqty merge lane` are one lane.
lane_canon() {
  if [ "$MUTANT" = "no_lane_canon_fold" ]; then norm "$1" | sed 's/^delwaqty //'; return 0; fi
  norm "$1" | tr '_-' '  ' | tr -s ' ' | sed -e 's/^delwaqty //' -e 's/ *$//' -e 's/ lane$//'
}

# canon_set <raw list joined by " | "> -> the distinct lanes it names, joined by " | ".
canon_set() {
  if [ "$MUTANT" = "raw_producer_compare" ]; then printf '%s' "$1"; return 0; fi
  printf '%s' "$1" | awk -v mut="$MUTANT" -F'[|]' '{
    n=0
    for (i=1;i<=NF;i++) {
      v=$i
      # \r is not a space. A verdict written through the web form ends every line CRLF, and
      # producers_at_head captures PRODUCED BY with a jq scan that never touches field_of, so this
      # trim is the only one the producer passes through. Without \r in the class one lane that
      # signed twice reads as two and the gate refuses a head both lanes approved (#1465).
      if (mut == "no_cr_producer_strip") gsub(/^[ \t]+|[ \t]+$/, "", v); else gsub(/^[ \t\r]+|[ \t\r]+$/, "", v)
      if (v=="") continue
      v=tolower(v); gsub(/[ \t]+/," ",v); sub(/^delwaqty /,"",v)
      if (!(v in seen)) { seen[v]=1; out[n++]=v }
    }
    s=""; for (i=0;i<n;i++) s = s (i ? " | " : "") out[i]
    print s
  }'
}

# producers_at_head <comments.json> <head> -> the PRODUCED BY values of the GO verdicts that name
# that head, joined by " | ". A GO that names an older head is not evidence about this one: reading
# the producer from every GO on the pull request meant a head that had moved after a GO existed was
# judged against a producer that had never seen it, and read REFUSED instead of the neutral "nothing
# to judge yet" the gate is supposed to post for a head nobody has reviewed.
producers_at_head() {
  jq -r --arg head "$2" --arg mut "$MUTANT" '
    def names_head($h):
      if $mut == "strict_head" then . == $h
      else ((gsub("[`*\\s]"; "") | ascii_downcase)) as $s
        | (($s | length) >= 7) and ($h | startswith($s))
      end;
    [ .[]
      | select(.body|test("(?m)^VERDICT:\\s*GO"))
      | { p: ([.body | scan("(?m)^PRODUCED BY:[ ]*(.+)")] | (.[0][0] // "")),
          h: ([.body | scan("(?m)^HEAD:[ ]*([^\\n]+)")] | (.[0][0] // "")) }
      | select($mut == "producer_from_any_head" or (.h | names_head($head)))
      | .p ] | unique | join(" | ")' "$1" 2>/dev/null || true
}

# names_tree <HEAD line value> <head> -> 0 when that HEAD line names the head being judged.
# One reader for both sides of the comparison. A HEAD line is read the way
# check_pr_verdict.py's names_head() reads it: backticks and asterisks stripped, lower-cased, a
# prefix of at least seven characters. If the approver path accepted `3bca70d3` while the producer
# path counted no producer for the same comment, a head whose verdicts all carry an abbreviated HEAD
# line would read NO VERDICT YET and post neutral - the signed pull request that looks unreviewed.
names_tree() {
  local s=$1 head=$2
  if [ "$MUTANT" = "strict_head" ]; then [ "$s" = "$head" ] && return 0; return 1; fi
  [ -n "$s" ] || return 1
  s=$(printf '%s' "$s" | tr -d '`*' | tr 'A-Z' 'a-z')
  [ "${#s}" -ge 7 ] || return 1
  case "$head" in "$s"*) return 0 ;; esac
  return 1
}

# The lane registry: the only producer and approver names the gate will accept. Read from the same
# checkout as this script, so a lane list a pull request adds cannot vouch for that pull request.
# The registry is always the one beside this script. It is deliberately not configurable: a gate
# whose rules can be pointed at another file by an environment variable is a gate that will be
# pointed at another file, by someone who believes they are fixing something.
LANE_LIST="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lanes.txt"
# The registry is read in two sections, and the gate reads them differently:
#   [section: lanes]            a lane: usable as PRODUCED BY and as APPROVED BY
#   [section: producers-only]   a historical appendix: usable as PRODUCED BY, refused as APPROVED BY
# An entry before the first marker is a lane, so a file whose markers are lost or mistyped behaves as
# it did before the sections existed. The failure mode of a marker typo must not be "every producer
# is unregistered" or "every name is accepted".
# Every line that begins with `[section:` must parse as one of the two markers. A marker that does
# not parse does not fail: it leaves `sec` at whatever the previous marker set, so a mistyped
# `[section:producers-only]` leaves the file in the lanes section and silently promotes every
# historical producer name into the approving set. `keeper` and `Elsayed Mohamed` would approve
# again, through a typo, with nothing red. So an unrecognised marker is a refusal.
lane_marker_errors() { # -> one line per marker that does not parse
  awk '
    { sub(/#.*/, "") }
    {
      line = $0
      gsub(/^[ \t]+|[ \t]+$/, "", line)
      if (line ~ /^\[section:/ && line !~ /^\[section:[ \t]*(lanes|producers-only)[ \t]*\]$/) print line
    }
  ' "$LANE_LIST"
}

lane_section_entries() { # -> "<section><TAB><entry>" per entry, comments stripped
  awk '
    { sub(/#.*/, "") }
    {
      line = $0
      gsub(/^[ \t]+|[ \t]+$/, "", line)
      if (line == "") next
      if (line ~ /^\[section:[ \t]*lanes[ \t]*\]$/) { sec = "lanes"; next }
      if (line ~ /^\[section:[ \t]*producers-only[ \t]*\]$/) { sec = "producers"; next }
      if (sec == "") sec = "lanes"
      printf "%s\t%s\n", sec, line
    }
  ' "$LANE_LIST"
}

# lane_registered <value> [approver|producer] -> 0 when the registry lists that lane.
# The default is producer, because a producer is what a caller means when it does not say.
lane_registered() {
  local want mode sec e
  want=$(lane_canon "$1"); mode=${2:-producer}
  [ -n "$want" ] || return 1
  [ -r "$LANE_LIST" ] || return 1
  while IFS=$'\t' read -r sec e; do
    [ -n "$e" ] || continue
    [ "$mode" = "approver" ] && [ "$sec" != "lanes" ] && continue
    [ "$(lane_canon "$e")" = "$want" ] && return 0
  done < <(lane_section_entries)
  return 1
}

# lane_registered_any <list joined by " | "> -> 0 when at least one of the spellings it carries is a
# lane the registry lists. The registry is the list of spellings verdicts actually used, so it is read
# against the spelling a verdict wrote. canon_set is for comparing lanes to each other, not for asking
# whether a name is known: it strips a leading `delwaqty `, and where the registry's only entry for a
# lane is the prefixed form - `Delwaqty DB lane`, and there is no bare `db lane` line - a registry
# check made on the canonical form refuses a lane that is on the list. Measured on #1570, where two
# GOs named that producer as `DB lane` and `Delwaqty DB lane` and the gate refused the head as
# unregistered. A head whose verdicts name two different lanes is caught by the disagreement test
# before this, on the canonical form, so accepting any registered spelling cannot merge two lanes.
lane_registered_any() { # <list joined by " | "> [approver|producer]
  local s mode=${2:-producer}
  # The trailing newline is load-bearing: read returns non-zero at EOF without one, the while body
  # never runs, and every producer reads as unregistered.
  while IFS= read -r s; do
    [ -n "$(norm "$s")" ] || continue
    lane_registered "$s" "$mode" && return 0
  done < <(printf '%s\n' "$1" | tr '|' '\n')
  return 1
}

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
#
#
# The set the rule counted, by lane and comment id, for the summary. Every approver the gate found
# is printed, not only the verdict it chose to publish: on a money path the two lanes and their
# comment ids are what a reader needs to reconstruct the approval afterwards, and the summary is
# the only place that survives an edited or deleted comment. A lane in the producing set is
# skipped, because a lane's own GO is not an approval of its own change.
print_approvers() {
  local prod=$1; shift
  local row lane cid
  for row in "${@:-}"; do
    [ -n "$row" ] || continue
    lane=${row%%|*}
    cid=${row##*|}
    [ -n "$lane" ] || continue
    printf '%s\n' "$prod" | grep -qxF -- "$lane" && continue
    echo "  APPROVER: $lane  comment $cid"
  done
}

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
  # tr -d '\r' is the whole of it. A verdict written through the web form ends every line CRLF, and
  # a trim on one field cannot fix a body whose every line ends the same way: HEAD and APPROVED BY
  # kept the \r, so a security GO sitting in the comments was read as a lane that never signed and
  # the gate reported "Found: code reviewer" twice on a body that held two lanes.
  printf '%s\n' "$1" | awk '
    /^[[:space:]]*```/ { f = !f; next }
    f == 1 { next }
    /^[[:space:]]*>/ { next }
    { print }' | { if [ "$MUTANT" = "no_cr_strip" ]; then cat; else tr -d '\r'; fi; } | sed -n "s/^${2}:[[:space:]]*//p" | head -1
}

# --- the logic, over three fixture files -------------------------------------
# pr.json      { "head": "<sha>", "files": ["path", ...], "rpc_hits": [{file,rpc}], "base_touched": [path] }
# comments.json [{ "author": "login", "body": "HEAD: ...\nVERDICT: ...\n...", "at": 1 }]
# checks.json  [{ "name": "...", "status": "completed", "conclusion": "success", "app": "github-actions" }]
gate() {
  local dir=$1 produced=$2 approved=${3:-} produced_raw=${4:-$2}
  local head; head=$(jq -r .head "$dir/pr.json")
  local files=(); mapfile -t files < <(jq -r '.files[]?' "$dir/pr.json")
  # The producer is keyed the same way an approver is. Keying it with norm() made `Delwaqty CI`
  # produce as `delwaqty ci` and approve as `ci`, so the producing lane was never subtracted and its
  # own GO counted as one of the two lanes a money path needs.
  # EVERY lane named as a producer at this head is subtracted, not the newest one. A verdict's
  # PRODUCED BY is a field two lanes can disagree about, and the safe reading of a disagreement is
  # that all the lanes it names are suspect as approvers - not that the last one to speak is the one
  # to trust. Newest-wins was tried in #1632 and the code reviewer broke it with a fixture: the
  # security GO names cashier-lane as producer, cashier-lane then posts its own GO naming ci lane,
  # and with only the newest subtracted the producing lane's own signature counts as one of the two
  # approvals. Measured here: GATE PASS on a money path where one lane approved its own change.
  # A GO whose PRODUCED BY is not a lane is malformed, and a malformed field is ignored with a
  # warning rather than counted as a disagreement. The field means "a lane on this list produced the
  # change", so a value outside the list is not a competing claim about production - it is not a
  # claim at all. Counting it as one let a single stray comment block a head permanently, and a lane
  # cannot edit or delete a comment through its integration, so the only ways out were deleting a
  # comment from the record or closing the pull request.
  local kept=() raw_part ids
  while IFS= read -r raw_part; do
    raw_part=$(norm "$raw_part")
    [ -n "$raw_part" ] || continue
    if lane_registered_any "$raw_part"; then
      kept+=("$raw_part")
      continue
    fi
    ids=$(jq -r --arg w "$raw_part" '[.[] | select(((.body // "") | test("(?im)^PRODUCED BY:[[:space:]]*" + ($w | gsub("[^a-z0-9 ]"; "."))))) | .id] | map(tostring) | join(", ")' "$dir/comments.json")
    echo "WARNING: comment(s) ${ids:-none} name PRODUCED BY '$raw_part' at head $head, which is not a lane in tool/lanes.txt. That verdict is ignored for the producer rule: PRODUCED BY names the lane that produced the change, and a value outside the list is not a claim about production."
  done < <(printf '%s\n' "$produced_raw" | tr '|' '\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  if [ "${#kept[@]}" -gt 0 ]; then
    produced_raw=$(printf '%s | ' "${kept[@]}"); produced_raw=${produced_raw% | }
    produced=$(printf '%s | ' "${kept[@]}"); produced=${produced% | }
  fi
  local pset=() p
  if [ "$MUTANT" = "no_union_subtract" ]; then
    # The rule as it shipped at 7dcf2d14: one key, and it is the whole raw string. With two lanes
    # named as producers that key matches neither, so neither is subtracted and the producing
    # lane's own GO counts as an approval. This is the mutant that makes zp1 and zp2 red.
    pset=("$(norm "$produced")")
  else
    while IFS= read -r p; do
      p=$(norm "$p"); [ -n "$p" ] || continue
      if [ "$MUTANT" = "no_producer_canon" ]; then pset+=("$p"); else pset+=("$(lane_canon "$p")"); fi
    done < <(printf '%s\n' "$produced_raw" | tr '|' '\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  fi
  local fails=0

  # 0a. an unregistered producer is a refusal, never "no lane conflict". The two-lane rule subtracts
  # the producing lane from the approving set by name, so a producer outside the registry subtracts
  # nothing and two unrelated lane names carry a money change whose producer nobody can look up.
  if [ "$MUTANT" != "no_lane_registry" ] && ! lane_registered_any "$produced_raw"; then
    echo "REFUSED: PRODUCED BY '$produced_raw' is not a registered lane (tool/lanes.txt). The gate subtracts the producing lane by name, so an unregistered producer subtracts nothing and the two-lane rule can be satisfied by lanes approving work nobody can attribute."
    fails=$((fails+1))
  fi


  # 0a1. a producer recognised only in the historical appendix names an account or a label, not a
  # lane. A warning, not a refusal: those entries exist so a verdict already written that way keeps
  # its meaning, and the field is declarative either way - the git author is the shared account on
  # every commit, so nothing here proves who produced the change. The reader of a summary needs the
  # distinction, printed where they will see it.
  if [ "$MUTANT" != "no_lane_registry" ] && lane_registered_any "$produced_raw" \
     && ! lane_registered_any "$produced_raw" approver; then
    echo "WARNING: PRODUCED BY names an account or a historical label, not a lane. PRODUCED BY names the lane that produced the change. This value is recognised so verdicts already written that way keep their meaning, and it cannot approve anything; the field is declarative and nothing in the gate proves it."
  fi

  # 0a2. a registry marker that does not parse is a refusal, never a fallthrough to the section
  # above it. See lane_marker_errors.
  if [ "$MUTANT" != "no_marker_strict" ]; then
    local mk; mk=$(lane_marker_errors)
    if [ -n "$mk" ]; then
      echo "REFUSED: tool/lanes.txt carries a line that begins with '[section:' and is not a recognised section marker: $mk. A marker that does not parse leaves the previous section in force, which silently promotes the producers-only appendix into the approving set."
      fails=$((fails+1))
    fi
  fi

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
  local idx n total go_lanes=() go_rows=() hold_lanes=() l
  total=$(jq 'length' "$dir/comments.json")
  for ((idx=0; idx<total; idx++)); do
    local body v lane ch
    body=$(jq -r --argjson i "$idx" '.[$i].body // ""' "$dir/comments.json")
    v=$(verdict_of "$body")
    lane=$(norm "$(field_of "$body" "APPROVED BY")")
    # The approving set is compared against a canonical producer, so the lane a GO names is
    # canonicalised here too. Comparing a canonical producer against a normed approver used two
    # alphabets: `delwaqty ci lane` became `ci lane` on the producing side and stayed
    # `delwaqty ci lane` on the approving side, so the producing lane was never subtracted and its
    # own GO counted as one of the two lanes a money path needs. The HOLD path below keeps the
    # normed spelling, because there it matches the text a lane wrote rather than the lane's key.
    lane_key=$(lane_canon "$lane")
    ch=$(field_of "$body" "HEAD" | tr -d ' ')
    case "$v" in
      GO)
        if [ -n "$ch" ] && names_tree "$ch" "$head" && [ -n "$lane_key" ]; then
          # An approver is a lane the registry lists, or it is not an approval. The header of
          # tool/lanes.txt has always said so - "a PRODUCED BY or APPROVED BY value that is not on
          # this list is a refusal in the gate" - and the gate checked only the producer, which is
          # worse than not saying it: a money path was carried by one real lane and any string.
          # Measured on 2026-12-10 at 7dcf2d14, APPROVED BY `ghost lane` beside the security GO was
          # GATE PASS. A producers-only appendix entry is refused here too: it can produce, it
          # cannot approve.
          if [ "$MUTANT" != "no_approver_registry" ] && ! lane_registered_any "$lane" approver; then
            echo "REFUSED: a GO at this head names APPROVED BY '$lane', which is not a registered approving lane (tool/lanes.txt). An approval by a name the registry does not list is an approval by nobody, and the two-lane rule would count it."
            fails=$((fails+1))
          else
            go_lanes+=("$lane_key")
            # The comment id travels with the lane. A summary that names only the verdict it
            # published is a pointer to a comment that can be edited or deleted, and then the
            # record of who approved a money path goes with it.
            go_rows+=("$lane_key|$(jq -r --argjson i "$idx" '.[$i].id // 0' "$dir/comments.json")")
          fi
        fi ;;
      HOLD) hold_lanes+=("$lane|$(jq -r --argjson i "$idx" '.[$i].at // 0' "$dir/comments.json")") ;;
      NOGO) echo "REFUSED: a lane posted VERDICT: NO-GO, which approves nothing"; fails=$((fails+1)) ;;
      *) ;;
    esac
  done

  local distinct=() d
  for l in "${go_lanes[@]:-}"; do [ -n "$l" ] && ! grep -qx "$l" <<<"$(printf '%s\n' "${distinct[@]:-}")" && distinct+=("$l"); done
  local nonproducing=()
  for d in "${distinct[@]:-}"; do
    [ -n "$d" ] || continue
    printf '%s\n' "${pset[@]:-}" | grep -qxF -- "$d" && continue
    nonproducing+=("$d")
  done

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
    echo "APPROVERS COUNTED for this money path: ${#nonproducing[@]} distinct non-producing lane(s), security reviewer required among them"
    print_approvers "$(printf '%s\n' "${pset[@]:-}")" "${go_rows[@]:-}"
    if [ "${#nonproducing[@]}" -lt 2 ]; then
      echo "REFUSED: a money-path change needs two distinct APPROVED BY values, neither the producing lane. Found: ${nonproducing[*]:-none}"
      fails=$((fails+1))
      [ "${#nonproducing[@]}" -gt 0 ] || NOVERDICT=1
    fi
    if [ "$MUTANT" = "no_security" ]; then
      :
    elif grep -qx "$(lane_canon "$SECURITY_LANE")" <<<"$(printf '%s\n' "${nonproducing[@]:-}")"; then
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
    echo "APPROVERS COUNTED: ${#nonproducing[@]} distinct non-producing lane(s)"
    print_approvers "$(printf '%s\n' "${pset[@]:-}")" "${go_rows[@]:-}"
  fi

  if [ -n "$approved" ]; then
    if grep -qx "$(lane_canon "$(norm "$approved")")" <<<"$(printf '%s\n' "${go_lanes[@]:-}")"; then :; else
      echo "APPROVER CONTRADICTION: no GO naming this head names '$approved'"; fails=$((fails+1))
    fi
  fi

  # 3. HOLDs: cleared only by a GO from the same lane, posted later, naming the head being merged.
  # Both comparisons use the same readers as the rest of the gate: the lane is canonicalised on both
  # sides, so a HOLD answered by its own lane spelled with the `delwaqty ` prefix is answered, and the
  # HEAD line is read by names_head, so an abbreviated, backticked HEAD answers a HOLD exactly as a
  # full one does. A gate that refuses a properly answered HOLD teaches people to distrust a refusal,
  # and every other refusal here is real.
  if [ "$MUTANT" != "no_sticky_hold" ]; then
    local entry hlane hat answer hkey
    for entry in "${hold_lanes[@]:-}"; do
      [ -n "$entry" ] || continue
      hlane=${entry%%|*}; hat=${entry##*|}
      if [ -z "$hlane" ]; then
        echo "REFUSED: a HOLD carries no lane, so it cannot be answered. Ask the holder to name itself in APPROVED BY."
        fails=$((fails+1)); continue
      fi
      if [ "$MUTANT" = "normed_hold_lane" ]; then hkey=$(norm "$hlane"); else hkey=$(lane_canon "$hlane"); fi
      answer=$(jq -r --argjson at "$hat" --arg lane "$hkey" --arg head "$head" --arg mut "$MUTANT" '
        def lane_key: gsub("^\\s+|\\s+$";"") | gsub("\\s+";" ") | ascii_downcase | sub("^delwaqty ";"");
        def names_head($h):
          if $mut == "strict_head" then . == $h
          else ((gsub("[`*\\s]"; "") | ascii_downcase)) as $s
            | (($s | length) >= 7) and ($h | startswith($s))
          end;
        [ .[] | select((.at // 0) > $at) | (.body // "") as $b
          | select(($b|test("(?m)^VERDICT:\\s*GO")) or ($b|test("(?m)^HEAD:.*\\nVERDICT:\\s*GO")))
          | select((([$b | scan("(?im)^APPROVED BY:[ ]*(.+)")] | (.[0][0] // "")
                     | if $mut == "normed_hold_lane" then gsub("\\s+";" ") | ascii_downcase else lane_key end)
                   | startswith($lane)))
          | select((([$b | scan("(?m)^HEAD:[ ]*([^\\n]+)")] | (.[0][0] // "")) | names_head($head)))
        ] | length' "$dir/comments.json")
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
# --- the gate's own anchoring -------------------------------------------------
# The registry and this script are read from the tree the merge-gate workflow checks out, so a pull
# request that adds a lane to tool/lanes.txt and then relies on it is judged against the base
# commit's registry and refused. That property is not in gate(): gate() cannot see the pull
# request's registry at all, so no fixture can express the difference, and a fixture that tried
# would prove nothing. The property lives in one line of .github/workflows/merge-gate.yml, and this
# asserts that line. Each rule below is proved by a copy of the real workflow with exactly that rule
# removed, in the self-test, because an assertion that has never been red is an assertion about
# nothing.
#
# What it does not prove: that the workflow file on GitHub is the one in this checkout. A change to
# this workflow is a tool/ and .github/workflows/ change, which the gate treats as money, so it
# needs two lanes and the security lane before it lands.
job_block() { # <workflow> <job id> -> that job's lines
  awk -v want="$2" '
    /^  [A-Za-z0-9_.-]+:[[:space:]]*$/ { name=$0; sub(/^  /,"",name); sub(/:.*/,"",name); inblk=(name==want) }
    inblk { print }
  ' "$1"
}

assert_gate_anchoring() { # <merge-gate.yml> <merge_gate.sh> -> 0 when the gate is anchored
  local wf=$1 script=$2 gjob rjob base bad=0 nco nref
  if [ "$MUTANT" = "no_anchoring" ]; then return 0; fi
  if [ ! -r "$wf" ]; then echo "REFUSED: $wf is not readable, so the anchoring of the gate cannot be checked"; return 1; fi
  if [ ! -r "$script" ]; then echo "REFUSED: $script is not readable, so the registry it reads cannot be checked"; return 1; fi

  gjob=$(job_block "$wf" gate)
  if [ -z "$gjob" ]; then
    echo "REFUSED: $wf has no 'gate' job, so there is nothing whose checkout can be pinned"; bad=1
  elif ! printf '%s\n' "$gjob" | grep -q 'check-runs'; then
    echo "REFUSED: the 'gate' job in $wf does not write a check run, so it is not the job that sets the verdict. This would be pinning a job that decides nothing"; bad=1
  else
    nco=$(printf '%s\n' "$gjob" | grep -cE '^[[:space:]]*(-[[:space:]]+)?uses:[[:space:]]*actions/checkout@' || true)
    if [ "${nco:-0}" -ne 1 ]; then
      echo "REFUSED: the 'gate' job in $wf has ${nco:-0} actions/checkout steps. A second checkout is a second tree, and the registry is read from whichever tree the job runs in"; bad=1
    fi
    nref=$(printf '%s\n' "$gjob" | grep -cE '^[[:space:]]+ref:[[:space:]]*\$\{\{[[:space:]]*steps\.base\.outputs\.sha[[:space:]]*\}\}[[:space:]]*$' || true)
    if [ "${nref:-0}" -ne 1 ]; then
      echo "REFUSED: the checkout in the 'gate' job of $wf does not pin ref: \${{ steps.base.outputs.sha }}. The registry and this script are read from that checkout, so a checkout of any other commit lets a pull request extend the registry that judges it"; bad=1
    fi
    # The ref is pinned to an output, so the output is what matters. A step that resolves the base
    # from a head makes the pinned ref a checkout of the head, with every rule above still satisfied.
    base=$(printf '%s\n' "$gjob" | awk '/id:[[:space:]]*base[[:space:]]*$/{f=1} f&&/^      - /{exit} f{print}')
    if [ -z "$base" ]; then
      echo "REFUSED: the 'gate' job in $wf has no step with id: base, so the ref it checks out is an output nothing produces"; bad=1
    else
      if ! printf '%s\n' "$base" | grep -q '\.base\.sha'; then
        echo "REFUSED: the step that resolves the base in $wf does not read .base.sha, so what it resolves is not the base"; bad=1
      fi
      if printf '%s\n' "$base" | grep -qE '\.head\.sha|pull_request\.head'; then
        echo "REFUSED: the step that resolves the base in $wf reads a head. The checkout is pinned to this step's output, so a base resolved from a head is a checkout of the head"; bad=1
      fi
    fi
  fi

  # No ref anywhere in the file may be a head. Comments are stripped first: a note about the head
  # sha is not a checkout of it.
  if sed 's/#.*//' "$wf" | grep -qE '^[[:space:]]+ref:.*(pull_request\.head\.sha|pull_request\.merge_commit_sha|github\.head_ref|refs/pull/|github\.sha[^a-z])'; then
    echo "REFUSED: $wf checks out a pull request head in a ref:. The tree that judges a pull request must not be the pull request's own"; bad=1
  fi

  rjob=$(job_block "$wf" verdict-report-on-comment)
  if printf '%s\n' "$rjob" | grep -q 'check-runs'; then
    echo "REFUSED: the report job in $wf writes a check run. It checks out the default branch, so it must not be able to set the verdict"; bad=1
  fi

  if grep -qE '^LANE_LIST="\$\{LANE_LIST|^LANE_LIST="\$\{LANES_FILE' "$script"; then
    echo "REFUSED: $script takes the registry path from the environment. A gate whose rules can be pointed at another file is a gate that will be pointed at another file"; bad=1
  fi
  if ! grep -qF 'LANE_LIST="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lanes.txt"' "$script"; then
    echo "REFUSED: $script does not read its registry from the directory it lives in, so the registry and the script can come from different trees"; bad=1
  fi

  if [ "$bad" = 0 ]; then echo "anchored: the gate job reads the registry and the script from the pull request's base commit"; fi
  return "$bad"
}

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

  cmt() { jq -nc --arg b "$1" --argjson at "${2:-1}" '{id:$at, author:"delwaqtyapp", body:$b, at:$at}'; }
  body() { printf 'HEAD: %s\nVERDICT: %s\nAPPROVED BY: %s\nPRODUCED BY: %s' "$1" "$2" "$3" "$4"; }
  # The same body as written on Windows: every line ends CRLF. Not a hypothetical - a verdict posted
  # through the web form arrives that way, and its GO stopped counting.
  crlf() { printf '%s' "$1" | sed 's/$/\r/'; }

  run_case() { # name want dir produced approved commentsfile [checks] [text]
    local name=$1 want=$2 dir=$3 produced=$4 approved=$5 cf=$6 checksf=${7:-} wanttext=${8:-}
    local d2 out got ok=1
    d2=$(mktemp -d); cp "$dir" "$d2/pr.json"; cp "$cf" "$d2/comments.json"
    if [ -n "$checksf" ]; then cp "$checksf" "$d2/checks.json"; else cp "$tmp/checks_ok.json" "$d2/checks.json"; fi
    out=$(gate "$d2" "$produced" "$approved" "${9:-$produced}" 2>&1); got=$?
    [ "$got" = "$want" ] || ok=0
    if [ -n "$wanttext" ] && ! grep -qF -- "$wanttext" <<<"$out"; then ok=0; fi
    if [ "$ok" = 1 ]; then pass=$((pass+1)); echo "PASS  $name (exit $got)"; else failn=$((failn+1)); echo "FAIL  $name (exit $got, wanted $want${wanttext:+, containing: $wanttext})"; fi
    printf '%s\n' "$out" | sed 's/^/      /'
    rm -rf "$d2"
  }
  w() { printf '%s\n' "$@" | jq -s '.'; }

  w "$(cmt "$(body "$head" GO 'code reviewer' 'CI lane')" 2)" > "$tmp/a.json"
  w "$(cmt "$(body "$head" GO 'security reviewer' 'security reviewer')" 1)" "$(cmt "$(body "$head" GO 'code reviewer' 'security reviewer')" 2)" > "$tmp/zz.json"
  w "$(cmt "$(body "$head" GO 'code reviewer' 'ci lane')" 1)" "$(cmt "$(body "$head" GO 'security reviewer' 'decision lane')" 2)" > "$tmp/zp4.json"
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
  run_case "b2 the money pass prints every approver it counted, with the comment id" 0 "$tmp/money.json" "CI lane" "" "$tmp/b.json" "" "APPROVER: security reviewer  comment 3"
  run_case "b3 the money pass prints the other approver too" 0 "$tmp/money.json" "CI lane" "" "$tmp/b.json" "" "APPROVER: code reviewer  comment 2"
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
  # The producing lane is not an approver of its own change: the counted set must not name it.
  d2=$(mktemp -d); cp "$tmp/money.json" "$d2/pr.json"; cp "$tmp/zz.json" "$d2/comments.json"; cp "$tmp/checks_ok.json" "$d2/checks.json"
  out=$(gate "$d2" "security reviewer" "" "security reviewer" 2>&1) || true
  if grep -qF -- "APPROVER: security reviewer" <<<"$out"; then failn=$((failn+1)); echo "FAIL  the counted approvers include the producing lane"; else pass=$((pass+1)); echo "PASS  the counted approvers exclude the producing lane"; fi
  if grep -qF -- "APPROVER: code reviewer  comment 2" <<<"$out"; then pass=$((pass+1)); echo "PASS  the counted approvers name the other lane"; else failn=$((failn+1)); echo "FAIL  the counted approvers lost the other lane"; fi
  rm -rf "$d2"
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
  run_case "z4 an unregistered producer refuses even with two lanes green" 2 "$tmp/money.json" "anyone at all" "" "$tmp/b.json" "" "is not a registered lane"
  # One lane, two spellings, and the registry carrying only the prefixed one. The registry check used
  # to be made on the canonical form, which strips `delwaqty `, so the name it looked for was `db lane`
  # and tool/lanes.txt has no such line: the gate refused a head whose producer is on the list. Real
  # case, #1570 at 331de9d1.
  w "$(cmt "$(body "$head" GO 'code reviewer' 'DB lane')" 2)" "$(cmt "$(body "$head" GO 'security reviewer' 'Delwaqty DB lane')" 3)" > "$tmp/zdb.json"
  run_case "zdb one lane written two ways, the prefixed spelling on the registry" 0 "$tmp/money.json" "db lane" "" "$tmp/zdb.json" "" "GATE PASS" "DB lane | Delwaqty DB lane"
  # The producer is compared as a lane, not as the string a verdict happened to use, and only GOs
  # that name the head being judged contribute one. Both were measured on a real pull request at a
  # real head: two lanes signed the same change as `ci lane` and `delwaqty CI lane`, and the gate
  # refused a head both had approved, printing "the GO verdicts disagree about PRODUCED BY".
  local pc
  pc=$(canon_set "ci lane | delwaqty CI lane | delwaqty ci lane")
  if [ "$pc" = "ci lane" ]; then pass=$((pass+1)); echo "PASS  zd three spellings of one lane canon to one lane"
  else failn=$((failn+1)); echo "FAIL  zd canon_set said '$pc', wanted 'ci lane'"; fi
  pc=$(canon_set "ci lane | security reviewer")
  if [ "$pc" = "ci lane | security reviewer" ]; then pass=$((pass+1)); echo "PASS  ze two different lanes still disagree after canonicalisation"
  else failn=$((failn+1)); echo "FAIL  ze canon_set said '$pc', wanted 'ci lane | security reviewer'"; fi
  w "$(cmt "$(body "$head" GO 'code reviewer' 'ci lane')" 2)" "$(cmt "$(body "$head" GO 'security reviewer' 'delwaqty CI lane')" 3)" > "$tmp/zspell.json"
  pc=$(canon_set "$(producers_at_head "$tmp/zspell.json" "$head")")
  if [ "$pc" = "ci lane" ]; then pass=$((pass+1)); echo "PASS  zf two lanes naming one producer two ways agree at the head"
  else failn=$((failn+1)); echo "FAIL  zf producers at the head said '$pc', wanted 'ci lane'"; fi
  # The producing lane's own GO is not a second lane, however that lane spells itself. Before the
  # approving set was canonicalised, `delwaqty ci lane` was subtracted as `ci lane` while its own GO
  # stayed `delwaqty ci lane`, so a money change carried by one lane counted that lane twice and
  # passed on a single independent review. This case is red on the old code and green on the fix.
  w "$(cmt "$(body "$head" GO 'delwaqty ci lane' 'ci lane')" 2)" "$(cmt "$(body "$head" GO 'security reviewer' 'ci lane')" 3)" > "$tmp/zh.json"
  run_case "zh the producing lane's own GO, spelled with the prefix, is not a second lane" 2 "$tmp/money.json" "ci lane" "" "$tmp/zh.json" "" "needs two distinct APPROVED BY values"
  w "$(cmt "$(body "$other" GO 'code reviewer' 'ci lane')" 2)" > "$tmp/zold.json"
  pc=$(producers_at_head "$tmp/zold.json" "$head")
  if [ -z "$pc" ]; then pass=$((pass+1)); echo "PASS  zg a GO naming an older head contributes no producer at this one"
  else failn=$((failn+1)); echo "FAIL  zg an older GO supplied producer '$pc' at a head it does not name"; fi
  # One reader for both sides: an abbreviated, backticked HEAD line names the same head whether the
  # gate is counting an approver or reading the producer, so a head whose verdicts all abbreviate
  # reads as reviewed rather than as NO VERDICT YET.
  w "$(cmt "$(body "$head" GO 'security reviewer' 'ci lane')" 2)" "$(cmt "$(body '`1111111`' GO 'code reviewer' 'ci lane')" 3)" > "$tmp/zi.json"
  run_case "zi an abbreviated, backticked HEAD line counts as an approver at this head" 0 "$tmp/money.json" "ci lane" "" "$tmp/zi.json"
  w "$(cmt "$(body '`1111111`' GO 'code reviewer' 'ci lane')" 2)" > "$tmp/zj.json"
  pc=$(producers_at_head "$tmp/zj.json" "$head")
  if [ "$pc" = "ci lane" ]; then pass=$((pass+1)); echo "PASS  zj producers_at_head reads the same abbreviated HEAD line"
  else failn=$((failn+1)); echo "FAIL  zj producers_at_head said '$pc' for an abbreviated HEAD line, wanted 'ci lane'"; fi

  # No full-sha HEAD line anywhere in this fixture: both approvers abbreviate and backtick their HEAD
  # line, so nothing but the shared reader can supply either lane. If a case like this one passes only
  # because a full-head GO sat beside the abbreviated one, it is green for the wrong reason.
  w "$(cmt "$(body '`1111111`' GO 'security reviewer' 'ci lane')" 2)" "$(cmt "$(body '`1111111`' GO 'code reviewer' 'ci lane')" 3)" > "$tmp/zm.json"
  run_case "zm a money PR whose only two GOs both abbreviate their HEAD line still counts two lanes" 0 "$tmp/money.json" "ci lane" "" "$tmp/zm.json"
  w "$(cmt "$(body "$head" HOLD 'security reviewer' 'cashier-lane')" 1)" "$(cmt "$(body '`1111111`' GO 'security reviewer' 'cashier-lane')" 3)" > "$tmp/zk.json"
  run_case "zk a HOLD answered by an abbreviated, backticked HEAD line is answered" 0 "$tmp/code.json" "cashier-lane" "" "$tmp/zk.json"
  w "$(cmt "$(body "$head" HOLD 'delwaqty ci lane' 'cashier-lane')" 1)" "$(cmt "$(body "$head" GO 'ci lane' 'cashier-lane')" 3)" > "$tmp/zl.json"
  run_case "zl a HOLD answered by its own lane spelled with the prefix is answered" 0 "$tmp/code.json" "cashier-lane" "" "$tmp/zl.json"
  # A verdict written through the web form ends every line CRLF. Before the strip in field_of the
  # security lane's GO was invisible: HEAD and APPROVED BY carried the \r, the gate saw one lane on a
  # money PR and refused, naming the code lane twice on a body that held two.
  w "$(cmt "$(body "$head" GO 'code reviewer' 'ci lane')" 2)" "$(cmt "$(crlf "$(body "$head" GO 'security reviewer' 'ci lane')")" 3)" > "$tmp/zn.json"
  run_case "zn a CRLF security GO beside an LF code GO is two lanes" 0 "$tmp/money.json" "ci lane" "" "$tmp/zn.json"
  local cn; cn=$(field_of "$(crlf "$(body "$head" GO 'security reviewer' 'ci lane')")" "APPROVED BY")
  if [ "$cn" = "security reviewer" ]; then pass=$((pass+1)); echo "PASS  znb field_of reads APPROVED BY out of a CRLF body"
  else failn=$((failn+1)); echo "FAIL  znb field_of left something in APPROVED BY (got: $(printf '%s' "$cn" | od -c | head -1))"; fi
  # The producer half of the same carriage return. producers_at_head reads PRODUCED BY with a jq
  # scan, so a CRLF verdict's producer kept its \r and canon_set did not trim it: two verdicts from
  # one lane arrived as "ci lane | ci lane\r", which the gate reads as two lanes. #1465, one lane in
  # place of two.
  w "$(cmt "$(body "$head" GO 'code reviewer' 'ci lane')" 2)" "$(cmt "$(crlf "$(body "$head" GO 'security reviewer' 'ci lane')")" 3)" > "$tmp/zo.json"
  local co; co=$(canon_set "$(producers_at_head "$tmp/zo.json" "$head")")
  if [ "$co" = "ci lane" ]; then pass=$((pass+1)); echo "PASS  zob canon_set folds a CRLF PRODUCED BY into the one lane that wrote it"
  else failn=$((failn+1)); echo "FAIL  zob canon_set gave '$(printf '%s' "$co" | od -c | head -1)' for one lane spelled twice"; fi
  run_case "zo a CRLF PRODUCED BY does not turn one lane into two" 0 "$tmp/money.json" "$co" "" "$tmp/zo.json"

  local rep=0 rc
  for i in $(seq 1 20); do
    is_money $(jq -r '.files[]' "$tmp/bigmoney.json") ; rc=$?
    [ "$rc" = 0 ] || rep=$((rep+1))
  done
  if [ "$rep" = 0 ] && ! is_money lib/features/cart/presentation/cart_page.dart; then pass=$((pass+1)); echo "  OK:  is_money answers money for 300 paths 20 of 20 times, and non-money for a client path"
  else failn=$((failn+1)); echo "FAIL  is_money lost $rep of 20 calls on 300 money paths, or called a client path money"; fi

  # The mapping the required check depends on. A refusal and a run that could not judge are
  # failures; nothing to judge yet publishes nothing at all, because a required check is satisfied
  # by success, skipped or neutral and only absence blocks.
  local m ok=1
  for pair in "0:success" "3:failure" "4:absent" "2:failure"; do
    m=$(conclusion_for "${pair%%:*}")
    [ "$m" = "${pair##*:}" ] || { ok=0; echo "      conclusion_for(${pair%%:*}) said $m, wanted ${pair##*:}"; }
  done
  if [ "$ok" = 1 ]; then pass=$((pass+1)); echo "PASS  zc conclusion mapping: pass success, could-not-judge failure, nothing-to-judge absent, refusal failure"; else failn=$((failn+1)); echo "FAIL  zc conclusion mapping"; fi

  # --- the registry, on both fields --------------------------------------------
  # Every case below was GATE PASS before this change, measured against the shipped gate() at
  # 7dcf2d14 with a money-path fixture and all six required contexts green.
  w "$(cmt "$(body "$head" GO 'security reviewer' 'ci lane')" 2)" "$(cmt "$(body "$head" GO 'ghost lane' 'ci lane')" 3)" > "$tmp/zp.json"
  run_case "zp an APPROVED BY that is not a registered lane is a refusal" 2 "$tmp/money.json" "ci lane" "" "$tmp/zp.json" "" "is not a registered approving lane"

  w "$(cmt "$(body "$head" GO 'Delwaqty CI' 'Delwaqty CI')" 2)" "$(cmt "$(body "$head" GO 'security reviewer' 'Delwaqty CI')" 3)" > "$tmp/zq.json"
  run_case "zq the producing lane's own GO, the same prefixed spelling on both sides" 2 "$tmp/money.json" "Delwaqty CI" "" "$tmp/zq.json" "" "needs two distinct APPROVED BY values"

  w "$(cmt "$(body "$head" GO 'delwaqty-bot' 'Delwaqty Bot')" 2)" "$(cmt "$(body "$head" GO 'security reviewer' 'Delwaqty Bot')" 3)" > "$tmp/zr.json"
  run_case "zr a hyphen and a space are one lane, producing and approving" 2 "$tmp/money.json" "Delwaqty Bot" "" "$tmp/zr.json" "" "needs two distinct APPROVED BY values"

  w "$(cmt "$(body "$head" GO 'delwaqtyapp' 'ci lane')" 2)" "$(cmt "$(body "$head" GO 'security reviewer' 'ci lane')" 3)" > "$tmp/zs.json"
  run_case "zs a producers-only appendix entry cannot approve" 2 "$tmp/money.json" "ci lane" "" "$tmp/zs.json" "" "is not a registered approving lane"

  w "$(cmt "$(body "$head" GO 'code reviewer' 'instinct')" 2)" "$(cmt "$(body "$head" GO 'security reviewer' 'instinct')" 3)" > "$tmp/zt.json"
  run_case "zt a producers-only appendix entry is still a producer" 0 "$tmp/money.json" "instinct" "" "$tmp/zt.json" "" "GATE PASS"
  run_case "zt2 a producers-only producer prints the account warning" 0 "$tmp/money.json" "instinct" "" "$tmp/zt.json" "" "names an account or a historical label"

  # --- every producer named at the head is subtracted, not the newest -------------------
  # The reviewer's fixture against #1632. Two GOs at the head on a money path: the security GO
  # names cashier-lane as the producer, then cashier-lane posts its own GO naming ci lane. Under
  # newest-wins only ci lane is subtracted, cashier-lane is not, and the producing lane's own
  # signature counts as one of the two approvals. Under the union both are subtracted.
  w "$(cmt "$(body "$head" GO 'security reviewer' 'cashier-lane')" 2)" \
    "$(cmt "$(body "$head" GO 'cashier-lane' 'ci lane')" 3)" > "$tmp/zp1.json"
  run_case "zp1 the producing lane signs its own change, second GO renaming the producer" 2 "$tmp/money.json" "cashier lane | ci lane" "" "$tmp/zp1.json" "" "needs two distinct APPROVED BY values"
  # The same two comments in the other order. Newest-wins decides a different lane here, which is
  # the point: a rule whose answer depends on which lane posted last is not a rule about who
  # produced the change.
  w "$(cmt "$(body "$head" GO 'cashier-lane' 'ci lane')" 2)" \
    "$(cmt "$(body "$head" GO 'security reviewer' 'cashier-lane')" 3)" > "$tmp/zp2.json"
  run_case "zp2 the same two GOs in the other order are refused the same way" 2 "$tmp/money.json" "ci lane | cashier lane" "" "$tmp/zp2.json" "" "needs two distinct APPROVED BY values"
  # #1620's real shape, and the reason #1632 existed: two lanes name the producer differently and
  # both of them approve. Neither named lane is an approver, so both approvals stand.
  w "$(cmt "$(body "$head" GO 'security reviewer' 'Elsayed Mohamed')" 2)" \
    "$(cmt "$(body "$head" GO 'code reviewer' 'delwaqty ci lane')" 3)" > "$tmp/zp3.json"
  run_case "zp3 two lanes disagree about the producer and both approve it: still a pass" 0 "$tmp/money.json" "Elsayed Mohamed | delwaqty ci lane" "" "$tmp/zp3.json" "" "GATE PASS"
  run_case "zp5 an unregistered producer value is ignored with a warning, not a disagreement" 0 "$tmp/money.json" "decision lane | delwaqty ci lane" "" "$tmp/zp4.json" "" "WARNING: comment(s) 2 name PRODUCED BY"

  # A marker that does not parse must refuse. Without this, `[section:producers_only]` leaves the
  # file in the lanes section and `keeper` - an appendix entry - approves a money path again.
  sed 's/^\[section: producers-only\]$/[section:producers_only]/' "$LANE_LIST" > "$tmp/lanes_typo.txt"
  if ! grep -qx '\[section:producers_only\]' "$tmp/lanes_typo.txt"; then
    echo "      FIXTURE: tool/lanes.txt has no '[section: producers-only]' line to mistype"
  fi
  w "$(cmt "$(body "$head" GO 'security reviewer' 'ci lane')" 2)" \
    "$(cmt "$(body "$head" GO 'keeper' 'ci lane')" 3)" > "$tmp/zmk.json"
  LANE_LIST_SAVED="$LANE_LIST"; LANE_LIST="$tmp/lanes_typo.txt"
  run_case "zmk a mistyped section marker is a refusal, not a fallthrough" 2 "$tmp/money.json" "ci lane" "" "$tmp/zmk.json" "" "is not a recognised section marker"
  LANE_LIST="$LANE_LIST_SAVED"

  # --- the anchoring of the gate, which no fixture can express -----------------
  local root; root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
  anchor_case() { # name want workflow script
    local name=$1 want=$2 aw=$3 as=$4 out got ok=1
    out=$(assert_gate_anchoring "$aw" "$as" 2>&1); got=$?
    [ "$got" = "$want" ] || ok=0
    if [ "$ok" = 1 ]; then pass=$((pass+1)); echo "PASS  $name (exit $got)"; else failn=$((failn+1)); echo "FAIL  $name (exit $got, wanted $want)"; fi
    printf '%s\n' "$out" | sed 's/^/      /'
  }
  local GW="$root/.github/workflows/merge-gate.yml" GS="$root/tool/merge_gate.sh"
  anchor_case "zaa the real merge-gate.yml reads its rules from the pull request's base commit" 0 "$GW" "$GS"
  sed 's/steps\.base\.outputs\.sha/github.event.pull_request.head.sha/' "$GW" > "$tmp/wf_head.yml"
  anchor_case "zab a checkout of the pull request head is refused" 1 "$tmp/wf_head.yml" "$GS"
  sed 's/steps\.base\.outputs\.sha/github.sha/' "$GW" > "$tmp/wf_sha.yml"
  anchor_case "zac a checkout of the event's sha instead of the resolved base is refused" 1 "$tmp/wf_sha.yml" "$GS"
  sed 's|^      - uses: actions/checkout@v4$|      - uses: actions/checkout@v4\n      - uses: actions/checkout@v4|' "$GW" > "$tmp/wf_two.yml"
  anchor_case "zad a second checkout in the gate job is refused" 1 "$tmp/wf_two.yml" "$GS"
  sed 's/^  gate:$/  not-gate:/' "$GW" > "$tmp/wf_nogate.yml"
  anchor_case "zae a workflow with no gate job is refused" 1 "$tmp/wf_nogate.yml" "$GS"
  sed 's/\.base\.sha/.head.sha/' "$GW" > "$tmp/wf_basehead.yml"
  anchor_case "zah a base resolved from a head is refused, though the ref line is unchanged" 1 "$tmp/wf_basehead.yml" "$GS"
  cp "$GS" "$tmp/script_env.sh"; printf 'LANE_LIST="${LANES_FILE:-$LANE_LIST}"\n' >> "$tmp/script_env.sh"
  anchor_case "zaf a registry path taken from the environment is refused" 1 "$GW" "$tmp/script_env.sh"
  sed 's|pwd)/lanes.txt"|pwd)/../lanes.txt"|' "$GS" > "$tmp/script_rel.sh"
  anchor_case "zag a registry read from outside the script's own directory is refused" 1 "$GW" "$tmp/script_rel.sh"

  rm -rf "$tmp"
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
  mutate no_lane_registry z4
  mutate no_sticky_hold d
  mutate no_money_paths a
  mutate no_rpc_rule n
  mutate no_staleness u
  mutate raw_producer_compare zd zf
  mutate producer_from_any_head zg
  mutate strict_head zi zj zk zm
  mutate normed_hold_lane zl
  mutate no_cr_strip zn znb
  mutate no_cr_producer_strip zo zob
  # The rules the registry work added on 2026-12-10: an approver must be a registered lane, the
  # producer and the approver are keyed the same way, and the workflow that runs the gate is
  # anchored to the base commit.
  mutate no_approver_registry zp zs
  mutate no_lane_canon_fold zr
  mutate no_producer_canon zq
  mutate no_union_subtract zp1 zp2
  mutate no_marker_strict zmk
  mutate no_anchoring zab zac zad zae zaf zag
  echo "mutations: $([ "$rc" = 0 ] && echo 'every rule has a red case' || echo 'A RULE HAS NO RED CASE')"
  return $rc
}

# --- live mode ---------------------------------------------------------------
# Reads the API and writes the same three fixture files the self-test writes, so the code that
# runs in CI is the code the cases exercise.
api() { curl -sS -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" "$@"; }

conclusion_for() {
  # The conclusion a required context may carry for this outcome. A required status check is
  # satisfied by success, skipped OR neutral, so neutral blocks nothing: nothing to judge yet (4)
  # publishes NO check run at all, and the required context reads "Expected" and blocks. Could not
  # judge (3) is an error and publishes failure, because publishing nothing there would leave an
  # earlier success standing at a head this run could not read.
  case "$1" in
    0) echo success ;;
    4) echo absent ;;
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

  jq -n --arg h "$head" --argjson m "${mergeable:-null}" --slurpfile hits "$dir/rpc_hits.json" \
     --slurpfile fl "$dir/files.json" --argjson bt "${touched:-[]}" \
     '{head:$h, mergeable:$m, files:[$fl[0][].filename], rpc_hits:($hits[0] // []), base_touched:$bt}' > "$dir/pr.json"

  api "$api/issues/$n/comments?per_page=100" |
    jq --arg login "$VERDICT_LOGIN" '[ .[] | select(.user.login == $login) | {author:.user.login, body:(.body // ""), at:(.created_at|fromdateiso8601)} ]' \
    > "$dir/comments.json"

  api "$api/commits/$head/check-runs?per_page=100" |
    jq '[.check_runs[] | {name, status, conclusion, completed_at, app: (.app.slug // "none")}]' > "$dir/checks.json"

  local produced_raw produced
  produced_raw=$(producers_at_head "$dir/comments.json" "$head")
  produced=$(canon_set "$produced_raw")
  echo "head: $head"
  echo "produced by (read from the verdict text, not authenticated): ${produced_raw:-not stated}"
  if [ -z "$produced" ]; then
    echo "NO VERDICT YET: no GO verdict names a producing lane at this head, so there is nothing to judge. This is not a refusal - it is a head nobody has reviewed yet, and the verdicts are a response to the run that just happened."
    return 4
  fi
  # The disagreement test is on the lane each verdict names, not on the string it used to name it.
  case "$produced" in *" | "*) echo "REFUSED: the GO verdicts disagree about PRODUCED BY: $produced_raw"; echo "NOT MERGEABLE: 1 refusal(s)"; return 2 ;; esac
  if [ "${mergeable:-null}" = "false" ]; then echo "REFUSED: GitHub reports the pull request as not mergeable"; echo "NOT MERGEABLE: 1 refusal(s)"; return 2; fi

  local rc; gate "$dir" "$produced" "" "$produced_raw"; rc=$?
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    { echo "## merge gate: #$n at \`$head\`"; echo '```'; gate "$dir" "$produced" "" "$produced_raw" 2>&1; echo '```'; } >> "$GITHUB_STEP_SUMMARY"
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
