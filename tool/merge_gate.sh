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
# A CARRY. A verdict names the head it was written on, and a merge from the base branch moves that
# head without changing the change. `--carry-from <sha>` asks the gate to move a GO from an earlier
# head to this one, and R3 is the rule it applies: the earlier head must carry a GO, it must be an
# ancestor of this head, the base merge must touch none of the files the verdict covers, and every
# one of those files must have a byte-identical blob at both heads. Any of those failing is a
# refusal that names which one. The verdict format itself is unchanged: a carry names a head,
# because a head is what verdicts in this tree name, and the comparison is the gate's own work -
# there is then only one place that computes it, so there is no second computation to disagree
# with the first.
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
# The carry head. --carry-from sets it; MERGE_GATE_CARRY_FROM is the same request through the
# environment, so the workflow that publishes the required check can ask for the carry the merge
# lane asked for without a second, differently-shaped entry point.
CARRY=$(printf '%s' "${CARRY:-${MERGE_GATE_CARRY_FROM:-}}" | tr 'A-F' 'a-f')

norm() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -s ' ' | sed 's/^ *//;s/ *$//'; }

# is_full_sha <value> -> 0 only for exactly 40 hex characters. A carry names one commit, and a
# prefix is a name that starts matching a different commit as the tree grows: the same reason a
# verdict's HEAD line is compared to a full head rather than to a name that nearly matches.
is_full_sha() {
  [ "${#1}" = 40 ] || return 1
  case "$1" in *[!0-9a-f]*) return 1 ;; esac
  return 0
}

# paths_of: the paths a compare or files answer names, one per line, both sides of a rename. A
# rename touches two paths, and a set that carries only the new one lets a base merge that changes
# the old one through: the PR deletes it, the merge edits it, and the path is in neither list.
paths_of() { jq -r '(.files // [])[] | .filename, (.previous_filename // empty)'; }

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

# carry_line <body> -> the full sha a CARRY-FROM: line states, or nothing.
# Read the way a verdict is read: a fenced block and a blockquote are not statements by this pull
# request, so a body that quotes a template, or a comment quoting someone else, asserts no carry.
# The line lives in the pull request body rather than in an operator's command so that every run at
# the head reads the same carry - a dispatch-only carry holds only until the next comment re-runs
# the gate without it, which is a red that has nothing to do with the change.
carry_line() {
  printf '%s\n' "$1" | awk '
    /^[[:space:]]*```/ { f = !f; next }
    f == 1 { next }
    /^[[:space:]]*>/ { next }
    { print }' | sed -n 's/^[*_`[:space:]-]*CARRY-FROM[*_]*:[*_`[:space:]]*\([0-9a-fA-F]\{40\}\)[*_`[:space:]]*$/\1/p' | head -1 | tr 'A-F' 'a-f'
}

# carry_resolve <dir> <carry head> <head> <GO verdicts naming the carry head>
#  0 the carry holds; 12 there is no GO on the carry head to carry; 2 the carry does not hold.
# Reads the evidence live mode gathered into pr.json's carry object and decides, so the rule the
# self-test drives is the rule that runs. Every refusal names the fact that failed, because a
# refusal a lane cannot act on is a refusal that teaches people to re-run until it passes.
carry_resolve() {
  local dir=$1 carry=$2 head=$3 goes=$4
  local mb status
  # THIS COPY IS BELIEVED UNREACHABLE IN PRODUCTION, and it stays anyway: a refusal is not deleted
  # on a reading. Every head that reaches gate() either carries a GO, which clears the carry in
  # gate()'s note branch, or carries none, which judge_head() refuses before gate() is called. c18
  # exists to kill carry_any_go on this copy; it is not coverage of a live path. It becomes reachable
  # if judge_head() is ever given a producer out of band (live() passes only the directory) or if the
  # note branch that clears the carry on a head GO is removed. Open question, not a settled fact.
  if [ "$MUTANT" != "carry_any_go" ] && [ "$goes" = 0 ]; then
    echo "REFUSED: a carry was asked for from $carry, and no GO verdict names that head. A carry moves a signature from a head that was signed to one that was not; this head carries none, so there is nothing to carry. (exit 12)"
    return 12
  fi
  status=$(jq -r '.carry.status // ""' "$dir/pr.json")
  if [ "$MUTANT" != "carry_any_ancestor" ] && [ "$status" != "ahead" ]; then
    echo "REFUSED: $carry is not an ancestor of $head (the comparison says '${status:-unknown}'), so this head was rewritten rather than carried forward. A rebase puts the same change on a different tree, and the verdict covers the tree it was written on, so no comparison of the diff can see the difference."
    echo "  the carry head:        $carry"
    echo "  the head being judged: $head"
    return 2
  fi
  mb=$(jq -r '.carry.merge_base // ""' "$dir/pr.json")
  # The third list the carry reads is what the base branch changed since the commit the verdict's
  # diff was cut from, and it is the only one of the three with no fetch of its own to guard: the
  # comparison at $carry_head...$head and the one at $base_sha...$carry_head both refuse at the
  # API's 300-file cap, and this one is fetched the same way but its length was never checked. So
  # the guard goes on the length the fetch produced, before either rule below can answer from it.
  # Both rules read this list and both fail open on a truncated one: the base-touched refusal sees
  # only the intersection, so a path past the cap reads as not touched; and the chain rule counts
  # chain paths in it, so a migration the base added past the cap counts zero and a covered
  # migration carries across a moved chain with every other condition still satisfied. That is the
  # direction a carry must never get wrong, so a capped list is refused rather than trusted.
  local bta_n
  # The cap is on the API's own file list, not on the paths that list expands to. A comparison of 299
  # files with one rename expands to 300 paths (the old name and the new one), and a test that
  # counted paths refused a complete list - the safe direction, but a false refusal that would waste
  # someone an afternoon. The number the API truncates at 300 is `.files`, so that is the number
  # asked about. Fixtures do not carry it, and for them the path list is the only length there is.
  if [ "$MUTANT" = "cap_counts_paths" ]; then
    bta_n=$(jq -r '(.carry.base_touched_all // []) | length' "$dir/pr.json")
  else
    bta_n=$(jq -r '(.carry.base_move_files // ((.carry.base_touched_all // []) | length))' "$dir/pr.json")
  fi
  if [ "$MUTANT" != "carry_capped_base" ] && [ "$bta_n" -ge 300 ]; then
    echo "REFUSED: the base branch's move since merge base ${mb:-unknown} names $bta_n paths, at or over the API's cap of 300 on a comparison's file list, so the paths it touched cannot be listed completely. A migration the base added can sit past the cap: the chain rule then counts zero and a covered migration carries across a moved chain with every other condition satisfied. A carry needs a complete base list, and the way through is a fresh GO at this head."
    return 2
  fi
  if [ "$MUTANT" != "carry_any_base" ] && [ "$(jq -r '(.carry.base_touched // []) | length' "$dir/pr.json")" -gt 0 ]; then
    echo "REFUSED: the merge base ${mb:-unknown} touches files the verdict at $carry covers, so the change the reviewer read is not the change this head makes:"
    jq -r '(.carry.base_touched // [])[]' "$dir/pr.json" | sed 's/^/  /'
    return 2
  fi
  # Byte-identity is not rule-identity for a migration. The chain is applied in number order, so a
  # base move that adds or rewrites a migration changes what a signed migration does without touching
  # one byte of it: one numbered below it runs before it and changes what it sees, one numbered above
  # it can replace a function, a policy or a grant it created. The intersection above cannot see that,
  # because the base's new migration is not a path the verdict covers. So a covered diff under
  # migrations/, rollback/ or baseline/ plus any base move under any of those three is refused
  # outright, and the way through is a fresh GO at the new head rather than a carry. Both sides test
  # the same three prefixes: a covered rollback is a chain artifact too, because it reverses a
  # numbered migration, and a base move that rewrote the migration it reverses changes what the
  # rollback means even though no byte of the rollback moved.
  if [ "$MUTANT" != "carry_any_base" ]; then
    local mig_covered mig_base
    mig_covered=$(jq -r 'def chain: startswith("supabase/migrations/") or startswith("supabase/rollback/") or startswith("supabase/baseline/"); [(.carry.verdict_paths // [])[] | select(chain)] | length' "$dir/pr.json")
    mig_base=$(jq -r 'def chain: startswith("supabase/migrations/") or startswith("supabase/rollback/") or startswith("supabase/baseline/"); [(.carry.base_touched_all // [])[] | select(chain)] | length' "$dir/pr.json")
    if [ "$mig_covered" -gt 0 ] && [ "$mig_base" -gt 0 ]; then
      echo "REFUSED: this change carries a migration, and the base merge moved the migration chain, so the chain order is why the carry does not hold. A migration numbered below this one runs before it and changes what it sees; one numbered above it can replace a function, a policy or a grant it created. Byte-identical files are not the same change when the order around them moved. The way through is a fresh GO at this head, not a carry."
      echo "  the base move touched:"
      jq -r 'def chain: startswith("supabase/migrations/") or startswith("supabase/rollback/") or startswith("supabase/baseline/"); (.carry.base_touched_all // [])[] | select(chain)' "$dir/pr.json" | sed 's/^/    /'
      echo "  the verdict covers:"
      jq -r 'def chain: startswith("supabase/migrations/") or startswith("supabase/rollback/") or startswith("supabase/baseline/"); (.carry.verdict_paths // [])[] | select(chain)' "$dir/pr.json" | sed 's/^/    /'
      return 2
    fi
  fi
  if [ "$MUTANT" != "carry_any_paths" ] && [ "$(jq -r '(((.carry.verdict_paths // []) - (.carry.head_paths // [])) + ((.carry.head_paths // []) - (.carry.verdict_paths // []))) | length' "$dir/pr.json")" -gt 0 ]; then
    echo "REFUSED: the diff at $head is not the diff the verdict at $carry covers. These paths are in one and not the other, so a change was added to or dropped from the diff after it was signed:"
    jq -r '(((.carry.verdict_paths // []) - (.carry.head_paths // [])) + ((.carry.head_paths // []) - (.carry.verdict_paths // []))) | .[]' "$dir/pr.json" | sed 's/^/  /'
    return 2
  fi
  if [ "$MUTANT" != "carry_any_moved" ] && [ "$(jq -r '(.carry.moved // []) | length' "$dir/pr.json")" -gt 0 ]; then
    echo "REFUSED: these paths are not byte-identical at $carry and at $head, so the verdict at the earlier head does not cover this tree:"
    jq -r '(.carry.moved // [])[]' "$dir/pr.json" | sed 's/^/  /'
    return 2
  fi
  return 0
}

# --- the logic, over three fixture files -------------------------------------
# pr.json      { "head": "<sha>", "files": ["path", ...], "rpc_hits": [{file,rpc}], "base_touched": [path] }
# comments.json [{ "author": "login", "body": "HEAD: ...\nVERDICT: ...\n...", "at": 1 }]
# checks.json  [{ "name": "...", "status": "completed", "conclusion": "success", "app": "github-actions" }]
gate() {
  local dir=$1 produced=$2 approved=${3:-} produced_raw=${4:-$2}
  local head; head=$(jq -r .head "$dir/pr.json")
  local carry_head; carry_head=$(jq -r '.carry.head // ""' "$dir/pr.json")
  [ "$MUTANT" = "no_carry" ] && carry_head=""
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

  # The same reduction over the carry head, when a carry is on offer. A carry GO is judged at the
  # head it names, so "that lane's latest verdict" means its latest verdict there - a lane that
  # corrected its own verdict at the carry head is judged on the correction, and a lane that
  # posted a second verdict there has superseded its first.
  local -A cwin_id=() cwin_kind=()
  if [ -n "$carry_head" ]; then
    local ci ctotal cb cv chh cl ckey cid2
    ctotal=$(jq 'length' "$dir/comments.json")
    for ((ci=0; ci<ctotal; ci++)); do
      cb=$(jq -r --argjson i "$ci" '.[$i].body // ""' "$dir/comments.json")
      cv=$(verdict_of "$cb")
      [ "$cv" = "OTHER" ] && continue
      chh=$(field_of "$cb" "HEAD" | tr -d ' ')
      names_tree "$chh" "$carry_head" || continue
      cl=$(norm "$(field_of "$cb" "APPROVED BY")")
      ckey=$(lane_canon "$cl")
      [ -n "$ckey" ] || continue
      cid2=$(jq -r --argjson i "$ci" '(.[$i].id // ($i + 1))' "$dir/comments.json")
      if [ -z "${cwin_id[$ckey]:-}" ] || [ "${cid2:-0}" -gt "${cwin_id[$ckey]}" ]; then
        cwin_id[$ckey]=$cid2; cwin_kind[$ckey]=$cv
      fi
    done
  fi

  # 2. verdicts naming this head
  local idx n total go_lanes=() carry_lanes=() hold_lanes=() l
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
        # A carry is a GO, so it is held to everything a GO is held to: the whole chain below runs
        # for it, and only at the end is it routed to the carry set instead of the approving set.
        # A carried verdict that skipped the chain would be a verdict that was never checked, and
        # the chain is the only thing standing between a stale GO and a merge. Which head the GO
        # names decides where it lands, and nothing else about it changes.
        local go_scope=""
        if [ -n "$ch" ] && [ -n "$lane_key" ] && names_tree "$ch" "$head"; then go_scope=this
        elif [ -n "$carry_head" ] && [ -n "$ch" ] && [ -n "$lane_key" ] && names_tree "$ch" "$carry_head"; then go_scope=carry
        fi
        if [ -n "$go_scope" ]; then
          # The reduction is over the head this GO names: this head for a GO that names it, and the
          # carry head for a carry. A carry is a claim about the tree the verdict was written on, so
          # the verdict that governs it is the one at that tree - that lane's latest verdict, or the
          # one at carry_head when the diff it covered is unchanged, which is the condition
          # carry_resolve() tests below.
          local sid skind
          if [ "$go_scope" = carry ]; then sid=${cwin_id[$nkey]:-}; skind=${cwin_kind[$nkey]:-}
          else sid=${win_id[$nkey]:-}; skind=${win_kind[$nkey]:-}; fi
          local praw pcanon
          praw=$(field_of "$body" "PRODUCED BY")
          if [ "$MUTANT" = "raw_producer_field" ]; then pcanon=$praw; else pcanon=$(canon_set "$praw"); fi
          if [ "$MUTANT" != "no_supersede" ] && [ -n "$nkey" ] && [ "$sid" != "$cid" ]; then
            if [ "$go_scope" = carry ]; then
              echo "SUPERSEDED: GO comment $cid names APPROVED BY '$lane' at the carry head $carry_head, and that lane's latest verdict there is comment $sid ($skind). Only a lane's latest verdict at the head it names counts, so this GO approves nothing and its PRODUCED BY is not subtracted from anyone."
            else
              echo "SUPERSEDED: GO comment $cid names APPROVED BY '$lane', and that lane's latest verdict at this head is comment $sid ($skind). Only a lane's latest verdict at this head counts, so this GO approves nothing and its PRODUCED BY is not subtracted from anyone."
            fi
          # The test is on the canonical set, not on the raw string: an empty field and a field that
          # canonicalises to nothing are the same thing, and `PRODUCED BY: |` is non-empty while
          # naming no lane at all. Testing the raw string let a GO pass per-verdict validation and
          # contribute no producer key, so nothing was subtracted and the lane approved its own work.
          elif [ "$MUTANT" != "no_missing_producer" ] && [ -z "$pcanon" ]; then
            if [ -z "$praw" ]; then
              echo "REFUSED: GO comment $cid names APPROVED BY '$lane' and carries no PRODUCED BY: line. The gate subtracts the producing lane from the approvers by name, so a GO with no PRODUCED BY leaves the lane that produced the change unsubtracted and free to approve its own work. Re-post that verdict with a PRODUCED BY: line naming the producing lane."
            else
              echo "REFUSED: GO comment $cid names APPROVED BY '$lane' and carries a PRODUCED BY that names no lane ('$praw'). A separator is not a lane: the canonical set it reduces to is empty, so nothing is subtracted and the lane that produced the change approves its own work. Re-post that verdict with a PRODUCED BY: line naming the producing lane."
            fi
            fails=$((fails+1))
          # An approver is one lane. Two lanes in one APPROVED BY is not an approval by either of
          # them: one part satisfied the registry and the composite was never subtracted, so one
          # comment supplied a producing lane its own second signature.
          elif [ "$MUTANT" != "composite_approver" ] && [ "${#apart[@]}" -gt 1 ]; then
            echo "REFUSED: GO comment $cid names APPROVED BY '$lane', which is ${#apart[@]} lanes (${apart[*]}). A GO names one approving lane. A composite satisfied the registry check because one part registers, and it was never subtracted because the composite is not a producer key, so a single comment could supply the second signature for the lane that produced the change."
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
          elif [ "$go_scope" = carry ]; then
            carry_lanes+=("$lane_key")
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

  # 2b. the carry. R3's rule: a GO at an earlier head still covers this one when nothing it covers
  # moved. A GO that names this head makes the question moot - the ordinary rule has already been
  # satisfied - and saying so out loud is the difference between "the carry was used" and "the
  # carry was ignored", which a reader of the check run cannot otherwise tell apart.
  local carried=0 carry_used=""
  # The GOs that name this head, kept before a carry replaces the set: a carry may supply one
  # signature and never the last one, so the two are counted separately below.
  local -a fresh_lanes=("${go_lanes[@]:-}")
  if [ -n "$carry_head" ]; then
    if [ "${#go_lanes[@]}" -gt 0 ] && [ "${#carry_lanes[@]}" -eq 0 ]; then
      # Nothing to carry and nothing needed: a GO names this head and no GO names the carry head, so
      # the carry is a leftover in the body rather than a signature. Not exit 12 - nobody asserted a
      # carry that turned out to be empty, they asserted one the ordinary rule already satisfied.
      echo "NOTE: a carry was offered from $carry_head and is not needed: a GO verdict names this head, so nothing is carried."
      carry_head=""
    fi
  fi
  if [ -n "$carry_head" ]; then
    local crc
    carry_resolve "$dir" "$carry_head" "$head" "${#carry_lanes[@]}"; crc=$?
    if [ "$crc" != 0 ]; then echo "NOT MERGEABLE: 1 refusal(s)"; return "$crc"; fi
    if [ "${#go_lanes[@]}" -gt 0 ]; then
      # A GO names this head, so the carry is not what carries the change - and its lanes are still
      # counted, as carried ones, because that is the shape the money-path rule turns on: one
      # signature written about the tree being merged, one carried onto it. The note stays, because
      # "the carry was used" and "the carry was ignored" are different answers and a reader of the
      # check run cannot otherwise tell them apart.
      echo "NOTE: a carry was offered from $carry_head and is not needed to carry the change: a GO verdict names this head. Its lanes are counted as carried signatures, and a carried signature may be the first on a money path and never the last."
    fi
    go_lanes=("${go_lanes[@]:-}" "${carry_lanes[@]:-}")
    carried=1; carry_used="$carry_head"
    echo "CARRIED: the verdict at $carry_head covers this head. No path it covers changed between $(printf '%s' "$carry_head" | cut -c1-12) and $(printf '%s' "$head" | cut -c1-12), and the base merge touches none of them."
    for l in "${carry_lanes[@]}"; do echo "  $l  GO at $carry_head, carried to $head"; done
  fi

  local distinct=() d
  for l in "${go_lanes[@]:-}"; do [ -n "$l" ] && ! grep -qx "$l" <<<"$(printf '%s\n' "${distinct[@]:-}")" && distinct+=("$l"); done
  local nonproducing=()
  for d in "${distinct[@]:-}"; do
    [ -n "$d" ] || continue
    printf '%s\n' "${pset[@]:-}" | grep -qxF -- "$d" && continue
    nonproducing+=("$d")
  done
  # The same subtraction over the GOs written about this head, so "the second signature" below is a
  # lane that looked at the tree being merged rather than one whose verdict was carried onto it.
  local fresh=() f
  for f in "${fresh_lanes[@]:-}"; do
    [ -n "$f" ] || continue
    printf '%s\n' "${pset[@]:-}" | grep -qxF -- "$f" && continue
    grep -qx "$f" <<<"$(printf '%s\n' "${fresh[@]:-}")" || fresh+=("$f")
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
    # A carry may be the first signature and never the second. The second is a lane looking at the
    # tree that is about to be merged; a carried verdict was written about a different tree, and the
    # carry holds precisely because nothing in the diff changed - which is a reason to trust the
    # first signature and no reason at all to supply the last one. Without this, a head two lanes
    # signed before a base merge could be carried in on those two signatures with nobody having
    # looked at the merge commit, and a money path is the worst place to learn that.
    if [ "$MUTANT" != "carry_second" ] && [ "$carried" = 1 ] && [ "${#fresh[@]}" -lt 1 ]; then
      echo "REFUSED: this money-path change is carried from $carry_used and no GO names this head. A carry may be the first signature and never the second: the second signature is a lane looking at the tree being merged, and a carried verdict was written about a different one. Post one GO at this head and the carry can supply the other."
      fails=$((fails+1))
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
      #
      # An approval may widen to the carry head, because a carry says the code did not change; a
      # refusal may not, because a HOLD is a judgement about a tree the holder looked at and a
      # verdict about a different tree does not answer it. The widening is behind a mutant name so
      # that the permissive reading has a case that goes red: `hold_carry_answer` is the reading this
      # refuses, not a mode anything runs in.
      answer=$(jq -r --argjson cid "$hat" --arg head "$head" --arg carry "$carry_used" --arg mut "$MUTANT" '
        def names_head($h):
          if $mut == "strict_head" then . == $h
          else ((gsub("[`*\\s]"; "") | ascii_downcase)) as $s
            | (($s | length) >= 7) and ($h | startswith($s))
          end;
        [ .[] | select((.id // 0) > $cid) | (.body // "") as $b
          | select(($b|test("(?m)^VERDICT:\\s*GO")) or ($b|test("(?m)^HEAD:.*\\nVERDICT:\\s*GO")))
          | select((([$b | scan("(?m)^HEAD:[ ]*([^\\n]+)")] | (.[0][0] // "")) as $x
                     | (($x | names_head($head)) or (($mut == "hold_carry_answer") and ($carry != "") and ($x | names_head($carry))))))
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
  if [ "$carried" = 1 ]; then
    echo "GATE PASS (CARRIED FROM $carry_head)"
  else
    echo "GATE PASS"
  fi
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

  # --- the carry ---------------------------------------------------------------
  # R3's rule, both directions, with the evidence live mode gathers written into the fixture: the
  # paths the verdict's own diff covers, the paths this head's diff covers, the paths the base merge
  # touched, and the paths that are not byte-identical at the two heads.
  local third="3333333333333333333333333333333333333333"
  carry_fixture() { # out head carry status merge_base verdict_paths head_paths base_touched moved files
    jq -nc --arg h "$2" --arg c "$3" --arg st "$4" --arg mb "$5" \
      --arg a "$6" --arg b "$7" --arg bt "$8" --arg mv "$9" --arg fl "${10}" --arg bta "${11:-${8}}" \
      '{head:$h, files:($fl|split(" ")|map(select(length>0))),
        carry:{head:$c, status:$st, merge_base:$mb,
               verdict_paths:($a|split(" ")|map(select(length>0))),
               head_paths:($b|split(" ")|map(select(length>0))),
               base_touched:($bt|split(" ")|map(select(length>0))),
               base_touched_all:($bta|split(" ")|map(select(length>0))),
               moved:($mv|split(" ")|map(select(length>0)))}}' > "$1"
  }
  local A="lib/features/cart/presentation/cart_page.dart"
  local B="lib/features/cart/domain/cart_line.dart"
  local M="supabase/migrations/1256_qr_shortfall_insurance_closed.sql"
  carry_fixture "$tmp/carry_ok.json"      "$head" "$other" ahead   abcdef0123456789abcdef0123456789abcdef01 "$A $B" "$A $B" ""  ""  "$A $B"
  carry_fixture "$tmp/carry_base.json"    "$head" "$other" ahead   abcdef0123456789abcdef0123456789abcdef01 "$A $B" "$A $B" "$B" "" "$A $B"
  carry_fixture "$tmp/carry_rewritten.json" "$head" "$other" diverged abcdef0123456789abcdef0123456789abcdef01 "$A $B" "$A $B" "" "" "$A $B"
  carry_fixture "$tmp/carry_paths.json"   "$head" "$other" ahead   abcdef0123456789abcdef0123456789abcdef01 "$A $B" "$A"  ""  ""  "$A"
  carry_fixture "$tmp/carry_moved.json"   "$head" "$other" ahead   abcdef0123456789abcdef0123456789abcdef01 "$A"    "$A"  ""  "$A" "$A"
  carry_fixture "$tmp/carry_money.json"   "$head" "$other" ahead   abcdef0123456789abcdef0123456789abcdef01 "$M"    "$M"  ""  ""  "$M"
  # The base merge added a migration the verdict does not cover. Intersection with the covered set is
  # empty, so the base-touched refusal cannot see it; the migration rule must.
  local N="supabase/migrations/1302_admin_tables_owner_only_writes.sql"
  carry_fixture "$tmp/carry_money_chain.json" "$head" "$other" ahead abcdef0123456789abcdef0123456789abcdef01 "$M" "$M" "" "" "$M" "$N"
  carry_fixture "$tmp/carry_money_libbase.json" "$head" "$other" ahead abcdef0123456789abcdef0123456789abcdef01 "$M" "$M" "" "" "$M" "$A"
  # The same rule on the other side of the chain: a covered rollback reverses a numbered migration, so a
  # base move that rewrote the chain changes what the rollback reverses. A rollback-only fix is a real
  # shape - the lane has written them - and the intersection cannot see it either, because the covered
  # path is under rollback/ and the base move is under migrations/.
  local R="supabase/rollback/1256_qr_shortfall_insurance_closed_rollback.sql"
  carry_fixture "$tmp/carry_rollback_chain.json" "$head" "$other" ahead abcdef0123456789abcdef0123456789abcdef01 "$R" "$R" "" "" "$R" "$N"
  carry_fixture "$tmp/carry_rollback_libbase.json" "$head" "$other" ahead abcdef0123456789abcdef0123456789abcdef01 "$R" "$R" "" "" "$R" "$A"
  # The verdict at the earlier head, and nothing at this one. This is the shape of the four signed
  # pull requests a base merge left behind: both lanes signed an older head.
  w "$(cmt "$(body "$other" GO 'code reviewer' 'CI lane')" 2)" > "$tmp/carry_go.json"
  w "$(cmt "$(body "$other" GO 'code reviewer' 'CI lane')" 2)" \
    "$(cmt "$(body "$other" GO 'security reviewer' 'CI lane')" 3)" > "$tmp/carry_go2.json"
  w "$(cmt "$(body "$third" GO 'code reviewer' 'CI lane')" 2)" > "$tmp/carry_elsewhere.json"
  w "$(cmt "$(body "$other" GO 'security reviewer' 'CI lane')" 2)" \
    "$(cmt "$(body "$head" GO 'code reviewer' 'CI lane')" 3)" > "$tmp/carry_go2_fresh.json"
  w "$(cmt "$(body "$head" GO 'code reviewer' 'CI lane')" 2)" > "$tmp/carry_head_go.json"
  w "$(cmt "$(body "$head" HOLD 'security reviewer' 'CI lane')" 1)" \
    "$(cmt "$(body "$other" GO 'security reviewer' 'CI lane')" 3)" > "$tmp/carry_answers_hold.json"

  run_case "c1 a verdict at an earlier head carries across a base merge that touched none of it" 0 "$tmp/carry_ok.json" "CI lane" "" "$tmp/carry_go.json" "" "CARRIED FROM $other"
  run_case "c2 the merge base touches a file the verdict covers: refused, naming the base and the file" 2 "$tmp/carry_base.json" "CI lane" "" "$tmp/carry_go.json" "" "merge base abcdef0123456789abcdef0123456789abcdef01"
  run_case "c3 the carry head is not an ancestor of this head: refused, naming both" 2 "$tmp/carry_rewritten.json" "CI lane" "" "$tmp/carry_go.json" "" "not an ancestor of $head"
  run_case "c4 this head's diff is not the diff the verdict covers" 2 "$tmp/carry_paths.json" "CI lane" "" "$tmp/carry_go.json" "" "is not the diff the verdict at $other covers"
  run_case "c5 a covered path is not byte-identical at the two heads" 2 "$tmp/carry_moved.json" "CI lane" "" "$tmp/carry_go.json" "" "not byte-identical at $other"
  run_case "c6 a carry from a head with no GO on it is exit 12, not nothing-to-judge" 12 "$tmp/carry_ok.json" "CI lane" "" "$tmp/carry_elsewhere.json" "" "there is nothing to carry"
  # The second reader of the same rule, and the reason the 9th argument exists: carry_resolve() has
  # its own copy of "no GO on the carry head", and no head that reaches gate() gets to it, because a
  # GO at this head clears the carry and no GO at this head is caught by judge_head's early return.
  # So this case supplies the producer out of band to reach the function, and it proves the copy's
  # own contract, and it is not coverage of a live path: the copy is believed unreachable in
  # production (see the note at the guard in carry_resolve), so this case proves the function works
  # if reached and says nothing about whether it is. The two readers are the same rule written twice
  # - the sweep only found that when carry_any_go disabled one of them and nothing went red.
  w "$(cmt "$(body "$head" 'NO-GO' 'code reviewer' 'CI lane')" 2)" > "$tmp/carry_nogo.json"
  run_case "c18 carry_resolve's own no-GO-on-the-carry-head refusal is exit 12 too" 12 "$tmp/carry_ok.json" "CI lane" "" "$tmp/carry_nogo.json" "" "there is nothing to carry" "CI lane"
  run_case "c7 a carry offered beside a GO at this head is not needed, and says so" 0 "$tmp/carry_ok.json" "CI lane" "" "$tmp/carry_head_go.json" "" "not needed"
  run_case "c8 a money migration does not carry across a base merge that moved the chain" 2 "$tmp/carry_money_chain.json" "CI lane" "" "$tmp/carry_go2.json" "" "the chain order is why the carry does not hold"
  run_case "c10 a money path still carries when the base move touched only lib/" 0 "$tmp/carry_money_libbase.json" "CI lane" "" "$tmp/carry_go2_fresh.json" "" "CARRIED FROM $other"
  run_case "c11 a covered rollback does not carry across a base merge that moved the chain" 2 "$tmp/carry_rollback_chain.json" "CI lane" "" "$tmp/carry_go2.json" "" "the chain order is why the carry does not hold"
  run_case "c12 the same covered rollback still carries when the base move touched only lib/" 0 "$tmp/carry_rollback_libbase.json" "CI lane" "" "$tmp/carry_go2_fresh.json" "" "CARRIED FROM $other"
  # The base move at the API's cap. Every path in the list is a lib path, so the chain rule counts
  # zero chain paths and finds nothing to refuse, and the intersection is empty, so the base-touched
  # refusal finds nothing either: this fixture is the bug itself, a base move that could have added
  # a migration past the cap carrying a covered migration on the strength of a list it cannot show
  # is complete. The refusal has to come from the list's own length, and it has to name it.
  local capbt
  capbt=$(seq -f 'lib/features/bulk/f%g.dart' 1 300 | tr '\n' ' ')
  carry_fixture "$tmp/carry_capped_base.json" "$head" "$other" ahead abcdef0123456789abcdef0123456789abcdef01 "$M" "$M" "" "" "$M" "$capbt"
  run_case "c13 a base move at the API's 300-path cap is refused, naming the count" 2 "$tmp/carry_capped_base.json" "CI lane" "" "$tmp/carry_go2.json" "" "at or over the API's cap of 300"
  # 299 files with one rename is 300 paths and is NOT at the cap. Counting paths refused a complete
  # list, which is the safe direction and still a false refusal: the number the API truncates at 300
  # is its file list, so that is the number the guard asks about.
  local renamebt
  renamebt=$( { seq -f 'lib/features/bulk/g%g.dart' 1 298; printf 'lib/features/old_name.dart\nlib/features/new_name.dart\n'; } | tr '\n' ' ')
  carry_fixture "$tmp/carry_rename299.json" "$head" "$other" ahead abcdef0123456789abcdef0123456789abcdef01 "$M" "$M" "" "" "$M" "$renamebt"
  jq '.carry.base_move_files = 299' "$tmp/carry_rename299.json" > "$tmp/carry_rename299.tmp" && mv "$tmp/carry_rename299.tmp" "$tmp/carry_rename299.json"
  run_case "c15 299 files with one rename is 300 paths and is not at the cap" 0 "$tmp/carry_rename299.json" "CI lane" "" "$tmp/carry_go2_fresh.json" "" "CARRIED FROM $other"
  # This case used to expect GATE PASS, and the old expectation was not a mistake: the suite
  # asserted it, so the widening was decided rather than accidental. This is a policy reversal, not
  # a bug fix. Someone held that a GO naming the carry head should answer a HOLD at the judged head,
  # on the reasoning that a carry means the code did not change. The ruling now is the opposite, and
  # the reason it wins is that a carry is a claim about the diff, while a HOLD is a judgement about a
  # tree a person looked at. The two are not the same object, so a verdict about the older tree does
  # not answer the holder, and the holder has to speak to the judged head. An approval may widen to
  # the carry head; a refusal may not.
  run_case "c9 a HOLD at this head is not answered by a GO at the carry head" 2 "$tmp/carry_ok.json" "CI lane" "" "$tmp/carry_answers_hold.json" "" "posted a HOLD"
  # The ruling: a carry may be the first signature and never the second. c16 is the hole it closes -
  # two lanes signed an older head, a base merge moved this one, and the carry would supply both
  # signatures for a merge commit nobody looked at. c17 is the shape that must keep working: the
  # carried verdict is one signature, and a lane has spoken to the tree being merged.
  run_case "c16 a carry cannot be both signatures on a money path" 2 "$tmp/carry_money_libbase.json" "CI lane" "" "$tmp/carry_go2.json" "" "may be the first signature and never the second"
  run_case "c17 a carried security GO beside a fresh code GO at this head passes" 0 "$tmp/carry_money_libbase.json" "CI lane" "" "$tmp/carry_go2_fresh.json" "" "CARRIED FROM $other"

  # The CARRY-FROM reader. A carry written in the pull request body is what every run at the head
  # reads, so the reader is the same kind of reader as the verdict parser: fenced and quoted text
  # asserts nothing, an abbreviated sha is not a carry, and the sha is one commit.
  local cl
  cl=$(carry_line "CARRY-FROM: 4444444444444444444444444444444444444444")
  [ "$cl" = "4444444444444444444444444444444444444444" ] && { pass=$((pass+1)); echo "PASS  zq carry_line reads a plain CARRY-FROM line"; } || { failn=$((failn+1)); echo "FAIL  zq carry_line said '$cl' for a plain line"; }
  cl=$(carry_line "- **CARRY-FROM:** 4444444444444444444444444444444444444444")
  [ "$cl" = "4444444444444444444444444444444444444444" ] && { pass=$((pass+1)); echo "PASS  zq2 carry_line reads a markdown bullet and bold label"; } || { failn=$((failn+1)); echo "FAIL  zq2 carry_line said '$cl' for a markdown line"; }
  cl=$(carry_line "CARRY-FROM: 4444444444444444444444444444444444444444" | tr 'a-f' 'A-F')
  cl=$(carry_line "CARRY-FROM: AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA")
  [ "$cl" = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ] && { pass=$((pass+1)); echo "PASS  zq3 carry_line lowercases the sha it reads"; } || { failn=$((failn+1)); echo "FAIL  zq3 carry_line said '$cl' for an uppercase sha"; }
  cl=$(carry_line 'CARRY-FROM: `4444444444444444444444444444444444444444`')
  [ "$cl" = "4444444444444444444444444444444444444444" ] && { pass=$((pass+1)); echo "PASS  zq3b carry_line reads a backticked sha"; } || { failn=$((failn+1)); echo "FAIL  zq3b carry_line said '$cl' for a backticked sha"; }
  cl=$(carry_line "CARRY-FROM: 4444444")
  [ -z "$cl" ] && { pass=$((pass+1)); echo "PASS  zq4 an abbreviated sha is not a carry"; } || { failn=$((failn+1)); echo "FAIL  zq4 carry_line accepted the prefix '$cl'"; }
  cl=$(carry_line "the template says:
\`\`\`
CARRY-FROM: 4444444444444444444444444444444444444444
\`\`\`")
  [ -z "$cl" ] && { pass=$((pass+1)); echo "PASS  zq5 a CARRY-FROM inside a fenced template asserts nothing"; } || { failn=$((failn+1)); echo "FAIL  zq5 carry_line read a quoted template as a carry: $cl"; }
  cl=$(carry_line "> CARRY-FROM: 4444444444444444444444444444444444444444")
  [ -z "$cl" ] && { pass=$((pass+1)); echo "PASS  zq6 a quoted CARRY-FROM asserts nothing"; } || { failn=$((failn+1)); echo "FAIL  zq6 carry_line read a blockquote as a carry: $cl"; }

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
  mutate no_carry c1 c8 c9
  mutate carry_any_go c6 c18
  mutate carry_any_ancestor c3
  mutate carry_any_base c2
  mutate carry_any_paths c4
  mutate carry_any_moved c5
  mutate hold_carry_answer c9
  mutate carry_second c16
  mutate cap_counts_paths c15
  mutate carry_capped_base c13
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
  local dir=$1 approved=${2:-} produced_raw=${3:-} head produced ngo carry_head
  head=$(jq -r .head "$dir/pr.json")
  carry_head=$(jq -r '.carry.head // ""' "$dir/pr.json")
  [ "$MUTANT" = "no_carry" ] && carry_head=""
  [ -n "$produced_raw" ] || produced_raw=$(producers_at_head "$dir/comments.json" "$head")
  produced=$(canon_set "$produced_raw")
  ngo=$(gos_at_head "$dir/comments.json" "$head")
  if [ -n "$carry_head" ] && [ -z "$produced" ] && [ "${ngo:-0}" = 0 ]; then
    # The producer is read from the verdicts that are going to count, and with a carry those are
    # the ones at the carry head. Reading it from the head alone would report "no lane produced
    # this" about a head whose producer is stated plainly one comment above.
    produced_raw=$(producers_at_head "$dir/comments.json" "$carry_head")
    produced=$(canon_set "$produced_raw")
    echo "carry: no GO names $head; the producer is read from the verdicts at $carry_head"
  fi
  echo "head: $head"
  echo "produced by (read from the verdict text, not authenticated): ${produced_raw:-not stated}"
  # Nothing to judge: no GO names this head. A required context is satisfied by neutral, so this
  # must publish nothing rather than a failure a later run cannot clear. A GO that names this head
  # and states no producer is not this case - gate() refuses it and the lane re-posts.
  if [ -z "$produced" ] && [ "${ngo:-0}" = 0 ]; then
    # Two readers of this rule: this early return and carry_resolve() below. carry_any_go has to
    # disable both, or a case proves one copy while the other stays unexercised - which is exactly
    # what carry_any_go was doing: c6 hit this copy, the mutant only touched that one, and the
    # sweep reported a rule with no red case. c6 covers this reader and c18 covers the other.
    if [ -n "$carry_head" ] && [ "$MUTANT" != "carry_any_go" ]; then
      # R3's own exit code. A carry with no GO on the head it names is not "nothing to judge yet":
      # someone asserted a carry, and the assertion is what is false.
      echo "REFUSED: a carry was asked for from $carry_head, and no GO verdict names that head, so there is nothing to carry. (exit 12)"
      return 12
    fi
    echo "NO VERDICT YET: no GO verdict names a producing lane at this head, so there is nothing to judge. This is not a refusal - it is a head nobody has reviewed yet, and the verdicts are a response to the run that just happened."
    return 4
  fi
  gate "$dir" "$produced" "$approved" "$produced_raw"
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

  # --- the carry -------------------------------------------------------------
  # The evidence R3's rule needs, gathered here and judged in gate(). Nothing below decides
  # anything: it reads the two comparisons and writes down what they say, so the rule that runs in
  # CI is the rule the self-test drives over fixtures.
  #
  # The comparison has to be computed the same way on both sides, and there is only one way to
  # compute it here: the paths the PR's own diff names at each head, and the blob shas git stores
  # for those paths. A carry that accepts a changed diff is worse than no carry at all, so every
  # place this cannot answer completely is a refusal rather than a pass.
  local carry_json='{"head":""}' carry_head="$CARRY"
  # The pull request body is where the carry is written, so every run at this head reads the same
  # one. --carry-from still works and still wins, because the merge lane asks for the same carry at
  # the moment of merging and the two must not be able to disagree.
  local body_carry
  body_carry=$(carry_line "$(printf '%s' "$pr" | jq -r '.body // ""')")
  if [ -n "$body_carry" ]; then
    if [ -z "$carry_head" ]; then
      carry_head="$body_carry"
      echo "carry: CARRY-FROM $carry_head, read from the pull request body"
    elif [ "$body_carry" != "$carry_head" ]; then
      echo "REFUSED: --carry-from names $carry_head and the pull request body names $body_carry. Two different carries are two different assertions, and the gate will not pick one."
      echo "NOT MERGEABLE: 1 refusal(s)"; return 2
    fi
  fi
  if [ -n "$carry_head" ]; then
    if ! is_full_sha "$carry_head"; then
      echo "REFUSED: --carry-from '$carry_head' is not a full 40-character commit sha. A carry names one commit, and a prefix starts matching a different commit as the tree grows."
      echo "NOT MERGEABLE: 1 refusal(s)"; return 2
    fi
    if [ "$carry_head" = "$head" ]; then
      echo "carry: $carry_head is the head being judged, so there is nothing to carry; the ordinary rule applies."
      carry_head=""
    fi
  fi
  if [ -n "$carry_head" ]; then
    local c_cmp c_status c_base c_mb a_paths b_paths bt_paths mv_paths
    c_cmp=$(api "$api/compare/$carry_head...$head")
    c_status=$(printf '%s' "$c_cmp" | jq -r '.status // empty')
    if [ -z "$c_status" ]; then
      echo "REFUSED: could not compare $carry_head with $head, so whether the carry holds is unknown. An unreadable comparison is not a pass."
      echo "NOT MERGEABLE: 1 refusal(s)"; return 3
    fi
    # 300 is the API's cap on the files array of a comparison. A truncated list makes "not in the
    # list" mean "not changed", which is the one direction a carry must never get wrong.
    if [ "$(printf '%s' "$c_cmp" | jq '(.files // []) | length')" -ge 300 ]; then
      echo "REFUSED: $carry_head...$head changes 300 or more files, which is the API's cap on the list, so the comparison cannot be shown to be complete. A carry needs a complete one."
      echo "NOT MERGEABLE: 1 refusal(s)"; return 2
    fi
    c_base=$(api "$api/compare/$base_sha...$carry_head")
    c_mb=$(printf '%s' "$c_base" | jq -r '.merge_base_commit.sha // empty')
    if [ -z "$c_mb" ]; then
      echo "REFUSED: could not read the merge base of $carry_head and $base_sha, so the change the verdict covers is unknown."
      echo "NOT MERGEABLE: 1 refusal(s)"; return 3
    fi
    if [ "$(printf '%s' "$c_base" | jq '(.files // []) | length')" -ge 300 ]; then
      echo "REFUSED: the diff the verdict at $carry_head covers names 300 or more files, which is the API's cap on the list, so the paths it covers cannot be listed completely."
      echo "NOT MERGEABLE: 1 refusal(s)"; return 2
    fi
    a_paths=$(printf '%s' "$c_base" | paths_of | sort -u)
    b_paths=$(jq -r '.[] | .filename, (.previous_filename // empty)' "$dir/files.json" | sort -u)
    # What the base branch changed since the commit the verdict's diff was cut from. This is the
    # merge base R3's refusal names, and it is read from the carry head rather than from the head
    # being judged: after a catch-up merge the head's own merge base IS the base, so the comparison
    # that matters is the one against the tree the reviewer saw.
    # bt_all is the base move before it is intersected with what the verdict covers, and
    # bt_paths is the intersection. The intersection is what the base-touched refusal uses; bt_all
    # is what the migration rule needs, because a migration the base added is by definition not a
    # path the verdict covers, and that is exactly the case the rule is about.
    if [ "$c_mb" != "$base_sha" ]; then
      c_move=$(api "$api/compare/$c_mb...$base_sha")
      # The API's own file count, before it is expanded to paths. See carry_resolve: the cap is on
      # this list, and a rename makes two paths out of one file.
      bta_files=$(printf '%s' "$c_move" | jq '(.files // []) | length')
      bt_all=$(printf '%s' "$c_move" | paths_of | sort -u)
      bt_paths=$(printf '%s\n' "$bt_all" | comm -12 - <(printf '%s\n' "$a_paths"))
    else
      bt_all=""; bt_paths=""; bta_files=0
    fi
    mv_paths=$(printf '%s' "$c_cmp" | paths_of | sort -u | comm -12 - <(printf '%s\n' "$a_paths"))
    carry_json=$(jq -n --arg h "$carry_head" --arg st "$c_status" --arg mb "$c_mb" \
      --arg a "$a_paths" --arg b "$b_paths" --arg bt "$bt_paths" --arg mv "$mv_paths" --arg bta "$bt_all" --argjson btaf "${bta_files:-0}" \
      '{head:$h, status:$st, merge_base:$mb,
        verdict_paths:($a|split("\n")|map(select(length>0))),
        head_paths:($b|split("\n")|map(select(length>0))),
        base_touched:($bt|split("\n")|map(select(length>0))),
        base_touched_all:($bta|split("\n")|map(select(length>0))),
        base_move_files:$btaf,
        moved:($mv|split("\n")|map(select(length>0)))}')
    echo "carry: $carry_head -> $head, comparison says '$c_status', merge base ${c_mb}"
    echo "carry: $(printf '%s\n' "$a_paths" | grep -c . || true) path(s) the verdict covers; $(printf '%s\n' "$mv_paths" | grep -c . || true) of them changed between the two heads; $(printf '%s\n' "$bt_paths" | grep -c . || true) touched by the base merge"
  fi

  jq -n --arg h "$head" --argjson m "${mergeable:-null}" --slurpfile hits "$dir/rpc_hits.json" \
     --slurpfile fl "$dir/files.json" --argjson bt "${touched:-[]}" --argjson carry "$carry_json" \
     '{head:$h, mergeable:$m, files:[$fl[0][].filename], rpc_hits:($hits[0] // []), base_touched:$bt, carry:$carry}' > "$dir/pr.json"

  api "$api/issues/$n/comments?per_page=100" |
    jq --arg login "$VERDICT_LOGIN" '[ .[] | select(.user.login == $login) | {author:.user.login, body:(.body // ""), at:(.created_at|fromdateiso8601), id:(.id // 0)} ]' \
    > "$dir/comments.json"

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

case "${1:-}" in
  --self-test)
    if [ "${2:-}" = "--mutants" ]; then mutations; exit $?; fi
    self_test; exit $? ;;
  --pr)
    shift; PRN=$1; shift; REPO=${GITHUB_REPOSITORY:-}
    while [ $# -gt 0 ]; do case "$1" in
      --repo) REPO=$2; shift 2 ;;
      --carry-from) CARRY=$(printf '%s' "${2:-}" | tr 'A-F' 'a-f'); shift 2 ;;
      *) shift ;; esac; done
    live "$PRN" "$REPO"; exit $? ;;
  "") echo "usage: merge_gate.sh --pr N --repo owner/name [--carry-from SHA] | --self-test [--mutants]" >&2; exit 2 ;;
  *) echo "merge_gate.sh: merge-side mode is not wired; use --pr N or --self-test" >&2; exit 9 ;;
esac
