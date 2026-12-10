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
# The required contexts are read from tool/required_contexts_baseline.txt - the same file
# tool/check_required_contexts.py reconciles against live branch protection in the merge path
# (tool/merge_pr.sh:97). The inline list this replaces was a different object from the thing GitHub
# enforces: it could not require "verdict-lanes", which protection does require, because the gate
# publishes that check rather than reading it. A second list is a list nobody compares, and that
# difference was half of tonight's cancelled-suite failure.
# The path is taken from the script's own directory and from nowhere else: a gate whose rules can be
# pointed at another file is a gate that will be pointed at another file, which is the rule case zaf
# already asserts about the registry.
BASELINE_FILE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/required_contexts_baseline.txt"
# The gate cannot check its own verdict, so its own name is dropped from the walk rather than
# silently passing. The circular case - a verdict-lanes run in a cancelled check suite, which reads
# success and is not counted - is refused before any write, in .github/workflows/merge-gate.yml.
OWN_CONTEXT="verdict-lanes"
# One context is required by this gate and not by protection, and it is required here on purpose:
# `Harness suites` is required here and not in protection because protection cannot express a
# path-scoped requirement, and `harness-suites.yml` runs only on `supabase/**` or its own file, so
# the gate's `NOT APPLICABLE` branch is what makes the refusal precise rather than accidental.
# This is the one difference between the two lists, written where the difference is decided. It is
# not a second copy of the baseline: nothing here repeats a context the file already lists.
GATE_ONLY_CONTEXTS=("Harness suites")
REQUIRED_CONTEXTS=()

# A baseline that cannot be read is a refusal, never an empty list: an empty list passes every head.
load_required_contexts() { # [path] - the argument exists so the self-test can prove the refusal
  local file=${1:-$BASELINE_FILE} line
  REQUIRED_CONTEXTS=()
  if [ ! -r "$file" ]; then
    echo "REFUSED: $file is not readable, so the gate cannot tell which contexts this branch requires. An empty list would pass every head"
    return 1
  fi
  # `|| [ -n "$line" ]`: a file whose last line carries no trailing newline still lists that
  # context, and a loop that drops it checks one context fewer than the file names - the same defect
  # as an empty list, one line at a time. Both ends are trimmed, because check_required_contexts.py
  # trims both and an indented name would otherwise never match its own check.
  while IFS= read -r line || [ -n "$line" ]; do
    line=$(printf '%s' "$line" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
    case "$line" in ''|'#'*) continue ;; esac
    [ "$line" = "$OWN_CONTEXT" ] && continue
    REQUIRED_CONTEXTS+=("$line")
  done < "$file"
  if [ "${#REQUIRED_CONTEXTS[@]}" -eq 0 ]; then
    echo "REFUSED: $file lists no context this gate can check, so every head would pass"
    return 1
  fi
  # Added after the emptiness check, so an empty baseline stays the refusal it is: a gate left
  # walking one context of its own choosing is not checking this branch.
  if [ "${#GATE_ONLY_CONTEXTS[@]}" -gt 0 ]; then REQUIRED_CONTEXTS+=("${GATE_ONLY_CONTEXTS[@]}"); fi
  return 0
}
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

  # 0b. the required contexts come from the baseline file, and a baseline that cannot be read is a
  # refusal rather than an empty list.
  if ! load_required_contexts; then
    echo "NOT MERGEABLE: 1 refusal(s)"; return 2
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
        # `Harness suites` is the one context this gate requires that protection cannot: its workflow
        # starts only on a supabase path or on its own file, so on a pull request that touches
        # neither it can never report, and requiring it there would refuse every head over a check
        # that was never going to run. The exemption is scoped to that path, so a context missing
        # for any other reason is still pending.
        # Membership of GATE_ONLY_CONTEXTS, not its first element: a second name added to that list
        # is exempt by the same rule. Reading the array as a scalar would make the next gate-only
        # context required on every pull request with no exemption, silently - the defect this PR
        # exists to fix, one level down inside the fix. Case k3 puts two names in the list and
        # asserts both are exempt, and the mutant below is what proves that case can fail.
        local gate_only=0 gc
        if [ "${#GATE_ONLY_CONTEXTS[@]}" -gt 0 ]; then
          if [ "$MUTANT" = "gate_only_scalar" ]; then
            [ "$ctx" = "${GATE_ONLY_CONTEXTS[0]}" ] && gate_only=1
          else
            for gc in "${GATE_ONLY_CONTEXTS[@]}"; do [ "$ctx" = "$gc" ] && gate_only=1; done
          fi
        fi
        if [ "$gate_only" = 1 ]; then
          local harness=0 f
          # The path test is harness-suites.yml's trigger. A context added to the list later needs
          # its own, and case k3 is what will say so.
          # The mutant skips the path test, so the exemption applies to every pull request and case
          # k2 shows it: a supabase change with no Harness suites check would pass unnoticed.
          if [ "$MUTANT" != "harness_exempt_always" ]; then
            for f in "${files[@]}"; do case "$f" in supabase/*|.github/workflows/harness-suites.yml) harness=1 ;; esac; done
          fi
          if [ "$harness" = 0 ]; then echo "NOT APPLICABLE: $ctx (no supabase path, workflow cannot start)"; continue; fi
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
        [ .[] | select((.id // 0) > $cid) | (.body // "") as $b
          | select(($b|test("(?m)^VERDICT:\\s*GO")) or ($b|test("(?m)^HEAD:.*\\nVERDICT:\\s*GO")))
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
  # The fixture builds its context names from the loader itself, so this suite cannot drift from the
  # list the gate walks: the baseline contexts, the gate-only one, and no copy of either written here.
  local CH=()
  load_required_contexts || { echo "FAIL  fixture the real baseline does not load"; return 1; }
  CH=("${REQUIRED_CONTEXTS[@]}")
  printf '%s' "{\"head\":\"$head\",\"files\":[\"supabase/migrations/1256_qr_shortfall_insurance_closed.sql\",\"supabase/rollback/1256_qr_shortfall_insurance_closed_rollback.sql\",\"supabase/tests/1256_qr_shortfall_insurance_closed_test.sql\",\"supabase/migrations/DEPENDENCIES.txt\"]}" > "$tmp/money.json"
  printf '%s' "{\"head\":\"$head\",\"files\":[\"lib/features/cart/presentation/cart_page.dart\"]}" > "$tmp/code.json"
  printf '%s' "{\"head\":\"$head\",\"files\":[\"lib/features/customer/wallet/presentation/wallet_page.dart\"],\"rpc_hits\":[{\"file\":\"lib/features/customer/wallet/presentation/wallet_page.dart\",\"rpc\":\"wallet_topup\"}]}" > "$tmp/client.json"
  printf '%s' "{\"head\":\"$head\",\"files\":[]}" > "$tmp/empty.json"
  printf '%s' "{\"head\":\"$head\",\"files\":[\"lib/features/cart/presentation/cart_page.dart\"],\"base_touched\":[\"lib/features/cart/presentation/cart_page.dart\"]}" > "$tmp/stale.json"
  jq -nc --argjson names "$(printf '%s\n' "${CH[@]}" | jq -R . | jq -s .)" '$names|map({name:.,status:"completed",conclusion:"success",app:"github-actions"})' > "$tmp/checks_ok.json"
  # Every context but the gate-only one, which is the one protection does not require.
  jq -nc --argjson names "$(printf '%s\n' "${CH[@]}" | jq -R . | jq -s .)" --arg skip "${GATE_ONLY_CONTEXTS[0]:-}" '$names|map(select(.!=$skip))|map({name:.,status:"completed",conclusion:"success",app:"github-actions"})' > "$tmp/checks_noharness.json"
  printf '%s' '[]' > "$tmp/checks_none.json"
  jq -nc --argjson names "$(printf '%s\n' "${CH[@]}" | jq -R . | jq -s .)" --arg foreign "${CH[0]}" '$names|map({name:.,status:"completed",conclusion:"success",app:(if .==$foreign then "other-app" else "github-actions" end)})' > "$tmp/checks_foreign.json"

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
  # ... and it says the reason is that no verdict names this head, not that a verdict is missing a
  # field. The second reading sends a lane to fix a verdict that does not exist yet.
  d4=$(mktemp -d); cp "$tmp/code.json" "$d4/pr.json"; cp "$tmp/f.json" "$d4/comments.json"; cp "$tmp/checks_ok.json" "$d4/checks.json"
  out=$(judge_head "$d4" "" 2>&1); got=$?
  if [ "$got" = 4 ] && grep -qF "no GO verdict names this head" <<<"$out" && ! grep -qi 'producing lane at this head' <<<"$out"; then
    pass=$((pass+1)); echo "PASS  f2 no verdict names the head, and the message does not blame PRODUCED BY"
  else
    failn=$((failn+1)); echo "FAIL  f2 no verdict names the head, and the message does not blame PRODUCED BY (exit $got)"; printf '%s\n' "$out" | sed 's/^/      /'
  fi
  rm -rf "$d4"
  run_case "g HOLD with no lane" 2 "$tmp/money.json" "CI lane" "" "$tmp/g.json" "" "a HOLD carries no lane"
  run_case "h security produced it, nobody signs as security" 2 "$tmp/money.json" "security reviewer" "" "$tmp/h.json" "" "APPROVED BY: security reviewer"
  run_case "i security produced it, and signs its own security verdict" 2 "$tmp/money.json" "security reviewer" "" "$tmp/i.json" "" "APPROVED BY: security reviewer"
  run_case "j 1256 as it merged: four real paths, one code GO" 2 "$tmp/money.json" "CI lane" "" "$tmp/a.json" "" "matched supabase/migrations/"
  run_case "k required context missing" 2 "$tmp/money.json" "CI lane" "" "$tmp/b.json" "$tmp/checks_none.json" "PENDING: Test (MISSING)"
  # The gate-only context, both directions: it cannot start on a pull request with no supabase path,
  # so it is not applicable there, and it is still required on a pull request that has one.
  run_case "k1 Harness suites missing, no supabase path" 0 "$tmp/code.json" "CI lane" "" "$tmp/a.json" "$tmp/checks_noharness.json" "NOT APPLICABLE: Harness suites"
  run_case "k2 Harness suites missing, supabase path" 2 "$tmp/money.json" "CI lane" "" "$tmp/b.json" "$tmp/checks_noharness.json" "PENDING: Harness suites (MISSING)"
  # Two names in GATE_ONLY_CONTEXTS, and both must be exempt on a pull request with no supabase
  # path. Written against the list rather than against one name, because the defect this guards
  # against is the list being read as a scalar: the first name exempt, the second silently required.
  local saved_go=("${GATE_ONLY_CONTEXTS[@]}") saved_req=("${REQUIRED_CONTEXTS[@]}")
  GATE_ONLY_CONTEXTS=("Harness suites" "Second gate-only")
  REQUIRED_CONTEXTS=("${saved_req[@]}" "Second gate-only")
  jq -nc --argjson names "$(printf '%s\n' "${REQUIRED_CONTEXTS[@]}" | jq -R . | jq -s .)" --arg a "${GATE_ONLY_CONTEXTS[0]}" --arg b "${GATE_ONLY_CONTEXTS[1]}" '$names|map(select(.!=$a and .!=$b))|map({name:.,status:"completed",conclusion:"success",app:"github-actions"})' > "$tmp/checks_nogateonly.json"
  d3=$(mktemp -d); cp "$tmp/code.json" "$d3/pr.json"; cp "$tmp/a.json" "$d3/comments.json"; cp "$tmp/checks_nogateonly.json" "$d3/checks.json"
  out=$(judge_head "$d3" "" 2>&1); got=$?
  if [ "$got" = 0 ] && grep -qF "NOT APPLICABLE: Harness suites" <<<"$out" && grep -qF "NOT APPLICABLE: Second gate-only" <<<"$out"; then
    pass=$((pass+1)); echo "PASS  k3 two gate-only contexts, both exempt"
  else
    failn=$((failn+1)); echo "FAIL  k3 two gate-only contexts, both exempt (exit $got)"; printf '%s\n' "$out" | sed 's/^/      /'
  fi
  rm -rf "$d3"
  GATE_ONLY_CONTEXTS=("${saved_go[@]}"); REQUIRED_CONTEXTS=("${saved_req[@]}")
  run_case "l two lanes, neither security" 2 "$tmp/money.json" "CI lane" "" "$tmp/l.json" "" "APPROVED BY: security reviewer"
  run_case "m required context from another app" 2 "$tmp/money.json" "CI lane" "" "$tmp/b.json" "$tmp/checks_foreign.json" "comes from app 'other-app'"
  # A list in the script is a list nobody compares. This fails if the gate names any *baseline*
  # context as a literal, in quotes, anywhere in the file. The gate-only context is not in this
  # list: it is the one difference between the two lists and it is written where that difference is
  # decided, which is the point - a baseline context written here would be a second copy of the file.
  local lit="" c
  local BASE=()
  mapfile -t BASE < <(grep -v '^[[:space:]]*#' "$BASELINE_FILE" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//' | grep -v '^$' | grep -vx "$OWN_CONTEXT")
  for c in "${BASE[@]}"; do
    if grep -qF "\"$c\"" "${BASH_SOURCE[0]}" || grep -qF "'$c'" "${BASH_SOURCE[0]}"; then lit="$lit $c"; fi
  done
  if [ -z "$lit" ]; then pass=$((pass+1)); echo "PASS  m2 the gate holds no literal required-context list"
  else failn=$((failn+1)); echo "FAIL  m2 the gate names required contexts literally:$lit"; fi
  # An unreadable baseline is a refusal, not an empty list. Called directly, because the path is
  # fixed at the script's own directory and there is no environment override to misuse.
  if load_required_contexts /nonexistent/required_contexts_baseline.txt >"$tmp/m3.out" 2>&1; then
    failn=$((failn+1)); echo "FAIL  m3 an unreadable baseline is refused"
  elif grep -qF "REFUSED: /nonexistent/required_contexts_baseline.txt is not readable" "$tmp/m3.out"; then
    pass=$((pass+1)); echo "PASS  m3 an unreadable baseline is refused"
  else
    failn=$((failn+1)); echo "FAIL  m3 an unreadable baseline is refused (wrong message)"; sed 's/^/      /' "$tmp/m3.out"
  fi
  load_required_contexts || { failn=$((failn+1)); echo "FAIL  m3b the real baseline does not load"; }

  # A read that decides a write has to fail closed in the check, not only in the job. This is the
  # dispatch's verdict-read failure: the comments could not be read, so the head's verdict state is
  # unknown and the verdict-lanes run at that head must not go on reading success. A stub curl
  # stands in for the API and records what was written, so each case asserts the state the check
  # would carry rather than what the script says about itself.
  local rf="$tmp/rf"; mkdir -p "$rf/bin"
  cat > "$rf/bin/curl" <<'STUB'
#!/usr/bin/env bash
url=""; method=GET; data=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    PATCH|POST|GET) method=$1 ;;
    http*) url=$1 ;;
    -d) shift; data=${1#@} ;;
  esac
  shift
done
printf '%s %s\n' "$method" "$url" >> "$RF_DIR/requests"
[ -n "$data" ] && cp "$data" "$RF_DIR/body.$method.$(basename "$url")"
case "$url" in
  */check-runs/[0-9]*) printf '%s' "${RF_RUN_JSON:-{\}}" ;;
  */commits/*/check-runs*)
    [ "${RF_RUNS:-ok}" = fail ] && { printf 'the read failed'; exit 22; }
    printf '%s' "$RF_RUNS_JSON" ;;
  */check-suites/*)
    [ "${RF_SUITE:-completed}" = fail ] && { printf 'the read failed'; exit 22; }
    printf '{"conclusion":"%s"}' "$RF_SUITE" ;;
  *) printf '{}' ;;
esac
STUB
  chmod +x "$rf/bin/curl"
  local runs_json='{"check_runs":[{"id":77,"name":"verdict-lanes","app":{"slug":"github-actions"},"started_at":"2026-12-10T00:00:00Z","check_suite":{"id":900}}]}'
  rf_run() { # $1=label, rest = env assignments before the call. The failed read began at 11:59Z.
    : > "$rf/requests"; rm -f "$rf"/body.*
    env RF_DIR="$rf" PATH="$rf/bin:$PATH" GITHUB_TOKEN=x GITHUB_REPOSITORY=owner/repo "$@" \
      bash "$(dirname "${BASH_SOURCE[0]}")/gate_readfail_publish.sh" "$head" 2026-12-10T11:59:00Z >"$rf/out" 2>&1
    rf_rc=$?
  }
  rf_run_at() { # $1 = when the failed read began, rest = env assignments
    local rs=$1; shift
    : > "$rf/requests"; rm -f "$rf"/body.*
    env RF_DIR="$rf" PATH="$rf/bin:$PATH" GITHUB_TOKEN=x GITHUB_REPOSITORY=owner/repo "$@" \
      bash "$(dirname "${BASH_SOURCE[0]}")/gate_readfail_publish.sh" "$head" "$rs" >"$rf/out" 2>&1
    rf_rc=$?
  }
  # rf1: the read failed, the run exists in a live suite. The state written must not be success.
  rf_run RF_RUNS_JSON="$runs_json" RF_SUITE=completed
  rf_concl=$(jq -r '.conclusion // "MISSING"' "$rf/body.PATCH.77" 2>/dev/null)
  if [ "$rf_rc" = 0 ] && [ "$rf_concl" = "action_required" ]; then
    pass=$((pass+1)); echo "PASS  rf1 a verdict-read failure leaves the check at action_required exactly"
  else
    failn=$((failn+1)); echo "FAIL  rf1 a verdict-read failure leaves the check at ${rf_concl:-nothing} (rc=$rf_rc)"; sed 's/^/      /' "$rf/out"
  fi
  # rf2: a run in a cancelled suite is left alone - nothing written can be counted there.
  rf_run RF_RUNS_JSON="$runs_json" RF_SUITE=cancelled
  if [ "$rf_rc" = 0 ] && ! grep -q '^PATCH' "$rf/requests"; then pass=$((pass+1)); echo "PASS  rf2 a cancelled suite is left exactly as it is"
  else failn=$((failn+1)); echo "FAIL  rf2 a cancelled suite is left exactly as it is (rc=$rf_rc)"; sed 's/^/      /' "$rf/out"; fi
  # rf3: no run at the head - nothing is created, and the job's failure is the signal.
  rf_run RF_RUNS_JSON='{"check_runs":[]}' RF_SUITE=completed
  if [ "$rf_rc" != 0 ] && ! grep -qE '^(POST|PATCH)' "$rf/requests"; then pass=$((pass+1)); echo "PASS  rf3 no verdict-lanes run is created when none exists"
  else failn=$((failn+1)); echo "FAIL  rf3 no verdict-lanes run is created when none exists (rc=$rf_rc)"; sed 's/^/      /' "$rf/out"; fi
  # rf4: the check-run read fails too - nothing can be corrected, and that is said out loud.
  rf_run RF_RUNS=fail RF_SUITE=completed
  if [ "$rf_rc" != 0 ] && ! grep -qE '^(POST|PATCH)' "$rf/requests"; then pass=$((pass+1)); echo "PASS  rf4 a failed check-run read writes nothing and refuses"
  else failn=$((failn+1)); echo "FAIL  rf4 a failed check-run read writes nothing and refuses (rc=$rf_rc)"; sed 's/^/      /' "$rf/out"; fi
  # rf7: on the pull_request event, a failed verdict read with no run at the head must leave a run
  # behind. Both publishers refuse to create outside that event, so without this the head is blocked
  # by an absent context that no later comment and no dispatch can supply until the next push.
  : > "$rf/requests"; rm -f "$rf"/body.*
  env RF_DIR="$rf" PATH="$rf/bin:$PATH" GITHUB_TOKEN=x GITHUB_REPOSITORY=owner/repo RF_RUNS_JSON='{"check_runs":[]}' RF_SUITE=completed \
    bash "$(dirname "${BASH_SOURCE[0]}")/gate_readfail_publish.sh" "$head" 2026-12-10T11:59:00Z --create >"$rf/out" 2>&1
  rf_rc=$?
  if [ "$rf_rc" = 0 ] && grep -q '^POST' "$rf/requests" && grep -q 'in_progress' "$rf"/body.POST.check-runs 2>/dev/null \
     && grep -q 'could not be read' "$rf"/body.POST.check-runs 2>/dev/null; then
    pass=$((pass+1)); echo "PASS  rf7 the pull_request path creates an unfinished run when the read fails"
  else failn=$((failn+1)); echo "FAIL  rf7 the pull_request path creates an unfinished run when the read fails (rc=$rf_rc)"; sed 's/^/      /' "$rf/out"; fi
  # rf5: a verdict published after this run began reading is newer than this run's failure to read.
  # The run's own state is read again immediately before the write, and a conclusion that moved is
  # left alone: overwriting it would turn a fresh success into action_required on a signed head.
  rf_run_at 2026-12-10T12:00:00Z RF_RUNS_JSON="$runs_json" RF_SUITE=completed \
    RF_RUN_JSON='{"id":77,"status":"completed","conclusion":"success","completed_at":"2026-12-10T12:00:30Z"}'
  if [ "$rf_rc" = 0 ] && ! grep -q '^PATCH' "$rf/requests"; then
    pass=$((pass+1)); echo "PASS  rf5 a conclusion published after the read began is left alone"
  else failn=$((failn+1)); echo "FAIL  rf5 a conclusion published after the read began is left alone (rc=$rf_rc)"; sed 's/^/      /' "$rf/out"; fi
  # rf6: the same run, but its conclusion predates the read - it is the one that must be corrected.
  rf_run_at 2026-12-10T12:00:00Z RF_RUNS_JSON="$runs_json" RF_SUITE=completed \
    RF_RUN_JSON='{"id":77,"status":"completed","conclusion":"success","completed_at":"2026-12-10T11:58:00Z"}'
  if [ "$rf_rc" = 0 ] && grep -q '^PATCH' "$rf/requests"; then
    pass=$((pass+1)); echo "PASS  rf6 a conclusion that predates the read is corrected"
  else failn=$((failn+1)); echo "FAIL  rf6 a conclusion that predates the read is corrected (rc=$rf_rc)"; sed 's/^/      /' "$rf/out"; fi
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

  printf '%s' "{\"head\":\"$head\",\"files\":[\"lib/features/cart/presentation/cart_page.dart\"],\"base_touched\":[],\"reverts\":[\"lib/features/cart/presentation/cart_page.dart\"]}" > "$tmp/revert.json"
  run_case "u2 PR restores the version master replaced" 2 "$tmp/revert.json" "CI lane" "" "$tmp/a.json" "" "restores the previous version"

  # detect_reverts() against a stub API: the two reads are what populate `reverts`, so a broken
  # detector has to turn a case red. The stub answers from files named for the request.
  mkdir -p "$tmp/stub"; REVERT_RETRY_SLEEP=0
  # the body, then the status line rapi asks curl for: the message decides it, as GitHub's would
  stub_reply() {
    local st=200 m; m=$(jq -r 'if type == "object" then (.message // "") else "" end' "$1" 2>/dev/null)
    case "$m" in "") ;; "Not Found") st=404 ;; "Server Error") st=500 ;; *) st=403 ;; esac
    cat "$1"; printf '\n%s' "$st"
  }
  stub_api() {
    local u; for u; do :; done   # the URL is the last argument; rapi puts curl flags before it
    case "$u" in
      */commits\?*path=f.txt*)
        if [ -f "$tmp/stub/commits_f.txt.first" ]; then stub_reply "$tmp/stub/commits_f.txt.first"; rm -f "$tmp/stub/commits_f.txt.first"; return 0; fi
        [ -f "$tmp/stub/commits_f.txt" ] || return 22; stub_reply "$tmp/stub/commits_f.txt" ;;
      */contents/f.txt\?ref=p0) [ -f "$tmp/stub/contents_p0_f.txt" ] || return 22; stub_reply "$tmp/stub/contents_p0_f.txt" ;;
      *) return 22 ;;
    esac
  }
  det_case() { # name want-regex-or-EMPTY commits-body contents-body [files-sha]
    local name=$1 want=$2 out ok=1
    rm -f "$tmp/stub"/*
    [ -z "$3" ] || printf '%s' "$3" > "$tmp/stub/commits_f.txt"
    [ -z "$4" ] || printf '%s' "$4" > "$tmp/stub/contents_p0_f.txt"
    printf '%s' "[{\"filename\":\"f.txt\",\"status\":\"modified\",\"sha\":\"${5:-BLOBB}\"}]" > "$tmp/stub_files.json"
    out=$( api() { stub_api "$@"; }; REVERT_FILE_CAP=${6:-100} detect_reverts "https://stub" base "$tmp/stub_files.json" )
    if [ "$want" = EMPTY ]; then [ -z "$out" ] || ok=0; else grep -qE -- "$want" <<<"$out" || ok=0; fi
    if [ "$ok" = 1 ]; then pass=$((pass+1)); echo "PASS  $name"; else failn=$((failn+1)); echo "FAIL  $name (got: ${out:-nothing})"; fi
  }
  local c1='[{"sha":"c0","parents":[{"sha":"p0"}]}]'
  det_case "v1 head blob equals the blob before master's change: revert" '^revert	f.txt' "$c1" '{"sha":"BLOBB"}'
  det_case "v2 head blob differs from the blob before master's change: not a revert" EMPTY "$c1" '{"sha":"BLOBA"}'
  det_case "v3 a rate-limited commit list is unreadable, not absent" '^unreadable	f.txt' '{"message":"API rate limit exceeded"}' ''
  det_case "v4 a failed commit request is unreadable, not absent" '^unreadable	f.txt' '' ''
  det_case "v5 a merge as the latest commit touching the file is refused" '^unreadable	f.txt.*merge' '[{"sha":"c0","parents":[{"sha":"p0"},{"sha":"p1"}]}]' '{"sha":"BLOBB"}'
  det_case "v6 a forbidden contents read is unreadable, not absent" '^unreadable	f.txt' "$c1" '{"message":"Forbidden"}'
  det_case "v7 a file that did not exist before master's change has nothing to restore" EMPTY "$c1" '{"message":"Not Found"}'
  det_retry_case() { rm -f "$tmp/stub"/*; printf '%s' '{"message":"API rate limit exceeded"}' > "$tmp/stub/commits_f.txt.first"
    printf '%s' "$c1" > "$tmp/stub/commits_f.txt"; printf '%s' '{"sha":"BLOBB"}' > "$tmp/stub/contents_p0_f.txt"
    printf '%s' '[{"filename":"f.txt","status":"modified","sha":"BLOBB"}]' > "$tmp/stub_files.json"
    local o; o=$( api() { stub_api "$@"; }; detect_reverts "https://stub" base "$tmp/stub_files.json" )
    if grep -q '^revert	f.txt' <<<"$o"; then pass=$((pass+1)); echo "PASS  v9 a rate limit that clears on the retry is read, not refused"
    else failn=$((failn+1)); echo "FAIL  v9 a rate limit that clears on the retry is read, not refused (got: ${o:-nothing})"; fi; }
  det_retry_case
  det_five_case() { rm -f "$tmp/stub"/*; printf '%s' '{"message":"Server Error"}' > "$tmp/stub/commits_f.txt.first"
    printf '%s' "$c1" > "$tmp/stub/commits_f.txt"; printf '%s' '{"sha":"BLOBB"}' > "$tmp/stub/contents_p0_f.txt"
    printf '%s' '[{"filename":"f.txt","status":"modified","sha":"BLOBB"}]' > "$tmp/stub_files.json"
    local o; o=$( api() { stub_api "$@"; }; detect_reverts "https://stub" base "$tmp/stub_files.json" )
    if grep -q '^unreadable	f.txt' <<<"$o"; then pass=$((pass+1)); echo "PASS  v11 a server error is not retried: it is unreadable"
    else failn=$((failn+1)); echo "FAIL  v11 a server error is not retried: it is unreadable (got: ${o:-nothing})"; fi; }
  det_five_case
  det_case "v12 a parents field that is not a list is not called a merge" '^unreadable	f.txt.*no readable parents list' '[{"sha":"c0","parents":null}]' '{"sha":"BLOBB"}'
  det_case "v10 files past the cap are unreadable, not unchecked" '^unreadable	f.txt.*more than 0 files' "$c1" '{"sha":"BLOBA"}' BLOBB 0
  det_case "v8 a file with no history on the base branch is new" EMPTY '[]' ''
  printf '%s' "{\"head\":\"$head\",\"files\":[\"lib/features/cart/presentation/cart_page.dart\"],\"base_touched\":[],\"revert_unreadable\":[\"lib/features/cart/presentation/cart_page.dart: the commit list request failed\"]}" > "$tmp/revert_unread.json"
  run_case "u4 a revert with no verdict at the head is a refusal, not NO VERDICT YET" 2 "$tmp/revert.json" "CI lane" "" "$tmp/f.json" "" "restores the previous version"
  run_case "u5 an unreadable revert check with no verdict at the head is a refusal" 2 "$tmp/revert_unread.json" "CI lane" "" "$tmp/f.json" "" "read failure, not a revert"
  run_case "u3 an unreadable revert check refuses and says it is a read failure" 2 "$tmp/revert_unread.json" "CI lane" "" "$tmp/a.json" "" "This is a read failure, not a revert"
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
  mutate no_master_revert u2 u3 u4 u5
  mutate swallow_revert_read_failure v3 v4 v6
  mutate first_parent_blind v5
  mutate no_revert_retry v9
  mutate no_revert_cap v10
  mutate retry_server_errors v11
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
  # The dispatch's read-failure publication: without it the check keeps an earlier success.
  mutate readfail_success rf1
  # The gate-only context is exempt from the walk only where its workflow cannot start.
  mutate harness_exempt_always k2
  # ... and the exemption is keyed on the whole list, not on its first element.
  mutate gate_only_scalar k3
  # ... and the no-verdict message states the timing fact, not a missing field on a verdict.
  mutate noverdict_blames_producer f2
  echo "mutations: $([ "$rc" = 0 ] && echo 'every rule has a red case' || echo 'A RULE HAS NO RED CASE')"
  return $rc
}

# --- live mode ---------------------------------------------------------------
# Reads the API and writes the same three fixture files the self-test writes, so the code that
# runs in CI is the code the cases exercise.
api() { curl -sS -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" "$@"; }

# detect_reverts <api base url> <base sha> <files.json> -> one TSV line per file it could not clear.
#   revert<TAB>path               the PR head's blob equals the blob master had before master last changed it
#   unreadable<TAB>path<TAB>why   the answer could not be read. A failed read is NOT "not a revert": it refuses.
# A file with no history on the base branch is new and has nothing to restore. A file that did not exist
# before master's latest change has no earlier version to restore either. Only a normal one-parent commit
# is walked back; a merge is refused, because first-parent state is not necessarily the pre-change blob.
# MUTANT swallow_revert_read_failure and first_parent_blind remove those two rules so the suite shows them.
# rapi: api() that reads the HTTP status, so a failed request cannot look like an empty answer.
#   200 and 404 are answers (a 404 is what the caller is looking for on a file that did not exist).
#   403 and 429 are rate limits: one retry after a short pause, and if the retry also fails the body is
#   returned as it came, so the caller refuses with its own wording. Anything else (a 5xx, a dropped
#   connection) is a failed request and returns non-zero. Only 403 and 429 are retried.
rapi() {
  local out code body rc=0 tried=0
  while :; do
    out=$(api -w $'\n%{http_code}' "$@") && rc=0 || rc=$?
    code=${out##*$'\n'}; body=${out%$'\n'*}
    if [ "$rc" != 0 ]; then printf '%s' "$body"; return 1; fi
    case "$code" in
      200|404) printf '%s' "$body"; return 0 ;;
      403|429) ;;
      5??) [ "$MUTANT" = "retry_server_errors" ] || { printf '%s' "$body"; return 1; } ;;
      *) printf '%s' "$body"; return 1 ;;
    esac
    if [ "$tried" = 1 ] || [ "$MUTANT" = "no_revert_retry" ]; then printf '%s' "$body"; return 0; fi
    tried=1; sleep "${REVERT_RETRY_SLEEP:-2}"
  done
}

# At most REVERT_FILE_CAP files are checked (two reads each). Files past the cap are reported
# unreadable, so a large PR refuses rather than passing unchecked.
detect_reverts() {
  local base_url=$1 base=$2 files=$3 path blob enc resp np prev pblob seen=0 cap=${REVERT_FILE_CAP:-100}
  [ "$MUTANT" != "no_revert_cap" ] || cap=1000000
  unread() { [ "$MUTANT" = "swallow_revert_read_failure" ] && return 0; printf 'unreadable\t%s\t%s\n' "$1" "$2"; }
  while IFS=$'\t' read -r path blob; do
    [ -n "$path" ] || continue
    seen=$((seen+1))
    if [ "$seen" -gt "$cap" ]; then unread "$path" "more than $cap files changed, so the revert check stopped at the cap (REVERT_FILE_CAP) and did not read this one"; continue; fi
    enc=$(printf '%s' "$path" | jq -sRr @uri)
    if [ -z "$blob" ]; then unread "$path" "the pull request files list gave no blob id for it"; continue; fi
    resp=$(rapi "$base_url/commits?sha=$base&path=$enc&per_page=1") || { unread "$path" "the commit list request failed"; continue; }
    if ! printf '%s' "$resp" | jq -e 'type == "array"' >/dev/null 2>&1; then unread "$path" "the commit list did not come back as a list (rate limit, permission or truncated response)"; continue; fi
    [ "$(printf '%s' "$resp" | jq 'length')" != 0 ] || continue
    np=$(printf '%s' "$resp" | jq -r '.[0].parents | if type == "array" then length else "bad" end')
    if [ "$np" = bad ]; then unread "$path" "the latest commit touching it has no readable parents list"; continue; fi
    if [ "$np" = 0 ]; then continue; fi
    if [ "$MUTANT" != "first_parent_blind" ] && [ "$np" != 1 ]; then unread "$path" "the latest commit touching it on the base branch is a merge, so its first parent is not necessarily the version before the change"; continue; fi
    prev=$(printf '%s' "$resp" | jq -r '.[0].parents[0].sha // empty')
    if [ -z "$prev" ]; then unread "$path" "the latest commit touching it has no readable parent"; continue; fi
    resp=$(rapi "$base_url/contents/$enc?ref=$prev") || { unread "$path" "the contents request failed"; continue; }
    pblob=$(printf '%s' "$resp" | jq -r 'if type == "object" then (.sha // empty) else empty end' 2>/dev/null)
    if [ -z "$pblob" ]; then
      if printf '%s' "$resp" | jq -e 'type == "object" and .message == "Not Found"' >/dev/null 2>&1; then continue; fi
      unread "$path" "the earlier version could not be read (rate limit, permission or truncated response)"; continue
    fi
    [ "$pblob" != "$blob" ] || printf 'revert\t%s\n' "$path"
  done < <(jq -r '.[] | select(.status != "removed") | [.filename, (.sha // "")] | @tsv' "$files")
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
# revert_refusal <dir> -> prints the refusal and returns 0 when pr.json says this head restores a file
# master changed, or that the check could not be read. It does not depend on any verdict: no GO can
# clear it, so judge_head() calls it before the no-verdict path returns, and the result is a failure.
revert_refusal() {
  [ "$MUTANT" != "no_master_revert" ] || return 1
  local reverted unread_rv rc=1
  reverted=$(jq -r '(.reverts // [])[]?' "$1/pr.json")
  unread_rv=$(jq -r '(.revert_unreadable // [])[]?' "$1/pr.json")
  if [ -n "$reverted" ]; then
    echo "REFUSED: this PR restores the previous version of files the base branch changed on purpose since. No verdict can clear this:"
    printf '%s\n' "$reverted" | sed 's/^/  /'
    rc=0
  fi
  if [ -n "$unread_rv" ]; then
    echo "REFUSED: could not tell whether this PR restores the previous version of a file the base branch changed. This is a read failure, not a revert; re-run the gate:"
    printf '%s\n' "$unread_rv" | sed 's/^/  /'
    rc=0
  fi
  return $rc
}

judge_head() { # <dir> [approved] [produced_raw]
  local dir=$1 approved=${2:-} produced_raw=${3:-} head produced ngo
  head=$(jq -r .head "$dir/pr.json")
  [ -n "$produced_raw" ] || produced_raw=$(producers_at_head "$dir/comments.json" "$head")
  produced=$(canon_set "$produced_raw")
  ngo=$(gos_at_head "$dir/comments.json" "$head")
  echo "head: $head"
  echo "produced by (read from the verdict text, not authenticated): ${produced_raw:-not stated}"
  if revert_refusal "$dir"; then echo "NOT MERGEABLE: 1 refusal(s)"; return 2; fi
  # Nothing to judge: no GO names this head. A required context is satisfied by neutral, so this
  # must publish nothing rather than a failure a later run cannot clear. A GO that names this head
  # and states no producer is not this case - gate() refuses it and the lane re-posts.
  if [ -z "$produced" ] && [ "${ngo:-0}" = 0 ]; then
    # The reason is that no verdict names this head, not that a verdict is missing a field. Those are
    # two different refusals and only one of them is about the producer: a GO that names this head and
    # states no PRODUCED BY is refused above, by comment id, because the producing lane cannot be
    # subtracted. Measured at #1425 on 2026-12-09: the gate printed "no GO verdict states PRODUCED BY"
    # at 12:58:28Z against head ec909245, and the first GO naming that head landed at 13:01:52Z - the
    # message blamed a field on a verdict that did not exist yet, and a lane reading it would go and
    # fix the wrong thing.
    local why="no GO verdict names this head"
    [ "$MUTANT" = "noverdict_blames_producer" ] && why="no GO verdict names a producing lane at this head"
    echo "NO VERDICT YET: $why, so there is nothing to judge. This is not a refusal - it is a head nobody has reviewed yet, and the verdicts are a response to the run that just happened. A GO that names this head and states no PRODUCED BY is a different case: that is refused by comment id, because the producing lane cannot be subtracted from the approvers."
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

  # master revert: a file whose head blob equals the version master had before master's latest change
  # to it restores something master changed. Unreadable state is its own refusal, never an absence.
  local rv_out reverts unreadable
  rv_out=$(detect_reverts "$api" "$base_sha" "$dir/files.json")
  reverts=$(printf '%s\n' "$rv_out" | awk -F'\t' '$1=="revert"{print $2}' | jq -R . | jq -s 'map(select(length>0))')
  unreadable=$(printf '%s\n' "$rv_out" | awk -F'\t' '$1=="unreadable"{print $2 ": " $3}' | jq -R . | jq -s 'map(select(length>0))')

  jq -n --arg h "$head" --argjson m "${mergeable:-null}" --slurpfile hits "$dir/rpc_hits.json" \
     --slurpfile fl "$dir/files.json" --argjson bt "${touched:-[]}" --argjson rv "${reverts:-[]}" --argjson ru "${unreadable:-[]}" \
     '{head:$h, mergeable:$m, files:[$fl[0][].filename], rpc_hits:($hits[0] // []), base_touched:$bt, reverts:$rv, revert_unreadable:$ru}' > "$dir/pr.json"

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
    { echo "## merge gate: #$n at '$head'"; echo '```'; judge_head "$dir" 2>&1; echo '```'; } >> "$GITHUB_STEP_SUMMARY"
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
