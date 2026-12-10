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

norm() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -s ' ' | sed 's/^ *//;s/ *$//'; return 0; }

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
  return 0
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
  return 0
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
  return 0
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
  return 0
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
  return 0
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

# approver_lanes <APPROVED BY value> -> the distinct lanes it names, one per line, each canonicalised.
# A GO names one approving lane. A composite - `cashier-lane | code reviewer` - was accepted because
# the registry check is satisfied by one part, and it was never subtracted because the producer keys
# are single lanes, so one comment gave a producing lane its own second signature. Refusing a
# composite is not the same as counting its parts: `security reviewer | security-reviewer` folds to
# one lane under lane_canon and is that lane, so the parts are canonicalised and deduped before
# anything is counted. They are also kept apart until each has been canonicalised - folding the
# whole string first runs the parts together (`ci lane | code reviewer` becomes the single key
# `cicode reviewer`), which reads as one lane and passes.
approver_lanes() {
  if [ "$MUTANT" = "composite_approver" ]; then lane_canon "$1"; return 0; fi
  local part
  local -a parts=()
  local -A seen=()
  while IFS= read -r part; do
    part=$(lane_canon "$part")
    [ -n "$part" ] || continue
    [ -n "${seen[$part]:-}" ] && continue
    seen[$part]=1; parts+=("$part")
  done < <(printf '%s\n' "$1" | tr '|' '\n')
  [ "${#parts[@]}" -gt 0 ] || return 0
  printf '%s\n' "${parts[@]}"
  return 0
}

money_paths_hit() {
  local f p
  for f in "$@"; do for p in "${MONEY_PATHS[@]}"; do
    case "$f" in "$p"*) echo "  $f   (matched $p)"; break ;; esac
  done; done
  return 0
}
# Not "money_paths_hit | grep -q .": grep -q exits at its first match, the writer can take SIGPIPE,
# and under pipefail that reads as "no match" - a money diff classed non-money once it names more
# than ~20 files. Capture first, then test; no pipe, so nothing can be cut off.
is_money() { [ -n "$(money_paths_hit "$@")" ]; return $?; }

# rpc_hits_from <hits.tsv> <out> -> the distinct money-RPC hits, or a refusal.
#
# The hits are collected as tab-separated text and turned into JSON here, so a filename that
# contains a double quote cannot produce invalid JSON: it used to be printf'd straight into a JSON
# object, and one quote in a path took the read into its default branch.
rpc_hits_from() {
  local raw=$1 out=$2
  if [ "$MUTANT" = "hits_default_empty" ]; then
    jq -R -s 'split("\n") | map(select(length > 0) | split("\t") | {file: .[0], rpc: .[1]}) | unique' "$raw" > "$out" 2>/dev/null || echo '[]' > "$out"
    return 0
  fi
  if ! jq -R -s 'split("\n") | map(select(length > 0) | split("\t") | {file: .[0], rpc: .[1]}) | unique' "$raw" > "$out"; then
    echo "REFUSED: the money-RPC hit list could not be read, so the gate cannot tell whether this pull request touches a money RPC"
    return 1
  fi
  if ! jq -e 'type == "array"' "$out" > /dev/null 2>&1; then
    echo "REFUSED: the money-RPC hit list is not a JSON array, so the gate cannot tell whether this pull request touches a money RPC"
    return 1
  fi
  return 0
}

# read_changed_files <api-base> <pr> <dir> -> the changed-file pages, or a refusal.
#
# The page loop broke on `jq 'length' -gt 0`, and an error body is an object whose length is its key
# count: {"message":..., "documentation_url":...} is 2, not 0. So a 403 rate limit did not break the
# loop, it was written as page 1 and read as "fewer than 100, so that was the last page". The add
# that followed then failed over [array, object], files.json ended up empty, and every later step
# read "this pull request touches no lib/ or pos/ path": a money change judged as non-money, in the
# read that decides whether the money rules apply at all.
#
# "The API stopped answering" and "there are no more files" are different facts and only one of them
# is a reason to judge the pull request. Each page must be an array or the run refuses naming the
# page; the assembled list must be an array before anything reads it; and the page cap refuses
# rather than breaking, because a truncated list is a partial list.
read_changed_files() {
  local base=$1 n=$2 dir=$3 page=1 pg cnt got=0
  if [ "$MUTANT" = "files_error_body" ]; then
    # the old loop, kept so a case can go red without it
    while :; do
      pg=$(api "$base/pulls/$n/files?per_page=100&page=$page")
      [ "$(printf '%s' "$pg" | jq 'length' 2>/dev/null || echo 0)" -gt 0 ] || break
      printf '%s' "$pg" > "$dir/page_$page.json"
      [ "$(printf '%s' "$pg" | jq 'length')" -lt 100 ] && break
      page=$((page+1)); [ "$page" -gt 30 ] && break
    done
    jq -s 'add // []' "$dir"/page_*.json > "$dir/files.json" 2>/dev/null || true
    return 0
  fi
  while :; do
    pg=$(api "$base/pulls/$n/files?per_page=100&page=$page")
    if ! printf '%s' "$pg" | jq -e 'type == "array"' > /dev/null 2>&1; then
      echo "REFUSED: page $page of the changed-file list on #$n is not a JSON array, so the gate cannot tell what this pull request touches"
      return 1
    fi
    cnt=$(printf '%s' "$pg" | jq 'length')
    printf '%s' "$pg" > "$dir/page_$page.json"; got=$((got + 1))
    [ "$cnt" -lt 100 ] && break
    page=$((page + 1))
    if [ "$page" -gt 30 ]; then
      echo "REFUSED: more than 3000 changed files on #$n, so the changed-file list cannot be read in one pass"
      return 1
    fi
  done
  if [ "$got" = 0 ]; then
    echo "REFUSED: no page of the changed-file list on #$n could be read, so the gate cannot tell what it touches"
    return 1
  fi
  if ! jq -s 'add // []' "$dir"/page_*.json > "$dir/files.json"; then
    echo "REFUSED: the changed-file list on #$n could not be assembled from its pages"
    return 1
  fi
  if ! jq -e 'type == "array"' "$dir/files.json" > /dev/null 2>&1; then
    echo "REFUSED: the changed-file list on #$n is not a JSON array, so the gate cannot tell what this pull request touches"
    return 1
  fi
  return 0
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
  return 0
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
  return 0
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

  # 1b. the winning verdict per lane, at this head
  # A lane's verdict at this head is its latest one, and the reduction is over verdicts, not over
  # GOs: under "latest GO wins" a lane that posts GO and then HOLD still counts as approving, so a
  # reviewer who finds a defect after signing has no way to withdraw the signature. A lane whose
  # latest verdict at this head is a HOLD does not approve, and one whose latest verdict is a GO
  # does, whatever it said before.
  #
  # The head filter runs inside the same scan, before the reduction. If the reduction were global, a
  # lane signing a newer head would retroactively void its signature on an older one, and a head
  # mid-merge would lose a lane with nobody saying so.
  #
  # The order is the comment id, not created_at: GitHub's timestamps are second-granular and two
  # verdicts from one lane can share a second, while the id is monotonic per repository. Ordering by
  # timestamp gives an arbitrary winner on exactly the case this rule exists to settle.
  #
  # The winning set is printed, one line per lane, because "why did this head pass?" has to be
  # answerable afterwards. It also makes the one unsafe direction visible: deleting a comment can
  # only remove the newest verdict, so a lane that deletes its latest GO reverts to an older one, and
  # a log naming the comment ids makes that a deliberate, visible act rather than a silent one.
  local -A win_id=() win_kind=() win_prod=()
  local wi wtotal wb wv wh wl wid wkey
  wtotal=$(jq 'length' "$dir/comments.json")
  for ((wi=0; wi<wtotal; wi++)); do
    wb=$(jq -r --argjson i "$wi" '.[$i].body // ""' "$dir/comments.json")
    wv=$(verdict_of "$wb")
    [ "$wv" = "OTHER" ] && continue
    if [ "$MUTANT" != "global_supersede" ]; then
      wh=$(field_of "$wb" "HEAD" | tr -d ' ')
      names_tree "$wh" "$head" || continue
    fi
    wl=$(norm "$(field_of "$wb" "APPROVED BY")")
    wkey=$(lane_canon "$wl")
    [ -n "$wkey" ] || continue
    wid=$(jq -r --argjson i "$wi" '(.[$i].id // ($i + 1))' "$dir/comments.json")
    if [ -z "${win_id[$wkey]:-}" ] || [ "${wid:-0}" -gt "${win_id[$wkey]}" ]; then
      win_id[$wkey]=$wid; win_kind[$wkey]=$wv; win_prod[$wkey]=$(field_of "$wb" "PRODUCED BY")
    fi
  done
  if [ "${#win_id[@]}" -gt 0 ]; then
    echo "winning verdict per lane at this head (lane | comment id | verdict | PRODUCED BY):"
    while IFS= read -r wkey; do
      printf '  %s | %s | %s | %s\n' "$wkey" "${win_id[$wkey]}" "${win_kind[$wkey]}" "${win_prod[$wkey]:-not stated}"
    done < <(printf '%s\n' "${!win_id[@]}" | sort)
  fi

  # 2. verdicts naming this head
  local idx n total go_lanes=() hold_lanes=() l
  total=$(jq 'length' "$dir/comments.json")
  for ((idx=0; idx<total; idx++)); do
    local body v lane ch cid lane_key
    local -a apart=()
    body=$(jq -r --argjson i "$idx" '.[$i].body // ""' "$dir/comments.json")
    cid=$(jq -r --argjson i "$idx" '(.[$i].id // ($i + 1))' "$dir/comments.json")
    v=$(verdict_of "$body")
    lane=$(norm "$(field_of "$body" "APPROVED BY")")
    # The approving set is compared against a canonical producer, so the lane a GO names is
    # canonicalised here too. Comparing a canonical producer against a normed approver used two
    # alphabets: `delwaqty ci lane` became `ci lane` on the producing side and stayed
    # `delwaqty ci lane` on the approving side, so the producing lane was never subtracted and its
    # own GO counted as one of the two lanes a money path needs. The HOLD path below keeps the
    # normed spelling, because there it matches the text a lane wrote rather than the lane's key.
    # The lane key this verdict is reduced on: the same key the winning set above is built with, so
    # a composite is compared as the composite it is and refused below rather than being read as
    # its first part.
    local nkey; nkey=$(lane_canon "$lane")
    # The approving set is built here, and a composite APPROVED BY is split, canonicalised and
    # deduped here: one lane is the key, more than one is a refusal below, and none is not an
    # approval at all. See approver_lanes.
    mapfile -t apart < <(approver_lanes "$lane")
    lane_key=${apart[0]:-}
    ch=$(field_of "$body" "HEAD" | tr -d ' ')
    case "$v" in
      GO)
        if [ -n "$ch" ] && names_tree "$ch" "$head" && [ -n "$lane_key" ]; then
          # A GO that names this head and states no PRODUCED BY leaves the lane that produced the
          # change unsubtracted, and it is the quietest way through: producers_at_head() returns an
          # empty producer, canon_set() drops it, no " | " survives, the disagreement test has
          # nothing to see, and the producing lane's own GO counts as one of the two approvals.
          # Measured on the reviewer's fixture: a security GO naming `delwaqty ci lane` beside a
          # `cashier-lane` GO with APPROVED BY: cashier-lane and no producer line was GATE PASS.
          local praw pcanon
          praw=$(field_of "$body" "PRODUCED BY")
          if [ "$MUTANT" = "raw_producer_field" ]; then pcanon=$praw; else pcanon=$(canon_set "$praw"); fi
          if [ "$MUTANT" != "no_supersede" ] && [ -n "$nkey" ] && [ "${win_id[$nkey]:-}" != "$cid" ]; then
            echo "SUPERSEDED: GO comment $cid names APPROVED BY '$lane', and that lane's latest verdict at this head is comment ${win_id[$nkey]} (${win_kind[$nkey]}). Only a lane's latest verdict at this head counts, so this GO approves nothing and its PRODUCED BY is not subtracted from anyone."
          # The test is on the canonical set, not on the raw string: an empty field and a field that
          # canonicalises to nothing are the same thing, and `PRODUCED BY: |` is non-empty while
          # naming no lane at all. Testing the raw string let a GO pass per-verdict validation and
          # contribute no producer key, so nothing was subtracted and the lane approved its own work.
          elif [ "$MUTANT" != "no_missing_producer" ] && [ -z "$pcanon" ]; then
            if [ -z "$praw" ]; then
              echo "REFUSED: GO comment $cid at this head names APPROVED BY '$lane' and carries no PRODUCED BY: line. The gate subtracts the producing lane from the approvers by name, so a GO with no PRODUCED BY leaves the lane that produced the change unsubtracted and free to approve its own work. Re-post that verdict with a PRODUCED BY: line naming the producing lane."
            else
              echo "REFUSED: GO comment $cid at this head names APPROVED BY '$lane' and carries a PRODUCED BY that names no lane ('$praw'). A separator is not a lane: the canonical set it reduces to is empty, so nothing is subtracted and the lane that produced the change approves its own work. Re-post that verdict with a PRODUCED BY: line naming the producing lane."
            fi
            fails=$((fails+1))
          # An approver is one lane. Two lanes in one APPROVED BY is not an approval by either of
          # them: one part satisfied the registry and the composite was never subtracted, so one
          # comment supplied a producing lane its own second signature.
          elif [ "$MUTANT" != "composite_approver" ] && [ "${#apart[@]}" -gt 1 ]; then
            echo "REFUSED: GO comment $cid at this head names APPROVED BY '$lane', which is ${#apart[@]} lanes (${apart[*]}). A GO names one approving lane. A composite satisfied the registry check because one part registers, and it was never subtracted because the composite is not a producer key, so a single comment could supply the second signature for the lane that produced the change."
            fails=$((fails+1))
          # An approver is a lane the registry lists, or it is not an approval. The header of
          # tool/lanes.txt has always said so - "a PRODUCED BY or APPROVED BY value that is not on
          # this list is a refusal in the gate" - and the gate checked only the producer, which is
          # worse than not saying it: a money path was carried by one real lane and any string.
          # Measured on 2026-12-10 at 7dcf2d14, APPROVED BY `ghost lane` beside the security GO was
          # GATE PASS. A producers-only appendix entry is refused here too: it can produce, it
          # cannot approve.
          elif [ "$MUTANT" != "no_approver_registry" ] && ! lane_registered_any "$lane" approver; then
            echo "REFUSED: a GO at this head names APPROVED BY '$lane', which is not a registered approving lane (tool/lanes.txt). An approval by a name the registry does not list is an approval by nobody, and the two-lane rule would count it."
            fails=$((fails+1))
          else
            go_lanes+=("$lane_key")
          fi
        fi ;;
      HOLD) hold_lanes+=("$lane|$cid") ;;
      NOGO)
        # A NO-GO that names no head cannot be superseded and cannot be ignored. The reduction is
        # built from verdicts that name this head, so a headless NO-GO never enters it: the lane's
        # earlier GO was the winner, this NO-GO's id did not match it, and the refusal was replaced
        # by SUPERSEDED - the GO stayed counted and the gate reported PASS. It is refused instead,
        # and the message names the missing field so the lane can re-post.
        if [ -z "$ch" ] && [ "$MUTANT" != "no_headless_nogo" ]; then
          echo "REFUSED: NO-GO comment $cid names APPROVED BY '$lane' and carries no HEAD: line, so the gate cannot tell which head it judges. A NO-GO that names no head is neither superseded nor ignored: re-post it with a HEAD: line naming the head it is about."
          fails=$((fails+1))
        elif [ -n "$ch" ] && ! names_tree "$ch" "$head"; then
          : # a NO-GO that names another head is not a verdict about this one, the same as a GO
        elif [ "$MUTANT" != "no_supersede" ] && [ -n "$nkey" ] && [ "${win_id[$nkey]:-}" != "$cid" ]; then
          echo "SUPERSEDED: NO-GO comment $cid names APPROVED BY '$lane', and that lane's latest verdict at this head is comment ${win_id[$nkey]} (${win_kind[$nkey]}). A lane's later GO at the same head withdraws its own NO-GO."
        else
          echo "REFUSED: a lane posted VERDICT: NO-GO, which approves nothing"; fails=$((fails+1))
        fi ;;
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

  # A head whose verdicts name more than one producer is a disagreement, and a disagreement is what
  # a lane needs in order to approve its own work under the other spelling of the producer. The
  # subtraction settles it silently; this says so. A GO from a lane the verdicts name as a producer
  # is a refusal here, because which lane produced the change is a question two verdicts answer
  # differently, and neither of them can be trusted to decide who may approve it.
  #
  # live() used to refuse every such head before gate() ran - `case "$produced" in *" | "*)` - which
  # refused #1620, where two lanes named the producer two ways and neither named lane approved, and
  # which left this rule and the union subtraction with no case they could reach. Here a
  # disagreement nobody approves from is still a pass; one that carries an approval from a lane it
  # names as a producer is not.
  local pcount; pcount=$(printf '%s\n' "${pset[@]:-}" | sed '/^$/d' | sort -u | wc -l)
  if [ "$MUTANT" != "no_disagreement_refusal" ] && [ "${pcount:-0}" -gt 1 ]; then
    for d in "${distinct[@]:-}"; do
      [ -n "$d" ] || continue
      printf '%s\n' "${pset[@]:-}" | grep -qxF -- "$d" || continue
      echo "REFUSED: the GO verdicts at this head disagree about PRODUCED BY (${produced_raw:-not stated}), and a GO approves as '$d', which is one of the lanes they name as a producer. A lane cannot approve a change another verdict says it produced. Re-post the verdict that carries the wrong PRODUCED BY, so the gate subtracts the one lane that produced it."
      fails=$((fails+1))
    done
  fi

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
      # The answer is a later verdict from the same lane at this head, ordered by comment id for the
      # same reason the reduction is: a GO and the HOLD it answers can share a second. The lane is
      # compared for EQUALITY on the canonical key, by the same canonicaliser that produced the
      # holder's key. This test used to end `| startswith($lane)`, a prefix test, so a GO from
      # `cashier team` answered a HOLD from `cashier-lane` and a distinct registered lane could clear
      # another lane's veto - both names are on the registry, and one canonical key beginning with
      # the other is all the bypass needed.
      answer=$(jq -r --argjson cid "$hat" --arg head "$head" --arg mut "$MUTANT" '
        def names_head($h):
          if $mut == "strict_head" then . == $h
          else ((gsub("[`*\\s]"; "") | ascii_downcase)) as $s
            | (($s | length) >= 7) and ($h | startswith($s))
          end;
        # A12. The GO that answers a HOLD has to BE a verdict, and a verdict is what a comment says
        # after fenced blocks and blockquotes are removed - the rule stated in the header of this
        # file, and the rule verdict_of() has always applied. This filter tested the RAW body, so a lane could clear
        # its own HOLD by posting a comment that quoted a GO inside a fence: `VERDICT: GO`, `HEAD:`,
        # `APPROVED BY:`, all of it in a quotation and none of it a verdict. The rule protecting HOLDs
        # was weaker than the rule reading GOs, which is the wrong way round.
        def unquoted:
          ( split("\n")
            | reduce .[] as $l ({ fence: false, keep: [] };
                if ($l | test("^[[:space:]]*```")) then .fence = (.fence | not)
                elif .fence then .
                elif ($l | test("^[[:space:]]*>")) then .
                else .keep += [$l] end)
            | .keep | join("\n") );
        # Opening lines only, the shape verdict_of() reads: VERDICT: GO, or a HEAD: line and then
        # VERDICT: GO. A GO mentioned in the middle of a paragraph is a mention, not a verdict.
        def opens_go:
          ( unquoted | split("\n") | map(select(test("\\S"))) ) as $l
          | ( (($l[0] // "") | ascii_downcase) | test("^verdict:[[:space:]]*go") )
            or ( (($l[0] // "") | ascii_downcase | test("^head:"))
                 and ((($l[1] // "") | ascii_downcase) | test("^verdict:[[:space:]]*go")) );
        [ .[] | select((.id // 0) > $cid) | (.body // "") as $b
          | select(if $mut == "raw_fence_hold"
                   then (($b|test("(?m)^VERDICT:\\s*GO")) or ($b|test("(?m)^HEAD:.*\\nVERDICT:\\s*GO")))
                   else ($b | opens_go) end)
          | select((([$b | scan("(?m)^HEAD:[ ]*([^\\n]+)")] | (.[0][0] // "")) | names_head($head)))
          | ([$b | scan("(?im)^APPROVED BY:[ ]*(.+)")] | (.[0][0] // ""))
        ] | .[]' "$dir/comments.json" 2>/dev/null | while IFS= read -r glane; do
          if [ "$MUTANT" = "prefix_hold_lane" ]; then
            case "$(lane_canon "$glane")" in "$hkey"*) echo answered ;; esac
          elif [ "$(lane_canon "$glane")" = "$hkey" ]; then
            echo answered
          fi
        done | grep -c answered || true)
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
  return 0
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

# --- every function answers with its own status ----------------------------------------------
# A function whose last statement is a cleanup returns the cleanup's status. fetch_comments ended
# with `rm -rf "$ftmp"`, so a jq that failed to write the verdict list left the function reporting
# success and the caller's `if ! fetch_comments` could not fire. The rule is not about that one
# function: no function in this file may end on a statement whose status is not its own answer.
assert_explicit_returns() { # <script> [min functions] -> 0 when every function ends with a return
  local script=$1 min=${2:-27}
  if [ "$MUTANT" = "no_return_rule" ]; then return 0; fi
  if [ ! -r "$script" ]; then
    echo "REFUSED: $script is not readable, so the functions in it cannot be checked"
    return 1
  fi
  local report nfuncs nbad
  report=$(awk '
    /^[A-Za-z_][A-Za-z0-9_]*\(\)[ \t]*\{/ {
      name=$0; sub(/\(.*/, "", name); lineno=NR
      if ($0 ~ /\}[ \t]*$/) {
        n++
        body=$0; sub(/^[^{]*\{/, "", body); sub(/\}[ \t]*$/, "", body); sub(/[ \t]+$/, "", body)
        if (body !~ /return[ \t]+[^ \t]/) { nbad++; printf "BAD %s (line %d): a one-line body with no return status\n", name, lineno }
        next
      }
      inblk=1; last=""; ref=0; zret=1; next
    }
    inblk && /^}[ \t]*$/ {
      inblk=0; n++
      if (last !~ /^return[ \t]+[^ \t]/) { nbad++; printf "BAD %s (line %d): last statement is %s\n", name, lineno, (last == "" ? "empty" : last) }
      if (last !~ /^return([ \t;]|$)/) { nbad++; printf "BAD %s (line %d): last statement is %s\n", name, lineno, (last == "" ? "empty" : last) }
      if (ref && zret) { nbad++; printf "BAD %s (line %d): prints a refusal and every return in it is return 0\n", name, lineno }
      next
    }
    inblk {
      line=$0; sub(/^[ \t]+/, "", line); sub(/[ \t]+$/, "", line)
      if (line == "" || line ~ /^#/) next
      if (line ~ /echo[^|;]*REFUSED/) ref=1
      if (line ~ /(^|[^a-z])return[ \t]/) { if (line ~ /return[ \t]+[^0 \t;]/) zret=0 }
      last=line
    }
    END { printf "functions %d\n", n }
  ' "$script")
  nfuncs=$(printf '%s\n' "$report" | sed -n 's/^functions //p')
  nbad=$(printf '%s\n' "$report" | grep -c '^BAD' || true)
  # A scanner that finds nothing agrees with everything, so a scan that comes back short is a
  # refusal rather than a pass. The floor is the number of functions the file has.
  if [ "${nfuncs:-0}" -lt "$min" ]; then
    echo "REFUSED: the function scan found only ${nfuncs:-0} functions in $script, so this check cannot be trusted"
    return 1
  fi
  if [ "$nbad" != 0 ]; then
    printf '%s\n' "$report" | grep '^BAD'
    echo "REFUSED: $nbad function(s) in $script end on a statement that is not an explicit return"
    return 1
  fi
  echo "every one of $nfuncs functions in $script ends with an explicit return"
  return 0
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

  # id is the comment id the refusal messages name, so a lane can find the verdict it has to re-post.
  cmt() { jq -nc --arg b "$1" --argjson at "${2:-1}" '{author:"delwaqtyapp", body:$b, at:$at, id:$at}'; }
  body() { printf 'HEAD: %s\nVERDICT: %s\nAPPROVED BY: %s\nPRODUCED BY: %s' "$1" "$2" "$3" "$4"; }
  # The same body as written on Windows: every line ends CRLF. Not a hypothetical - a verdict posted
  # through the web form arrives that way, and its GO stopped counting.
  crlf() { printf '%s' "$1" | sed 's/$/\r/'; }

  # Every case goes through judge_head(), the function live() calls, and nothing here calls gate()
  # directly: a suite that exercised a different entry point from production is what hid the
  # pre-check that made the union subtraction unreachable. The producer is read out of the verdict
  # text by that same function, so a case cannot pass by supplying a producer its comments do not
  # name; $produced is the case's label, and the ninth argument overrides the derived producer only
  # where a case is about the producer itself.
  run_case() { # name want dir produced approved commentsfile [checks] [text] [produced_raw]
    local name=$1 want=$2 dir=$3 produced=$4 approved=$5 cf=$6 checksf=${7:-} wanttext=${8:-}
    local d2 out got ok=1
    d2=$(mktemp -d); cp "$dir" "$d2/pr.json"; cp "$cf" "$d2/comments.json"
    if [ -n "$checksf" ]; then cp "$checksf" "$d2/checks.json"; else cp "$tmp/checks_ok.json" "$d2/checks.json"; fi
    out=$(judge_head "$d2" "$approved" "${9:-}" 2>&1); got=$?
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
  run_case "f verdict naming another head is nothing to judge, and exits 4" 4 "$tmp/code.json" "CI lane" "" "$tmp/f.json" "" "NO VERDICT YET"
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
  run_case "z2 the security lane posts GO twice on a money PR" 2 "$tmp/money.json" "CI lane" "" "$tmp/dup.json" "" "needs two distinct APPROVED BY values"
  w "$(cmt "$(body "$head" GO 'Security  Reviewer' 'CI lane')" 2)" "$(cmt "$(body "$head" GO 'security reviewer' 'CI lane')" 3)" > "$tmp/dup2.json"
  run_case "z3 the same lane written with different spacing and case is still one lane" 2 "$tmp/money.json" "CI lane" "" "$tmp/dup2.json" "" "needs two distinct APPROVED BY values"
  run_case "z4 an unregistered producer refuses even with two lanes green" 2 "$tmp/money.json" "anyone at all" "" "$tmp/b.json" "" "is not a registered lane" "anyone at all"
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

  # --- the composite APPROVED BY, the missing PRODUCED BY, and the disagreement ---------------
  # One comment, two lanes: `cashier-lane | code reviewer` satisfied the registry check because one
  # part registers, and it was never subtracted because the producer keys are single lanes, so the
  # lane that produced the change wrote its own second signature in a single comment.
  w "$(cmt "$(body "$head" GO 'cashier-lane | code reviewer' 'cashier-lane')" 2)" \
    "$(cmt "$(body "$head" GO 'security reviewer' 'cashier-lane')" 3)" > "$tmp/zp5.json"
  run_case "zp5 a composite APPROVED BY naming the producing lane is refused" 2 "$tmp/money.json" "cashier-lane" "" "$tmp/zp5.json" "" "which is 2 lanes"
  # The honest control for zp5: the same head and producer, the second approval written as one lane.
  w "$(cmt "$(body "$head" GO 'code reviewer' 'cashier-lane')" 2)" \
    "$(cmt "$(body "$head" GO 'security reviewer' 'cashier-lane')" 3)" > "$tmp/zp6.json"
  run_case "zp6 the honest control: APPROVED BY: code reviewer beside security still passes" 0 "$tmp/money.json" "cashier-lane" "" "$tmp/zp6.json" "" "GATE PASS"
  # Counting raw parts would refuse this one, and it is one lane: lane_canon folds
  # `security-reviewer` to `security reviewer`, so the parts are canonicalised and deduped before
  # anything is counted.
  w "$(cmt "$(body "$head" GO 'security reviewer | security-reviewer' 'cashier-lane')" 2)" \
    "$(cmt "$(body "$head" GO 'code reviewer' 'cashier-lane')" 3)" > "$tmp/zp7.json"
  run_case "zp7 a composite that folds to one lane is that lane, and still counts" 0 "$tmp/money.json" "cashier-lane" "" "$tmp/zp7.json" "" "GATE PASS"
  # A GO that names the head and states no PRODUCED BY is a refusal, not an approval that happens
  # not to be subtracted. The reviewer's fixture: a security GO naming `delwaqty ci lane`, and a
  # cashier-lane GO with APPROVED BY: cashier-lane and no producer line - GATE PASS before this rule.
  w "$(cmt "$(body "$head" GO 'security reviewer' 'delwaqty ci lane')" 2)" \
    "$(cmt "HEAD: $head
VERDICT: GO
APPROVED BY: cashier-lane" 3)" > "$tmp/zp8.json"
  run_case "zp8 a GO carrying no PRODUCED BY is refused, and the message names the comment" 2 "$tmp/money.json" "ci lane" "" "$tmp/zp8.json" "" "carries no PRODUCED BY: line"
  # The disagreement the deleted pre-check caught in live(), caught here by the function both paths
  # call. Two producers named at the head and one of them approves: on a non-money path the
  # subtraction alone leaves the code reviewer's GO standing and the head passes, so this case is red
  # without the refusal. A disagreement nobody approves from is zp3, and stays green.
  w "$(cmt "$(body "$head" GO 'cashier-lane' 'ci lane')" 2)" \
    "$(cmt "$(body "$head" GO 'code reviewer' 'cashier lane')" 3)" > "$tmp/zp9.json"
  run_case "zp9 two producers named at the head, and one of them approves: refused" 2 "$tmp/code.json" "ci lane | cashier lane" "" "$tmp/zp9.json" "" "disagree about PRODUCED BY"
  # Plain self-approval, no composite anywhere: the producing lane's own GO is not a second lane.
  w "$(cmt "$(body "$head" GO 'cashier-lane' 'cashier-lane')" 2)" \
    "$(cmt "$(body "$head" GO 'security reviewer' 'cashier-lane')" 3)" > "$tmp/zpa.json"
  run_case "zpa plain self-approval, no composite, is still refused" 2 "$tmp/money.json" "cashier-lane" "" "$tmp/zpa.json" "" "needs two distinct APPROVED BY values"

  # --- supersede: a lane's latest verdict at this head is the one that counts -------------------
  # GO then HOLD from one lane at one head. Under "latest GO wins" the security lane would still
  # count as approving after withdrawing its signature. It must refuse, and it must refuse on the
  # HOLD: the producer here is one lane named the same way by every comment, so a producer mismatch
  # is not what is being judged.
  w "$(cmt "$(body "$head" GO 'security reviewer' 'ci lane')" 2)" \
    "$(cmt "$(body "$head" HOLD 'security reviewer' 'ci lane')" 3)" \
    "$(cmt "$(body "$head" GO 'code reviewer' 'ci lane')" 4)" > "$tmp/zpb.json"
  run_case "zpb a lane's later HOLD withdraws its GO, and the refusal is the HOLD" 2 "$tmp/money.json" "ci lane" "" "$tmp/zpb.json" "" "posted a HOLD"
  # The head filter runs before the reduction. The security lane's GO at another head carries the
  # higher comment id, and if the reduction were global it would supersede this head's GO and leave
  # one approval where there are two.
  w "$(cmt "$(body "$other" GO 'security reviewer' 'ci lane')" 5)" \
    "$(cmt "$(body "$head" GO 'security reviewer' 'ci lane')" 2)" \
    "$(cmt "$(body "$head" GO 'code reviewer' 'ci lane')" 3)" > "$tmp/zpc.json"
  run_case "zpc a GO at another head does not supersede this head's GO" 0 "$tmp/money.json" "ci lane" "" "$tmp/zpc.json" "" "GATE PASS"
  # A lane's later GO at the same head withdraws its own NO-GO. Without the reduction the NO-GO
  # branch refuses every head a lane has ever said NO-GO on.
  w "$(cmt "$(body "$head" 'NO-GO' 'code reviewer' 'ci lane')" 2)" \
    "$(cmt "$(body "$head" GO 'code reviewer' 'ci lane')" 3)" \
    "$(cmt "$(body "$head" GO 'security reviewer' 'ci lane')" 4)" > "$tmp/zpd.json"
  run_case "zpd a lane's later GO withdraws its own NO-GO at the same head" 0 "$tmp/money.json" "ci lane" "" "$tmp/zpd.json" "" "GATE PASS"
  # The tiebreaker, and the reason the order is the comment id: these two verdicts from one lane
  # share a created_at, so ordering by timestamp picks an arbitrary winner. The HOLD carries the
  # higher id and is the one that counts.
  { jq -nc --arg b "$(body "$head" GO 'security reviewer' 'ci lane')" '{author:"delwaqtyapp", body:$b, at:7, id:2}'
    jq -nc --arg b "$(body "$head" HOLD 'security reviewer' 'ci lane')" '{author:"delwaqtyapp", body:$b, at:7, id:3}'
    jq -nc --arg b "$(body "$head" GO 'code reviewer' 'ci lane')" '{author:"delwaqtyapp", body:$b, at:8, id:4}'; } | jq -s . > "$tmp/zpe.json"
  run_case "zpe two verdicts from one lane in the same second are settled by comment id" 2 "$tmp/money.json" "ci lane" "" "$tmp/zpe.json" "" "posted a HOLD"

  # --- three holes the review found at b8aff32d, each closed by a case ------------------------
  # A distinct registered lane must not clear another lane's HOLD. `cashier-lane` and `cashier team`
  # are both on the registry, and one canonical key beginning with the other is all the old prefix
  # test needed: the GO from cashier team answered the HOLD from cashier-lane, and a non-money head
  # passed with the veto never withdrawn.
  w "$(cmt "$(body "$head" HOLD 'cashier-lane' 'ci lane')" 1)" \
    "$(cmt "$(body "$head" GO 'cashier team' 'ci lane')" 3)" > "$tmp/zpf.json"
  run_case "zpf a lane whose key begins with the holder's does not answer a HOLD" 2 "$tmp/code.json" "ci lane" "" "$tmp/zpf.json" "" "posted a HOLD"
  # A NO-GO that names no head is refused, not superseded. The lane's own GO at this head wins the
  # reduction, so before this the headless NO-GO printed SUPERSEDED, the GO stayed counted, and the
  # gate reported PASS on a money path.
  w "$(cmt "$(body "$head" GO 'code reviewer' 'ci lane')" 2)" \
    "$(cmt "$(body "$head" GO 'security reviewer' 'ci lane')" 3)" \
    "$(cmt "VERDICT: NO-GO
APPROVED BY: code reviewer
PRODUCED BY: ci lane" 5)" > "$tmp/zpg.json"
  run_case "zpg a NO-GO with no HEAD line is refused, not superseded" 2 "$tmp/money.json" "ci lane" "" "$tmp/zpg.json" "" "carries no HEAD: line"
  # `PRODUCED BY: |` is not empty and names no lane. The per-GO test read the raw string, so it
  # passed, contributed no producer key, subtracted nothing, and the lane approved its own work.
  w "$(cmt "HEAD: $head
VERDICT: GO
APPROVED BY: cashier-lane
PRODUCED BY: |" 2)" \
    "$(cmt "$(body "$head" GO 'security reviewer' 'ci lane')" 3)" > "$tmp/zph.json"
  run_case "zph a PRODUCED BY of a bare separator names no lane and is refused" 2 "$tmp/money.json" "ci lane" "" "$tmp/zph.json" "" "names no lane"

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

  # --- A12: a fenced quote is not a verdict, and it must not clear a HOLD ---------------------
  # The holding lane posts a comment that quotes a GO inside a fence, HEAD and APPROVED BY and all.
  # The raw-body test read that as an answering GO and lifted the HOLD; the answer has to be a
  # verdict, and a verdict is what the comment says after the fences and quotes are removed.
  w "$(cmt "$(body "$head" HOLD 'security reviewer' 'ci lane')" 1)" \
    "$(cmt "Reviewed. For reference, my earlier verdict was:

\`\`\`
HEAD: $head
VERDICT: GO
APPROVED BY: security reviewer
PRODUCED BY: ci lane
\`\`\`" 3)" \
    "$(cmt "$(body "$head" GO 'code reviewer' 'ci lane')" 4)" > "$tmp/zph1.json"
  run_case "zph1 a fenced GO quoted by the holding lane does not answer its own HOLD" 2 "$tmp/money.json" "ci lane" "" "$tmp/zph1.json" "" "posted a HOLD"

  # --- A11: every page of comments is read ---------------------------------------------------
  # One page of 100 returns the OLDEST hundred, so a HOLD posted after them is invisible and the
  # gate decides on the GOs above it. 120 comments: 119 GOs and one security HOLD at position 119.
  # Read only the first page and the HOLD is not in the list at all.
  page_cmt() { jq -nc --arg b "$1" --argjson at "$2" '{user:{login:"delwaqtyapp"}, body:$b, created_at:"2026-12-10T10:00:00Z", id:$at}'; }
  { for i in $(seq 1 100); do page_cmt "$(body "$head" GO 'code reviewer' 'ci lane')" "$i"; done; } | jq -s . > "$tmp/page1.json"
  { for i in $(seq 101 118); do page_cmt "$(body "$head" GO 'code reviewer' 'ci lane')" "$i"; done
    page_cmt "$(body "$head" HOLD 'security reviewer' 'ci lane')" 119
    page_cmt "$(body "$head" GO 'code reviewer' 'ci lane')" 120; } | jq -s . > "$tmp/page2.json"
  # The stub answers page 1 and page 2 however many times it is asked, and an empty array after that.
  api() {
    # The page number is the last thing in the URL, so read it off the end: `*page=1*` would also
    # match `page=10` and the loop would run to its guard instead of stopping at the short page.
    local pg=${1##*page=}
    case "$pg" in
      1) cat "$tmp/page1.json" ;;
      2) cat "$tmp/page2.json" ;;
      *) printf '[]' ;;
    esac
  }
  local paged_out paged_rc paged_go paged_hold paged_ok=1
  paged_out=$(fetch_comments "https://api.github.com/repos/x/y" 7 "$tmp/paged.json" 2>&1); paged_rc=$?
  paged_go=$(jq '[.[] | select(.body|test("(?m)^VERDICT: GO"))] | length' "$tmp/paged.json" 2>/dev/null || echo 0)
  paged_hold=$(jq '[.[] | select(.body|test("(?m)^VERDICT: HOLD"))] | length' "$tmp/paged.json" 2>/dev/null || echo 0)
  [ "$paged_rc" = 0 ] && [ "${paged_go:-0}" = 119 ] && [ "${paged_hold:-0}" = 1 ] || paged_ok=0
  if [ "$paged_ok" = 1 ]; then pass=$((pass+1)); echo "PASS  zpg1 every page of comments is read (exit $paged_rc, $paged_go GO and $paged_hold HOLD)"
  else failn=$((failn+1)); echo "FAIL  zpg1 every page of comments is read (exit $paged_rc, $paged_go GO and $paged_hold HOLD, wanted 119 GO and 1 HOLD)"; fi
  printf '%s\n' "$paged_out" | sed 's/^/      /'

  # --- the read's status is the read's, not the cleanup's -------------------------------------
  # fetch_comments ended with `rm -rf "$ftmp"` and no return, so its status was rm's. A jq that
  # failed to write the verdict list left a 0-byte file, the caller's `if ! fetch_comments` never
  # fired, and the gate judged a head with no verdicts on it. Nothing to judge publishes nothing,
  # so an earlier success at that head stands and the HOLD posted after it is outvoted.
  jq -nc --arg b "$(body "$head" GO 'code reviewer' 'ci lane')" '{user:{login:"delwaqtyapp"}, body:$b, created_at:"2026-12-10T10:00:00Z", id:1}' | jq -s . > "$tmp/one.json"
  api() { cat "$tmp/one.json"; }
  local sw_out sw_rc sw_n sw_ok=1
  sw_out=$(fetch_comments "https://api.github.com/repos/x/y" 7 "$tmp/good.json" 2>&1); sw_rc=$?
  sw_n=$(jq 'length' "$tmp/good.json" 2>/dev/null || echo -1)
  [ "$sw_rc" = 0 ] && [ "${sw_n:-0}" = 1 ] || sw_ok=0
  if [ "$sw_ok" = 1 ]; then pass=$((pass+1)); echo "PASS  zsw1a a comment list that could be written is reported as read (exit $sw_rc, $sw_n entries)"
  else failn=$((failn+1)); echo "FAIL  zsw1a a comment list that could be written is reported as read (exit $sw_rc, $sw_n entries, wanted 0 and 1)"; fi
  printf '%s\n' "$sw_out" | sed 's/^/      /'

  sw_ok=1
  sw_out=$(fetch_comments "https://api.github.com/repos/x/y" 7 "$tmp/no-such-dir/comments.json" 2>&1); sw_rc=$?
  [ "$sw_rc" != 0 ] || sw_ok=0
  printf '%s' "$sw_out" | grep -q 'verdicts are not all here' || sw_ok=0
  if [ "$sw_ok" = 1 ]; then pass=$((pass+1)); echo "PASS  zsw1b a verdict list that could not be written is a refusal, not a success"
  else failn=$((failn+1)); echo "FAIL  zsw1b a verdict list that could not be written is a refusal, not a success (exit $sw_rc)"; fi
  printf '%s\n' "$sw_out" | sed 's/^/      /'

  # --- a hit list that cannot be read is not an empty hit list ---------------------------------
  # The read defaulted to '[]', which the gate reads as "no money RPC here", with 2>/dev/null
  # hiding why. A money change then dropped to the weaker path.
  local h_rc h_n h_file h_ok
  printf 'lib/features/customer/wallet/presentation/wallet_page.dart\twallet_topup\n' > "$tmp/hits.tsv"
  rpc_hits_from "$tmp/hits.tsv" "$tmp/hits.json"; h_rc=$?
  h_n=$(jq 'length' "$tmp/hits.json" 2>/dev/null || echo -1)
  h_file=$(jq -r '.[0].file // ""' "$tmp/hits.json" 2>/dev/null)
  h_ok=1; [ "$h_rc" = 0 ] && [ "${h_n:-0}" = 1 ] && [ "$h_file" = "lib/features/customer/wallet/presentation/wallet_page.dart" ] || h_ok=0
  if [ "$h_ok" = 1 ]; then pass=$((pass+1)); echo "PASS  zsw2a a readable hit list becomes the money-RPC list (exit $h_rc, $h_n hit)"
  else failn=$((failn+1)); echo "FAIL  zsw2a a readable hit list becomes the money-RPC list (exit $h_rc, $h_n hit, file '$h_file')"; fi

  printf 'lib/a"b.dart\twallet_topup\n' > "$tmp/hits_q.tsv"
  rpc_hits_from "$tmp/hits_q.tsv" "$tmp/hits_q.json"; h_rc=$?
  h_file=$(jq -r '.[0].file // ""' "$tmp/hits_q.json" 2>/dev/null)
  if [ "$h_rc" = 0 ] && [ "$h_file" = 'lib/a"b.dart' ]; then pass=$((pass+1)); echo "PASS  zsw2b a filename containing a double quote survives as a filename"
  else failn=$((failn+1)); echo "FAIL  zsw2b a filename containing a double quote survives as a filename (exit $h_rc, file '$h_file')"; fi

  sw_out=$(rpc_hits_from "$tmp/no-such-hits.tsv" "$tmp/hits2.json" 2>&1); h_rc=$?
  h_ok=1; [ "$h_rc" != 0 ] || h_ok=0
  printf '%s' "$sw_out" | grep -q 'money-RPC hit list could not be read' || h_ok=0
  if [ "$h_ok" = 1 ]; then pass=$((pass+1)); echo "PASS  zsw2c a hit list that cannot be read is a refusal, not an empty list"
  else failn=$((failn+1)); echo "FAIL  zsw2c a hit list that cannot be read is a refusal, not an empty list (exit $h_rc)"; fi
  printf '%s\n' "$sw_out" | sed 's/^/      /'

  # --- every function answers with its own status ----------------------------------------------
  # The rule is checked on the file, and the check is checked on a function that breaks it: an
  # assertion that has never been red is an assertion about nothing.
  ret_case() { # name want script min
    local name=$1 want=$2 rs=$3 rmin=$4 rout rgot rok=1
    rout=$(assert_explicit_returns "$rs" "$rmin" 2>&1); rgot=$?
    [ "$rgot" = "$want" ] || rok=0
    if [ "$rok" = 1 ]; then pass=$((pass+1)); echo "PASS  $name (exit $rgot)"; else failn=$((failn+1)); echo "FAIL  $name (exit $rgot, wanted $want)"; fi
    printf '%s\n' "$rout" | sed 's/^/      /'
  }
  printf 'f() {\n  rm -rf /tmp/x\n}\n' > "$tmp/noret.sh"
  ret_case "zsw3 every function in the gate ends with an explicit return, and a function that ends on its cleanup is caught" 0 "$GS" 27
  ret_case "zsw3b the same scan over one function that ends on its cleanup reports it" 1 "$tmp/noret.sh" 1
  printf 'g() {\n  rm -rf /tmp/x\n  return\n}\n' > "$tmp/bare.sh"
  ret_case "zsw3c a bare return, which answers with the previous status, is caught too" 1 "$tmp/bare.sh" 1

  # --- the read that decides whether the money rules apply at all -------------------------------
  # api is curl -sS, so a 403 rate limit returns an error OBJECT, and jq 'length' on an object is its
  # key count: {"message":..,"documentation_url":..} is 2, not 0. The loop did not break on that; it
  # wrote the error body as page 1, read "2 < 100, so that was the last page", and the add that
  # followed failed over [array, object]. files.json ended up empty and a money pull request was
  # judged as touching no lib/ or pos/ path.
  local fd="$tmp/fd" rf_out rf_rc rf_ok rf_n
  mkdir -p "$fd"
  api() { printf '%s' '{"message":"API rate limit exceeded","documentation_url":"https://docs.github.com"}'; }
  rf_out=$(read_changed_files "https://api.github.com/repos/x/y" 7 "$fd" 2>&1); rf_rc=$?
  rf_ok=1; [ "$rf_rc" != 0 ] || rf_ok=0
  printf '%s' "$rf_out" | grep -q 'page 1 of the changed-file list on #7 is not a JSON array' || rf_ok=0
  if [ "$rf_ok" = 1 ]; then pass=$((pass+1)); echo "PASS  zrf1 an error body on the changed-file read is a refusal, not an empty file list"
  else failn=$((failn+1)); echo "FAIL  zrf1 an error body on the changed-file read is a refusal, not an empty file list (exit $rf_rc)"; fi
  printf '%s\n' "$rf_out" | sed 's/^/      /'

  rm -rf "$fd"; mkdir -p "$fd"
  jq -n '[range(1;101) | {filename:"lib/x\(.).dart"}]' > "$tmp/f1.json"
  jq -n '[{filename:"pos/a.cs"},{filename:"pos/b.cs"}]' > "$tmp/f2.json"
  api() { case "${1##*page=}" in 1) cat "$tmp/f1.json" ;; 2) cat "$tmp/f2.json" ;; *) printf '[]' ;; esac; }
  rf_out=$(read_changed_files "https://api.github.com/repos/x/y" 7 "$fd" 2>&1); rf_rc=$?
  rf_n=$(jq 'length' "$fd/files.json" 2>/dev/null || echo -1)
  rf_ok=1; [ "$rf_rc" = 0 ] && [ "${rf_n:-0}" = 102 ] || rf_ok=0
  if [ "$rf_ok" = 1 ]; then pass=$((pass+1)); echo "PASS  zrf2 two array pages become one list of 102 files (exit $rf_rc, $rf_n files)"
  else failn=$((failn+1)); echo "FAIL  zrf2 two array pages become one list of 102 files (exit $rf_rc, $rf_n files, wanted 0 and 102)"; fi

  rm -rf "$fd"; mkdir -p "$fd"
  api() { cat "$tmp/f1.json"; }
  rf_out=$(read_changed_files "https://api.github.com/repos/x/y" 7 "$fd" 2>&1); rf_rc=$?
  rf_ok=1; [ "$rf_rc" != 0 ] || rf_ok=0
  printf '%s' "$rf_out" | grep -q 'more than 3000 changed files on #7' || rf_ok=0
  if [ "$rf_ok" = 1 ]; then pass=$((pass+1)); echo "PASS  zrf3 a page cap that is reached is a refusal, not a short list"
  else failn=$((failn+1)); echo "FAIL  zrf3 a page cap that is reached is a refusal, not a short list (exit $rf_rc)"; fi
  printf '%s\n' "$rf_out" | sed 's/^/      /'
  # The arm zsw3 and zsw3b do not cover: fetch_comments printed its refusal and returned 0, so the
  # refusal was written and the caller's `if !` could not fire. A function whose last statement is a
  # return is still wrong when that return is the only status it can ever answer with.
  printf 'f() {\n  if [ -z "$1" ]; then echo "REFUSED: there is nothing to read"; fi\n  return 0\n}\n' > "$tmp/fallthrough.sh"
  ret_case "zft a refusal that can only reach return 0 is a finding, even though the last statement is a return" 1 "$tmp/fallthrough.sh" 1
  printf 'f() {\n  if [ -z "$1" ]; then echo "REFUSED: there is nothing to read"; return 1; fi\n  echo ok\n  return 0\n}\n' > "$tmp/refok.sh"
  ret_case "zfu a refusal with its own return, and a closing return 0, is clean" 0 "$tmp/refok.sh" 1

  # --- a missing registry is not an empty one ---------------------------------------------------
  # The registry is the file beside this script (assert_gate_anchoring requires it to be), so a copy
  # run from a temp directory has none. It used to run anyway: the whole suite against no registered
  # lanes, 23 cases failing with messages about verdicts instead of the missing file. The copy must
  # refuse once, name the path, and stop before any case runs.
  # A nested run must not recurse: without this guard, a broken refusal would spawn a full suite
  # inside a full suite, which is exactly what the mutant run does.
  if [ "${GATE_SELFTEST_NESTED:-0}" = 1 ]; then
    echo "SKIP  zrg1 a copy with no registry refuses (this run is the nested copy)"
  else
    cp "$GS" "$tmp/copy.sh"
    local rg_out rg_rc rg_ok=1
    rg_out=$(cd "$tmp" && GATE_SELFTEST_NESTED=1 bash "$tmp/copy.sh" --self-test 2>&1); rg_rc=$?
    [ "$rg_rc" != 0 ] || rg_ok=0
    printf '%s' "$rg_out" | grep -qF "the lane registry at $tmp/lanes.txt could not be read" || rg_ok=0
    printf '%s' "$rg_out" | grep -q '^self-test:' && rg_ok=0
    if [ "$rg_ok" = 1 ]; then pass=$((pass+1)); echo "PASS  zrg1 a copy with no registry refuses, names the path and stops (exit $rg_rc)"
    else failn=$((failn+1)); echo "FAIL  zrg1 a copy with no registry refuses, names the path and stops (exit $rg_rc)"; fi
    printf '%s\n' "$rg_out" | head -3 | sed 's/^/      /'
  fi

  rm -rf "$tmp"
  echo "self-test: $pass passed, $failn failed"
  [ "$failn" = 0 ]
  return $?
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
  mutate composite_approver zp5
  mutate no_missing_producer zp8
  mutate no_disagreement_refusal zp9
  mutate no_supersede zpd
  mutate global_supersede zpc
  mutate prefix_hold_lane zpf
  mutate no_headless_nogo zpg
  mutate raw_producer_field zph
  mutate no_marker_strict zmk
  # A11 and A12: the two holes the review found in the comment read.
  mutate no_paginate zpg1
  mutate raw_fence_hold zph1
  # The two holes the review found in the comment read, and the rule that keeps the class out.
  mutate swallow_read_status zsw1b
  mutate hits_default_empty zsw2c
  mutate no_return_rule zsw3b
  mutate no_registry_refusal zrg1
  mutate files_error_body zrf1 zrf3
  mutate no_anchoring zab zac zad zae zaf zag
  echo "mutations: $([ "$rc" = 0 ] && echo 'every rule has a red case' || echo 'A RULE HAS NO RED CASE')"
  return $rc
}

# --- live mode ---------------------------------------------------------------
# Reads the API and writes the same three fixture files the self-test writes, so the code that
# runs in CI is the code the cases exercise.
api() { curl -sS -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" "$@"; return $?; }

# fetch_comments <api-base> <pr> <out> -> every comment on the pull request, oldest first.
#
# A11. One page of 100 is not the comment list. The API returns comments OLDEST first, so
# `?per_page=100` on its own drops the NEWEST verdicts on exactly the pull requests that have been
# argued over most - and the verdict that goes missing first is a late HOLD, while the GOs it answers
# stay visible. The gate then merges on what it can still see. Measured on the gate as it shipped at
# 1a765ecb: one call, no page parameter, comments read oldest first.
#
# Every page is read until a short one arrives, the result is sorted by (at, id) so the order the
# reduction depends on is the gate's and not the API's default, and any page that cannot be read or
# is not a JSON array is a refusal: a partial comment list is a partial verdict list, and the gate
# must not decide on one.
fetch_comments() {
  local base=$1 n=$2 out=$3 page=1 cnt files=()
  # Named ftmp, not tmp: bash locals are dynamically scoped, so a `local tmp` here would be the
  # variable an `api()` stub in the suite writes its pages to, and the two would collide.
  local ftmp; ftmp=$(mktemp -d)
  while :; do
    if [ "$MUTANT" = "no_paginate" ] && [ "$page" -gt 1 ]; then break; fi
    if ! api "$base/issues/$n/comments?per_page=100&page=$page" > "$ftmp/p$page.json"; then
      echo "REFUSED: page $page of the comments on #$n could not be read, so the verdicts are not all here"
      rm -rf "$ftmp"; return 1
    fi
    if ! jq -e 'type == "array"' "$ftmp/p$page.json" > /dev/null 2>&1; then
      echo "REFUSED: page $page of the comments on #$n is not a JSON array, so the verdicts are not all here"
      rm -rf "$ftmp"; return 1
    fi
    cnt=$(jq 'length' "$ftmp/p$page.json")
    files+=("$ftmp/p$page.json")
    [ "$cnt" -lt 100 ] && break
    page=$((page + 1))
    if [ "$page" -gt 100 ]; then
      echo "REFUSED: more than 10000 comments on #$n, so the verdicts cannot be read in one pass"
      rm -rf "$ftmp"; return 1
    fi
  done
  # The reduction's status is the reduction's, not the cleanup's. This function used to end with
  # `rm -rf "$ftmp"`, so its status was rm's: a jq that failed wrote a 0-byte verdict list, the
  # caller's `if ! fetch_comments` never fired, and the gate judged a head with no verdicts on it.
  # Nothing to judge publishes nothing, so an earlier success at that same head stands - and a HOLD
  # posted after it is outvoted by the GO it answers.
  local jrc=0
  jq -s --arg login "$VERDICT_LOGIN" 'add // []
    | [ .[] | select(.user.login == $login)
        | {author:.user.login, body:(.body // ""), at:(.created_at|fromdateiso8601), id:(.id // 0)} ]
    | sort_by(.at, .id)' "${files[@]}" > "$out" || jrc=$?
  if [ "$MUTANT" != "swallow_read_status" ]; then
    if [ "$jrc" != 0 ]; then
      echo "REFUSED: the comments on #$n could not be reduced to a verdict list (jq exited $jrc), so the verdicts are not all here"
      rm -rf "$ftmp"; return 1
    fi
    if ! jq -e 'type == "array"' "$out" > /dev/null 2>&1; then
      echo "REFUSED: the verdict list for #$n is not a JSON array, so the verdicts are not all here"
      rm -rf "$ftmp"; return 1
    fi
  fi
  rm -rf "$ftmp"
  return 0
}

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
  return 0
}

# gos_at_head <comments.json> <head> -> how many GO verdicts name that head. Same reader as
# producers_at_head: a GO that names an older head is not a verdict about this one.
gos_at_head() {
  jq -r --arg head "$2" --arg mut "$MUTANT" '
    def names_head($h):
      if $mut == "strict_head" then . == $h
      else ((gsub("[`*\\s]"; "") | ascii_downcase)) as $s
        | (($s | length) >= 7) and ($h | startswith($s))
      end;
    [ .[]
      | select(.body|test("(?m)^VERDICT:\\s*GO"))
      | ([.body | scan("(?m)^HEAD:[ ]*([^\\n]+)")] | (.[0][0] // ""))
      | select(names_head($head)) ] | length' "$1" 2>/dev/null || echo 0
  return 0
}

# --- one entry point for "who approved this head" ------------------------------
# live() and the self-test's run_case() both call this function, and neither calls gate() directly.
# That is the property the removed pre-check broke. live() used to decide, before gate() was ever
# called, that a head whose verdicts named more than one producer was a refusal - so #1620, where
# two lanes signed and named the producer two different ways, was refused there, and the union
# subtraction inside gate() had no case that could reach it: one producer needs no union, and two
# producers never arrived. The self-test could not see any of it, because run_case() called gate()
# directly while production called it behind that pre-check. A suite that exercises a different
# entry point from production is what hid this. The refusal lives in gate() now, judged by what a
# disagreement costs: a lane the verdicts name as a producer may not approve, and a head where
# nobody named as a producer approves is still a pass (#1620).
judge_head() { # <dir> [approved] [produced_raw]
  local dir=$1 approved=${2:-} produced_raw=${3:-} head produced ngo
  head=$(jq -r .head "$dir/pr.json")
  [ -n "$produced_raw" ] || produced_raw=$(producers_at_head "$dir/comments.json" "$head")
  produced=$(canon_set "$produced_raw")
  ngo=$(gos_at_head "$dir/comments.json" "$head")
  echo "head: $head"
  echo "produced by (read from the verdict text, not authenticated): ${produced_raw:-not stated}"
  # Nothing to judge: no GO names this head. A required context is satisfied by neutral, so this
  # must publish nothing rather than a failure a later run cannot clear. A GO that names this head
  # and states no producer is not this case - gate() refuses it and the lane re-posts.
  if [ -z "$produced" ] && [ "${ngo:-0}" = 0 ]; then
    echo "NO VERDICT YET: no GO verdict names a producing lane at this head, so there is nothing to judge. This is not a refusal - it is a head nobody has reviewed yet, and the verdicts are a response to the run that just happened."
    return 4
  fi
  gate "$dir" "$produced" "$approved" "$produced_raw"
  return $?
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

  if ! read_changed_files "$api" "$n" "$dir"; then
    echo "NOT MERGEABLE: 1 refusal(s)"; return 2
  fi

  local hits="$dir/hits.tsv"; : > "$hits"
  jq -r '.[] | select(.filename|test("^(lib|pos)/")) | "\(.filename)\t\((.patch // "")|@base64)"' "$dir/files.json" |
  while IFS=$(printf '\t') read -r fname b64; do
    [ -n "$fname" ] || continue
    printf '%s' "$b64" | base64 -d | while IFS= read -r line; do
      case "$line" in +++*|---*|@@*) continue ;; +*|-[!-]*) ;; *) continue ;; esac
      for r in "${MONEY_RPCS[@]}"; do
        if grep -qE "(^|[^A-Za-z0-9_])$r([^A-Za-z0-9_]|$)" <<<"$line"; then
          printf '%s\t%s\n' "$fname" "$r"
        fi
      done
    done
  done > "$hits"
  # A hit list that cannot be read is not an empty hit list. This read used to default to '[]' with
  # 2>/dev/null, and the gate reads '[]' as "this pull request touches no money RPC": a money change
  # dropped to the weaker path and the reason was thrown away.
  if ! rpc_hits_from "$hits" "$dir/rpc_hits.json"; then
    echo "NOT MERGEABLE: 1 refusal(s)"; return 2
  fi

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

  # A11: every page, not the first hundred. fetch_comments() carries the measurement and why the
  # verdicts a single page loses are the newest ones.
  if ! fetch_comments "$api" "$n" "$dir/comments.json"; then
    echo "NOT MERGEABLE: 1 refusal(s)"; return 2
  fi

  api "$api/commits/$head/check-runs?per_page=100" |
    jq '[.check_runs[] | {name, status, conclusion, completed_at, app: (.app.slug // "none")}]' > "$dir/checks.json"

  if [ "${mergeable:-null}" = "false" ]; then echo "REFUSED: GitHub reports the pull request as not mergeable"; echo "NOT MERGEABLE: 1 refusal(s)"; return 2; fi

  # The verdict decision - nothing to judge, who produced this head, whether the verdicts disagree
  # about it - is made by judge_head(), the same function the self-test's run_case() calls.
  local rc; judge_head "$dir"; rc=$?
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    { echo "## merge gate: #$n at `$head`"; echo '```'; judge_head "$dir" 2>&1; echo '```'; } >> "$GITHUB_STEP_SUMMARY"
  fi
  rm -rf "$dir"
  return $rc
}

# A missing registry is not an empty one.
#
# LANE_LIST is the file beside this script, and assert_gate_anchoring() requires it to be: the
# registry and the gate must come from the same checkout. So a copy of this file run from anywhere
# else has no registry at all, and running anyway means every lane is unregistered - the suite runs
# 85 cases against nothing and 23 of them fail naming verdicts rather than the missing file, and the
# gate itself refuses every GO for a reason that is not the reviewer's fault. Refuse once, name the
# path, and say what to do about it.
require_registry() {
  if [ "$MUTANT" = "no_registry_refusal" ]; then return 0; fi
  if [ ! -r "$LANE_LIST" ]; then
    echo "REFUSED: the lane registry at $LANE_LIST could not be read; this is not an empty registry and the gate will not run against one. Run this script from the tool/ directory it was checked out in, or restore that file." >&2
    return 1
  fi
  return 0
}

case "${1:-}" in
  --self-test)
    require_registry || exit 2
    if [ "${2:-}" = "--mutants" ]; then mutations; exit $?; fi
    self_test; exit $? ;;
  --pr)
    require_registry || exit 2
    shift; PRN=$1; shift; REPO=${GITHUB_REPOSITORY:-}
    while [ $# -gt 0 ]; do case "$1" in --repo) REPO=$2; shift 2 ;; *) shift ;; esac; done
    live "$PRN" "$REPO"; exit $? ;;
  "") echo "usage: merge_gate.sh --pr N --repo owner/name | --self-test [--mutants]" >&2; exit 2 ;;
  *) echo "merge_gate.sh: merge-side mode is not wired; use --pr N or --self-test" >&2; exit 9 ;;
esac
