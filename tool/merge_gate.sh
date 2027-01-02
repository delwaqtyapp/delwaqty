#!/usr/bin/env bash
# merge_gate.sh - the merge gate, as a file in the tree so it has a history and a test.
#
# A verdict is a comment whose body, after fenced blocks and blockquotes are removed, opens with
# a field block - HEAD / APPROVED BY / PRODUCED BY / SCOPE / COVERS / ANSWERS lines in any order -
# carrying a VERDICT: GO|HOLD|NO-GO line inside that block. Prose before the VERDICT line ends the
# block: a verdict quoted or discussed in prose is not a verdict. Text inside a fence or a quote is
# never a verdict, because a reviewer quoting someone else has not approved anything.
#
# A HOLD IS LIFTED BY A LANE OR BY A COMMENT ID, AND THE SECOND ROUTE EXISTS BECAUSE THE FIRST ONE
# CAN HAVE NOBODY IN IT. A HOLD is answered by a later GO at the same head from the lane its
# APPROVED BY names, or by a GO from any registered lane whose ANSWERS field names the HOLD's own
# comment id. The lane route was the only one, and it made a HOLD whose APPROVED BY was not a lane
# into a veto: #2335 carried `none. A HOLD is a refusal, and another lane's approval does not
# answer it.` on two HOLDs, the sentence became the lane key, no GO could ever equal it, and the
# two refusals stood at every head the pull request would ever have. A HOLD that cannot be matched
# is a HOLD that cannot be lifted. So APPROVED BY on a HOLD is now held to the same registry the
# GO side has always required - a field that is not a registered approving lane is refused the way
# an empty one is - and ANSWERS is the route out: it names a comment, not a name, so it cannot be
# unmatchable. The id is read from the field block by field_of, which strips fences and quotes, so
# a GO that merely quotes a HOLD has not answered it - the same lesson the quoted-verdict rule
# carries, one field over.
#
# WHAT A VERDICT PROVES, AND WHAT IT ONLY ASSERTS. APPROVED BY and PRODUCED BY are read as text in
# the comment, and the only thing this file can check is that the lane they name is on the registry
# in tool/lanes.txt. Every lane posts from the same GitHub account, so a lane that can write a
# comment can write another lane's name in it, and nothing here or in the workflow tells the two
# apart. A GATE PASS therefore means: the comments at this head name two distinct registered lanes,
# neither of them the producing lane. It does not mean two different lanes signed, and it must not
# be read as one until a lane's identity is verifiable independently of the text it writes.
#
# THE REQUIRED CHECK IS THE JOB NAMED "verdict-lanes", AND THIS SCRIPT NO LONGER WRITES IT. The
# workflow runs this script and concludes the check with its verdict: success when the verdicts at
# the head pass, failure when they refuse it or when none names it. Nothing here writes a check run
# through the API any more - a row written that way lands in whichever suite the API picks and does
# not count toward a required check, which is the failure the workflow header cites. A green
# "verdict-lanes" therefore means the verdicts passed; a red one means either that they refused the
# head or that none names it, and the job's summary says which.
#
# THE GATE JUDGES AT THE MOMENT IT RUNS. It reads the required contexts once, and nothing re-runs it
# when one of them changes afterwards: the workflow triggers on pull_request, issue_comment and
# workflow_dispatch, not on a check run completing. A required context that goes red after the gate
# ran does not reopen the judgement it already published.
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
# Money by exact path, for a rule file that is not a directory. AGENTS.md is the rule table this gate
# and the checkers enforce, and tool/ is already money by path, so the mechanism was protected and the
# rule it enforces was not: a pull request that changed only the rule text merged on one lane's GO, and
# the gate then enforced the rewritten rule faithfully. Measured by the DB keeper on 2026-12-20 at
# 02:21 while adding the R13 security-posture exception; that PR was money for another reason (it
# touched a baseline under tool/), so the gap it found was the next rule-only change.
# CONTRIBUTING.md and CLAUDE.md are deliberately not here: they carry process text, and no checker in
# this tree reads them, so they are documentation rather than a rule the gate enforces. Adding them
# would make a prose edit to a root document a two-lane change, which is how a money list stops
# meaning anything.
# A required check's configuration is a rule its checker enforces, even when the checker is a
# third-party action, and neither of these is money by any prefix:
#   .gitleaks.toml          read by gitleaks-action@v2 at .github/workflows/ci.yml:925, the
#                           Secret scan. It already allowlists three regexes, so one lane's GO on a
#                           fourth makes the scan blind to whatever that regex matches.
#   analysis_options.yaml   read by `flutter analyze` at .github/workflows/ci.yml:254, Analyze &
#                           Format. Weakening a lint there makes that context pass on code it would
#                           otherwise fail.
RULE_PATHS=("AGENTS.md" ".gitleaks.toml" "analysis_options.yaml")
# REQUIRED_CONTEXTS is read from tool/required_contexts_baseline.txt below, after MUTANT is set.
SECURITY_LANE="security reviewer"
CODE_LANE="code reviewer"
VERDICT_LOGIN=${VERDICT_LOGIN:-delwaqtyapp}
TOKEN=${GITHUB_TOKEN:-${TOKEN:-}}

# --- the mutant is chosen on the command line, never inherited -------------------------------------
# MUTANT is read here and by every rule below, several of them at startup before the dispatch at the
# bottom of the file has looked at an argument, so it has to be settled before the first read: a flag
# parsed there would arrive after the rules that were already read.
# An inherited mutant is worse than no mutant. It rewrites the baseline every case in the suite is
# compared against, so a self-test run in that state proves nothing about the tree; and in a --pr run
# it turns a rule off in a real gate run that still looks green. The harness passes its mutant on the
# command line, so nothing legitimate needs the environment for this.
MUTANT_FLAG=""
MUTANT_FLAG_SET=0
for _arg in "$@"; do
  case "$_arg" in
    --mutant=*) MUTANT_FLAG=${_arg#--mutant=}; MUTANT_FLAG_SET=1 ;;
  esac
done
unset _arg
# The one exception, and it takes BOTH: the name on the command line and the same name in
# INSTINCT_MUTANT. The mutant that proves this refusal can fire has to reach the child that asserts
# it, and mutate() runs children with `env -u MUTANT`, so the name travels in INSTINCT_MUTANT as
# well as the flag. The environment alone must never open this: a shell that merely carried the
# variable, plus any MUTANT, would run the whole suite with every rule rewritten and this refusal
# silent - the defect this guard exists to catch, wearing the guard's own name.
mutant_bypass=0
if [ "$MUTANT_FLAG_SET" = 1 ] && [ "${MUTANT_FLAG}" = "no_inherited_mutant_guard" ] && [ "${INSTINCT_MUTANT:-none}" = "no_inherited_mutant_guard" ]; then
  mutant_bypass=1
fi
if [ "$mutant_bypass" = 0 ] && [ -n "${MUTANT:-}" ] && [ "${MUTANT}" != "none" ]; then
  echo "REFUSED: MUTANT is set in the environment (MUTANT=${MUTANT}). A mutant is chosen on the command line (--mutant=<name>), never inherited: an inherited one rewrites every case in the suite, so a run in that state cannot be read as a self-test or as a gate result. Unset it and pass --mutant." >&2
  exit 2
fi
# The mutants this harness knows, by name: every rule that reads MUTANT compares it with one of these.
# A name that is not on this list is not a mutant, it is a typo, and a typo runs the baseline while the
# harness reports a clean suite for a rule it never disabled - the same failure as an inherited MUTANT,
# arriving as a misspelling instead of an environment variable, and quieter: in a --pr run it would
# print "MUTANT <typo> active" while no rule of that name was ever switched off. A rule that adds a
# mutant adds its name here, and a name missing from here is refused loudly rather than ignored.
# `none` is the baseline rather than a mutant, and is accepted because that is what an unset run means.
MUTANT_NAMES="anchor_underived_conclusion anchor_renamed_job baseline_ignored baseline_missing_ok cancelled_supersede_blind queued_reads_as_missing carry_ancestor_always composite_approver double_judge_run error_reads_as_skip first_parent_blind global_supersede harness_always_required hold_id_raw_reader hold_raw_reader merge_absent_skips_parents merge_always_revert merge_parents_blind naive_lane_registry no_anchoring no_api_retry no_approver_registry no_cancelled_guard no_carry no_cr_producer_strip no_cr_strip no_disagreement_refusal no_harness_required no_headless_nogo hold_id_no_producer hold_id_producer no_hold_id_answer no_hold_lane_registry no_inherited_mutant_guard no_lane_alias no_lane_canon_fold no_lane_registry no_marker_strict no_master_revert no_missing_producer no_path_quote no_money_paths no_producer_canon no_restore_route no_revert_cap no_revert_retry no_rpc_rule no_rule_file_money no_security no_staleness no_sticky_hold no_supersede no_union_subtract normed_hold_lane one_run_per_context order_by_created prefix_hold_lane producer_any_registered producer_from_any_head producer_is_approver raw_producer_compare raw_producer_field retry_server_errors self_written_required strict_head swallow_revert_read_failure verdict_field_order workflow_path_substring wf_always_step wf_dispatch_not_on_rerun"
if [ "$MUTANT_FLAG_SET" = 1 ] && [ "$MUTANT_FLAG" != "none" ]; then
  case " $MUTANT_NAMES " in
    *" $MUTANT_FLAG "*) ;;
    *) echo "REFUSED: --mutant='${MUTANT_FLAG}' is not a mutant this harness knows (an empty --mutant= names nothing), so a run with it would report the baseline as a clean suite for a rule it never disabled. Known mutants: $MUTANT_NAMES" >&2
       exit 2 ;;
  esac
fi
MUTANT=${MUTANT_FLAG:-none}

# --- the required contexts, read from the file that records the decision ----------------------------
# tool/required_contexts_baseline.txt is where the decision about what blocks a merge on master is
# recorded, and tool/check_required_contexts.py and tool/merge_pr.sh both read it. This script used to
# carry its own copy of the list, and the copy had drifted from the file in both directions: it
# required `Harness suites`, which branch protection does not require, and it did not require
# `verdict-lanes`, which protection does. A list that is a copy of a decision is a list that will
# disagree with it, so the list is read here instead of restated.
#
# `verdict-lanes` is in the file and is deliberately NOT required here. This gate is the one thing
# that writes that check (see the header of .github/workflows/merge-gate.yml), and it writes it at the
# end of its own run: while this script runs, the check at the head is the workflow's placeholder,
# in_progress with no conclusion, and the loop below treats anything that is not completed|success as
# PENDING. Requiring it would refuse the head on the run that has to publish it, and every later run
# at that head would read the refusal this one published. Branch protection is what requires
# verdict-lanes; this list is the second lock on the five contexts the gate does not write.
SELF_WRITTEN_CONTEXTS=("verdict-lanes")
# Contexts this gate requires that the baseline does not name, each with the reason it is here.
# `Harness suites` is a real job - .github/workflows/harness-suites.yml, workflow name at :1 and the
# job name at :51 - that is path-filtered to supabase paths and to its own workflow file, so it does
# not run on every pull request. Branch protection on master was read directly through the API on
# 2026-12-11 01:00 EET and returned six required contexts - Analyze & Format, Test, Secret scan, pgTAP
# RLS negative tests, adr-convention, verdict-lanes - with Harness suites not among them, so as of
# that reading this script is its only enforcement that blocks a merge. That reading is a reading,
# not a guarantee: re-read it before relying on it, and note the branch-protection audit workflow has
# not yet produced a success. It was independently confirmed the same night by a second lane reading
# the same rule through the settings UI - the REST endpoint returns 401 unauthenticated, which is why
# that second reading was taken from the browser rather than the API. Dropping the name here would have removed a real control on
# supabase-touching pull requests, so it stays, and it stays conditional: the loop below prints
# NOT APPLICABLE when the diff cannot start that workflow. The follow-up that removes this special
# case is tracked as issue #1770: make harness-suites.yml report on every pull request and conclude
# success when not applicable, after which it can go into the baseline and into protection like the
# rest and this exception, its branch, and the path predicate that copies that workflow all go.
# READING A RUN IN THE CHECKS API, because a person reading it and this gate see different things
# there. A required context that shows as pending with zero jobs may be a run its successor
# cancelled: the concurrency group is cancel-in-progress, so a push supersedes the run queued for the
# previous head and the cancelled run keeps a record with no jobs in it, which is indistinguishable
# in the checks API from a workflow that never started. This gate's CONTEXTS line names the case, but
# by absence rather than by a label: it prints how many runs it read and what each of them concluded,
# and a cancelled run that a later run of the same context has already replaced is dropped before the
# list is built, so the word superseded appears nowhere. A run missing from that list is one this gate
# judged superseded, not one it could not see - so before reporting a broken workflow, run this script
# at the head, read that line, and count the runs rather than looking for a label.
EXTRA_REQUIRED_CONTEXTS=("Harness suites")
BASELINE_CONTEXTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/required_contexts_baseline.txt"

# load_required_contexts <file> -> one context per line, comments and blank lines dropped, the
# contexts this gate writes itself dropped. A file that is missing, unreadable or names nothing is a
# refusal with a non-zero return: an empty list requires nothing and passes every head, so a read
# failure must never arrive as "no contexts required".
load_required_contexts() {
  local f=$1 raw line skip s
  local -a out=()
  if [ ! -r "$f" ]; then
    if [ "$MUTANT" = "baseline_missing_ok" ]; then return 0; fi
    echo "REFUSED: the required-context baseline $f is missing or unreadable. The gate will not run with an empty required list: an empty list requires nothing and passes every head." >&2
    return 2
  fi
  while IFS= read -r raw || [ -n "$raw" ]; do
    # A comment is a line that starts with #, not any line containing one: a context name may
    # contain #, and truncating it here would make this reader disagree with
    # check_required_contexts.py, which compares names literally.
    if printf '%s' "$raw" | grep -q '^[[:space:]]*#'; then continue; fi
    line=$raw
    line=$(printf '%s' "$line" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
    [ -n "$line" ] || continue
    skip=0
    for s in "${SELF_WRITTEN_CONTEXTS[@]}"; do
      if [ "$line" = "$s" ]; then skip=1; fi
    done
    if [ "$MUTANT" = "self_written_required" ]; then skip=0; fi
    [ "$skip" = 1 ] && continue
    out+=("$line")
  done < "$f"
  if [ "${#out[@]}" -eq 0 ]; then
    echo "REFUSED: the required-context baseline $f names no context. A list that requires nothing passes every head, which is not what an unreadable decision means." >&2
    return 2
  fi
  printf '%s\n' "${out[@]}"
}

REQUIRED_CONTEXTS=()
if [ "$MUTANT" = "baseline_ignored" ]; then
  # A hardcoded list, to show what the reader is worth. The payload deliberately does NOT match the
  # file: a copy kept in step with the file is indistinguishable from reading it, and a mutant that
  # deletes its own meaning every time the baseline changes proves nothing. `adr-convention` is left
  # out on purpose so the drift case dies for the reason it exists.
  REQUIRED_CONTEXTS=("Analyze & Format" "Test" "Secret scan" "pgTAP RLS negative tests" "Harness suites")
elif ctxlist=$(load_required_contexts "$BASELINE_CONTEXTS"); then
  mapfile -t REQUIRED_CONTEXTS <<< "$ctxlist"
elif [ "$MUTANT" = "baseline_missing_ok" ]; then
  REQUIRED_CONTEXTS=()
else
  echo "REFUSED: the required contexts could not be read from $BASELINE_CONTEXTS, and this gate does not run without them" >&2
  exit 2
fi
# The extras are appended, and a name the baseline already lists is not added twice: the mutant path
# that restores a hardcoded list contains one of them, and a duplicated requirement reads as a
# two-context drift in the case that compares this list with the file.
if [ "$MUTANT" != "no_harness_required" ]; then
  for c in "${EXTRA_REQUIRED_CONTEXTS[@]}"; do
    already=0
    for have in "${REQUIRED_CONTEXTS[@]}"; do [ "$have" = "$c" ] && already=1; done
    [ "$already" = 1 ] || REQUIRED_CONTEXTS+=("$c")
  done
fi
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
lane_fold() {  # the fold on its own: case, separators, the delwaqty prefix, a trailing ` lane`
  norm "$1" | tr '_-' '  ' | tr -s ' ' | sed -e 's/^delwaqty //' -e 's/ *$//' -e 's/ lane$//'
}

# The alias map, read once from [section: aliases] into two arrays a subshell inherits. lane_canon
# is called for every verdict field and every registry entry, so the lookup is a shell loop over two
# arrays rather than a read of the registry per call. An alias maps a spelling onto ONE lane; it
# never creates a lane, which is why it is not an entry in [section: lanes] - two keys for one lane
# would let that lane satisfy a money path's two-lane rule by itself.
LANE_ALIAS_FROM=()
LANE_ALIAS_TO=()
lane_alias_load() {
  local sec e
  LANE_ALIAS_FROM=(); LANE_ALIAS_TO=()
  while IFS=$'\t' read -r sec e; do
    [ "$sec" = "aliases" ] || continue
    case "$e" in *=*) ;; *) continue ;; esac
    LANE_ALIAS_FROM+=("$(lane_fold "${e%%=*}")")
    LANE_ALIAS_TO+=("$(lane_fold "${e#*=}")")
  done < <(lane_section_entries)
}

# lane_alias_hit <value> -> 0 and the lane the map resolves it to, when the folded value is an alias.
lane_alias_hit() {
  local key i
  key=$(lane_fold "$1")
  for i in "${!LANE_ALIAS_FROM[@]}"; do
    if [ "${LANE_ALIAS_FROM[$i]}" = "$key" ]; then printf '%s' "${LANE_ALIAS_TO[$i]}"; return 0; fi
  done
  return 1
}

lane_canon() {
  if [ "$MUTANT" = "no_lane_canon_fold" ]; then norm "$1" | sed 's/^delwaqty //'; return 0; fi
  local key hit
  key=$(lane_fold "$1")
  if [ "$MUTANT" != "no_lane_alias" ]; then
    if hit=$(lane_alias_hit "$1"); then key=$hit; fi
  fi
  printf '%s' "$key"
}

# newer <seq> <id> <seq2> <id2> -> 0 when the first verdict is the later one.
# A verdict's place in the order is the later of its creation and its last edit, and the comment id
# breaks a tie. Ordering by the comment id alone let a lane edit an earlier comment into a NO-GO and
# be overruled by its own later GO: the id never moves, so a changed mind could not win, and the
# winning-verdict table printed the id as though the edit had been considered. Ordering by
# created_at alone picks an arbitrary winner when two verdicts share a second. The pair is the order
# a reviewer's words are actually in.
newer() {
  if [ "$1" -gt "$3" ]; then return 0; fi
  if [ "$1" -eq "$3" ] && [ "$2" -gt "$4" ]; then return 0; fi
  return 1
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
      if (line ~ /^\[section:/ && line !~ /^\[section:[ \t]*(lanes|aliases|producers-only)[ \t]*\]$/) print line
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
      if (line ~ /^\[section:[ \t]*aliases[ \t]*\]$/) { sec = "aliases"; next }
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

# lane_registered_naive <one producer part> -> 0 when that spelling
# norm-matches a registry entry as written. Mutant only: this is the naive reader
# naive_lane_registry stands for, and it must bypass lane_canon entirely. lane_registered is not
# that reader any more - it canonicalises both sides through lane_fold, so `db lane` matches the
# registry's `Delwaqty DB lane` under it exactly as under the live rule and the mutant kills
# nothing (measured on 4be5c8e9: zdb green with the mutant on). Here the entry is read as written
# and the comparison is norm() alone - case and runs of spaces, no delwaqty prefix dropped, no
# trailing ` lane` dropped, no hyphen folded, no alias - so `db lane` does not match
# `Delwaqty DB lane` and zdb goes red, which is the whole point of the case. Alias lines are not
# entries and are skipped; producers-only entries count, as they do for a producer in
# lane_registered.
lane_registered_naive() {
  local want sec e
  [ -r "$LANE_LIST" ] || return 1
  while IFS= read -r want; do
    want=$(norm "$want"); [ -n "$want" ] || continue
    while IFS=$'\t' read -r sec e; do
      [ -n "$e" ] || continue
      [ "$sec" = "aliases" ] && continue
      [ "$(norm "$e")" = "$want" ] && return 0
    done < <(lane_section_entries)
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

# answers_id <ANSWERS field> <comment id> -> 0 when that field names that comment id.
# The field is a list, because one GO can answer more than one HOLD: ids separated by commas, spaces
# or both are all read. Every run of digits is a candidate and the comparison is exact, so
# `ANSWERS: 50011` does not answer comment 5001 - a substring test would, and the ids are adjacent
# numbers in a repository that posts thousands of comments a day. The loop is fed by process
# substitution rather than `printf | grep -q`: grep exits at its first match, the writer can take
# SIGPIPE, and under pipefail that reads as "no match" - the same trap is_money documents.
answers_id() {
  local id
  while IFS= read -r id; do
    [ -n "$id" ] || continue
    [ "$id" = "$2" ] && return 0
  done < <(printf '%s\n' "$1" | tr -c '0-9' '\n')
  return 1
}

money_paths_hit() {
  local f p
  for f in "$@"; do
    for p in "${MONEY_PATHS[@]}"; do
      case "$f" in "$p"*) echo "  $f   (matched $p)"; continue 2 ;; esac
    done
    # Exact match, not a prefix: AGENTS.md is a file, and a path that merely starts with its name is
    # another file. no_rule_file_money removes this half so the case that exists for it can go green.
    if [ "$MUTANT" != "no_rule_file_money" ]; then
      for p in "${RULE_PATHS[@]}"; do
        case "$f" in "$p") echo "  $f   (the rule file $p)"; continue 2 ;; esac
      done
    fi
  done
}
# Not "money_paths_hit | grep -q .": grep -q exits at its first match, the writer can take SIGPIPE,
# and under pipefail that reads as "no match" - a money diff classed non-money once it names more
# than ~20 files. Capture first, then test; no pipe, so nothing can be cut off.
is_money() { [ -n "$(money_paths_hit "$@")" ]; }

# verdict_of <body> -> GO|HOLD|NOGO|OTHER, reading only the comment's own opening field block.
# The block is the opening non-empty lines that are verdict fields (HEAD, APPROVED BY, PRODUCED BY,
# SCOPE, COVERS) plus the VERDICT line among them, in any order. This reader used to accept only
# VERDICT first, or HEAD then VERDICT, while producers_at_head(), gos_at_head(), the workflow's
# has-GO read and tool/check_pr_verdict.py all read the fields in any order - so a trio written
# APPROVED BY / HEAD / PRODUCED BY / VERDICT (measured on #1831 at ab3492fd, comments 7624069439,
# 7624077522, 7624084171) counted as a producer naming the head and as no approver at all, and the
# head read REFUSED instead of signed. One block, any order, is the shape every reader now agrees
# on. Prose before the VERDICT line still ends it: a comment discussing a verdict is not one.
verdict_of() {
  local cleaned line v seen=0
  cleaned=$(printf '%s\n' "$1" | awk '
    /^[[:space:]]*```/ { f = !f; next }
    f == 1 { next }
    /^[[:space:]]*>/ { next }
    { print }')
  while IFS= read -r line; do
    case "$line" in *[![:space:]]*) ;; *) continue ;; esac
    # Nine, not six: the block can carry all six fields plus the VERDICT line, and ANSWERS may repeat
    # (one line per HOLD answered), so a GO that answers two HOLDs and names everything else would
    # otherwise stop being a verdict at the eighth line - read as prose, and invisible.
    seen=$((seen+1)); [ "$seen" -le 9 ] || break
    case "$line" in
      VERDICT:*)
        v=$(norm "${line#VERDICT:}")
        case "$v" in
          go*) echo GO ;;
          hold*) echo HOLD ;;
          no-go*|nogo*|"no go"*) echo NOGO ;;
          *) echo OTHER ;;
        esac
        return ;;
      HEAD:*|APPROVED\ BY:*|PRODUCED\ BY:*|SCOPE:*|COVERS:*|ANSWERS:*)
        # The old rule, as a mutant: only a HEAD line may precede the VERDICT line.
        if [ "$MUTANT" = "verdict_field_order" ]; then
          case "$line" in HEAD:*) [ "$seen" -eq 1 ] || { echo OTHER; return; } ;; *) echo OTHER; return ;; esac
        fi ;;
      *) echo OTHER; return ;;
    esac
  done <<<"$cleaned"
  echo OTHER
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

# field_all_of <body> <FIELD NAME> -> every value on that field's lines, one per line.
# field_of returns the first match, and for every other field that is the whole answer. ANSWERS is the
# exception: one GO may answer several HOLDs, so a lane that writes two ANSWERS lines and a lane that
# writes one line with two ids are saying the same thing. Reading only the first line would leave the
# second HOLD refused with the message it already had, and the lane that just answered would read that
# as the fix not working - #2335 carries two prose HOLDs, so this is the shape it would hit first.
field_all_of() {  # field_all_of <body> <FIELD NAME> -> one value per line
  printf '%s\n' "$1" | awk '
    /^[[:space:]]*```/ { f = !f; next }
    f == 1 { next }
    /^[[:space:]]*>/ { next }
    { print }' | { if [ "$MUTANT" = "no_cr_strip" ]; then cat; else tr -d '\r'; fi; } | sed -n "s/^${2}:[[:space:]]*//p"
}

# --- the logic, over three fixture files -------------------------------------
# pr.json      { "head": "<sha>", "files": ["path", ...], "rpc_hits": [{file,rpc}], "base_touched": [path] }
# comments.json [{ "author": "login", "body": "HEAD: ...\nVERDICT: ...\n...", "at": 1 }]
# checks.json  [{ "name": "...", "status": "completed", "conclusion": "success", "app": "github-actions" }]
gate() {
  local dir=$1 produced=$2 approved=${3:-} produced_raw=${4:-$2} from_winners=${5:-0}
  local head; head=$(jq -r .head "$dir/pr.json")
  local files=(); mapfile -t files < <(jq -r '.files[]?' "$dir/pr.json")
  local -A win_id=() win_seq=() win_kind=() win_prod=()
  local wi wtotal wb wv wh wl wid wkey vseq vat vup
  wtotal=$(jq 'length' "$dir/comments.json")
  # One parse of the verdicts, written once and read by every rule below. The HOLD path used to run
  # its own regexes over raw bodies, so a GO quoted inside a fence answered a HOLD and a verdict
  # written through the web form kept a trailing carriage return on its lane. One reader, one set
  # of lessons: verdict_of, field_of and names_tree are the only things that decide what a comment
  # says.
  : > "$dir/verdicts.tsv"
  for ((wi=0; wi<wtotal; wi++)); do
    wb=$(jq -r --argjson i "$wi" '.[$i].body // ""' "$dir/comments.json")
    wv=$(verdict_of "$wb")
    [ "$wv" = "OTHER" ] && continue
    vat=$(jq -r --argjson i "$wi" '.[$i].at // 1' "$dir/comments.json")
    vup=$(jq -r --argjson i "$wi" '(.[$i].up // .[$i].at) // 1' "$dir/comments.json")
    if [ "$MUTANT" = "order_by_created" ]; then vseq=$vat; elif [ "$vat" -gt "$vup" ]; then vseq=$vat; else vseq=$vup; fi
    wh=$(field_of "$wb" "HEAD" | tr -d ' ')
    wl=$(norm "$(field_of "$wb" "APPROVED BY")")
    wkey=$(lane_canon "$wl")
    wid=$(jq -r --argjson i "$wi" '(.[$i].id // ($i + 1))' "$dir/comments.json")
    # The ANSWERS field travels with the verdict, read by the same field_of as every other field.
    # hold_id_raw_reader is the reader this replaces: the ids found anywhere in the body, fences and
    # quotes included, under which a GO that pastes a template answers the HOLD the template names.
    if [ "$MUTANT" = "hold_id_raw_reader" ]; then
      wa=$(printf '%s' "$wb" | tr -c '0-9' ' ')
    else
      wa=$(field_all_of "$wb" "ANSWERS" | tr '\n' ' ')
    fi
    # US (0x1f), not a tab. `read` with IFS=$'\t' collapses a run of separators, because tab is IFS
    # whitespace, so an EMPTY field does not survive the round trip: a GO with no PRODUCED BY - which
    # the GO path refuses - had its ANSWERS value read as its producer, and the table then subtracted
    # a producer the verdict never named. A non-whitespace separator keeps every empty field where it
    # belongs. Measured on zhold11, which is the case that shape produced.
    printf '%s\x1f%s\x1f%s\x1f%s\x1f%s\x1f%s\x1f%s\n' "$vseq" "$wid" "$wv" "$wkey" "$wh" "$(field_of "$wb" "PRODUCED BY")" "$wa" >> "$dir/verdicts.tsv"
  done
  while IFS=$'\x1f' read -r vseq wid wv wkey wh _wp _wa; do
    [ -n "$wkey" ] || continue
    if [ "$MUTANT" != "global_supersede" ]; then
      names_tree "$wh" "$head" || continue
    fi
    if [ -z "${win_id[$wkey]:-}" ] || newer "$vseq" "$wid" "${win_seq[$wkey]}" "${win_id[$wkey]}"; then
      win_id[$wkey]=$wid; win_seq[$wkey]=$vseq; win_kind[$wkey]=$wv; win_prod[$wkey]=$_wp
    fi
  done < "$dir/verdicts.tsv"
  if [ "${#win_id[@]}" -gt 0 ]; then
    echo "winning verdict per lane at this head (lane | comment id | order | verdict | PRODUCED BY):"
    while IFS= read -r wkey; do
      printf '  %s | %s | %s | %s | %s\n' "$wkey" "${win_id[$wkey]}" "${win_seq[$wkey]}" "${win_kind[$wkey]}" "${win_prod[$wkey]:-not stated}"
    done < <(printf '%s\n' "${!win_id[@]}" | sort)
  fi
  # The producer set is read from the winning verdict per lane - the same table every rule below
  # reads - instead of reducing the raw comments a second time. The second reduction disagreed with
  # the gate in two ways that both matter: it ordered by comment id where the winner is newer() on
  # (at, up) with the id breaking a tie, so a correction made by EDITING a verdict read as the loser;
  # and it grouped on a lowercase-and-squeeze where the gate groups on lane_canon, so one lane
  # spelling itself two ways became two lanes and the withdrawn producer came back. The first is the
  # stuck head this change exists to remove; the second is fail-open - a producer the gate counts and
  # this scan misses is never subtracted, and a money path passes on a change its own winning verdict
  # says that lane produced.
  # from_winners is set by judge_head, which is production. run_case drives gate() with an explicit
  # producer, and a fixture that names one is testing a rule about that name - recomputing it there
  # would replace the case's own subject with the table it is meant to be compared against.
  if [ "$from_winners" = 1 ] && [ "$MUTANT" != "producer_from_any_head" ]; then
    produced_raw=$(
      for wkey in "${!win_id[@]}"; do
        [ "${win_kind[$wkey]}" = "GO" ] || continue
        printf '%s\n' "${win_prod[$wkey]}"
      done | sed '/^[[:space:]]*$/d' | awk '!seen[$0]++' | paste -sd'|' - | sed 's/|/ | /g'
    )
    produced=$(canon_set "$produced_raw")
  fi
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
  local preg_ok=1 preg_bad=""
  if [ "$MUTANT" = "producer_any_registered" ]; then
    # One registered name in the set satisfies the check for every name beside it. An EMPTY set is
    # not that rule: a head nobody has produced has nothing to validate, and refusing it here made
    # this mutant about a second thing - zfp, which is a case about a verdict the reader does not
    # accept, went red under it and had to be declared somewhere it does not belong. The mutant
    # keeps the per-set test and drops only the per-name one, which is the rule it names.
    if [ -z "${produced_raw//[ |]/}" ]; then preg_ok=1
    elif lane_registered_any "$produced_raw"; then preg_ok=1
    else preg_ok=0; fi
  else
    # Every producer named at the head must be a registered lane, not just one of them. This test
    # used to ask lane_registered_any of the whole union, so one registered name laundered every
    # unregistered one beside it: a GO naming `ci lane` plus a GO naming `ghost lane` passed, the
    # ghost subtracted nobody, and the lane that produced the change approved its own work.
    # lanes.txt's own header says a PRODUCED BY value that is not on the list is a refusal; the
    # union test is how that promise was broken. The same line closed a second defect: the union
    # check ran lane_registered on the raw captured producer, so `ci lane\r` from a CRLF verdict was
    # unregistered and the head was refused for it. Validating each part strips the carriage return
    # first. Two defects, one line, and the line was only visible once there was one place to look.
    while IFS= read -r p; do
      p=$(printf '%s' "$p" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
      [ -n "$p" ] || continue
      # naive_lane_registry applies the naive reader per part instead: each part must norm-match a
      # registry entry as written, with no canonicalisation. That is the rule zdb exists to catch -
      # `DB lane` is refused because the registry lists only `Delwaqty DB lane` - while the live
      # per-part lane_registered check canonicalises both spellings to the same lane.
      if [ "$MUTANT" = "naive_lane_registry" ]; then
        lane_registered_naive "$p" || { preg_ok=0; preg_bad=$p; }
      else
        lane_registered "$p" || { preg_ok=0; preg_bad=$p; }
      fi
    done < <(printf '%s\n' "$produced_raw" | tr '|' '\n')
  fi
  if [ "$MUTANT" != "no_lane_registry" ] && [ "$preg_ok" = 0 ]; then
    echo "REFUSED: PRODUCED BY names '${preg_bad:-$produced_raw}', which is not a registered lane (tool/lanes.txt). Every producer named at a head is subtracted by name, so an unregistered one subtracts nothing and the two-lane rule can be satisfied by lanes approving work nobody can attribute. A registered name beside it does not make it a lane."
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
    local runs n st cc app badline listing
    # EVERY run with this name at the head, not the newest one. A required context name is not unique:
    # on 2026-12-20 at cd62a10 two runs named Analyze & Format sat at one sha - an instant no-op marker
    # that succeeded and the real job that failed - and the gate read one of them and happened to get
    # the failure. Read the success and it would have written GATE PASS over a red job. A context is
    # green only when every run with its name is green, and the count plus each run's id and
    # completed_at are printed, so a lane reading a refusal can see which run is holding the head
    # without going to the API.
    #
    # verdict-lanes is NOT the example and was wrongly named as one in the first cut of this change: it
    # is in SELF_WRITTEN_CONTEXTS and load_required_contexts drops it, because this gate writes that
    # check and requiring it would refuse the head on the run that has to publish it. So
    # --print-required-contexts at this head prints six names with verdict-lanes absent, this loop
    # never judges it, and no run count here can decide it. The incident this change closes is the
    # Analyze & Format one above.
    runs=$(jq -c --arg n "$ctx" '[.[]|select(.name==$n or (.name|startswith($n+" ")))]' "$dir/checks.json")
    # A cancelled run is history once a later run of the same context exists at this head. Our own
    # concurrency group is cancel-in-progress, so every re-trigger cancels the previous run of that
    # context and GitHub keeps the cancelled run stored against the head. Read as the head's result,
    # the act of re-running a check would make the head unmergeable: the gate punishing the thing it
    # asks lanes to do. Measured shape: a verdict comment cancelled its pull_request run 7s in
    # (2026-12-10, run 48474726832). The latest run for a context at a head is that context's result;
    # an older cancelled one is not. A cancelled run that IS the latest is still read and still
    # refuses - nothing green came after it.
    if [ "$MUTANT" != "cancelled_supersede_blind" ]; then
      runs=$(printf '%s' "$runs" | jq -c '
        sort_by(.created_at // .completed_at // "") as $s
        | (($s[-1] // {}).id // "") as $last
        | [$s[] | select((.conclusion // "") != "cancelled" or ((.id // "")|tostring) == ($last|tostring))]')
    fi
    if [ "$MUTANT" = "one_run_per_context" ]; then
      # The reader this replaces: one run, the newest completed_at, and no count.
      runs=$(printf '%s' "$runs" | jq -c 'sort_by(.completed_at//"")|last|if .==null then [] else [.] end')
    fi
    n=$(printf '%s' "$runs" | jq 'length')
    # A run of this name from another app is a refusal even beside a green Actions run: the name is
    # the only thing that ties a run to a context, and a stranger's run of the same name is not the
    # job this gate decided to trust.
    app=$(printf '%s' "$runs" | jq -r '[.[]|select((.app//"-") != "-" and (.app//"-") != "github-actions")|.app]|first // "-"')
    if [ "$app" != "-" ]; then
      echo "REFUSED: the required context '$ctx' comes from app '$app', not Actions, so it does not count"
      fails=$((fails+1)); continue
    fi
    if [ "$n" = 0 ]; then
      echo "CONTEXTS: $ctx (0 run(s) read)"
        # Harness suites is the one required context that can be absent because its workflow cannot
        # start, not because it failed: it only runs when the diff touches supabase paths. Absent on
        # such a diff is a refusal; absent on any other diff is not a signal at all.
        #
        # The path predicate below COPIES .github/workflows/harness-suites.yml's pull_request.paths -
        # supabase/* and that workflow's own file. It matches today. It is the same copy-of-a-decision
        # shape this change removes for the context list, one level down, and it is load-bearing only
        # while that job is invisible on most pull requests. When the job reports on every pull request
        # (issue #1770) this whole branch goes, and the copy goes with it: do not maintain it.
      if [ "$ctx" = "Harness suites" ]; then
        local harness=0 f
        for f in "${files[@]}"; do case "$f" in supabase/*|.github/workflows/harness-suites.yml) harness=1 ;; esac; done
        if [ "$harness" = 0 ] && [ "$MUTANT" != "harness_always_required" ]; then
          # Say what matched, not just that something did not. An excused absence and a broken
          # workflow used to print the same line, so a reader could only trust it. This one a
          # reader can check against the diff.
          echo "NOT APPLICABLE: Harness suites (no file in the diff is under supabase/ or .github/workflows/harness-suites.yml, so its workflow cannot start)"
          continue
        fi
      fi
      # A context with no check run is either absent or not created yet. A queued workflow has no
      # check runs, so a head whose CI has not been picked up by a runner printed the same MISSING as
      # a head where nothing fired. The gate still refuses - a queued context is not a green one -
      # but it names the run it is waiting on and how long it has been waiting, because a lane that
      # reads MISSING goes looking for a defect in the pull request and there is none.
      qrun=""; qid=""
      if [ -f "$dir/runs.json" ] && [ "$MUTANT" != "queued_reads_as_missing" ]; then
        qline=$(jq -r '[.[]|select(.status=="queued" or .status=="pending" or .status=="waiting")]|sort_by(.created_at)|.[0] // empty | "\(.name)|\(.id)|\(.status)|\(.created_at)"' "$dir/runs.json" 2>/dev/null)
        if [ -n "$qline" ]; then
          qname=${qline%%|*}; rest=${qline#*|}; qid=${rest%%|*}; rest=${rest#*|}; qst=${rest%%|*}; qsince=${rest#*|}
          qage=""
          if qepoch=$(date -u -d "$qsince" +%s 2>/dev/null); then
            qmins=$(( ( $(date -u +%s) - qepoch ) / 60 ))
            [ "$qmins" -ge 0 ] && qage=" for ${qmins}m"
          fi
          qrun="$qname run $qid has been $qst since $qsince$qage"
        fi
      fi
      if [ -n "$qrun" ]; then
        echo "QUEUED: $ctx has no check run yet, and $qrun"
        echo "PENDING: $ctx (QUEUED)"; missing=1
      else
        echo "PENDING: $ctx (MISSING)"; missing=1
      fi
      continue
    fi
    listing=$(printf '%s' "$runs" | jq -r '[.[]|"\(.id // "no-id")@\(.completed_at // "-") \(.status // "MISSING")|\(.conclusion // "-")"]|join(", ")')
    echo "CONTEXTS: $ctx ($n run(s) read: $listing)"
    # The first run that is not completed+success decides the line, so a reader keeps the same
    # "PENDING: <context> (<status>|<conclusion>)" shape as before, beside the full list above.
    badline=$(printf '%s' "$runs" | jq -r '[.[]|select((.status//"") != "completed" or (.conclusion//"") != "success")]|if length==0 then "" else (.[0]|"\(.status // "MISSING")|\(.conclusion // "-")") end')
    if [ -n "$badline" ]; then st=${badline%%|*}; cc=${badline#*|}; echo "PENDING: $ctx ($st|$cc)"; missing=1; fi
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

  # 2. verdicts naming this head
  local idx n total go_lanes=() hold_lanes=() l
  total=$(jq 'length' "$dir/comments.json")
  for ((idx=0; idx<total; idx++)); do
    local body v lane ch cid lane_key vseq vat vup
    local -a apart=()
    body=$(jq -r --argjson i "$idx" '.[$i].body // ""' "$dir/comments.json")
    cid=$(jq -r --argjson i "$idx" '(.[$i].id // ($i + 1))' "$dir/comments.json")
    vat=$(jq -r --argjson i "$idx" '.[$i].at // 1' "$dir/comments.json")
    vup=$(jq -r --argjson i "$idx" '(.[$i].up // .[$i].at) // 1' "$dir/comments.json")
    if [ "$MUTANT" = "order_by_created" ]; then vseq=$vat; elif [ "$vat" -gt "$vup" ]; then vseq=$vat; else vseq=$vup; fi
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
          if [ "$MUTANT" != "no_supersede" ] && [ -n "$nkey" ] && { [ "${win_id[$nkey]:-}" != "$cid" ] || [ "${win_seq[$nkey]:-}" != "$vseq" ]; }; then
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
      HOLD) hold_lanes+=("$lane|$cid|$vseq") ;;
      NOGO)
        # A NO-GO that names no head cannot be superseded and cannot be ignored. The reduction is
        # built from verdicts that name this head, so a headless NO-GO never enters it: the lane's
        # earlier GO was the winner, this NO-GO's id did not match it, and the refusal was replaced
        # by SUPERSEDED - the GO stayed counted and the gate reported PASS. It is refused instead,
        # and the message names the missing field so the lane can re-post.
        if [ -z "$ch" ] && [ "$MUTANT" != "no_headless_nogo" ]; then
          echo "REFUSED: NO-GO comment $cid names APPROVED BY '$lane' and carries no HEAD: line, so the gate cannot tell which head it judges. A NO-GO that names no head is neither superseded nor ignored, and it is refused before the supersede test runs, so a fresh comment beside it does not clear this: edit that comment or delete it and post the NO-GO with a HEAD: line naming the head it is about."
          fails=$((fails+1))
        elif [ -n "$ch" ] && ! names_tree "$ch" "$head"; then
          : # a NO-GO that names another head is not a verdict about this one, the same as a GO
        elif [ "$MUTANT" != "no_supersede" ] && [ -n "$nkey" ] && { [ "${win_id[$nkey]:-}" != "$cid" ] || [ "${win_seq[$nkey]:-}" != "$vseq" ]; }; then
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

  # 3. HOLDs: lifted by a later GO at this head, from the lane the HOLD names or from a registered
  # lane that names the HOLD's comment id in ANSWERS. Both comparisons use the same readers as the
  # rest of the gate: the lane is canonicalised on both sides, so a HOLD answered by its own lane
  # spelled with the `delwaqty ` prefix is answered, and the HEAD line is read by names_head, so an
  # abbreviated, backticked HEAD answers a HOLD exactly as a full one does. A gate that refuses a
  # properly answered HOLD teaches people to distrust a refusal, and every other refusal here is
  # real.
  #
  # WHY THE FIELD IS NOW CHECKED AGAINST THE REGISTRY. This path used to take whatever text the
  # field carried as the holder's lane, with no registry test, while the GO path refused a lane the
  # registry does not list. The two layers were mutually exclusive, and the pair had no route
  # through: the only GO that can equal a prose key is a GO whose own APPROVED BY is prose, and that
  # GO is refused by the registry check. Neither layer was wrong alone. #2335 is the measurement -
  # two HOLDs carrying `none. A HOLD is a refusal, and another lane's approval does not answer it.`,
  # both lanes' GOs at the same green head, and a gate that reported two unanswerable refusals.
  #
  # WHY THAT ALONE DOES NOT UNBLOCK #2335, WHICH IS WHY THE ID ROUTE IS IN THE SAME CHANGE. Refusing
  # a malformed HOLD the way an empty one is refused makes the refusal true and keeps the head
  # blocked: the holder has no edit action, and a second HOLD does not retire the first. The id
  # route is what lifts it, and it is the route for every HOLD whose field is unusable - it names a
  # comment, so there is nothing in it that can fail to match.
  if [ "$MUTANT" != "no_sticky_hold" ]; then
    local entry hlane hat answer hkey hcid hseq
    for entry in "${hold_lanes[@]:-}"; do
      [ -n "$entry" ] || continue
      hlane=${entry%%|*}; hat=${entry#*|}; hcid=${hat%%|*}; hseq=${entry##*|}
      if [ "$MUTANT" = "normed_hold_lane" ]; then hkey=$(norm "$hlane"); else hkey=$(lane_canon "$hlane"); fi
      # The answer is a later verdict at this head, ordered by comment id for the same reason the
      # reduction is: a GO and the HOLD it answers can share a second. Two routes, and either one
      # answers:
      #   the lane route - a GO from the lane the HOLD names. The lane is compared for EQUALITY on
      #     the canonical key, by the same canonicaliser that produced the holder's key. This test
      #     used to end `| startswith($lane)`, a prefix test, so a GO from `cashier team` answered a
      #     HOLD from `cashier-lane` and a distinct registered lane could clear another lane's veto -
      #     both names are on the registry, and one canonical key beginning with the other is all
      #     the bypass needed.
      #   the id route - a GO from a REGISTERED approving lane whose ANSWERS field names this HOLD's
      #     comment id. This is the route for a HOLD whose field is unusable, and the one that lifts
      #     #2335. The answering lane must be on the registry for the same reason the GO side
      #     requires it: an id written by a name nobody can look up is a name approving by nobody.
      answer=0
      local gseq gid gkind gkey ghead gans gis_prod gp
      if [ "$MUTANT" = "hold_raw_reader" ]; then
        # The regression this case exists to catch: a second reader, matching raw bodies instead of
        # parsed verdicts. Under it a GO quoted inside a fence answers the HOLD it quotes, and a
        # CRLF verdict cannot answer anything because its lane keeps the carriage return.
        answer=$(jq -r --argjson cid "$hcid" --arg head "$head" '
          def names_head($h):
            ((gsub("[`*\\s]"; "") | ascii_downcase)) as $s
              | (($s | length) >= 7) and ($h | startswith($s));
          [ .[] | select((.id // 0) > $cid) | (.body // "") as $b
            | select(($b|test("(?m)^VERDICT:\\s*GO")) or ($b|test("(?m)^HEAD:.*\\nVERDICT:\\s*GO")))
            | select((([$b | scan("(?m)^HEAD:[ ]*([^\\n]+)")] | (.[0][0] // "")) | names_head($head)))
            | ([$b | scan("(?im)^APPROVED BY:[ ]*(.+)")] | (.[0][0] // ""))
          ] | .[]' "$dir/comments.json" 2>/dev/null | while IFS= read -r glane; do
            if [ "$(lane_canon "$glane")" = "$hkey" ]; then echo answered; fi
          done | grep -c answered || true)
      else
      while IFS=$'\x1f' read -r gseq gid gkind gkey ghead _gp gans; do
        [ "$gkind" = "GO" ] || continue
        newer "$gseq" "$gid" "$hseq" "$hcid" || continue
        names_tree "$ghead" "$head" || continue
        if [ "$MUTANT" = "prefix_hold_lane" ]; then
          case "$gkey" in "$hkey"*) answer=1; break ;; esac
        elif [ -n "$hkey" ] && [ "$gkey" = "$hkey" ]; then
          answer=1; break
        fi
        # The id route. `-n "$hkey"` on the lane route above is not decoration: a GO whose
        # APPROVED BY is empty has an empty key, and without it that GO would answer every HOLD whose
        # field is empty too - a GO the gate refuses as an approval, answering a refusal nobody
        # named.
        # The answering GO has to be one the gate would accept as an approval: a registered single
        # lane, a producer that names one, and NOT a lane this head names as a producer. The last is
        # the subtraction the approval path already makes - a lane cannot approve the change it
        # produced - and the same sentence has to be true on this path, or the producing lane lifts
        # the refusal on the change it wrote. Measured by the security lane on #2342 at 1565c992, on
        # a tool/ path: HOLD from code reviewer, GO security reviewer, GO money chain lane, and GO
        # CI lane carrying ANSWERS with PRODUCED BY ci lane was GATE PASS, and the identical comments
        # without the answering GO are refused. It is not a new rule: which lanes the head names as
        # producers is already read into pset above, and this asks the same question the approver
        # subtraction asks. Without the producer test itself a GO the GO path refuses for carrying no
        # PRODUCED BY could still lift a refusal, so a lane could answer a HOLD with a verdict that is
        # not an approval - zhold11 holds that.
        gis_prod=0
        for gp in "${pset[@]:-}"; do
          [ -n "$gp" ] || continue
          [ "$gp" = "$gkey" ] && { gis_prod=1; break; }
        done
        if [ "$MUTANT" != "no_hold_id_answer" ] && [ -n "$gans" ] && [ -n "$gkey" ] \
           && { [ "$MUTANT" = "hold_id_producer" ] || [ "$gis_prod" = 0 ]; } \
           && { [ "$MUTANT" = "hold_id_no_producer" ] || [ -n "$(canon_set "$_gp")" ]; } \
           && { [ "$MUTANT" = "no_hold_lane_registry" ] || lane_registered "$gkey" approver; } \
           && answers_id "$gans" "$hcid"; then
          answer=1; break
        fi
      done < "$dir/verdicts.tsv"
      fi
      # Answered, so nothing to refuse. This is tested before the lane is judged, which is the
      # whole point of the id route: a HOLD whose field is unusable is exactly the HOLD that needs
      # it, so a refusal for the field must not pre-empt the answer.
      [ "${answer:-0}" = 1 ] && continue
      if [ -z "$hlane" ]; then
        echo "REFUSED: a HOLD carries no lane, so it cannot be answered. Ask the holder to name itself in APPROVED BY, or answer this comment by id: a GO naming this head with ANSWERS: $hcid lifts it. ANSWERS takes a list - 'ANSWERS: 8259615322, 8260391309' - or one ANSWERS line per HOLD, so one GO can answer every HOLD it means to."
        fails=$((fails+1)); continue
      fi
      # (a) The same registry test the GO side has always made, made here. A field that is not a
      # registered approving lane names no lane: it is the empty field with text in it. Both mean
      # "no lane named", both are refused, and the refusal names the route out, because the holder
      # cannot edit the comment and a second HOLD does not retire the first.
      if [ "$MUTANT" != "no_hold_lane_registry" ] && ! lane_registered "$hlane" approver; then
        echo "REFUSED: a HOLD at this head names APPROVED BY '$hlane', which is not a registered approving lane (tool/lanes.txt). No GO may name that field - one under it is refused as an approval by nobody - so no lane could ever answer this HOLD by name, and a HOLD that cannot be answered is a veto rather than a refusal. Ask the holder to name itself in APPROVED BY, or answer this comment by id: a GO naming this head with ANSWERS: $hcid lifts it. ANSWERS takes a list - 'ANSWERS: 8259615322, 8260391309' - or one ANSWERS line per HOLD, so one GO can answer every HOLD it means to."
        fails=$((fails+1)); continue
      fi
      echo "REFUSED: $hlane posted a HOLD and has not posted a GO of its own naming this head since. Another lane's GO does not answer it, and neither does a GO at an older head. A GO from any registered lane naming this head with ANSWERS: $hcid lifts it, and ANSWERS takes a list, so one GO can answer several HOLDs."
      fails=$((fails+1))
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
  # These two break the WORKFLOW this assertion is handed rather than the rule, so the case that
  # expects the real file to be anchored (zaa) goes red. They are the proof that the rule is not a
  # comment: renaming the job, or stopping the job's conclusion from coming from the gate, has to be
  # caught by the rule and not only by a reviewer reading the diff.
  if [ "$MUTANT" = "anchor_renamed_job" ] || [ "$MUTANT" = "anchor_underived_conclusion" ]; then
    local mwf="${TMPDIR:-/tmp}/anchor_mut_$MUTANT.yml"
    case "$MUTANT" in
      anchor_renamed_job) sed '0,/^    name: verdict-lanes$/s//    name: gate script/' "$1" > "$mwf" ;;
      anchor_underived_conclusion) sed 's|bash tool/merge_gate.sh --pr |bash tool/merge_gate.sh --check |' "$1" > "$mwf" ;;
    esac
    wf=$mwf
  fi
  if [ ! -r "$wf" ]; then echo "REFUSED: $wf is not readable, so the anchoring of the gate cannot be checked"; return 1; fi
  if [ ! -r "$script" ]; then echo "REFUSED: $script is not readable, so the registry it reads cannot be checked"; return 1; fi

  gjob=$(job_block "$wf" gate)
  # The reads below take the captured block on a herestring, never printf | grep: grep -q exits
  # at its first match and grep -c counts only what arrived, so a writer cut off by SIGPIPE under
  # pipefail reads as "no match" or as a smaller count - a false refusal on zaa2 and a false pass
  # on zad, both measured 2026-12-15. Same lesson as is_money above: capture first, then test.
  if [ -z "$gjob" ]; then
    echo "REFUSED: $wf has no 'gate' job, so there is nothing whose checkout can be pinned"; bad=1
  else
    # THE JOB IS THE REQUIRED CHECK. This used to be anchored by "the gate job writes a check run",
    # because the verdict was published through the API. The required check is now the job's own
    # conclusion, so the anchor asks what this design answers: the job that decides the verdict is
    # the job NAMED the required context, and its conclusion comes from the gate's own decision.
    # The old literal was not wrong when it was written; it was the mechanism of that day, and a
    # rule that keeps asserting a retired mechanism refuses the workflow it is supposed to anchor.
    if ! grep -qE '^[[:space:]]+name:[[:space:]]*verdict-lanes[[:space:]]*$' <<<"$gjob"; then
      echo "REFUSED: the 'gate' job in $wf is not named verdict-lanes, so the job that decides the verdict is not the job whose conclusion is the required context. If the gate's shape changed on purpose, this rule is what needs re-expressing, not the workflow"; bad=1
    fi
    if ! grep -qE 'bash tool/merge_gate\.sh --pr ' <<<"$gjob"; then
      echo "REFUSED: the 'gate' job in $wf does not run the gate, so its conclusion is not the gate's decision. If the gate's shape changed on purpose, this rule is what needs re-expressing, not the workflow"; bad=1
    fi
    if ! grep -qE '^[[:space:]]*exit 1 ;;' <<<"$gjob"; then
      echo "REFUSED: the 'gate' job in $wf has no path that concludes failure, so a red verdict cannot reach the required check. If the gate's shape changed on purpose, this rule is what needs re-expressing, not the workflow"; bad=1
    fi
    nco=$(grep -cE '^[[:space:]]*(-[[:space:]]+)?uses:[[:space:]]*actions/checkout@' <<<"$gjob" || true)
    if [ "${nco:-0}" -ne 1 ]; then
      echo "REFUSED: the 'gate' job in $wf has ${nco:-0} actions/checkout steps. A second checkout is a second tree, and the registry is read from whichever tree the job runs in"; bad=1
    fi
    # The invariant, and the only thing this case is about: the code that judges a pull request
    # comes from a commit the pull request cannot write to. Two refs reach one - the pull request's
    # base commit, or the default branch - and both are master's trust domain. Any other ref is a
    # tree a pull request can influence, which is what zab, zac and zad refuse one at a time.
    #
    # This used to name one mechanism, ref: ${{ steps.base.outputs.sha }}, and the effect was that a
    # gate fix reached no open pull request at all: every run checked out its own base and executed
    # the rule that base carried. Measured on 2026-12-10: a clean pull request with no verdict-lanes
    # run was re-triggered, the run started and completed success, and it published nothing, because
    # its base predates the placeholder rule. The assertion was so literal that the freeze read as
    # intent. The invariant is what was meant; the literal was one way of reaching it.
    nref_base=$(grep -cE '^[[:space:]]+ref:[[:space:]]*\$\{\{[[:space:]]*steps\.base\.outputs\.sha[[:space:]]*\}\}[[:space:]]*$' <<<"$gjob" || true)
    nref_default=$(grep -cE '^[[:space:]]+ref:[[:space:]]*\$\{\{[[:space:]]*github\.event\.repository\.default_branch[[:space:]]*\}\}[[:space:]]*$' <<<"$gjob" || true)
    if [ "$(( ${nref_base:-0} + ${nref_default:-0} ))" -ne 1 ]; then
      echo "REFUSED: the checkout in the 'gate' job of $wf pins neither ref: \${{ steps.base.outputs.sha }} nor ref: \${{ github.event.repository.default_branch }}. The code judging a pull request has to come from a commit the pull request cannot write to, and those are the two ways this file may reach one"; bad=1
    fi
    if [ "${nref_base:-0}" -eq 1 ]; then
      # The ref is pinned to an output, so the output is what matters. A step that resolves the base
      # from a head makes the pinned ref a checkout of the head, with every rule above still satisfied.
      base=$(awk '/id:[[:space:]]*base[[:space:]]*$/{f=1} f&&/^      - /{exit} f{print}' <<<"$gjob")
      if [ -z "$base" ]; then
        echo "REFUSED: the 'gate' job in $wf pins the base output and has no step with id: base, so the ref it checks out is an output nothing produces"; bad=1
      else
        if ! grep -q '\.base\.sha' <<<"$base"; then
          echo "REFUSED: the step that resolves the base in $wf does not read .base.sha, so what it resolves is not the base"; bad=1
        fi
        if grep -qE '\.head\.sha|pull_request\.head' <<<"$base"; then
          echo "REFUSED: the step that resolves the base in $wf reads a head. The checkout is pinned to this step's output, so a base resolved from a head is a checkout of the head"; bad=1
        fi
      fi
    fi
  fi

  # No ref anywhere in the file may be a head. Comments are stripped first: a note about the head
  # sha is not a checkout of it.
  if grep -qE '^[[:space:]]+ref:.*(pull_request\.head\.sha|pull_request\.merge_commit_sha|github\.head_ref|refs/pull/|github\.sha[^a-z])' <<<"$(sed 's/#.*//' "$wf")"; then
    echo "REFUSED: $wf checks out a pull request head in a ref:. The tree that judges a pull request must not be the pull request's own"; bad=1
  fi

  # EXACTLY ONE JOB MAY CARRY THE NAME. Two jobs named verdict-lanes publish two rows under one
  # required context, and which one the merge reads is an ordering nobody wrote down - the same
  # defect as the API publisher, reached through the job name instead of the API.
  named=$(awk '
    /^jobs:[[:space:]]*$/ { inj=1; next }
    inj && /^[^ #]/ { inj=0 }
    inj && /^  [A-Za-z0-9_-]+:[[:space:]]*$/ { j=$0; sub(/^  /,"",j); sub(/:.*/,"",j); next }
    inj && /^    name:[[:space:]]*verdict-lanes[[:space:]]*$/ { print j }
  ' "$wf")
  namedn=$(grep -c . <<<"$named")
  if [ "$namedn" != 1 ] || [ "$named" != gate ]; then
    echo "REFUSED: $wf names $namedn job(s) verdict-lanes ($(printf '%s' "${named:-none}" | tr '\n' ' ')); the required context must be carried by the gate job and nothing else"; bad=1
  fi

  # A SECOND PRODUCER IS STILL A REFUSAL. The rule exists because two rows with one name in one
  # suite make the required check ambiguous, the later row winning by an ordering nobody wrote down.
  # That failure does not care which mechanism wrote the rows, so this check does not either.
  # A WRITE, not the string. The rule exists because a second producer makes the required check
  # ambiguous, and a GET cannot produce a row: a step that only displays contexts must not be
  # refused for naming the endpoint it reads. It refused the string until 2027-01-01, which told a
  # legitimate reader it "writes a check run through the API" about a GET.
  # WHAT COUNTS AS A WRITE: an explicit method, and the flags that imply one. `gh api --input`, and
  # curl's -d/-F (a request with a body is a POST unless the method says otherwise), all create a row
  # without ever spelling POST - so matching only -X/--method would have missed the easiest way to
  # write one. THE LIMIT THAT REMAINS, and it is a limit rather than an oversight: a producer whose
  # method is decided behind a helper script, a shell variable or a loop over a list is not on the
  # line that names check-runs - even after continuations are joined, because the method is not on
  # that line at all - and this rule cannot see it. That is why it is a guard against the
  # ordinary way of writing a row and not a proof that nothing writes one.
  # EVERY SPELLING OF A WRITE, DECIDED PER PROGRAM, because the same letter means different things
  # in different tools: gh's -f/--field forces a POST, while curl's -f is --fail and is how a read is
  # written. On 2027-01-02 three lanes each ran this rule against a list and each found a different
  # hole - curl's --request, gh's --method=, a backslash continuation, curl --json, wget --post-file,
  # --post-data - which is what a rule written from memory rather than from an enumeration does. THE
  # FIXTURE LIST IN THE SELF-TEST IS THE DELIVERABLE: every spelling below has a case there, in both
  # directions, and a spelling added without a case - or a case the rule does not satisfy - fails the
  # suite. Enumerate first, then change the pattern.
  #
  # gh api: an explicit method, --input, or a field flag (gh forces POST for -f/-F/--raw-field).
  GH_WRITE='(-X[[:space:]]*|--method[[:space:]=]+)(POST|PATCH|PUT)|--input([[:space:]=]|$)|(^|[[:space:]])(-f|-F|--field|--raw-field)([[:space:]=]|$)'
  # curl: an explicit method in either spelling, or a body/upload flag that sets one. -f is NOT in
  # this list: in curl it is --fail, and `curl -fsS .../check-runs` is a read.
  CURL_WRITE='(-X[[:space:]]*|--request[[:space:]=]+)(POST|PATCH|PUT)|(^|[[:space:]])(-d|-F|-T|--data|--data-raw|--data-binary|--data-urlencode|--json|--form|--upload-file)([[:space:]=@]|$)'
  # wget: its body flags set the method themselves.
  WGET_WRITE='--post-data|--post-file|--body-data|--method[[:space:]=]+(POST|PATCH|PUT)'
  # httpie spells the method as the first argument.
  HTTPIE_WRITE='(^|[[:space:]])(POST|PATCH|PUT)([[:space:]]|$)'
  # anything else naming check-runs with a method or body flag is refused rather than trusted: a tool
  # this rule has never seen is not evidence of a read.
  OTHER_WRITE='(-X[[:space:]]*|--method[[:space:]=]+|--request[[:space:]=]+)(POST|PATCH|PUT)|--input([[:space:]=]|$)|--post-data|--post-file|--body-data'
  # THE LIMIT THAT REMAINS, and it is a limit rather than an oversight: a producer whose method is
  # decided behind a helper script, a shell variable or a loop over a list is not on the line that
  # names check-runs - even after continuations are joined, because the method is not on that line at
  # all - and this rule cannot see it. That is why it is a guard against the ordinary way of writing
  # a row and not a proof that nothing writes one.
  apiwrite=$(sed 's/#.*//' "$wf" | awk '{ while (sub(/\\$/, "")) { if ((getline nxt) > 0) $0 = $0 nxt; else break } print }' | grep -n 'check-runs' | while IFS= read -r ln; do
      text=${ln#*:}
      case "$text" in
        *curl*)   pat=$CURL_WRITE ;;
        *wget*)   pat=$WGET_WRITE ;;
        *gh*)     pat=$GH_WRITE ;;
        *http*)   pat=$HTTPIE_WRITE ;;
        *)        pat=$OTHER_WRITE ;;
      esac
      # -e, always: WGET_WRITE begins with a dash, and a pattern passed as an option is not a
      # pattern at all - grep exits with a usage error, the pipeline says "not a write", and the
      # rule silently anchors every wget body. Caught by the fixture probe, not by reading it.
      printf '%s\n' "$text" | grep -qE -e "$pat" && printf '%s\n' "$ln"
    done)
  if [ -n "$apiwrite" ]; then
    echo "REFUSED: $wf writes a check run through the API ($(printf '%s' "$apiwrite" | head -1 | sed 's/^[[:space:]]*//')). The required check is the job's own conclusion, and a second producer leaves two rows with one name"; bad=1
  fi

  rjob=$(job_block "$wf" verdict-report-on-comment)
  if grep -q 'check-runs' <<<"$rjob"; then
    echo "REFUSED: the report job in $wf writes a check run. It checks out the default branch, so it must not be able to set the verdict"; bad=1
  fi

  if grep -qE '^LANE_LIST="\$\{LANE_LIST|^LANE_LIST="\$\{LANES_FILE' "$script"; then
    echo "REFUSED: $script takes the registry path from the environment. A gate whose rules can be pointed at another file is a gate that will be pointed at another file"; bad=1
  fi
  if ! grep -qF 'LANE_LIST="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lanes.txt"' "$script"; then
    echo "REFUSED: $script does not read its registry from the directory it lives in, so the registry and the script can come from different trees"; bad=1
  fi

  if [ "$bad" = 0 ]; then echo "anchored: the gate job reads the script and the registry from a commit the pull request cannot write to (its base commit, or the default branch)"; fi
  return "$bad"
}

# The mutation driver's own check: did THIS case go red in the child's output? The suite prints
# "FAIL  <name> <description>", so the name is a field, not a substring. A grep for `^FAIL  zo` is a
# prefix match and `FAIL  zob ...` satisfies it: on 2026-12-21 the driver printed "OK: case zo went
# red" for a case that printed PASS, called every rule held, and exited 0. Anchoring with a trailing
# space fixed that and left the name still a PATTERN - `FAIL  zob ...` satisfies the name `zo.`,
# because the dot is a metacharacter - which the security lane found on 2026-12-21 and did not hold
# on, since every one of the 160 case names today is alphanumeric. So the comparison is by field
# rather than by pattern: exact name or nothing, in both senses. zmut tests all of it, so tidying
# this back into a grep goes red instead of quietly widening the check.
#
# The comparison is also as TEXT. awk compares two fields numerically when both look like numbers, so
# `$2==n` answered a case named `010` with `FAIL  10 ...` - the same shape as the metacharacter hole
# #2066 closed, one field further on: a name being read as a number. No case name today is
# numeric-only (checked against the 160 names at 16f759f6), which is why this could sit here unseen;
# zmut holds it so the next numeric-only name cannot reopen it. `$2 ""` is a string, so the two
# operands are compared as the strings both of them are.
red_for() { awk -v n="$2" '$1=="FAIL" && $2 "" == n "" {f=1} END{exit !f}' <<<"$1"; }

self_test() {
  local tmp pass=0 failn=0
  tmp=$(mktemp -d)
  # --- znet: the suite must make no network call, and this is the only way to know ------------------
  # Every case that needs an answer from the API shadows api() in a subshell - api() { stub_api "$@"; }
  # at the detect_reverts cases and api() { carry_stub "$@"; } at the carry one - and that holds exactly
  # as long as every future case remembers. Nothing checks that they do, so the first case that reaches
  # live() or rapi() without shadowing makes real API calls, the suite goes flaky, and then it is trusted
  # anyway. Per-case discipline is not a property anyone can assert, so the network path itself is
  # replaced here: NET_CALL and curl both point at a shim that writes a marker and exits 99, and the
  # marker is read at the end of the run. A real call is caught by whatever route it takes - through
  # api(), through rapi(), or a bare curl a future case adds - and it does not depend on the case.
  # znet2 fires the shim on purpose below, because a marker that can never appear would pass for safety.
  local netdir netmark
  netdir=$(mktemp -d); netmark="$netdir/marker"
  local NET_CALL_REAL="$NET_CALL" PATH_REAL="$PATH"
  printf '#!/usr/bin/env bash\nprintf "net_call\\n" >> "%s"\nexit 99\n' "$netmark" > "$netdir/net_call"
  printf '#!/usr/bin/env bash\nprintf "curl\\n" >> "%s"\nexit 99\n' "$netmark" > "$netdir/curl"
  chmod +x "$netdir/net_call" "$netdir/curl"
  NET_CALL="$netdir/net_call"; PATH="$netdir:$PATH"
  local head="1111111111111111111111111111111111111111" other="2222222222222222222222222222222222222222"
  local CH=( "${REQUIRED_CONTEXTS[@]}" )
  printf '%s' "{\"head\":\"$head\",\"files\":[\"supabase/migrations/1256_qr_shortfall_insurance_closed.sql\",\"supabase/rollback/1256_qr_shortfall_insurance_closed_rollback.sql\",\"supabase/tests/1256_qr_shortfall_insurance_closed_test.sql\",\"supabase/migrations/DEPENDENCIES.txt\"]}" > "$tmp/money.json"
  printf '%s' "{\"head\":\"$head\",\"files\":[\"lib/features/cart/presentation/cart_page.dart\"]}" > "$tmp/code.json"
  printf '%s' "{\"head\":\"$head\",\"files\":[\"lib/features/customer/wallet/presentation/wallet_page.dart\"],\"rpc_hits\":[{\"file\":\"lib/features/customer/wallet/presentation/wallet_page.dart\",\"rpc\":\"wallet_topup\"}]}" > "$tmp/client.json"
  printf '%s' "{\"head\":\"$head\",\"files\":[]}" > "$tmp/empty.json"
  # A rule-only diff, and the control beside it: a root document that no checker reads. The control is
  # what keeps "the rule file is money" from becoming "any root file is money".
  printf '%s' "{\"head\":\"$head\",\"files\":[\"AGENTS.md\"]}" > "$tmp/rules.json"
  printf '%s' "{\"head\":\"$head\",\"files\":[\"README.md\"]}" > "$tmp/readme.json"
  printf '%s' "{\"head\":\"$head\",\"files\":[\"AGENTS.md.bak\"]}" > "$tmp/rulesbak.json"
  printf '%s' "{\"head\":\"$head\",\"files\":[\".gitleaks.toml\"]}" > "$tmp/gitleaks.json"
  printf '%s' "{\"head\":\"$head\",\"files\":[\"analysis_options.yaml\"]}" > "$tmp/analysis.json"
  printf '%s' "{\"head\":\"$head\",\"files\":[\"lib/features/cart/presentation/cart_page.dart\"],\"base_touched\":[\"lib/features/cart/presentation/cart_page.dart\"]}" > "$tmp/stale.json"
  # Carry fixtures. The carry block is what live() writes from the API; here it is written by hand so
  # each case can break exactly one of its fields and nothing else.
  local car="3333333333333333333333333333333333333333"
  printf '%s' "{\"head\":\"$head\",\"files\":[\"lib/features/cart/presentation/cart_page.dart\"],\"carry\":{\"head\":\"$car\",\"ancestor\":true,\"first_parent\":\"$car\",\"changed\":[]}}" > "$tmp/carry_ok.json"
  printf '%s' "{\"head\":\"$head\",\"files\":[\"lib/features/cart/presentation/cart_page.dart\"],\"carry\":{\"head\":\"$car\",\"ancestor\":false,\"first_parent\":\"$car\",\"changed\":[]}}" > "$tmp/carry_anc.json"
  printf '%s' "{\"head\":\"$head\",\"files\":[\"lib/features/cart/presentation/cart_page.dart\"],\"carry\":{\"head\":\"$car\",\"ancestor\":true,\"first_parent\":\"$car\",\"changed\":[\"lib/features/cart/presentation/cart_page.dart\"]}}" > "$tmp/carry_moved.json"
  printf '%s' "{\"head\":\"$head\",\"files\":[\"lib/features/cart/presentation/cart_page.dart\"],\"carry\":{\"head\":\"$car\",\"ancestor\":true,\"first_parent\":\"$other\",\"changed\":[]}}" > "$tmp/carry_rebase.json"
  printf '%s' "{\"head\":\"$head\",\"files\":[\"supabase/migrations/1256_qr_shortfall_insurance_closed.sql\"],\"carry\":{\"head\":\"$car\",\"ancestor\":true,\"first_parent\":\"$car\",\"changed\":[]}}" > "$tmp/carry_money.json"
  jq -nc --argjson names "$(printf '%s\n' "${CH[@]}" | jq -R . | jq -s .)" '$names|to_entries|map({id:(.key+101),name:.value,status:"completed",conclusion:"success",app:"github-actions",completed_at:"2026-12-20T00:00:00Z"})' > "$tmp/checks_ok.json"
  printf '%s' '[]' > "$tmp/checks_none.json"
  jq -nc --argjson names "$(printf '%s\n' "${CH[@]}" | jq -R . | jq -s .)" '$names|map({name:.,status:"completed",conclusion:"success",app:(if .==$names[-1] then "other-app" else "github-actions" end)})' > "$tmp/checks_foreign.json"
  # One context name can have more than one run at a head. Each fixture drops the single green Test run
  # checks_ok.json carries and puts back exactly the runs the case is about, so a case that says "two
  # runs" cannot pass because there were three. The two-run pair appears in both orders because the
  # reader this replaces sorted by completed_at and took the last.
  mkruns() { local out=$1 name=$2 r; shift 2
    jq -c --arg n "$name" '[.[]|select(.name != $n)]' "$tmp/checks_ok.json" > "$out"
    for r in "$@"; do jq -c --argjson r "$r" '. + [$r]' "$out" > "$out.tmp" && mv "$out.tmp" "$out"; done; }
  mkruns "$tmp/cr_1.json" Test \
    '{"id":501,"name":"Test","status":"completed","conclusion":"failure","app":"github-actions","completed_at":"2026-12-20T02:00:00Z"}' \
    '{"id":502,"name":"Test","status":"completed","conclusion":"success","app":"github-actions","completed_at":"2026-12-20T02:10:00Z"}'
  mkruns "$tmp/cr_2.json" Test \
    '{"id":511,"name":"Test","status":"completed","conclusion":"success","app":"github-actions","completed_at":"2026-12-20T02:00:00Z"}' \
    '{"id":512,"name":"Test","status":"completed","conclusion":"failure","app":"github-actions","completed_at":"2026-12-20T02:10:00Z"}'
  mkruns "$tmp/cr_3.json" Test \
    '{"id":521,"name":"Test","status":"in_progress","app":"github-actions","completed_at":"2026-12-20T01:50:00Z"}' \
    '{"id":522,"name":"Test","status":"completed","conclusion":"failure","app":"github-actions","completed_at":"2026-12-20T02:00:00Z"}' \
    '{"id":523,"name":"Test","status":"completed","conclusion":"success","app":"github-actions","completed_at":"2026-12-20T02:10:00Z"}'
  mkruns "$tmp/cr_4.json" Test \
    '{"id":531,"name":"Test","status":"completed","conclusion":"success","app":"github-actions","completed_at":"2026-12-20T02:00:00Z"}' \
    '{"id":532,"name":"Test","status":"completed","conclusion":"success","app":"github-actions","completed_at":"2026-12-20T02:10:00Z"}'
  mkruns "$tmp/cr_5.json" Test \
    '{"id":541,"name":"Test","status":"completed","conclusion":"cancelled","app":"github-actions","created_at":"2026-12-20T02:00:00Z","completed_at":"2026-12-20T02:01:00Z"}' \
    '{"id":542,"name":"Test","status":"completed","conclusion":"success","app":"github-actions","created_at":"2026-12-20T02:10:00Z","completed_at":"2026-12-20T02:11:00Z"}'
  mkruns "$tmp/cr_6.json" Test \
    '{"id":551,"name":"Test","status":"completed","conclusion":"success","app":"github-actions","created_at":"2026-12-20T02:00:00Z","completed_at":"2026-12-20T02:01:00Z"}' \
    '{"id":552,"name":"Test","status":"completed","conclusion":"cancelled","app":"github-actions","created_at":"2026-12-20T02:10:00Z","completed_at":"2026-12-20T02:11:00Z"}'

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
  run_case() { # name want dir produced approved commentsfile [checks] [text] [produced_raw] [must-not-contain]
    local name=$1 want=$2 dir=$3 produced=$4 approved=$5 cf=$6 checksf=${7:-} wanttext=${8:-}
    local nottext=${10:-}
    local d2 out got ok=1
    d2=$(mktemp -d); cp "$dir" "$d2/pr.json"; cp "$cf" "$d2/comments.json"
    if [ -n "$checksf" ]; then cp "$checksf" "$d2/checks.json"; else cp "$tmp/checks_ok.json" "$d2/checks.json"; fi
    out=$(judge_head "$d2" "$approved" "${9:-}" 2>&1); got=$?
    [ "$got" = "$want" ] || ok=0
    if [ -n "$wanttext" ] && ! grep -qF -- "$wanttext" <<<"$out"; then ok=0; fi
    # A case can also name a refusal it must NOT get: where two different refusals both exit 2 and one
    # of them is the one the case exists to rule out, the exit code alone cannot tell them apart.
    if [ -n "$nottext" ] && grep -qF -- "$nottext" <<<"$out"; then ok=0; fi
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
  # A GO at the carry head, and one that names the head being merged instead. The second is the case
  # that catches a carry with nothing on it: a GO at the new head is not a GO at the old one.
  w "$(cmt "$(body "$car" GO 'code reviewer' 'CI lane')" 2)" > "$tmp/carry_code.json"
  w "$(cmt "$(body "$car" GO 'code reviewer' 'CI lane')" 2)" "$(cmt "$(body "$car" GO 'security reviewer' 'CI lane')" 3)" > "$tmp/carry_both.json"
  w "$(cmt "$(body "$head" GO 'code reviewer' 'CI lane')" 2)" > "$tmp/carry_head_only.json"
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
  # rr1-rr3: the rule file is money. tool/ is already money by path, so before this the mechanism was
  # protected and the rule it enforces was not: a change to the rule text alone merged on one lane's GO
  # and the gate then enforced the rewritten rule. rr1 asserts the refusal names the rule file, so a
  # pass cannot come from some other money rule; rr3 is the control.
  run_case "rr1 a rule-file-only PR with one code GO" 2 "$tmp/rules.json" "CI lane" "" "$tmp/a.json" "" "the rule file AGENTS.md"
  run_case "rr2 a rule-file-only PR with security and code GOs" 0 "$tmp/rules.json" "CI lane" "" "$tmp/b.json" "" "GATE PASS"
  run_case "rr3 a root document no checker reads is not money" 0 "$tmp/readme.json" "CI lane" "" "$tmp/a.json" "" "GATE PASS"
  # rr4 is the exactness property itself: if the match became a prefix, AGENTS.md.bak would be money
  # and this case would go red while rr1-rr3 stayed green.
  run_case "rr4 a path that merely starts with the rule file name is not money" 0 "$tmp/rulesbak.json" "CI lane" "" "$tmp/a.json" "" "GATE PASS"
  # rr5-rr6: a required check's configuration is a rule its checker enforces. Secret scan reads
  # .gitleaks.toml and Analyze & Format reads analysis_options.yaml, so a change to either decides
  # what a required context fails on.
  run_case "rr5 the secret scan's allowlist with one code GO" 2 "$tmp/gitleaks.json" "CI lane" "" "$tmp/a.json" "" "the rule file .gitleaks.toml"
  run_case "rr6 the analyzer's options with one code GO" 2 "$tmp/analysis.json" "CI lane" "" "$tmp/a.json" "" "the rule file analysis_options.yaml"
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
  # cr1-cr4: a required context name is not unique, so one green run does not make it green. At
  # cd62a10 on 2026-12-20 Analyze & Format had an instant no-op marker that succeeded and the real job
  # that failed at the same sha, and at 43d26cf1 on 2026-12-21 verdict-lanes had three runs at one head
  # whose newest was the success. The reader took the newest and could have written GATE PASS over a
  # red job. cr1 is the shape that matters - older red, newer green - and it asserts the count and the
  # runs, not only the refusal, because "how many did you read" is the question a reader will ask.
  run_case "cr1 a context with an older red run and a newer green one is refused" 2 "$tmp/money.json" "CI lane" "" "$tmp/b.json" "$tmp/cr_1.json" "CONTEXTS: Test (2 run(s) read: 501@2026-12-20T02:00:00Z completed|failure, 502@2026-12-20T02:10:00Z completed|success)"
  run_case "cr2 the same two runs in the other order are refused too" 2 "$tmp/money.json" "CI lane" "" "$tmp/b.json" "$tmp/cr_2.json" "PENDING: Test (completed|failure)"
  run_case "cr3 three runs, the newest green and one still in progress" 2 "$tmp/money.json" "CI lane" "" "$tmp/b.json" "$tmp/cr_3.json" "CONTEXTS: Test (3 run(s) read: 521@2026-12-20T01:50:00Z in_progress|-, 522@2026-12-20T02:00:00Z completed|failure, 523@2026-12-20T02:10:00Z completed|success)"
  run_case "cr4 two green runs of one context still pass" 0 "$tmp/money.json" "CI lane" "" "$tmp/b.json" "$tmp/cr_4.json" "GATE PASS"
  # cr5-cr6: the cancelled-supersede rule, both directions. cr5 is the head that was unmergeable
  # before it: a context whose older run was cancelled by a re-trigger and whose newest run is green.
  # cr6 is the other half - a cancelled run that is the LATEST for its context is not history,
  # nothing green came after it, and the head is refused. A fix that only proves cr5 becomes a rule
  # that a cancelled run is never read, which is the defect in the opposite direction.
  run_case "cr5 a cancelled run superseded by a green one passes" 0 "$tmp/money.json" "CI lane" "" "$tmp/b.json" "$tmp/cr_5.json" "GATE PASS"
  run_case "cr6 a cancelled run that is the latest for its context is refused" 2 "$tmp/money.json" "CI lane" "" "$tmp/b.json" "$tmp/cr_6.json" "PENDING: Test (completed|cancelled)"
  run_case "n client change naming a money RPC, one lane" 2 "$tmp/client.json" "CI lane" "" "$tmp/a.json" "" "names wallet_topup"
  run_case "o client change with no money RPC, one lane" 0 "$tmp/code.json" "CI lane" "" "$tmp/a.json" "" "GATE PASS"
  run_case "p client change naming a money RPC, both lanes" 0 "$tmp/client.json" "CI lane" "" "$tmp/b.json" "" "GATE PASS"
  run_case "q a fenced block inside a comment is not a verdict" 2 "$tmp/money.json" "CI lane" "" "$tmp/q.json" "" "needs two distinct APPROVED BY values"
  # The #1831 shape: the opening field block in APPROVED BY / HEAD / PRODUCED BY / VERDICT order.
  # Every other reader accepted it; verdict_of alone read OTHER, so the producer counted and no
  # approver did. zfo is that trio on a non-money diff; zfp is the control that prose before the
  # VERDICT line is still not a verdict, however the fields around it are ordered.
  w "$(cmt "APPROVED BY: code reviewer
HEAD: $head
PRODUCED BY: CI lane
VERDICT: GO" 2)" > "$tmp/zfo.json"
  run_case "zfo verdict fields in any order in the opening block" 0 "$tmp/code.json" "CI lane" "" "$tmp/zfo.json" "" "GATE PASS"
  w "$(cmt "APPROVED BY: code reviewer
HEAD: $head
PRODUCED BY: CI lane
Reviewed, and the verdict is below.
VERDICT: GO" 2)" > "$tmp/zfp.json"
  run_case "zfp prose before the VERDICT line is not a verdict" 4 "$tmp/code.json" "CI lane" "" "$tmp/zfp.json" "" "no GO naming the head"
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
      */contents/f.txt\?ref=c0) [ -f "$tmp/stub/contents_c0_f.txt" ] || return 22; stub_reply "$tmp/stub/contents_c0_f.txt" ;;
      */contents/f.txt\?ref=p1) [ -f "$tmp/stub/contents_p1_f.txt" ] || return 22; stub_reply "$tmp/stub/contents_p1_f.txt" ;;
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
  # The merge path, in three comparisons. A merge is not a first-parent assumption: `cm` is the
  # merge's own tree, which is the base branch's version now, and `p0`/`p1` are the versions it joined.
  det_merge_case() { # name want commits-json merge-blob p0-blob p1-blob head-blob
    local name=$1 want=$2 out ok=1
    rm -f "$tmp/stub"/*
    printf '%s' "$3" > "$tmp/stub/commits_f.txt"
    if [ "$4" = NOTFOUND ]; then printf '%s' '{"message":"Not Found"}' > "$tmp/stub/contents_c0_f.txt"; elif [ "$4" != NONE ]; then printf '%s' "{\"sha\":\"$4\"}" > "$tmp/stub/contents_c0_f.txt"; fi
    [ "$5" = NONE ] || printf '%s' "{\"sha\":\"$5\"}" > "$tmp/stub/contents_p0_f.txt"
    [ "$6" = NONE ] || printf '%s' "{\"sha\":\"$6\"}" > "$tmp/stub/contents_p1_f.txt"
    printf '%s' "[{\"filename\":\"f.txt\",\"status\":\"modified\",\"sha\":\"$7\"}]" > "$tmp/stub_files.json"
    out=$( api() { stub_api "$@"; }; detect_reverts "https://stub" base "$tmp/stub_files.json" )
    if [ "$want" = EMPTY ]; then [ -z "$out" ] || ok=0; else grep -qE -- "$want" <<<"$out" || ok=0; fi
    if [ "$ok" = 1 ]; then pass=$((pass+1)); echo "PASS  $name"; else failn=$((failn+1)); echo "FAIL  $name (got: ${out:-nothing})"; fi
  }
  local cm='[{"sha":"c0","parents":[{"sha":"p0"},{"sha":"p1"}]}]'
  det_merge_case "v5 the head puts the file back to the merge's first parent: revert" '^revert	f.txt' "$cm" MERGEBLOB BLOBB OTHERBLOB BLOBB
  det_merge_case "v13 the head carries the merge's own version: changed nothing, not a revert" EMPTY "$cm" BLOBB BLOBB OTHERBLOB BLOBB
  det_merge_case "v14 the head equals the merge's second parent: revert too, both parents count" '^revert	f.txt' "$cm" MERGEBLOB BLOBB OTHERBLOB OTHERBLOB
  det_merge_case "v15 the head equals neither parent nor the merge: not a revert" EMPTY "$cm" MERGEBLOB BLOBB OTHERBLOB DIFFERENT
  det_merge_case "v16 the merge's own version cannot be read: unreadable, not absent" '^unreadable	f.txt.*merge' "$cm" NONE BLOBB OTHERBLOB BLOBB
  det_merge_case "v17 a parent of the merge cannot be read: unreadable, not absent" '^unreadable	f.txt.*parent of the merge' "$cm" MERGEBLOB NONE OTHERBLOB BLOBB
  # The merge deleted the file: there is no merge version to compare, and the parents are then the
  # only versions that exist. A head carrying one of them restores what the merge deleted.
  det_merge_case "v18 the merge deleted the file and the head restores a parent's content: revert" '^revert	f.txt' "$cm" NOTFOUND BLOBB OTHERBLOB BLOBB
  det_merge_case "v19 the merge deleted the file and the head matches no parent: not a revert" EMPTY "$cm" NOTFOUND BLOBB OTHERBLOB DIFFERENT
  det_case "v6 a forbidden contents read is unreadable, not absent" '^unreadable	f.txt' "$c1" '{"message":"Forbidden"}'
  det_case "v7 a file that did not exist before master's change has nothing to restore" EMPTY "$c1" '{"message":"Not Found"}'
  # carry_evidence reads the API and decides whether the carry head is an ancestor of the head being
  # merged. The seven carry cases above hand in a finished carry block, so without these the one
  # function that decides whether a carry is legitimate has no case that watches it fail. The status
  # semantics are GitHub's, read here rather than assumed: ahead and identical mean the carry head is
  # an ancestor, behind and diverged do not, and the merge base must be the carry head as well - a
  # status that says ahead for some other reason does not pass.
  carry_stub() {
    local u; for u; do :; done
    case "$u" in
      */commits/*) [ -f "$tmp/stub/carry_commit.json" ] || return 22; cat "$tmp/stub/carry_commit.json" ;;
      */compare/*) [ -f "$tmp/stub/carry_compare.json" ] || return 22; cat "$tmp/stub/carry_compare.json" ;;
      *) return 22 ;;
    esac
  }
  ce_case() { # name want-jq-expression commit-body compare-body
    local name=$1 want=$2 out ok=1
    rm -f "$tmp/stub"/*
    [ -z "$3" ] || printf '%s' "$3" > "$tmp/stub/carry_commit.json"
    [ -z "$4" ] || printf '%s' "$4" > "$tmp/stub/carry_compare.json"
    out=$( api() { carry_stub "$@"; }; carry_evidence "https://stub" "$head" "$car" )
    printf '%s' "$out" | jq -e "$want" >/dev/null 2>&1 || ok=0
    if [ "$ok" = 1 ]; then pass=$((pass+1)); echo "PASS  $name"; else failn=$((failn+1)); echo "FAIL  $name (got: ${out:-nothing})"; fi
  }
  local cp1='{"parents":[{"sha":"p0"}]}' cnot="9999999999999999999999999999999999999999"
  ce_case "ce1 status ahead with the carry head as merge base: ancestor" '.ancestor == true and .first_parent == "p0" and .unreadable == [] and .changed == ["x.dart"]' "$cp1" "{\"status\":\"ahead\",\"merge_base_commit\":{\"sha\":\"$car\"},\"files\":[{\"filename\":\"x.dart\"}]}"
  ce_case "ce2 status identical: ancestor" '.ancestor == true and .changed == []' "$cp1" "{\"status\":\"identical\",\"merge_base_commit\":{\"sha\":\"$car\"},\"files\":[]}"
  ce_case "ce3 status diverged: not an ancestor" '.ancestor == false' "$cp1" "{\"status\":\"diverged\",\"merge_base_commit\":{\"sha\":\"$cnot\"},\"files\":[{\"filename\":\"x.dart\"}]}"
  ce_case "ce4 status behind: not an ancestor" '.ancestor == false' "$cp1" "{\"status\":\"behind\",\"merge_base_commit\":{\"sha\":\"$car\"},\"files\":[]}"
  ce_case "ce5 ahead but the merge base is not the carry head: not an ancestor" '.ancestor == false' "$cp1" "{\"status\":\"ahead\",\"merge_base_commit\":{\"sha\":\"$cnot\"},\"files\":[]}"
  ce_case "ce6 the comparison cannot be read: unreadable, not absent" '.ancestor == false and (.unreadable|length) == 1' "$cp1" ""
  ce_case "ce8 a comparison at the API's 300-file cap is unreadable, not a short list" '.ancestor == true and (.unreadable|length) == 1' "$cp1" "{\"status\":\"ahead\",\"merge_base_commit\":{\"sha\":\"$car\"},\"files\":$(jq -nc '[range(300)|{filename:("f\(.)")}]')}"
  ce_case "ce7 the parents cannot be read: unreadable, not absent" '(.unreadable|length) == 1 and .first_parent == ""' "" "{\"status\":\"ahead\",\"merge_base_commit\":{\"sha\":\"$car\"},\"files\":[]}"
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
  # The default is a number with a measurement behind it, and it is asserted so it cannot drift back
  # to 100 without a case going red.
  rm -f "$tmp/stub"/*
  jq -n '[range(301) | {filename:("g\(.)"), status:"modified", sha:"BLOBB"}]' > "$tmp/stub_files.json"
  dout=$( api() { stub_api "$@"; }; detect_reverts "https://stub" base "$tmp/stub_files.json" )
  dcount=$(printf '%s\n' "$dout" | grep -c 'more than 300 files' || true)
  if [ "$dcount" = 1 ]; then pass=$((pass+1)); echo "PASS  ucap4 the default cap is 300: a 301-file diff stops exactly one file"
  else failn=$((failn+1)); echo "FAIL  ucap4 the default cap is 300: a 301-file diff stops exactly one file (got $dcount)"; fi
  det_case "v8 a file with no history on the base branch is new" EMPTY '[]' ''
  printf '%s' "{\"head\":\"$head\",\"files\":[\"lib/features/cart/presentation/cart_page.dart\"],\"base_touched\":[],\"revert_unreadable\":[\"lib/features/cart/presentation/cart_page.dart: the commit list request failed\"]}" > "$tmp/revert_unread.json"
  run_case "u4 a revert with no verdict at the head is a refusal, not NO VERDICT YET" 2 "$tmp/revert.json" "CI lane" "" "$tmp/f.json" "" "restores the previous version"
  run_case "u5 an unreadable revert check with no verdict at the head is a refusal" 2 "$tmp/revert_unread.json" "CI lane" "" "$tmp/f.json" "" "read failure, not a revert"
  run_case "u3 an unreadable revert check refuses and says it is a read failure" 2 "$tmp/revert_unread.json" "CI lane" "" "$tmp/a.json" "" "This is a read failure, not a revert"

  # --- RESTORES-ON-PURPOSE: the one route that can clear a revert refusal --------------------------
  # One refused path set, one run, one GO at the head. Every case breaks exactly one element, so a
  # route that clears on less than all three turns a named case red instead of passing the suite.
  # rp1 is the case the route exists for; rp2 is the refusal exactly as it stands today.
  local rp_base="4444444444444444444444444444444444444444" rp_run=51734228465
  local rp_other="5555555555555555555555555555555555555555"
  local rp_a="test/features/admin/work_requests/goldens/work_requests_page_ar_light.png"
  local rp_b="test/features/admin/work_requests/goldens/work_requests_page_en_light.png"
  printf '%s\n' "$rp_a" "$rp_b" | jq -R . | jq -s . > "$tmp/rp_paths.json"
  local rp_good
  # The manifest the regeneration workflow commits: one line per regenerated file, sha256 and path.
  # It is part of the good block, so every case built from rp_mk() carries a valid one and each case
  # below breaks exactly the element it is named for.
  rp_files=$(jq -nc --slurpfile p "$tmp/rp_paths.json" --arg r "$rp_run" \
    '{present:true, path:("tool/restore_paths/" + $r + ".txt"), unreadable:"", entries:[$p[0][] | {path:., digest:("a" * 64)}]}')
  rp_good=$(jq -nc --slurpfile p "$tmp/rp_paths.json" --arg r "$rp_run" --arg b "$rp_base" --argjson f "$rp_files" \
    '{block:true, paths:$p[0], run:$r, run_head:$b, run_at_base:true, run_status:"completed", run_conclusion:"success", run_path:".github/workflows/golden-regenerate.yml", files:$f, unreadable:""}')
  # rp_pr <out> <restores json> -> a pr.json whose head is refused on both paths, with that block.
  rp_pr() {
    jq -nc --slurpfile p "$tmp/rp_paths.json" --argjson rs "$2" --arg h "$head" \
      '{head:$h, files:$p[0], reverts:$p[0], restores:$rs}' > "$1"
  }
  rp_mk() { jq -c "$@" <<<"$rp_good"; }   # the good block with exactly one field broken
  rp_pr "$tmp/rp1.json"  "$rp_good"
  rp_pr "$tmp/rp2.json"  '{}'
  rp_pr "$tmp/rp3.json"  "$(rp_mk '.paths = []')"
  rp_pr "$tmp/rp4.json"  "$(rp_mk '.paths += ["lib/core/theme/home_glass.dart"]')"
  rp_pr "$tmp/rp5.json"  "$(rp_mk '.paths = [.paths[0]]')"
  rp_pr "$tmp/rp6.json"  "$(rp_mk '.run = ""')"
  rp_pr "$tmp/rp7.json"  "$(rp_mk '.unreadable = "run 999 could not be read, so the block proves nothing"')"
  rp_pr "$tmp/rp8.json"  "$(rp_mk --arg o "$rp_other" '.run_at_base = false | .run_head = $o')"
  rp_pr "$tmp/rp9.json"  "$(rp_mk '.run_status = "in_progress"')"
  rp_pr "$tmp/rp10.json" "$(rp_mk '.run_conclusion = "failure"')"
  rp_pr "$tmp/rp11.json" "$(rp_mk '.run_path = ".github/workflows/ci.yml"')"
  rp_pr "$tmp/rp12.json" "$rp_good"
  rp_pr "$tmp/rp13.json" "$rp_good"
  rp_pr "$tmp/rp14.json" "$rp_good"
  rp_pr "$tmp/rp15.json" "$rp_good"
  rp_pr "$tmp/rp16.json" "$rp_good"
  rp_pr "$tmp/rp17.json" "$rp_good"
  rp_pr "$tmp/rp18.json" "$(rp_mk '.run_path = ".github/workflows/golden-regenerate-lookalike.yml"')"
  rp_pr "$tmp/rp19.json" "$(rp_mk '.files.present = false')"
  rp_pr "$tmp/rp20.json" "$(rp_mk --arg r "$rp_run" '.files.unreadable = ("the manifest for run " + $r + " at tool/restore_paths/" + $r + ".txt could not be read: the request failed")')"
  rp_pr "$tmp/rp21.json" "$(rp_mk '.files.entries = []')"
  rp_pr "$tmp/rp22.json" "$(rp_mk --arg b "$rp_b" '.files.entries |= map(select(.path != $b))')"
  rp_pr "$tmp/rp23.json" "$(rp_mk '.files.entries += [{path:"lib/core/theme/home_glass.dart", digest:("b" * 64)}]')"
  rp_pr "$tmp/rp24.json" "$(rp_mk '.files.present = true | .files.entries = [] | .files.unreadable = "the manifest for run 51734228465 at tool/restore_paths/51734228465.txt could not be read: the answer carried no content"')"
  rp_pr "$tmp/rp25.json" "$(rp_mk --arg a "$rp_a" '.files.mismatch = [{path:$a, expected:("a" * 64), actual:("c" * 64)}]')"
  rp_pr "$tmp/rp26.json" "$(rp_mk --arg a "$rp_a" '.files.digest_unreadable = [{path:$a, why:"the file at the head could not be read, so its digest could not be checked"}]')"
  w "$(cmt "$(body "$head" GO 'a reader' 'a writer')" 2)" > "$tmp/rp_nolane.json"
  # The clearing GO has to quote the run and every refused path: the block sits in a body that can be
  # edited after the approval, so a GO written before the block existed clears nothing.
  bodyq() { printf '%s\n\nClears the revert refusal for run %s on:\n  %s\n  %s\n' "$(body "$1" "$2" "$3" "$4")" "$rp_run" "$rp_a" "$rp_b"; }
  w "$(cmt "$(bodyq "$head" GO 'code reviewer' 'CI lane')" 2)" > "$tmp/rp_quote.json"
  w "$(cmt "$(body "$head" GO 'code reviewer' 'CI lane')" 2)" > "$tmp/rp_noquote.json"
  run_case "rp1 a block with all three elements clears the revert refusal" 0 "$tmp/rp1.json" "CI lane" "" "$tmp/rp_quote.json" "" "GATE PASS"
  run_case "rp16 the same block with a GO that does not quote the run clears nothing" 2 "$tmp/rp16.json" "CI lane" "" "$tmp/rp_noquote.json" "" "no lane GO names"
  # rp17 and rp18 bind the two halves nothing bound: the GO's quote of every refused path, and exact
  # equality on the workflow path. Before them, deleting the per-path loop left the suite green and
  # *golden-regenerate* satisfied the workflow test as well as the real path.
  bodyr() { printf '%s\n\nClears the revert refusal for run %s on:\n  %s\n' "$(body "$1" "$2" "$3" "$4")" "$rp_run" "$rp_a"; }
  w "$(cmt "$(bodyr "$head" GO 'code reviewer' 'CI lane')" 2)" > "$tmp/rp_runonly.json"
  run_case "rp17 a GO that quotes the run but omits a refused path clears nothing" 2 "$tmp/rp17.json" "CI lane" "" "$tmp/rp_runonly.json" "" "no lane GO names"
  run_case "rp18 a lookalike workflow path is not a golden regeneration" 2 "$tmp/rp18.json" "CI lane" "" "$tmp/rp_quote.json" "" "not a golden regeneration run"
  # The evidence half. Each of the four refusals gets its own case, and rp23 is the control: a manifest
  # that lists MORE than the refusal names is not a refusal, because the run may have regenerated files
  # this pull request does not touch.
  run_case "rp19 a run with no manifest at the base head clears nothing" 2 "$tmp/rp19.json" "CI lane" "" "$tmp/rp_quote.json" "" "has no manifest at tool/restore_paths/"
  run_case "rp20 a manifest that could not be read clears nothing" 2 "$tmp/rp20.json" "CI lane" "" "$tmp/rp_quote.json" "" "could not be read"
  run_case "rp21 a manifest that lists no files clears nothing" 2 "$tmp/rp21.json" "CI lane" "" "$tmp/rp_quote.json" "" "lists no files"
  run_case "rp22 a manifest that omits a refused path clears nothing" 2 "$tmp/rp22.json" "CI lane" "" "$tmp/rp_quote.json" "" "does not list a path the refusal names"
  run_case "rp23 a manifest that lists more than the refusal names still clears it" 0 "$tmp/rp23.json" "CI lane" "" "$tmp/rp_quote.json" "" "GATE PASS"
  run_case "rp24 a present but contentless manifest is unreadable, not empty" 2 "$tmp/rp24.json" "CI lane" "" "$tmp/rp_quote.json" "" "carried no content"
  # The digest half. A manifest can name the right paths and still describe bytes that are not the
  # bytes being merged: an edit to a golden after the run is exactly that, and it is the one case the
  # paths alone cannot see.
  run_case "rp25 a digest that does not match the bytes at the head clears nothing" 2 "$tmp/rp25.json" "CI lane" "" "$tmp/rp_quote.json" "" "does not match the bytes at this head"
  run_case "rp26 a digest that could not be checked clears nothing" 2 "$tmp/rp26.json" "CI lane" "" "$tmp/rp_quote.json" "" "digest could not be checked"
  run_case "rp2 with no block the refusal is the one it always printed" 2 "$tmp/rp2.json" "CI lane" "" "$tmp/a.json" "" "restores the previous version"
  run_case "rp3 a block that names no paths clears nothing" 2 "$tmp/rp3.json" "CI lane" "" "$tmp/a.json" "" "names no paths"
  run_case "rp4 a block naming a path the refusal did not name clears nothing" 2 "$tmp/rp4.json" "CI lane" "" "$tmp/a.json" "" "lists a path the refusal did not name"
  run_case "rp5 a block that omits a refused path clears nothing" 2 "$tmp/rp5.json" "CI lane" "" "$tmp/a.json" "" "omits a path the refusal named"
  run_case "rp6 a block with no run id clears nothing" 2 "$tmp/rp6.json" "CI lane" "" "$tmp/a.json" "" "names no regeneration run"
  run_case "rp7 a run id that could not be read clears nothing" 2 "$tmp/rp7.json" "CI lane" "" "$tmp/a.json" "" "could not be read"
  run_case "rp8 a run at another head clears nothing" 2 "$tmp/rp8.json" "CI lane" "" "$tmp/a.json" "" "not at the base"
  run_case "rp9 a run that has not finished clears nothing" 2 "$tmp/rp9.json" "CI lane" "" "$tmp/a.json" "" "not a completed run"
  run_case "rp10 a run that failed clears nothing" 2 "$tmp/rp10.json" "CI lane" "" "$tmp/a.json" "" "did not conclude successfully"
  run_case "rp11 a run that is not a golden regeneration clears nothing" 2 "$tmp/rp11.json" "CI lane" "" "$tmp/a.json" "" "not a golden regeneration run"
  run_case "rp12 a GO at another head is not a lane GO at this one" 2 "$tmp/rp12.json" "CI lane" "" "$tmp/f.json" "" "no lane GO names"
  run_case "rp13 a GO that names no registered lane clears nothing" 2 "$tmp/rp13.json" "CI lane" "" "$tmp/rp_nolane.json" "" "no lane GO names"
  # rp14-rp15: the producer is not an approver. The first draft of this route read PRODUCED BY as
  # well, so a GO whose producer was a real lane and whose APPROVED BY was any string cleared the one
  # refusal the gate says no verdict can clear. rp13 could not catch it - both its names are
  # unregistered, so it tests "neither field is a lane" and not "the approver is not a lane". rp15 is
  # the second half: a name the registry lists in its producers-only appendix is registered and still
  # cannot approve, because "registered" and "registered as an approver" are two different tests.
  w "$(cmt "$(body "$head" GO 'a reader' 'ci lane')" 2)" > "$tmp/rp_producer_only.json"
  w "$(cmt "$(body "$head" GO 'instinct' 'ci lane')" 2)" > "$tmp/rp_producers_only_name.json"
  run_case "rp14 a GO whose PRODUCED BY is a lane and whose APPROVED BY is not clears nothing" 2 "$tmp/rp14.json" "CI lane" "" "$tmp/rp_producer_only.json" "" "no lane GO names"
  run_case "rp15 an APPROVED BY naming a producers-only entry is not an approver" 2 "$tmp/rp15.json" "CI lane" "" "$tmp/rp_producers_only_name.json" "" "no lane GO names"

  # The readers themselves. rq1-rq3 are the block parser; rq4-rq6 stub api() the way the v-series
  # does, because the run id is resolved in live() and a case that resolved it live would reach the
  # network. rq6 is the one that matters most: a run the gate cannot read is a refusal, never a pass.
  rcase() { # name want-substring got
    local name=$1 want=$2 got=$3
    if [ -z "$want" ]; then
      if [ -z "$got" ]; then pass=$((pass+1)); echo "PASS  $name"
      else failn=$((failn+1)); echo "FAIL  $name (wanted nothing, got: $(printf '%s' "$got" | head -2 | tr '\n' ' '))"; fi
    elif grep -qF -- "$want" <<<"$got"; then pass=$((pass+1)); echo "PASS  $name"
    else failn=$((failn+1)); echo "FAIL  $name (wanted: $want; got: $(printf '%s' "$got" | head -2 | tr '\n' ' '))"; fi
  }
  printf 'Prose before the block.\n\nRESTORES-ON-PURPOSE\npaths:\n  %s\n  %s\nrun: %s\n\nProse after it, which is not part of it.\n' \
    "$rp_a" "$rp_b" "$rp_run" > "$tmp/rq_body.txt"
  rcase "rq1 the block yields both of its paths" "$rp_b" "$(restore_block < "$tmp/rq_body.txt" | restore_paths)"
  rcase "rq2 the block yields its run id" "$rp_run" "$(restore_block < "$tmp/rq_body.txt" | restore_run)"
  rcase "rq3 prose that mentions the token is not a block" "" \
    "$(printf 'HEAD: %s\nVERDICT: GO\nThe RESTORES-ON-PURPOSE route does not apply here.\n' "$head" | restore_block)"
  rstub() { jq -nc --arg h "$1" '{id:51734228465, head_sha:$h, status:"completed", conclusion:"success", path:".github/workflows/golden-regenerate.yml"}'; }
  # rp2 is titled "the refusal it always printed", and a substring match cannot see a line added
  # after it. Read the whole output and assert the route is not mentioned at all.
  rp2_dir=$(mktemp -d); cp "$tmp/rp2.json" "$rp2_dir/pr.json"; cp "$tmp/a.json" "$rp2_dir/comments.json"; cp "$tmp/checks_ok.json" "$rp2_dir/checks.json"
  rp2_out=$(judge_head "$rp2_dir" "" 2>&1); rm -rf "$rp2_dir"
  rcase "rp2b a refusal with no block says nothing about the route" "" "$(printf '%s\n' "$rp2_out" | grep 'RESTORES-ON-PURPOSE' || true)"
  rcase "rp2c and it still carries the sentence it always printed" "No verdict can clear this:" "$rp2_out"
  rq_ev=$( api() { rstub "$rp_base"; }; restore_evidence "https://stub" "$rp_base" "$rp_base" "$tmp/rq_body.txt" )
  rcase "rq4 the run the block names is resolved to the head it ran at" "true" "$(jq -r '.run_at_base' <<<"$rq_ev")"
  rq_ev2=$( api() { rstub "$rp_other"; }; restore_evidence "https://stub" "$rp_base" "$rp_base" "$tmp/rq_body.txt" )
  rcase "rq5 a run at another head is not at the base" "false" "$(jq -r '.run_at_base' <<<"$rq_ev2")"
  rq_ev3=$( api() { return 22; }; restore_evidence "https://stub" "$rp_base" "$rp_base" "$tmp/rq_body.txt" )
  rcase "rq6 a run that cannot be read says so instead of passing" "could not be read" "$(jq -r '.unreadable' <<<"$rq_ev3")"
  # The resolver failing open is the one failure that would make this route worse than no route, so
  # each shape it can fail in is its own case rather than one "unreadable" case standing for all.
  rq_ev403=$( api() { jq -nc '{message:"Forbidden"}'; }; restore_evidence "https://stub" "$rp_base" "$rp_base" "$tmp/rq_body.txt" )
  rcase "rq7 an API 403 is unreadable, not absent" "could not be read" "$(jq -r '.unreadable' <<<"$rq_ev403")"
  rq_ev429=$( api() { jq -nc '{message:"API rate limit exceeded for user"}'; }; restore_evidence "https://stub" "$rp_base" "$rp_base" "$tmp/rq_body.txt" )
  rcase "rq8 a rate-limited body is unreadable, not absent" "could not be read" "$(jq -r '.unreadable' <<<"$rq_ev429")"
  rq_evnoid=$( api() { jq -nc '{id:null, head_sha:"x"}'; }; restore_evidence "https://stub" "$rp_base" "$rp_base" "$tmp/rq_body.txt" )
  rcase "rq9 a body with no run id is unreadable, not absent" "could not be read" "$(jq -r '.unreadable' <<<"$rq_evnoid")"
  rq_evnohead=$( api() { jq -nc '{id:51734228465, head_sha:"", status:"completed", conclusion:"success", path:".github/workflows/golden-regenerate.yml"}'; }; restore_evidence "https://stub" "$rp_base" "$rp_base" "$tmp/rq_body.txt" )
  rcase "rq10 a run with no head is not at the base" "false" "$(jq -r '.run_at_base' <<<"$rq_evnohead")"
  rq_evprefix=$( api() { rstub "${rp_base:0:12}"; }; restore_evidence "https://stub" "$rp_base" "$rp_base" "$tmp/rq_body.txt" )
  rcase "rq11 a head that is only a prefix of the base is not at the base" "false" "$(jq -r '.run_at_base' <<<"$rq_evprefix")"
  # The manifest reader, with api() stubbed so the suite stays off the network. rapi() reads the HTTP
  # status off the last line of api()'s output, so each stub answers with a body and a code.
  rr_manifest=$(printf '%064d  %s\n%064d  %s\n' 0 "$rp_a" 0 "$rp_b")
  rr_payload=$(printf '%s' "$rr_manifest" | base64 -w0 | jq -Rs '{content:., encoding:"base64"}')
  rr_call() { restore_run_files "https://stub" "$rp_base" "$rp_run"; }
  rr_ok=$( api() { printf '%s\n200\n' "$rr_payload"; }; rr_call )
  rcase "rr1 the manifest is read at the base head and yields both paths" "2" "$(jq -r '.entries | length' <<<"$rr_ok")"
  rcase "rr2 and it is present with no complaint" "true" "$(jq -r '.present' <<<"$rr_ok")"
  rcase "rr3 each entry carries its digest" "64" "$(jq -r '.entries[0].digest | length' <<<"$rr_ok")"
  rr_404=$( api() { printf '{"message":"Not Found"}\n404\n'; }; rr_call )
  rcase "rr4 a 404 is absent, not unreadable" "false" "$(jq -r '.present' <<<"$rr_404")"
  rcase "rr5 and absent carries no complaint of its own" "" "$(jq -r '.unreadable' <<<"$rr_404")"
  rr_fail=$( api() { return 22; }; rr_call )
  rcase "rr6 a failed request is unreadable, not absent" "the request failed" "$(jq -r '.unreadable' <<<"$rr_fail")"
  rr_garb=$( api() { printf '%s\n200\n' "$(printf 'not base64 at all' | jq -Rs '{content:., encoding:"base64"}')"; }; rr_call )
  rcase "rr7 a body that will not decode is unreadable, not empty" "could not be decoded" "$(jq -r '.unreadable' <<<"$rr_garb")"
  rr_nodig=$( api() { printf '%s\n200\n' "$(printf 'no-digest-here  %s\n' "$rp_a" | base64 -w0 | jq -Rs '{content:., encoding:"base64"}')"; }; rr_call )
  rcase "rr8 a line with no sha256 digest makes the manifest unreadable" "carries no sha256 digest" "$(jq -r '.unreadable' <<<"$rr_nodig")"
  rr_empty=$( api() { printf '%s\n200\n' "$(printf '' | base64 -w0 | jq -Rs '{content:., encoding:"base64"}')"; }; rr_call )
  rcase "rr9 an empty manifest is present with no entries, so the refusal can say which" "true 0" "$(jq -r '.present' <<<"$rr_empty") $(jq -r '.entries | length' <<<"$rr_empty")"
  rr_nonc=$( api() { printf '{"message":"Server Error"}\n200\n'; }; rr_call )
  rcase "rr10 an answer with no content field is unreadable, not absent" "carried no content" "$(jq -r '.unreadable' <<<"$rr_nonc")"
  # The digest verifier. sha256 of "abc" is a constant, so a case can tell a real recomputation from a
  # shape check: the actual digest in the mismatch must be that constant, not an echo of the manifest.
  dd_entries=$(jq -nc --arg p "$rp_a" --arg d "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad" '[{path:$p, digest:$d}]')
  dd_content=$(printf 'abc' | base64 -w0 | jq -Rs '{content:., encoding:"base64"}')
  dd_ok=$( api() { printf '%s\n200\n' "$dd_content"; }; restore_digests "https://stub" "$rp_base" "$dd_entries" )
  rcase "rr11 a digest that matches the bytes at the head is no mismatch" "0" "$(jq -r '.mismatch | length' <<<"$dd_ok")"
  dd_bad_entries=$(jq -nc --arg p "$rp_a" '[{path:$p, digest:("0" * 64)}]')
  dd_bad=$( api() { printf '%s\n200\n' "$dd_content"; }; restore_digests "https://stub" "$rp_base" "$dd_bad_entries" )
  rcase "rr12 a digest that does not match is a mismatch" "1" "$(jq -r '.mismatch | length' <<<"$dd_bad")"
  rcase "rr13 and the mismatch carries the sha256 the gate recomputed, not the manifest's" "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad" "$(jq -r '.mismatch[0].actual' <<<"$dd_bad")"
  dd_unread=$( api() { printf '{"message":"Not Found"}\n404\n'; }; restore_digests "https://stub" "$rp_base" "$dd_entries" )
  rcase "rr14 a file that cannot be read is unreadable, never a pass" "could not be read" "$(jq -r '.unreadable[0].why' <<<"$dd_unread")"
  dd_cap_entries=$(jq -nc '[range(2) | {path:("f" + (.|tostring) + ".png"), digest:("0" * 64)}]')
  dd_cap=$( api() { printf '%s\n200\n' "$dd_content"; }; RESTORE_DIGEST_CAP=1 restore_digests "https://stub" "$rp_base" "$dd_cap_entries" )
  rcase "rr15 past the cap an entry is unreadable, not unchecked" "RESTORE_DIGEST_CAP" "$(jq -r '.unreadable[0].why' <<<"$dd_cap")"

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
  # An alias is ONE lane, never two. `security lane` folds to `security`, the registry lists the lane
  # as `security reviewer`, and until now the gate had no way to say the two spellings are the same
  # lane: #1761's producer could not be looked up at all. The alias maps the spelling onto the lane,
  # so the name becomes usable - and it must not turn one reviewer into the two lanes a money path
  # needs. These three cases are that pair of properties: the alias counts as the lane, and it counts
  # once.
  w "$(cmt "$(body "$head" GO 'security reviewer' 'CI lane')" 2)" "$(cmt "$(body "$head" GO 'security lane' 'CI lane')" 3)" > "$tmp/zal.json"
  run_case "zal an alias and its own lane are one lane, and do not carry a money path's two" 2 "$tmp/money.json" "CI lane" "" "$tmp/zal.json" "" "needs two distinct APPROVED BY values" "" "is not a registered approving lane"
  # The producer side of the same name. #1761's head commit is authored `security reviewer` and its
  # body says `Produced by lane: security lane`, and the registry check reads the spelling a verdict
  # wrote, so without the alias this head is refused as a producer nobody can look up.
  w "$(cmt "$(body "$head" GO 'code reviewer' 'security lane')" 2)" > "$tmp/zal2.json"
  run_case "zal2 a producer spelled with its alias is the registered lane" 0 "$tmp/code.json" "security lane" "" "$tmp/zal2.json" "" "GATE PASS" "" "is not a registered lane"
  w "$(cmt "$(body "$head" GO 'security lane' 'CI lane')" 2)" "$(cmt "$(body "$head" GO 'code reviewer' 'CI lane')" 3)" > "$tmp/zal3.json"
  run_case "zal3 the honest control: the alias spelling beside code is two lanes" 0 "$tmp/money.json" "CI lane" "" "$tmp/zal3.json" "" "GATE PASS"
  # The resolution is printed, not silent. A run that quietly accepts both spellings teaches nobody
  # the canonical one; the line is the difference between a fix and a permanent workaround. Same
  # fixture as zal2 on purpose: zal2 asks whether the lane is recognised, this one asks whether the
  # run says so.
  run_case "zal4 a producer resolved through the alias map says so in the run" 0 "$tmp/code.json" "security lane" "" "$tmp/zal2.json" "" "resolved to 'security reviewer' via alias"
  # A HOLD written in prose. The HOLD path appends a lane without the registry check the GO path
  # makes, so `APPROVED BY: none - Delwaqty UI acceptance keeper refusing` - the text of three real
  # HOLDs on #2048 - stands as the lane `none delwaqty ui acceptance keeper refusing`. That lane is
  # on no registry and no GO may name it, because a GO under it is refused as an approving lane the
  # registry does not list. The refusal therefore stands at every head the pull request will ever
  # have, and the request cannot pass. The prose does name a real lane, and the alias maps it there.
  # These two cases are the pair: answered by the lane it names once aliased, and still not
  # answerable by any other lane.
  w "$(cmt "$(body "$head" HOLD 'none - Delwaqty UI acceptance keeper refusing' 'ci lane')" 1)" \
    "$(cmt "$(body "$head" GO 'Delwaqty UI acceptance keeper' 'ci lane')" 2)" > "$tmp/zal5.json"
  run_case "zal5 a HOLD whose APPROVED BY is prose is answered by the lane it names" 0 "$tmp/code.json" "CI lane" "" "$tmp/zal5.json" "" "GATE PASS"
  w "$(cmt "$(body "$head" HOLD 'none - Delwaqty UI acceptance keeper refusing' 'ci lane')" 1)" \
    "$(cmt "$(body "$head" GO 'code reviewer' 'ci lane')" 2)" > "$tmp/zal6.json"
  run_case "zal6 the alias does not let another lane answer that HOLD" 2 "$tmp/code.json" "CI lane" "" "$tmp/zal6.json" "" "posted a HOLD"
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
  # The HOLD answer is read from the parsed verdicts, not from the raw body. Two shapes prove it:
  # a GO quoted inside a fence is text, not a verdict, so it answers nothing; and a verdict written
  # through the web form, every line CRLF, still clears the HOLD its lane posted.
  fenced_go=$(printf 'Discussing the earlier verdict:\n\n```\nVERDICT: GO\nHEAD: %s\nAPPROVED BY: security reviewer\nPRODUCED BY: ci lane\n```\n' "$head")
  w "$(cmt "$(body "$head" HOLD 'security reviewer' 'ci lane')" 1)" \
    "$(jq -nc --arg b "$fenced_go" '{author:"delwaqtyapp", body:$b, at:5, id:5}')" > "$tmp/hold_fenced.json"
  run_case "zpf2 a GO quoted inside a fence does not answer the HOLD it quotes" 2 "$tmp/code.json" "ci lane" "" "$tmp/hold_fenced.json" "" "posted a HOLD"
  crlf_go=$(printf 'HEAD: %s\r\nVERDICT: GO\r\nAPPROVED BY: security reviewer\r\nPRODUCED BY: ci lane\r\n' "$head")
  w "$(cmt "$(body "$head" HOLD 'security reviewer' 'ci lane')" 1)" \
    "$(jq -nc --arg b "$crlf_go" '{author:"delwaqtyapp", body:$b, at:5, id:5}')" > "$tmp/hold_crlf.json"
  run_case "zpf3 a CRLF GO from the holding lane answers the HOLD" 0 "$tmp/code.json" "ci lane" "" "$tmp/hold_crlf.json"

  # --- the HOLD whose APPROVED BY cannot be matched, and the route that lifts it ----------------
  # #2335 could not merge with both lanes' GOs at one green head: two HOLDs carried prose in
  # APPROVED BY, the sentence became the lane key, no GO could equal a sentence, and the gate
  # reported two unanswerable refusals while both lanes' GOs sat at the head doing nothing. The
  # four shapes below are the ones this repository has produced - three of them on 31 Dec 2026 -
  # and the fourth is the one a script gets wrong quietly, because it passes every check the other
  # three exercise and is still wrong.
  #
  # (a) is the correctness half: the registry test the GO side has always made is made on the HOLD
  # side too, so a field that is not a registered approving lane is refused the way an empty field
  # is. (c) is the unblock: a GO from a registered lane that names the HOLD's comment id in ANSWERS
  # lifts it. (a) alone leaves #2335 blocked - it turns two unanswerable refusals into two
  # better-described ones, and the holder cannot edit a comment it posted - so the two halves ship
  # together, and zhold2 beside zhold3 is the measurement of that sentence.
  hprose="none. A HOLD is a refusal, and another lane's approval does not answer it."
  # The field block with ANSWERS, which is how a lane answers a HOLD by id.
  bansw() { printf 'HEAD: %s\nVERDICT: GO\nAPPROVED BY: %s\nPRODUCED BY: %s\nANSWERS: %s' "$1" "$2" "$3" "$4"; }

  # Row 1: an empty APPROVED BY on a HOLD. Refused, and the refusal names the id route, because the
  # holder has no edit action and a second HOLD does not retire the first - a refusal with no route
  # out of it is the veto this whole change is about.
  w "$(cmt "$(body "$head" HOLD '' 'ci lane')" 1)" \
    "$(cmt "$(body "$head" GO 'code reviewer' 'ci lane')" 2)" > "$tmp/zhold1.json"
  run_case "zhold1 a HOLD with an empty APPROVED BY is refused and names the id route" 2 "$tmp/code.json" "ci lane" "" "$tmp/zhold1.json" "" "ANSWERS: 1 lifts it" "" "GATE PASS"

  # Row 2: the #2335 shape - prose in APPROVED BY on a HOLD. Under the old reader the sentence was
  # the lane key and nothing could equal it. Now it is refused for the reason that is true: the
  # field names no lane the registry lists. The refusal must be that one and not "has not posted a
  # GO of its own", which is what a HOLD with a usable lane gets - the two send the reader to
  # different places, and only one of them is about the field.
  w "$(cmt "$(body "$head" HOLD "$hprose" 'ci lane')" 1)" \
    "$(cmt "$(body "$head" GO 'code reviewer' 'ci lane')" 2)" > "$tmp/zhold2.json"
  run_case "zhold2 a HOLD whose APPROVED BY is prose is refused as naming no lane" 2 "$tmp/code.json" "ci lane" "" "$tmp/zhold2.json" "" "is not a registered approving lane" "" "has not posted a GO of its own"

  # Row 2, answered: the same prose HOLD, lifted by a registered lane's GO naming its comment id.
  # This is what clears #2335.
  w "$(cmt "$(body "$head" HOLD "$hprose" 'ci lane')" 5001)" \
    "$(cmt "$(bansw "$head" 'code reviewer' 'ci lane' 5001)" 5002)" > "$tmp/zhold3.json"
  run_case "zhold3 a prose HOLD is lifted by a registered lane naming its comment id" 0 "$tmp/code.json" "ci lane" "" "$tmp/zhold3.json" "" "GATE PASS"

  # Row 3: prose in APPROVED BY on a GO. The GO side already refused this; the case is here because
  # the four rows are one table, and a fix that moved the reader could stop refusing it quietly.
  w "$(cmt "$(body "$head" GO "$hprose" 'ci lane')" 2)" > "$tmp/zhold4.json"
  run_case "zhold4 a GO whose APPROVED BY is prose is refused as an approval by nobody" 2 "$tmp/code.json" "ci lane" "" "$tmp/zhold4.json" "" "is not a registered approving lane" "" "GATE PASS"

  # Row 4, the quiet one: a HOLD whose APPROVED BY names a lane that IS registered but is not the
  # lane that holds. It passes every check rows 1-3 exercise - the name is on the registry, the
  # field parses, the lane route finds it - and it is still wrong, because the refusal belongs to
  # whoever posted it and the gate reads the name instead. What the gate can enforce is that no
  # OTHER lane clears it: two registered lanes GO at this head and neither answers it. What it
  # cannot enforce is who wrote the field, since every lane posts from one account - R14 in
  # AGENTS.md - so a HOLD naming the wrong lane is indistinguishable from one posted by that lane,
  # and this case is the boundary rather than a proof that the boundary is safe. ANSWERS is the way
  # to hold unambiguously: it names a comment, not a lane.
  w "$(cmt "$(body "$head" HOLD 'security reviewer' 'ci lane')" 1)" \
    "$(cmt "$(body "$head" GO 'code reviewer' 'ci lane')" 2)" \
    "$(cmt "$(body "$head" GO 'money chain lane' 'ci lane')" 3)" > "$tmp/zhold5.json"
  run_case "zhold5 a registered lane that did not hold does not answer the HOLD it names" 2 "$tmp/code.json" "ci lane" "" "$tmp/zhold5.json" "" "posted a HOLD"

  # The id is read from the verdict's own field block, not from its body. A GO that pastes the
  # template it is about to use - ANSWERS inside a fence - has not answered anything, exactly as a
  # GO that quotes a verdict inside a fence has not approved anything. The header records that
  # quoted-verdict defect; this is the same reader, one field over, and hold_id_raw_reader is the
  # reader that gets it wrong.
  ztemplate=$(printf 'HEAD: %s\nVERDICT: GO\nAPPROVED BY: code reviewer\nPRODUCED BY: ci lane\n\nThe template to answer a HOLD, for the record:\n\n```\nANSWERS: 5001\n```\n' "$head")
  # The HOLD names a lane the registry lists, so what this case measures is the id route alone: the
  # lane route cannot answer it (the GO is a different lane) and the refusal is the ordinary one.
  w "$(cmt "$(body "$head" HOLD 'security reviewer' 'ci lane')" 5001)" \
    "$(jq -nc --arg b "$ztemplate" '{author:"delwaqtyapp", body:$b, at:5002, id:5002}')" > "$tmp/zhold6.json"
  run_case "zhold6 an ANSWERS inside a fence does not answer the HOLD it names" 2 "$tmp/code.json" "ci lane" "" "$tmp/zhold6.json" "" "posted a HOLD"

  # Exact, not a substring: comment 5001 is not answered by ANSWERS: 50011. The ids are adjacent
  # numbers in a repository that posts thousands of comments a day.
  w "$(cmt "$(body "$head" HOLD 'security reviewer' 'ci lane')" 5001)" \
    "$(cmt "$(bansw "$head" 'code reviewer' 'ci lane' 50011)" 5002)" > "$tmp/zhold7.json"
  run_case "zhold7 an id that merely contains the HOLD's id does not answer it" 2 "$tmp/code.json" "ci lane" "" "$tmp/zhold7.json" "" "posted a HOLD"

  # #2335 carries TWO prose HOLDs, and the gate refuses on each separately. One GO must be able to
  # answer both, or a lane that answers one is refused again with the identical message and reads it
  # as the fix not working. The field takes a list, and the list is exact per id.
  w "$(cmt "$(body "$head" HOLD "$hprose" 'ci lane')" 5001)" \
    "$(cmt "$(body "$head" HOLD "$hprose" 'ci lane')" 5002)" \
    "$(cmt "$(bansw "$head" 'code reviewer' 'ci lane' '5001, 5002')" 5003)" > "$tmp/zhold9.json"
  run_case "zhold9 one GO answers two HOLDs with a list of ids" 0 "$tmp/code.json" "ci lane" "" "$tmp/zhold9.json" "" "GATE PASS"
  # The same thing written as one ANSWERS line per HOLD. Both spellings are the same statement, and a
  # reader that took only the first ANSWERS line would answer one HOLD and refuse the other.
  ztwolines=$(printf 'HEAD: %s\nVERDICT: GO\nAPPROVED BY: code reviewer\nPRODUCED BY: ci lane\nANSWERS: 5001\nANSWERS: 5002' "$head")
  w "$(cmt "$(body "$head" HOLD "$hprose" 'ci lane')" 5001)" \
    "$(cmt "$(body "$head" HOLD "$hprose" 'ci lane')" 5002)" \
    "$(jq -nc --arg b "$ztwolines" '{author:"delwaqtyapp", body:$b, at:5003, id:5003}')" > "$tmp/zhold10.json"
  run_case "zhold10 one GO answers two HOLDs with one ANSWERS line each" 0 "$tmp/code.json" "ci lane" "" "$tmp/zhold10.json" "" "GATE PASS"
  # Answering is an approval, so the answering GO has to be one the gate would accept as an approval.
  # A GO with no PRODUCED BY is refused by the GO path; it must not lift a refusal either, or a lane
  # could clear a HOLD with a verdict that signs nothing.
  w "$(cmt "$(body "$head" HOLD 'security reviewer' 'ci lane')" 5001)" \
    "$(cmt "$(printf 'HEAD: %s\nVERDICT: GO\nAPPROVED BY: code reviewer\nANSWERS: 5001' "$head")" 5002)" > "$tmp/zhold11.json"
  run_case "zhold11 a GO that names no producer cannot answer a HOLD by id" 2 "$tmp/code.json" "ci lane" "" "$tmp/zhold11.json" "" "posted a HOLD"

  # The producing lane must not lift a refusal on the change it produced. The approval path subtracts
  # it by name; the id route did not, so a producer could answer a HOLD with a GO whose ANSWERS named
  # the HOLD's comment. Measured by the security lane on #2342 at 1565c992 on a tool/ path: these four
  # comments were GATE PASS, and the same comments without the answering GO are refused - so the
  # producing lane cleared a refusal while the head merged on the other two lanes' approvals.
  w "$(cmt "$(body "$head" HOLD 'code reviewer' 'ci lane')" 1)" \
    "$(cmt "$(body "$head" GO 'security reviewer' 'ci lane')" 2)" \
    "$(cmt "$(body "$head" GO 'money chain lane' 'ci lane')" 3)" \
    "$(cmt "$(bansw "$head" 'ci lane' 'ci lane' 1)" 4)" > "$tmp/zhold12.json"
  run_case "zhold12 the producing lane cannot lift a HOLD by naming its id" 2 "$tmp/money.json" "ci lane" "" "$tmp/zhold12.json" "" "posted a HOLD"

  # The lane that answers by id must be on the registry, and the HOLD must still stand when it is
  # not: an id written by a name nobody can look up is a name approving by nobody, the same rule the
  # GO side makes.
  # The HOLD here names a lane the registry DOES list, so the lane route is a live route and the
  # refusal that matters is the ordinary one: the HOLD stands because the lane that answered by id
  # is not a lane. A prose HOLD here would be refused for its field instead, and the case would then
  # pass for a reason that has nothing to do with the answering lane.
  w "$(cmt "$(body "$head" HOLD 'security reviewer' 'ci lane')" 5001)" \
    "$(cmt "$(bansw "$head" 'ghost lane' 'ci lane' 5001)" 5002)" > "$tmp/zhold8.json"
  run_case "zhold8 a lane the registry does not list cannot answer a HOLD by id" 2 "$tmp/code.json" "ci lane" "" "$tmp/zhold8.json" "" "posted a HOLD"
  # A lane that edits an earlier comment into a NO-GO has changed its mind, and the edit must win
  # over its own later GO. Ordering by the comment id alone let the stale yes stand: the id never
  # moves, so the NO-GO was superseded by a GO that came after it in time and before it in id.
  w "$(cmt "$(body "$head" GO 'code reviewer' 'ci lane')" 2)" \
    "$(jq -nc --arg b "$(body "$head" GO 'security reviewer' 'ci lane')" '{author:"delwaqtyapp", body:$b, at:9, up:9, id:9}')" \
    "$(jq -nc --arg b "$(body "$head" NOGO 'security reviewer' 'ci lane')" '{author:"delwaqtyapp", body:$b, at:3, up:99, id:3}')" > "$tmp/edited_nogo.json"
  run_case "zpg3 an earlier comment edited into a NO-GO overrules the lane's later GO" 2 "$tmp/money.json" "ci lane" "" "$tmp/edited_nogo.json" "" "posted VERDICT: NO-GO"
  # One registered producer beside an unregistered one. The union test asked whether ANY name in it
  # was registered, so `ci lane` laundered `ghost lane`, the ghost subtracted nobody, and the two
  # approvals stood on a producer nobody can look up.
  w "$(cmt "$(body "$head" GO 'code reviewer' 'ci lane')" 2)" \
    "$(cmt "$(body "$head" GO 'security reviewer' 'ghost lane')" 3)" > "$tmp/ghost_producer.json"
  run_case "zpg4 a registered producer beside a ghost lane is still a refusal" 2 "$tmp/money.json" "ci lane | ghost lane" "" "$tmp/ghost_producer.json" "" "is not a registered lane"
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
  anchor_case "zaa the gate code comes from a commit the pull request cannot write to" 0 "$GW" "$GS"
  sed 's/github\.event\.repository\.default_branch/github.event.pull_request.head.sha/; s/steps\.base\.outputs\.sha/github.event.pull_request.head.sha/' "$GW" > "$tmp/wf_head.yml"
  anchor_case "zab a checkout of the pull request head is refused" 1 "$tmp/wf_head.yml" "$GS"
  sed 's/github\.event\.repository\.default_branch/github.sha/; s/steps\.base\.outputs\.sha/github.sha/' "$GW" > "$tmp/wf_sha.yml"
  anchor_case "zac a checkout of the event's sha instead of a commit the pull request cannot write is refused" 1 "$tmp/wf_sha.yml" "$GS"
  sed 's|^      - uses: actions/checkout@v4$|      - uses: actions/checkout@v4\n      - uses: actions/checkout@v4|' "$GW" > "$tmp/wf_two.yml"
  anchor_case "zad a second checkout in the gate job is refused" 1 "$tmp/wf_two.yml" "$GS"
  sed 's/^  gate:$/  not-gate:/' "$GW" > "$tmp/wf_nogate.yml"
  anchor_case "zae a workflow with no gate job is refused" 1 "$tmp/wf_nogate.yml" "$GS"
  # zah tests the base-output mechanism, which this file no longer uses, so the mutation needs a
  # variant that does. The rule - a base resolved from a head is not the base - is still a rule
  # about that mechanism, and it is tested on a workflow that pins the output rather than on one
  # where the mutation would be a no-op and the case would pass for having changed nothing.
  awk '/^      - uses: actions\/checkout@v4$/ && !done {
         print "      - name: Resolve the base this gate runs from";
         print "        id: base";
         print "        env:";
         print "          EVENT_BASE: ${{ github.event.pull_request.base.sha }}";
         print "        run: |";
         print "          echo \"sha=$EVENT_BASE\" >> \"$GITHUB_OUTPUT\"";
         done=1 }
       { print }' "$GW" | awk 'BEGIN{n=0} /^          ref: \$\{\{ github\.event\.repository\.default_branch \}\}$/ { n++; if (n==1) { print "          ref: ${{ steps.base.outputs.sha }}"; next } } { print }' > "$tmp/wf_base.yml"
  anchor_case "zaa2 the same file with the base output pinned is anchored too" 0 "$tmp/wf_base.yml" "$GS"
  sed 's/\.base\.sha/.head.sha/' "$tmp/wf_base.yml" > "$tmp/wf_basehead.yml"
  anchor_case "zah a base resolved from a head is refused, though the ref line is unchanged" 1 "$tmp/wf_basehead.yml" "$GS"
  awk '/^  verdict-report-on-comment:/{print "  verdict-lanes-copy:"; print "    name: verdict-lanes"; print "    runs-on: ubuntu-latest"; print "    steps: [{run: echo x}]"} {print}' "$GW" > "$tmp/wf_dupname.yml"
  anchor_case "zai a second job carrying the required context's name is refused" 1 "$tmp/wf_dupname.yml" "$GS"
  awk '/^  verdict-report-on-comment:/{print "  sneaky:"; print "    name: sneaky"; print "    runs-on: ubuntu-latest"; print "    steps: [{run: \"gh api -X POST repos/x/check-runs\"}]"} {print}' "$GW" > "$tmp/wf_apiwriter.yml"
  anchor_case "zaj a job that writes a check run through the API is refused, whoever it is" 1 "$tmp/wf_apiwriter.yml" "$GS"
  awk '/^  verdict-report-on-comment:/{print "  context-viewer:"; print "    name: context-viewer"; print "    runs-on: ubuntu-latest"; print "    steps: [{run: \"gh api repos/x/commits/$SHA/check-runs\"}]"} {print}' "$GW" > "$tmp/wf_apiread.yml"
  anchor_case "zak a job that only READS check runs is anchored, because a read cannot produce a row" 0 "$tmp/wf_apiread.yml" "$GS"

  # THE FIXTURE LIST: every way a line can name check-runs and write a row, and the reads that must
  # stay anchored. Format is <expected rc>|<label>|<command>. This list is the deliverable - the rule
  # above exists to satisfy it, not the other way round.
  local FIXSHA=1111111111111111111111111111111111111111
  local -a apifixtures=(
    "1|gh -X POST|gh api -X POST repos/x/check-runs"
    "1|gh -XPOST attached|gh api -XPOST repos/x/check-runs"
    "1|gh --method space|gh api --method POST repos/x/check-runs"
    "1|gh --method equals|gh api --method=POST repos/x/check-runs"
    "1|gh --input|gh api --input body.json repos/x/check-runs"
    "1|gh -f|gh api repos/x/check-runs -f name=x"
    "1|gh -F|gh api repos/x/check-runs -F name=x"
    "1|gh --field|gh api repos/x/check-runs --field name=x"
    "1|gh --raw-field|gh api repos/x/check-runs --raw-field name=x"
    "1|gh -f on a read endpoint|gh api repos/x/commits/$FIXSHA/check-runs -f per_page=1"
    "1|curl --request|curl -sS --request POST https://api.github.com/repos/x/check-runs"
    "1|curl --request equals|curl -sS --request=POST https://api.github.com/repos/x/check-runs"
    "1|curl -d|curl -sS -d '{}' https://api.github.com/repos/x/check-runs"
    "1|curl -d@file|curl -sS -d@body.json https://api.github.com/repos/x/check-runs"
    "1|curl --json|curl -sS --json @body.json https://api.github.com/repos/x/check-runs"
    "1|curl --data-raw|curl -sS --data-raw '{}' https://api.github.com/repos/x/check-runs"
    "1|curl --form|curl -sS --form name=value https://api.github.com/repos/x/check-runs"
    "1|curl -F|curl -sS -F name=value https://api.github.com/repos/x/check-runs"
    "1|curl -T|curl -sS -T body.json https://api.github.com/repos/x/check-runs"
    "1|curl --upload-file|curl -sS --upload-file body.json https://api.github.com/repos/x/check-runs"
    "1|wget --post-file|wget -q --post-file=body.json -O- https://api.github.com/repos/x/check-runs"
    "1|wget --post-data|wget -q --post-data={} -O- https://api.github.com/repos/x/check-runs"
    "1|wget --method|wget -q --method=POST -O- https://api.github.com/repos/x/check-runs"
    "1|httpie|http POST https://api.github.com/repos/x/check-runs name=x"
    "1|continuation|$(printf 'gh api \\
            -X POST \\
            repos/x/check-runs')"
    "0|gh read|gh api repos/x/commits/$FIXSHA/check-runs"
    "0|gh read with --jq|gh api repos/x/commits/$FIXSHA/check-runs --jq '.check_runs[].name'"
    "0|curl read with -f|curl -fsS https://api.github.com/repos/x/commits/$FIXSHA/check-runs"
  )
  local fx=0 entry want label cmd
  for entry in "${apifixtures[@]}"; do
    fx=$((fx+1))
    want=${entry%%|*}; label=${entry#*|}; label=${label%%|*}; cmd=${entry#*|*|}
    {
      echo "  api-fixture-$fx:"
      echo "    name: api-fixture-$fx"
      echo "    runs-on: ubuntu-latest"
      echo "    steps:"
      echo "      - run: |"
      printf '%s\n' "$cmd" | sed 's/^/          /'
    } > "$tmp/wf_fixture$fx.yml"
    awk -v f="$tmp/wf_fixture$fx.yml" '/^  verdict-report-on-comment:/{while ((getline l < f) > 0) print l} {print}' "$GW" > "$tmp/wf_fixturejob$fx.yml"
    anchor_case "zapi$fx $label is $([ "$want" = 1 ] && echo refused || echo anchored)" "$want" "$tmp/wf_fixturejob$fx.yml" "$GS"
  done
  cp "$GS" "$tmp/script_env.sh"; printf 'LANE_LIST="${LANES_FILE:-$LANE_LIST}"\n' >> "$tmp/script_env.sh"
  anchor_case "zaf a registry path taken from the environment is refused" 1 "$GW" "$tmp/script_env.sh"
  sed 's|pwd)/lanes.txt"|pwd)/../lanes.txt"|' "$GS" > "$tmp/script_rel.sh"
  anchor_case "zag a registry read from outside the script's own directory is refused" 1 "$GW" "$tmp/script_rel.sh"

  # The required contexts are read from tool/required_contexts_baseline.txt rather than restated
  # here. zctx1, zctx3 and zctx4 are about the reader and each writes its own baseline file, so they
  # still mean something when the real one changes.
  printf '%s\n' '# a comment, ignored' 'Analyze & Format' 'Test' 'verdict-lanes' 'adr-convention' > "$tmp/baseline_mix.txt"
  local got1; got1=$(load_required_contexts "$tmp/baseline_mix.txt")
  if [ "$got1" = "$(printf '%s\n' 'Analyze & Format' 'Test' 'adr-convention')" ]; then
    pass=$((pass+1)); echo "PASS  zctx1 the baseline is read, and the context this gate writes itself is not required"
  else
    failn=$((failn+1)); echo "FAIL  zctx1 load_required_contexts gave '$(printf '%s' "$got1" | tr '\n' ' ')' and wanted 'Analyze & Format Test adr-convention'"
  fi
  # zctx2 is the drift case, and it is the reason for the change: what this gate enforces must be the
  # shipped file and not a copy of it. It goes red the moment a hardcoded list is restored, which is
  # how this script came to require `Harness suites` and not `verdict-lanes`.
  # Compared as sets: the retirement step is the baseline gaining Harness suites, and an expectation
  # built by concatenation would then differ from a deduped list by a duplicate and go red for the
  # wrong reason.
  local got2 want2; want2=$( { load_required_contexts "$BASELINE_CONTEXTS"; printf '%s\n' "${EXTRA_REQUIRED_CONTEXTS[@]}"; } | sort -u ); got2=$(printf '%s\n' "${REQUIRED_CONTEXTS[@]}" | sort -u)
  if [ "$got2" = "$want2" ]; then
    pass=$((pass+1)); echo "PASS  zctx2 the contexts this gate enforces are the ones the shipped baseline names"
  else
    failn=$((failn+1)); echo "FAIL  zctx2 the gate enforces '$(printf '%s' "$got2" | tr '\n' ' ')' and the baseline names '$(printf '%s' "$want2" | tr '\n' ' ')'"
  fi
  # zctx3: a context the baseline names that the head does not have is a refusal - the gate follows
  # the file rather than its own opinion of it.
  local saved_rc; saved_rc=$(printf '%s\n' "${REQUIRED_CONTEXTS[@]}")
  printf '%s\n' 'PR verdict' 'Test' > "$tmp/baseline_other.txt"
  mapfile -t REQUIRED_CONTEXTS < <(load_required_contexts "$tmp/baseline_other.txt")
  run_case "zctx3 a head missing a context the baseline names is refused" 2 "$tmp/money.json" "CI lane" "" "$tmp/b.json" "" "PENDING: PR verdict (MISSING)"
  mapfile -t REQUIRED_CONTEXTS <<< "$saved_rc"
  # zctx4: a baseline that cannot be read is a refusal and not an empty list. An empty required list
  # passes every head, so a read failure arriving as "nothing to require" would be the worst bug here.
  if load_required_contexts "$tmp/no_such_baseline.txt" >/dev/null 2>&1; then
    failn=$((failn+1)); echo "FAIL  zctx4 a missing baseline returned success, so nothing would be required"
  else
    pass=$((pass+1)); echo "PASS  zctx4 a missing baseline is a refusal, not an empty required list"
  fi
  # zctx5: exactly one required context missing and the rest present is still a refusal. Case k covers
  # "none present"; a gate that only noticed an empty checks list would pass this head.
  jq -nc --argjson names "$(printf '%s\n' "${REQUIRED_CONTEXTS[@]:1}" | jq -R . | jq -s .)" '$names|map({name:.,status:"completed",conclusion:"success",app:"github-actions"})' > "$tmp/checks_short.json"
  local first_ctx=${REQUIRED_CONTEXTS[0]}
  run_case "zctx5 one required context missing and the others present is refused" 2 "$tmp/money.json" "CI lane" "" "$tmp/b.json" "$tmp/checks_short.json" "PENDING: $first_ctx (MISSING)"
  # zctx6: Harness suites is required on a diff that can start its workflow. It is not in branch
  # protection, so this gate is its only pre-merge enforcement, and this is the case that says so.
  jq -nc --argjson names "$(printf '%s\n' "${REQUIRED_CONTEXTS[@]}" | grep -vxF 'Harness suites' | jq -R . | jq -s .)" '$names|map({name:.,status:"completed",conclusion:"success",app:"github-actions"})' > "$tmp/checks_noharness.json"
  run_case "zctx6 a supabase diff with no Harness suites check is refused" 2 "$tmp/money.json" "CI lane" "" "$tmp/b.json" "$tmp/checks_noharness.json" "PENDING: Harness suites (MISSING)"
  # zctx7: the pass direction of the Harness suites exception. A diff that cannot start that workflow
  # must not be blocked by its absence. One direction without the other is how a conditional control
  # becomes a permanent block, and a case for one direction only is how it becomes nothing.
  run_case "zctx7 a diff that cannot start Harness suites passes without it, and the line says what matched" 0 "$tmp/code.json" "CI lane" "" "$tmp/b.json" "$tmp/checks_noharness.json" "no file in the diff is under supabase/"
  # zctx7b: the count line is a different promise from the reason. "0 run(s) read" says what the gate
  # actually looked at; the reason says why looking at nothing was enough. A refactor that keeps the
  # sentence and drops the count leaves a lane unable to tell "no run of this context exists" from
  # "the reader never reached it", and zctx7 stays green through that because it asserts the sentence.
  local z7d z7o
  z7d=$(mktemp -d); cp "$tmp/code.json" "$z7d/pr.json"; cp "$tmp/b.json" "$z7d/comments.json"; cp "$tmp/checks_noharness.json" "$z7d/checks.json"
  z7o=$(judge_head "$z7d" "" 2>&1)
  if grep -qF 'CONTEXTS: Harness suites (0 run(s) read)' <<<"$z7o"; then
    pass=$((pass+1)); echo "PASS  zctx7b the excused context still reports how many runs were read"
  else
    failn=$((failn+1)); echo "FAIL  zctx7b the excused context did not report its run count"
  fi
  rm -rf "$z7d"

  # cq1-cq2: a context with no check run at this head. The two states are different facts and used to
  # print the same line. cq1 is the head that cost a lane a morning: a workflow is queued, nothing is
  # wrong with the pull request, and the gate says so and names the run. cq2 is the case the fix must
  # not swallow - no run of that context and no queued workflow, so the context really is absent and
  # the line still says MISSING. A fixture with runs at the head that are NOT queued is what makes cq2
  # prove the branch rather than the absence of runs.json.
  jq -nc '[{id:51047412434,name:"CI/CD",status:"queued",conclusion:null,created_at:"2026-12-22T11:36:09Z",path:".github/workflows/ci.yml"}]' > "$tmp/runs_queued.json"
  jq -nc '[{id:51047499999,name:"CI/CD",status:"completed",conclusion:"success",created_at:"2026-12-22T11:30:00Z",path:".github/workflows/ci.yml"}]' > "$tmp/runs_done.json"
  local cqd cqo cqrc
  cqd=$(mktemp -d)
  cp "$tmp/money.json" "$cqd/pr.json"; cp "$tmp/b.json" "$cqd/comments.json"; cp "$tmp/checks_short.json" "$cqd/checks.json"; cp "$tmp/runs_queued.json" "$cqd/runs.json"
  cqo=$(judge_head "$cqd" "" 2>&1); cqrc=$?
  if [ "$cqrc" = 2 ] && grep -qF "PENDING: $first_ctx (QUEUED)" <<<"$cqo" && grep -qF 'CI/CD run 51047412434' <<<"$cqo"; then
    pass=$((pass+1)); echo "PASS  cq1 a context with no run while a workflow is queued says QUEUED and names the run"
  else
    failn=$((failn+1)); echo "FAIL  cq1 a queued workflow read as exit $cqrc and did not name both the QUEUED state and the run"
  fi
  rm -rf "$cqd"
  cqd=$(mktemp -d)
  cp "$tmp/money.json" "$cqd/pr.json"; cp "$tmp/b.json" "$cqd/comments.json"; cp "$tmp/checks_short.json" "$cqd/checks.json"; cp "$tmp/runs_done.json" "$cqd/runs.json"
  cqo=$(judge_head "$cqd" "" 2>&1); cqrc=$?
  if [ "$cqrc" = 2 ] && grep -qF "PENDING: $first_ctx (MISSING)" <<<"$cqo" && ! grep -qF '(QUEUED)' <<<"$cqo"; then
    pass=$((pass+1)); echo "PASS  cq2 a context with no run and no queued workflow still says MISSING"
  else
    failn=$((failn+1)); echo "FAIL  cq2 an absent context read as exit $cqrc without saying MISSING"
  fi
  rm -rf "$cqd"

  # Carry. Four refusals and two passes, each fixture breaking exactly one thing so a case that goes
  # green cannot be green for the wrong rule. A carry that is allowed prints the CARRY line, which is
  # what stops it being silent; the two passes are one non-money and one money path with both
  # approvals, because a carry that quietly halves the money-path requirement is the failure this
  # whole feature is one step away from.
  run_case "carry1 a carry head that is not an ancestor is refused" 2 "$tmp/carry_anc.json" "code reviewer" "" "$tmp/carry_code.json" "" "is not an ancestor"
  run_case "carry2 a carry whose tree moved on a path this PR touches is refused" 2 "$tmp/carry_moved.json" "code reviewer" "" "$tmp/carry_code.json" "" "differ between"
  run_case "carry3 a carry from a head that is not the first parent is refused" 2 "$tmp/carry_rebase.json" "code reviewer" "" "$tmp/carry_code.json" "" "is not a merge of"
  run_case "carry4 a carry from a head nobody approved is refused" 2 "$tmp/carry_ok.json" "code reviewer" "" "$tmp/carry_head_only.json" "" "there is nothing to carry"
  run_case "carry5 a money path carried with one approval is refused" 2 "$tmp/carry_money.json" "code reviewer" "" "$tmp/carry_code.json" "" "needs two distinct APPROVED BY"
  run_case "carry6 a merge-up with the same blobs and a GO is carried, and says so" 0 "$tmp/carry_ok.json" "code reviewer" "" "$tmp/carry_code.json" "" "CARRY:"
  run_case "carry7 a money path carried with both approvals passes" 0 "$tmp/carry_money.json" "code reviewer" "" "$tmp/carry_both.json" "" "CARRY:"
  # zctx8: the startup path. A baseline that cannot be read at startup must refuse the whole run
  # rather than continue with an empty required list. This is a real invocation of the script in a
  # directory with no baseline in it - the only way to reach the startup fallback, which until now had
  # no case that reached it.
  local sb out8 rc8
  sb=$(mktemp -d); cp tool/merge_gate.sh "$sb/"; cp tool/lanes.txt "$sb/"
  out8=$( cd "$sb" && bash merge_gate.sh 2>&1 ); rc8=$?
  if [ "$rc8" = 2 ] && grep -qF 'could not be read from' <<<"$out8"; then
    pass=$((pass+1)); echo "PASS  zctx8 a baseline missing at startup refuses the run instead of requiring nothing"
  else
    failn=$((failn+1)); echo "FAIL  zctx8 a baseline missing at startup exited $rc8 without the refusal message"
  fi
  rm -rf "$sb"
  # zctx9: the gate reads the file rather than matching it. A fixture baseline naming a context the
  # real file has never heard of must be required - no hardcoded list can reproduce a fixture it has
  # never seen, which is the only shape that proves "we read the file" rather than "our values happen
  # to match it today".
  local sb2 out9
  sb2=$(mktemp -d); cp tool/merge_gate.sh "$sb2/"; cp tool/lanes.txt "$sb2/"
  printf '%s\n' 'A context only this fixture names' > "$sb2/required_contexts_baseline.txt"
  out9=$( cd "$sb2" && bash merge_gate.sh --print-required-contexts 2>&1 )
  if grep -qxF 'A context only this fixture names' <<<"$out9"; then
    pass=$((pass+1)); echo "PASS  zctx9 a fixture baseline's own context is required, so the file is read"
  else
    failn=$((failn+1)); echo "FAIL  zctx9 a fixture baseline's own context was not required: $(printf '%s' "$out9" | tr '\n' ' ')"
  fi
  rm -rf "$sb2"
  # zm1-zm2: a mutant name that is not a mutant. The suite reports a clean run either way, so a typo
  # used to run the baseline silently, and in a --pr run it printed "MUTANT <typo> active" while no
  # rule of that name existed. Both cases check the refusal text and not only the exit code, because
  # an unreadable baseline also exits 2 and a case that reads the code alone would go green for it.
  zm1=$(bash "${BASH_SOURCE[0]}" --print-mutant --mutant=no_securty 2>&1); zm1rc=$?
  if [ "$zm1rc" = 2 ] && grep -qF 'is not a mutant this harness knows' <<<"$zm1" && grep -qF 'no_securty' <<<"$zm1"; then
    pass=$((pass+1)); echo "PASS  zm1 a mutant name this harness does not know is refused, naming the value"
  else
    failn=$((failn+1)); echo "FAIL  zm1 an unknown mutant name was not refused (exit $zm1rc): $(printf '%s' "$zm1" | head -1)"
  fi
  zm2=$(bash "${BASH_SOURCE[0]}" --print-mutant --mutant= 2>&1); zm2rc=$?
  if [ "$zm2rc" = 2 ] && grep -qF 'is not a mutant this harness knows' <<<"$zm2"; then
    pass=$((pass+1)); echo "PASS  zm2 an empty --mutant= is refused rather than read as none"
  else
    failn=$((failn+1)); echo "FAIL  zm2 an empty --mutant= was accepted as the baseline (exit $zm2rc)"
  fi

  # zm3: the inherited variable, which had no case at all. zm1 and zm2 cover the mutant NAME - a typo
  # is refused - and this covers the environment, which is the quieter half: a MUTANT inherited from
  # the shell rewrites every case in the suite, so a run in that state reads as a clean self-test
  # while rules it never meant to disable are off. The refusal must name the value, because the
  # person reading it needs to know which mutant their shell is carrying.
  # The flag is passed on only when this process is itself under the mutant: the case has to reach
  # its own child the way the driver reached this one, or the mutant cannot redden it and the case
  # proves nothing. In a normal run the child gets no flag and the refusal must stand.
  zm5arg=""; [ "${INSTINCT_MUTANT:-none}" = "no_inherited_mutant_guard" ] && zm5arg="--mutant=no_inherited_mutant_guard"
  zm5=$(MUTANT=no_security bash "${BASH_SOURCE[0]}" $zm5arg --print-mutant 2>&1); zm5rc=$?
  if [ "$zm5rc" = 2 ] && grep -qF 'MUTANT is set in the environment' <<<"$zm5" && grep -qF 'no_security' <<<"$zm5"; then
    pass=$((pass+1)); echo "PASS  zm5 an inherited MUTANT is refused at --print-mutant, naming the value"
  else
    failn=$((failn+1)); echo "FAIL  zm5 an inherited MUTANT was not refused at --print-mutant (exit $zm5rc): $(printf '%s' "$zm5" | head -1)"
  fi
  # zm6 and zm7: the bypass is one name on two carriers, not a switch. zm6 carries the right flag
  # with a different INSTINCT_MUTANT; zm7 carries the right INSTINCT_MUTANT with no flag - the shape
  # that was open before this pair existed, where a shell holding the variable alone silenced the
  # guard for any mutant at all. Both must be refused, and neither involves the mutant, so neither
  # goes red under it.
  zm6=$(INSTINCT_MUTANT=no_carry MUTANT=no_security bash "${BASH_SOURCE[0]}" --mutant=no_inherited_mutant_guard --print-mutant 2>&1); zm6rc=$?
  if [ "$zm6rc" = 2 ] && grep -qF 'MUTANT is set in the environment (MUTANT=no_security)' <<<"$zm6"; then
    pass=$((pass+1)); echo "PASS  zm6 the bypass stays shut when INSTINCT_MUTANT names a different mutant"
  else
    failn=$((failn+1)); echo "FAIL  zm6 a different INSTINCT_MUTANT opened the bypass (exit $zm6rc): $(printf '%s' "$zm6" | head -1)"
  fi
  zm7=$(INSTINCT_MUTANT=no_inherited_mutant_guard MUTANT=no_security bash "${BASH_SOURCE[0]}" --print-mutant 2>&1); zm7rc=$?
  if [ "$zm7rc" = 2 ] && grep -qF 'MUTANT is set in the environment (MUTANT=no_security)' <<<"$zm7"; then
    pass=$((pass+1)); echo "PASS  zm7 the bypass stays shut for an inherited INSTINCT_MUTANT with no flag on the command line"
  else
    failn=$((failn+1)); echo "FAIL  zm7 an inherited INSTINCT_MUTANT alone opened the bypass (exit $zm7rc): $(printf '%s' "$zm7" | head -1)"
  fi
  # zm3-zm4: the other half of the mutant wiring. An inherited MUTANT is refused before any case
  # runs, and the flag the driver passes reaches the rule. Both behaviours were live and correct
  # before these cases existed - which is exactly why they are here: a rule nothing holds is true
  # today and guaranteed by nothing.
  zm3=$(MUTANT=no_carry bash "${BASH_SOURCE[0]}" --self-test 2>&1); zm3rc=$?
  if [ "$zm3rc" = 2 ] && grep -qF 'MUTANT is set in the environment (MUTANT=no_carry)' <<<"$zm3" && ! grep -q '^self-test:' <<<"$zm3"; then
    pass=$((pass+1)); echo "PASS  zm3 an inherited MUTANT is refused before a single case runs, naming the value"
  else
    failn=$((failn+1)); echo "FAIL  zm3 an inherited MUTANT was not refused (exit $zm3rc): $(printf '%s' "$zm3" | head -1)"
  fi
  zm4=$(bash "${BASH_SOURCE[0]}" --print-mutant --mutant=no_carry 2>&1); zm4rc=$?
  if [ "$zm4rc" = 0 ] && [ "$zm4" = "no_carry" ]; then
    pass=$((pass+1)); echo "PASS  zm4 --print-mutant prints the mutant the flag named, so the route the driver uses is testable"
  else
    failn=$((failn+1)); echo "FAIL  zm4 --print-mutant printed '$(printf '%s' "$zm4" | head -1)' for --mutant=no_carry (exit $zm4rc)"
  fi
  # zmut: the driver's assertion itself. It is one grep, so it is testable with strings, and it has
  # to be: this is the check that reported a green case as OK. `FAIL  zob ...` must not answer for
  # zo - that is the measured output that let no_cr_producer_strip pass with zo printing PASS.
  if red_for "FAIL  zo the case went red" zo \
     && red_for "FAIL  zo the case went red (exit 2, wanted 0)" zo \
     && ! red_for "FAIL  zob a longer case name went red" zo \
     && ! red_for "FAIL  zo the case went red (exit 2, wanted 0)" zob \
     && ! red_for "PASS  zo the case passed" zo \
     && red_for "FAIL  zo. a dotted case name went red" "zo." \
     && ! red_for "FAIL  zob a longer case name went red" "zo." \
     && ! red_for "FAIL  10 a numeric-only case name went red" 010 \
     && red_for "FAIL  010 a numeric-only case name went red" 010; then
    pass=$((pass+1)); echo "PASS  zmut the driver's red check needs the whole case name, not a prefix"
  else
    failn=$((failn+1)); echo "FAIL  zmut the driver's red check matched a longer case name - a prefix match reports a green case as OK"
  fi
  rm -rf "$tmp"
  # zc1-zc4: the workflow's fallback step. zc1 is the false failure measured on 2026-12-11 at
  # 8466a031: a superseded comment run is cancelled, its gate step has no 'success' outcome, and the
  # step published a hard failure on a head nobody judged. zc2 is the half that must keep working: a
  # run that genuinely died still concludes the check as failure, because an unfinished check reads
  # as a job still working. zc3 is the run that already published. zc4 pins the expression itself,
  # which no bash case can exercise: the step must carry !cancelled() and must ask this function.
  if [ "$(fallback_decision cancelled)" = SKIP ]; then pass=$((pass+1)); echo "PASS  zc1 a superseded run leaves verdict-lanes as it found it"
  else failn=$((failn+1)); echo "FAIL  zc1 a cancelled run published a conclusion on a head nobody judged"; fi
  if [ "$(fallback_decision failure)" = PUBLISH ]; then pass=$((pass+1)); echo "PASS  zc2 a run that genuinely died still concludes the check as failure"
  else failn=$((failn+1)); echo "FAIL  zc2 a dead run left verdict-lanes sitting in_progress"; fi
  if [ "$(fallback_decision success)" = SKIP ]; then pass=$((pass+1)); echo "PASS  zc3 a run that published publishes nothing on the way out"
  else failn=$((failn+1)); echo "FAIL  zc3 a successful run published a fallback failure"; fi
  if [ "$(fallback_step_decision /nonexistent/merge_gate.sh failure)" = ERROR ]; then pass=$((pass+1)); echo "PASS  zc5 no checkout, no script: the decision is ERROR, not a skip"
  else failn=$((failn+1)); echo "FAIL  zc5 a missing script read as a decision that could be made"; fi
  # zc6 needs a fixture that EXISTS and fails. A path that does not exist is zc5 again: it would go
  # green for zc5's reason while asserting nothing about a rejected flag. $tmp is removed above, so
  # the directory is made again here, the fixture is proven to be there afterwards, and it is proven
  # to exit non-zero - a fixture whose creation silently failed would otherwise leave the case
  # asserting nothing while passing, which is the absent-value-reads-as-settled shape this whole
  # change is about.
  zc6dir="$tmp/zc6"; mkdir -p "$zc6dir"
  printf '#!/usr/bin/env bash\nexit 9\n' > "$zc6dir/stale_gate.sh"
  if [ ! -s "$zc6dir/stale_gate.sh" ]; then
    failn=$((failn+1)); echo "FAIL  zc6 the fixture could not be created, so the case would have asserted nothing"
  elif bash "$zc6dir/stale_gate.sh" --fallback-decide failure >/dev/null 2>&1; then
    failn=$((failn+1)); echo "FAIL  zc6 the fixture did not exit non-zero, so it does not stand in for a rejected flag"
  elif [ "$(fallback_step_decision "$zc6dir/stale_gate.sh" failure)" = ERROR ]; then
    pass=$((pass+1)); echo "PASS  zc6 a script too old to know the flag is ERROR, not a skip"
  else
    failn=$((failn+1)); echo "FAIL  zc6 a rejected flag read as a decision that could be made"
  fi
  # zc7 is the plumbing only: the step's path reaches the function and a genuine death still
  # publishes through it. The cancelled outcome belongs to zc1 alone, so a mutant that removes the
  # cancellation guard kills exactly one case and the two behaviours stay distinguishable.
  if [ "$(fallback_step_decision "${BASH_SOURCE[0]}" failure)" = PUBLISH ]; then pass=$((pass+1)); echo "PASS  zc7 the step decision reaches the function and publishes a genuine death"
  else failn=$((failn+1)); echo "FAIL  zc7 the step decision did not reach the function"; fi
  wf="${BASH_SOURCE[0]%/*}/../.github/workflows/merge-gate.yml"
  # Mutants that edit the WORKFLOW, for the cases below that read it directly. The claim in each is
  # about a job a later edit could change, so the proof has to be an edit to that job and not to the
  # rule that reads it.
  case "$MUTANT" in
    wf_always_step)
      awk '/^    steps:$/ && !done {print; print "      - name: Conclude the run whatever the gate said"; print "        if: always()"; print "        run: echo concluded"; done=1; next} {print}' "$wf" > "${TMPDIR:-/tmp}/wf_always_step.yml"
      wf="${TMPDIR:-/tmp}/wf_always_step.yml" ;;
    wf_dispatch_not_on_rerun)
      sed "s/^    if: (github.event_name == 'issue_comment' && github.event.issue.pull_request) || github.event_name == 'workflow_dispatch'$/    if: github.event_name == 'issue_comment' \&\& github.event.issue.pull_request/" "$wf" > "${TMPDIR:-/tmp}/wf_dispatch.yml"
      wf="${TMPDIR:-/tmp}/wf_dispatch.yml" ;;
  esac
  # zc4 used to pin the publishing fallback's if: - the step that concluded the check when the job
  # died before publishing. That step is retired with the API publisher: the check IS the job's
  # conclusion now, so a step that runs after a red gate is a step that can mask it. The property
  # that survives is the absence of any such step in the gate job, asserted against always(),
  # failure() and cancelled(), which are the three ways a step runs when the gate did not succeed.
  gjob_wf=$(job_block "$wf" gate)
  zc4=$(printf '%s\n' "$gjob_wf" | sed 's/#.*//' | grep -E '^[[:space:]]*(-[[:space:]]+)?if:.*(always\(\)|failure\(\)|cancelled\(\))' | head -3)
  if [ -z "$zc4" ]; then
    pass=$((pass+1)); echo "PASS  zc4 the gate job has no step that runs when the gate did not succeed"
  else
    failn=$((failn+1)); echo "FAIL  zc4 a step in the gate job runs regardless of the gate's decision (${zc4})"
  fi
  # zc11: the dispatch entry point has its own concluding step. Measured 2026-12-25: gate-dispatch
  # runs the gate step and nothing after it, so a dispatch whose gate step exits 1 (or whose script
  # cannot be read) left the verdict-lanes check it had just created at in_progress forever. A
  # check-run created and never concluded is worse than one that concludes red. The step is asserted
  # separately from zc4 because zc4's awk stops at the first step of that name - the gate job's - and
  # would pass with the dispatch step missing entirely.
  # zc11 used to read the gate-dispatch job, which this change retires: a workflow_dispatch run is
  # attached to the default branch, so it cannot carry the row at the head. workflow_dispatch now
  # lands on verdict-rerun-on-comment, and the properties that matter there are that it runs on the
  # dispatch event, that it takes the head and the number from the inputs and not from a body, and
  # that a head with no pull_request run is red rather than silent.
  zc11=$(awk '/^  verdict-rerun-on-comment:/{f=1;next} f&&/^  [a-zA-Z0-9_-]+:$/{exit} f{print}' "$wf")
  if grep -q "github.event_name == 'workflow_dispatch'" <<<"$zc11" \
     && grep -qF 'INPUT_HEAD: ${{ inputs.head }}' <<<"$zc11" \
     && grep -qF 'INPUT_PR: ${{ inputs.pr }}' <<<"$zc11" \
     && grep -q 'no pull_request run of merge-gate.yml exists at \$head' <<<"$zc11" \
     && grep -q '^            exit 1' <<<"$zc11"; then
    pass=$((pass+1)); echo "PASS  zc11 the dispatch entry point re-runs the gate at the head its input names, and a head with no run is red"
  else
    failn=$((failn+1)); echo "FAIL  zc11 the dispatch entry point does not re-run the gate at the head its input names (job missing, or the head, the number, or the red is not there)"
  fi
  # zc10: merge-gate must NOT cancel its own superseded runs. A cancelled run leaves a cancelled
  # check suite, and a verdict published later joins that suite instead of a live one; GitHub does
  # not count a check inside a cancelled suite when it evaluates a required context. Measured
  # 2026-12-22 at c253af49 (#2089): merge-gate run cancelled 12:52:43, verdict-lanes POSTed at
  # 13:16:48 into that suite, merge refused three times with "Required status check verdict-lanes is
  # expected" while the check was green at the right head. At 64f7bbe8 (#2088) the same POST landed
  # in a suite that concluded success, and that pull request merged first time. ci.yml keeps
  # cancelling on purpose: its runs are the expensive ones and its contexts were green in a
  # successful suite at both heads examined. The asymmetry is the rule, not an oversight.
  zc10=$(awk '/^concurrency:/{f=1} f{print} /^jobs:/{exit}' "$wf")
  # Anchored to the LINE SHAPE, not to the string. A bare grep for `cancel-in-progress: false` is
  # satisfied by any comment that quotes it, and this block now carries prose about exactly that
  # literal - measured: strip the real configuration lines out of the block and the bare greps still
  # found both strings in the commentary. `-x` matches a whole line and the leading two spaces
  # exclude a `#` comment, so the assertion can only be met by the configuration itself. The group
  # line is anchored the same way, at the start of the line and ending in the event-name expression.
  if printf '%s' "$zc10" | grep -qxE '  cancel-in-progress: false' && printf '%s' "$zc10" | grep -qE '^  group: merge-gate-.*\{\{ github\.event_name \}\}$'; then
    pass=$((pass+1)); echo "PASS  zc10 merge-gate does not cancel its own superseded runs, so a verdict keeps a live suite to land in"
  else
    failn=$((failn+1)); echo "FAIL  zc10 merge-gate cancels its own runs, which leaves the verdict a cancelled suite to attach to (block: '$(printf '%s' "$zc10" | tr '\n' ' ')')"
  # zc8 used to live here: it asserted `cancel-in-progress: true` with the event name in the
  # group, from the 2026-12-10 measurement of run 48474726832, where a verdict comment cancelled
  # the in-flight pull_request run 7s in. That measurement's actual failure - a comment run
  # cancelling a push run - is closed by the event name being in the group, which is still there.
  # What it did not foresee is 2026-12-22 at c253af49: a cancelled suite that a verdict later
  # joins leaves a required context that never resolves. zc10 below pins the policy that
  # supersedes it. Do not re-add a `true` assertion here without re-reading both.
  fi
  # zpub1: the summary and the exit code must come from ONE gate run. The old code called
  # judge_head twice, so the two halves could describe different runs and each run paid the API cost
  # twice. The counter is a file the stub appends to, not a text comparison: asserting that the text
  # matches would pass on two calls that happened to agree, which is exactly the case that hides the
  # bug. The stub also returns a distinctive status and body, so the rc and the summary are shown to
  # have come from the same invocation.
  pubdir=$(mktemp -d); pubcalls="$pubdir/calls"; pubsum="$pubdir/summary"
  : > "$pubcalls"; : > "$pubsum"
  pout=$( ( judge_head() { printf '%s\n' "STUB JUDGE OUTPUT"; printf '%s\n' "call" >> "$pubcalls"; return 2; }
            GITHUB_STEP_SUMMARY="$pubsum" publish_run "$pubdir" 42 "deadbeef" ) 2>&1 )
  prc=$?
  pn=$(wc -l < "$pubcalls" | tr -d ' ')
  if [ "$pn" = 1 ] && [ "$prc" = 2 ] && grep -q 'STUB JUDGE OUTPUT' "$pubsum" && grep -q 'deadbeef' "$pubsum" && ! grep -q 'command not found' "$pubsum"; then
    pass=$((pass+1)); echo "PASS  zpub1 the summary and the exit code come from one gate run"
  else
    failn=$((failn+1)); echo "FAIL  zpub1 judge_head ran $pn time(s) with status $prc; the summary must come from the run that set the status"
  fi
  rm -rf "$pubdir"
  # zn1-zn3: api() performs the retry net_call.sh's header promises. 175 is what net_call returns when a
  # call was killed with no output AND was declared --retry-safe, which api() declares on every call
  # because all 18 call sites are reads. Without the retry the gate refuses on a first silent death -
  # the exact shape the wrapper was added for on 22 Dec. The fake below is the case's own NET_CALL, not
  # the network: it counts its attempts in a file, so "retried exactly once" is measured rather than
  # inferred from the text.
  zncount="$tmp/zn_attempts"; znmode=none
  zn_net_call() { local n; n=$(cat "$zncount" 2>/dev/null || echo 0); n=$((n+1)); printf '%s' "$n" > "$zncount"
    case "$znmode" in
      once)  if [ "$n" = 1 ]; then return 175; fi; printf '%s' '{"second":"answer"}'; return 0 ;;
      twice) return 175 ;;
      fail)  return 3 ;;
      *)     return 0 ;;
    esac; }
  zn_saved="$NET_CALL"; NET_CALL=zn_net_call
  znmode=once; : > "$zncount"
  zno=$(api https://api.github.com/repos/o/r/pulls/1 2>"$tmp/zn_err1"); znrc=$?; znn=$(cat "$zncount")
  if [ "$znrc" = 0 ] && [ "$zno" = '{"second":"answer"}' ] && [ "$znn" = 2 ] && grep -q '^RETRY: gate api o/r/pulls/1 ' "$tmp/zn_err1"; then
    pass=$((pass+1)); echo "PASS  zn1 a call killed with no output is retried once, the second answer is used, and the retry is named in the output"
  else
    failn=$((failn+1)); echo "FAIL  zn1 a 175 was not retried once (exit $znrc, $znn attempt(s), body '${zno}'): a killed call refuses instead of retrying"
  fi
  znmode=twice; : > "$zncount"
  zno=$(api https://api.github.com/repos/o/r/pulls/2 2>"$tmp/zn_err2"); znrc=$?; znn=$(cat "$zncount")
  if [ "$znrc" = 175 ] && [ "$znn" = 2 ] && grep -q 'REFUSED: gate api o/r/pulls/2 was killed twice' "$tmp/zn_err2"; then
    pass=$((pass+1)); echo "PASS  zn2 a call killed twice is refused, says it was killed twice, and is not attempted a third time"
  else
    failn=$((failn+1)); echo "FAIL  zn2 a second 175 was not refused by name (exit $znrc, $znn attempt(s)): $(head -1 "$tmp/zn_err2")"
  fi
  znmode=fail; : > "$zncount"
  zno=$(api https://api.github.com/repos/o/r/pulls/3 2>"$tmp/zn_err3"); znrc=$?; znn=$(cat "$zncount")
  if [ "$znrc" = 3 ] && [ "$znn" = 1 ] && ! grep -q 'RETRY' "$tmp/zn_err3"; then
    pass=$((pass+1)); echo "PASS  zn3 only 175 is retried: a call that failed with its child's own code is not repeated"
  else
    failn=$((failn+1)); echo "FAIL  zn3 a non-175 failure was retried (exit $znrc, $znn attempt(s)): a retry the wrapper did not declare is a repeated write"
  fi
  NET_CALL="$zn_saved"
  # znet1 and znet2. The marker is read BEFORE znet2 fires the shim, or the control's own write would
  # answer for the suite. The count is printed with the routes that wrote it, so a run that did reach the
  # network says which way it went rather than only that something happened.
  local netcalls netrc
  netcalls=$(sort "$netmark" 2>/dev/null | uniq -c | tr -s ' ' | tr '\n' ' ')
  : > "$netmark"
  netrc=0
  "$netdir/net_call" >/dev/null 2>&1 || netrc=$?
  if [ "$netrc" = 99 ] && [ -s "$netmark" ]; then
    pass=$((pass+1)); echo "PASS  znet2 the network shim fires when it is called, so znet1 cannot pass by being inert"
  else
    failn=$((failn+1)); echo "FAIL  znet2 the network shim did not fire (exit $netrc), so a silent marker proves nothing about znet1"
  fi
  NET_CALL="$NET_CALL_REAL"; PATH="$PATH_REAL"
  rm -rf "$netdir"
  if [ -z "$netcalls" ]; then
    pass=$((pass+1)); echo "PASS  znet1 no case reached the network: NET_CALL and curl were shims for the whole run and neither was called"
  else
    failn=$((failn+1)); echo "FAIL  znet1 the self-test reached the network ($netcalls): a case is not stubbing api(), and a suite that makes live calls is one that gets read as green when it is only flaky"
  fi
  # A superseded verdict cannot refuse a head on a field the gate says it no longer counts.
  #
  # These six cases read the winning verdicts, so they redden under every mutant that changes which
  # verdict wins or how a name is validated - and each of those lines names them, because that is
  # where the blast radius belongs: producer_from_any_head (four of the six), no_lane_registry,
  # producer_any_registered, no_lane_canon_fold and order_by_created. None of them is in
  # mutant_red_baseline.txt: every red they produce is the rule they are about. The code
  # lane posted a GO naming an unregistered producer, corrected it at the same head, and the gate
  # named the correction the winner - "so this GO approves nothing and its PRODUCED BY is not
  # subtracted from anyone" - and then refused the head on the superseded name anyway.
  supd=$(mktemp -d)
  jq -n --arg h "$head" '{head:$h, files:["lib/x.dart"]}' > "$supd/pr.json"
  # Every required context, from the harness's own list - not the list minus Harness suites. A case
  # that is about who may name a producer must not also be about which contexts a head carries: with
  # the harness's context missing, `harness_always_required` - a rule about a context these cases
  # never mention - reddened zsup1, zsup4 and zsup5, and a red that comes from somewhere else is a
  # red that has to be declared on a line it does not belong to.
  jq -nc --argjson names "$(printf '%s\n' "${CH[@]}" | jq -R . | jq -s .)" '$names|map({name:.,status:"completed",conclusion:"success",app:"github-actions"})' > "$supd/checks.json"
  # The fixture carries the harness's own comment shape - id, at, up, author, body - because the
  # verdict scan orders by (at, up) and a fixture without them is not a verdict at all.
  svcm() { jq -nc --arg h "$head" --arg l "$3" --arg p "$4" --arg v "${5:-GO}" --argjson i "$1" --argjson at "$2" '{id:$i, at:$at, up:$at, author:"delwaqtyapp", body:("HEAD: "+$h+"\nVERDICT: "+$v+"\nAPPROVED BY: "+$l+"\nPRODUCED BY: "+$p)}'; }
  jq -n --argjson a "$(svcm 100 1 'code reviewer' 'POS lane')" --argjson b "$(svcm 101 2 'code reviewer' 'cashier-lane')" --argjson c "$(svcm 102 3 'security reviewer' 'cashier-lane')" '[$a,$b,$c]' > "$supd/comments.json"
  # WHY a case failed, not only that it did. These checks used to print the first "REFUSED: PRODUCED
  # BY" line and nothing else, so a refusal for any other reason - a missing context, a PENDING
  # check, a HOLD - printed "(exit 2): " and stopped, and the reader of a sweep log had to guess.
  # The same defect as a nightly that fails into a log nobody opens, one layer down.
  why() {
    local w
    w=$(printf '%s\n' "$1" | grep -E '^(REFUSED|PENDING|MISSING|NOT MERGEABLE|NO VERDICT)' | head -1)
    [ -n "$w" ] || w=$(printf '%s\n' "$1" | grep -v '^[[:space:]]*$' | tail -1)
    printf '%s' "$w"
  }
  supo=$( judge_head "$supd" "" "" "" 2>&1 ); suprc=$?
  if [ "$suprc" = 0 ] && ! grep -qF 'REFUSED: PRODUCED BY' <<<"$supo"; then
    pass=$((pass+1)); echo "PASS  zsup1 a superseded verdict naming an unregistered producer does not refuse the head"
  else
    failn=$((failn+1)); echo "FAIL  zsup1 superseded producer refused the head (exit $suprc): $(why "$supo")"
  fi
  jq -n --argjson a "$(svcm 100 1 'code reviewer' 'POS lane')" --argjson c "$(svcm 102 3 'security reviewer' 'cashier-lane')" '[$a,$c]' > "$supd/comments.json"
  supo=$( judge_head "$supd" "" "" "" 2>&1 ); suprc=$?
  if [ "$suprc" = 2 ] && grep -qF "REFUSED: PRODUCED BY names 'POS lane'" <<<"$supo"; then
    pass=$((pass+1)); echo "PASS  zsup2 the control: a live verdict naming an unregistered producer still refuses"
  else
    failn=$((failn+1)); echo "FAIL  zsup2 the control did not refuse (exit $suprc)"
  fi
  # The withdrawal shape: a lane GOes with a mistyped producer and withdraws with a NO-GO naming the
  # corrected one. Every verdict at the head has to enter the grouping, or the older GO wins by
  # default and the head is refused on the name the lane already corrected.
  jq -n --argjson a "$(svcm 100 1 'code reviewer' 'POS lane')" --argjson d "$(svcm 105 2 'code reviewer' 'cashier-lane' NO-GO)" --argjson c "$(svcm 102 3 'security reviewer' 'cashier-lane')" '[$a,$d,$c]' > "$supd/comments.json"
  supo=$( judge_head "$supd" "" "" "" 2>&1 ); suprc=$?
  if [ "$suprc" = 2 ] && ! grep -qF 'REFUSED: PRODUCED BY' <<<"$supo" && grep -qF 'REFUSED: a lane posted VERDICT: NO-GO' <<<"$supo"; then
    pass=$((pass+1)); echo "PASS  zsup3 a withdrawal naming the corrected producer does not revive the superseded one"
  else
    failn=$((failn+1)); echo "FAIL  zsup3 the withdrawal revived the old producer (exit $suprc): $(why "$supo")"
  fi
  rm -rf "$supd"

  # A correction made by EDITING a verdict, not by posting another. The winner is newer() on
  # (at, up) with the id breaking a tie, so the edited comment - older id, later updated_at - wins.
  # A reader that ordered by id picked the older text and refused the head on the producer the lane
  # had already corrected: the stuck head, reachable by editing instead of re-posting.
  ed=$(mktemp -d)
  jq -n --arg h "$head" '{head:$h, files:["lib/x.dart"]}' > "$ed/pr.json"
  # The same list as the block above, and for the same reason. This fixture kept the short one, so
  # zsup4 and zsup5 - the only two cases that use it - were still red under harness_always_required
  # after the first three were fixed: the rule was not about them, their head simply had no Harness
  # suites run on a night the harness was required.
  jq -nc --argjson names "$(printf '%s\n' "${CH[@]}" | jq -R . | jq -s .)" '$names|map({name:.,status:"completed",conclusion:"success",app:"github-actions"})' > "$ed/checks.json"
  edcm() { jq -nc --arg h "$head" --arg l "$3" --arg p "$4" --argjson i "$1" --argjson at "$2" --argjson up "$5" '{id:$i, at:$at, up:$up, author:"delwaqtyapp", body:("HEAD: "+$h+"\nVERDICT: GO\nAPPROVED BY: "+$l+"\nPRODUCED BY: "+$p)}'; }
  jq -n --argjson a "$(edcm 100 1 'code reviewer' 'cashier-lane' 9)" --argjson b "$(edcm 101 2 'code reviewer' 'POS lane' 2)" '[$a,$b]' > "$ed/comments.json"
  edo=$( judge_head "$ed" "" "" "" 2>&1 ); edrc=$?
  if [ "$edrc" = 0 ] && ! grep -qF 'REFUSED: PRODUCED BY' <<<"$edo"; then
    pass=$((pass+1)); echo "PASS  zsup4 a correction made by editing a verdict is the winner, not the id"
  else
    failn=$((failn+1)); echo "FAIL  zsup4 the edited correction lost to the newer id (exit $edrc): $(why "$edo")"
  fi
  # One lane spelling itself two ways at one head is one lane. The gate keys on lane_canon, which
  # folds "Delwaqty CI" and "ci lane" together; a reader that only lowercases sees two lanes, keeps
  # the withdrawn producer alive and refuses the head on it.
  jq -n --argjson a "$(edcm 100 1 'ci lane' 'POS lane' 1)" --argjson b "$(edcm 101 2 'Delwaqty CI' 'cashier-lane' 2)" '[$a,$b]' > "$ed/comments.json"
  edo=$( judge_head "$ed" "" "" "" 2>&1 ); edrc=$?
  if [ "$edrc" = 0 ] && ! grep -qF 'REFUSED: PRODUCED BY' <<<"$edo"; then
    pass=$((pass+1)); echo "PASS  zsup5 one lane under two spellings is one lane, so the withdrawn producer does not return"
  else
    failn=$((failn+1)); echo "FAIL  zsup5 two spellings were read as two lanes (exit $edrc): $(why "$edo")"
  fi
  rm -rf "$ed"

  echo "self-test: $pass passed, $failn failed"
  [ "$failn" = 0 ]
}

# --- mutation driver ----------------------------------------------------------
# --- why the red set is named on the lines and not asserted exactly ---------------------------------
# Every mutate line names every case that mutant reddens, and tool/mutant_red_baseline.txt records the
# ones a line does not name. The assertion stays deliberately loose: a case that reddens under a rule
# it does not name is not a defect, it is a rule that is load-bearing for a case nobody attributed to
# it, and an exact red set would fail on every legitimate change to a case's blast radius. A test that
# cries wolf gets its assertion loosened by whoever is in a hurry, which is the documented history of
# the 694-entry allowlist. So the run fails on four things and only these four:
#   (a) a case the line names is not red      - the rule is not what holds that case;
#   (b) the red set is empty                  - the mutant disabled nothing;
#   (c) a red neither the line nor the baseline claims - a rule became load-bearing somewhere nobody
#       is looking, and the next edit can narrow that case without a red anywhere;
#   (d) a baseline entry that has stopped reddening - so the baseline can only shrink without someone
#       editing it deliberately. (d) is what makes this a ratchet rather than a record: a stale entry
#       is a failure, not a note, so the file cannot drift into a list of things that used to be true.
# A red that is genuinely incidental goes in the baseline rather than being named on a line, because a
# line naming a case it does not hold teaches the next reader that the line is approximate.
#
# What this does not do: it does not make a line's claim true. A mutant that reddens eight cases
# because it disables one rule still says nothing about which of them would notice the rule changing.
mutations() {
  local rc=0 named=0 empty=0 unclaimed=0 stale=0
  local baseline_file
  baseline_file="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/mutant_red_baseline.txt"
  # baseline_for <mutant> -> the cases that mutant reddens without its line naming them, one per line.
  # A missing file is an empty baseline rather than a refusal: the baseline is the escape hatch, and a
  # tree that has never needed one is not broken. A malformed line is not read as a claim about a case
  # either - the driver's own output is what names it, below.
  baseline_for() {
    [ -r "$baseline_file" ] || return 0
    awk -v m="$1" '
      { sub(/#.*/, "") }
      { gsub(/^[ \t]+|[ \t]+$/, "") }
      $0 == "" { next }
      $1 == m && $2 != "" { print $2 }
    ' "$baseline_file" | sort -u
  }
  mutate() {
    local m=$1; shift
    local out reds want red_names base r claimed
    # Re-exec instead of calling self_test in process. A rule that is read at startup - the required
    # context list is one - has already been read by the time this function runs, so an in-process
    # mutant sets a variable that nothing will read again and the case stays green. That made a
    # registration print BAD while the same mutant, run as its own process, killed its case. The
    # runner must exercise the script the way it is invoked.
    # The mutant travels on the command line, so the child provably inherits nothing: there is no
    # environment variable for a caller to set and none for the harness to leak into the baseline.
    # The other side of that: MUTANT is a plain shell variable here, not exported, so a mutant no
    # longer propagates to a child process at all. Nothing depends on that today - the only child
    # that is the real gate is zc7, which asserts PUBLISH for a genuine death and reads the same
    # either way, and the rest are fixtures - but a case that spawns the gate expecting a mutant to
    # apply will get a clean child and pass for the wrong reason. If such a case is ever written, it
    # passes --mutant itself rather than relying on the environment.
    out=$(env -u MUTANT INSTINCT_MUTANT="$m" "$0" --self-test --mutant="$m" 2>&1)
    reds=$(printf '%s\n' "$out" | grep -c '^FAIL')
    # The red set as NAMES, from the child's own "FAIL  <name> <description>" lines. The count is kept
    # because a reader asks "how many" first, but every test below is on the names: a count can only
    # say that something went red.
    red_names=$(printf '%s\n' "$out" | awk '$1=="FAIL" && NF>=2 {print $2}' | sort -u)
    echo "=== MUTANT $m -> $reds case(s) red: $(printf '%s' "$red_names" | tr '\n' ' ')"
    printf '%s\n' "$out" | grep -E '^(FAIL|self-test)'
    for want in "$@"; do
      if red_for "$out" "$want"; then echo "    OK: case $want went red without the rule"
      else echo "    BAD: case $want stayed green without the rule - the test proves nothing"; rc=1; named=$((named+1)); fi
    done
    [ "$reds" = 0 ] && { echo "    BAD: nothing went red at all"; rc=1; empty=$((empty+1)); }
    base=$(baseline_for "$m")
    # (c) a red nobody claims. The message names the two ways to claim it, because the failure is
    # about a decision (is this rule load-bearing for that case?) rather than a mistake to correct.
    while IFS= read -r r; do
      [ -n "$r" ] || continue
      claimed=0
      for want in "$@"; do [ "$want" = "$r" ] && claimed=1; done
      if [ "$claimed" = 0 ] && grep -qxF -- "$r" <<<"$base"; then claimed=1; fi
      if [ "$claimed" = 0 ]; then
        echo "    BAD: case $r went red and neither the $m line nor the baseline claims it - name it on the $m line, or record '$m $r' in tool/mutant_red_baseline.txt"
        rc=1; unclaimed=$((unclaimed+1))
      fi
    done <<<"$red_names"
    # (d) a baseline entry that has stopped reddening. This is the half that makes the file a ratchet:
    # an entry that no longer reproduces is deleted in the change that removed the red, so the list
    # cannot become a record of what used to be true.
    while IFS= read -r r; do
      [ -n "$r" ] || continue
      if ! grep -qxF -- "$r" <<<"$red_names"; then
        echo "    BAD: baseline entry '$m $r' no longer reddens - delete it; an entry that cannot be reproduced records what used to be true, not what is"
        rc=1; stale=$((stale+1))
      fi
    done <<<"$base"
  }
  mutate no_security h i l
  mutate no_carry carry1 carry2 carry3 carry4 carry5 carry6 carry7
  mutate carry_ancestor_always ce3 ce4 ce5
  mutate no_inherited_mutant_guard zm5
  mutate no_api_retry zn1 zn2
  mutate cancelled_supersede_blind cr5
  mutate queued_reads_as_missing cq1
  mutate no_lane_registry z4 zpg4 zsup2
  mutate naive_lane_registry zal2 zal4 zdb
  mutate no_sticky_hold d g t v w zal6 zpb zpe zpf zpf2 zhold1 zhold2 zhold5 zhold6 zhold7 zhold8 zhold11 zhold12
  mutate no_money_paths a carry5 h i j l q rr1 rr5 rr6 z z2 z3 zal zh zp1 zp2 zpa zq zr
  mutate no_rule_file_money rr1 rr5 rr6
  # one_run_per_context restores the old reader: one run per name, newest completed_at, no count. cr1
  # and cr3 are the cases that can only pass when every run is read; cr2 and cr4 stay green either way,
  # which is the control that the mutant is not simply breaking the loop.
  mutate one_run_per_context cr1 cr3
  # zc1 alone: removing the cancellation guard must publish on a superseded run and leave zc2 (a
  # genuine death still concludes the check) green. If one mutant killed both, the two behaviours
  # would not be distinguished and the fix would be decoration.
  mutate no_cancelled_guard zc1
  # ERROR read as SKIP: the two cases that exist because a missing script and a rejected flag are a
  # run that died, not a run with nothing to do. zc7 stays green, which is what separates "could not
  # decide" from "decided".
  mutate error_reads_as_skip zc5 zc6
  # zpub1 alone: a second judge_head call is the defect, and the case counts calls rather than
  # comparing text.
  mutate double_judge_run zpub1
  mutate no_rpc_rule n
  mutate no_staleness u
  mutate no_master_revert u2 u3 u4 u5 rp2 rp2c rp3 rp4 rp5 rp6 rp7 rp8 rp9 rp10 rp11 rp12 rp13 rp14 rp15 rp16 rp17 rp18
  # no_restore_route switches the route off at its last step, so the reasons rp3-rp13 assert are
  # still printed and only the cases that clear go red: rp1, and rp23, which clears on a manifest
  # that lists more than the refusal names. A mutant that also silenced the reasons would redden
  # thirteen cases for one rule and prove nothing about the route.
  mutate no_path_quote rp17
  mutate workflow_path_substring rp18
  mutate no_restore_route rp1 rp23
  # producer_is_approver re-adds the rule the CI team's read caught: a GO whose PRODUCED BY is a real
  # lane clearing the refusal. rp14 is the case that rule breaks. rp15 reddens with it and is named
  # here rather than left to the baseline: with the producer branch back, its PRODUCED BY (ci lane)
  # clears the route, the head walks on to gate(), and it is refused there for the approver instead -
  # exit 2 with the wrong sentence, which is a red. Two cases, one rule.
  mutate producer_is_approver rp14 rp15 rp17
  mutate swallow_revert_read_failure ucap4 v10 v11 v12 v16 v17 v3 v4 v6
  mutate first_parent_blind v13 v14 v16 v17
  mutate no_revert_retry v9
  mutate no_revert_cap ucap4 v10
  mutate merge_parents_blind v14 v18 v5
  mutate merge_absent_skips_parents v18
  mutate merge_always_revert v15 v17 v19
  mutate retry_server_errors v11
  mutate raw_producer_compare zd zf zob zph
  mutate producer_from_any_head f zg zsup1 zsup3 zsup4 zsup5
  mutate strict_head zi zj zk zm zpf3
  mutate normed_hold_lane zal5 zl
  mutate no_cr_strip zn znb zo zpf3
  # zo is NOT on this line, and it cannot be: it asserts only the exit code, and the gate derives its
  # lane set from field_of(), which trims the CR itself - so no mutant of canon_set can change zo's
  # outcome. Measured 2026-12-21 at 9ed01109 with zo's expectation replaced by the literal "ci lane":
  # the child still printed "PASS  zo ... (exit 0)" under no_cr_producer_strip. zob is the case that
  # holds the strip, because it asserts canon_set's own output rather than asking the gate. zo's own
  # subject - a CRLF PRODUCED BY must not read as two lanes - is therefore asserted by nothing yet.
  # zo IS named on the no_cr_strip line above, because the sweep measured it red there, and the third
  # condition leaves no room to say otherwise: a red is named on its line or recorded in the baseline.
  # Which of the two is a question about cause, not about strength: a red is named when the line's own
  # rule causes it, and recorded in the baseline when the cause is the container the rule sits inside
  # - restore_refusal() under revert_refusal() is the one that has needed it. What that line
  # claims is the red set, not zo's subject: zo reddens under no_cr_strip on the APPROVED BY half -
  # the security lane's GO keeps its CR and the gate refuses - so naming it there does not make zo's
  # own subject held, and nobody should read it as though it did.
  mutate no_cr_producer_strip zob
  # The rules the registry work added on 2026-12-10: an approver must be a registered lane, the
  # producer and the approver are keyed the same way, and the workflow that runs the gate is
  # anchored to the base commit.
  mutate no_approver_registry zp zs zhold4
  mutate no_lane_canon_fold zal zal2 zal3 zal4 zal5 zal6 zp7 zp9 zr zsup5
  mutate no_lane_alias zal zal2 zal3 zal4 zal5 zal6
  mutate no_producer_canon zh zp1 zp2 zp9 zpa zq zr zhold12
  mutate no_union_subtract zh zp1 zp2 zp9 zpa zhold12
  mutate composite_approver zp5 zp7
  mutate no_missing_producer zp8 zph
  mutate no_disagreement_refusal zp9
  mutate no_supersede zpd
  mutate global_supersede zpc
  mutate prefix_hold_lane g zpf zhold1
  mutate no_headless_nogo zpg
  mutate order_by_created zpg3 zsup4
  mutate producer_any_registered zsup2 zpg4
  mutate hold_raw_reader zpf2 zpf3 zhold3 zhold9 zhold10
  mutate no_hold_lane_registry zhold2 zhold8
  mutate no_hold_id_answer zhold3 zhold9 zhold10
  mutate hold_id_no_producer zhold11
  mutate hold_id_producer zhold12
  mutate hold_id_raw_reader zhold6
  mutate raw_producer_field zph
  mutate no_marker_strict zmk
  mutate no_harness_required zctx2 zctx6 zctx7 zctx7b
  mutate harness_always_required zctx7
  mutate baseline_ignored zctx2
  mutate baseline_missing_ok zctx4
  mutate self_written_required zctx1
  mutate no_anchoring zab zac zad zae zaf zag zah zai zaj zapi1 zapi2 zapi3 zapi4 zapi5 zapi6 zapi7 zapi8 zapi9 zapi10 zapi11 zapi12 zapi13 zapi14 zapi15 zapi16 zapi17 zapi18 zapi19 zapi20 zapi21 zapi22 zapi23 zapi24 zapi25
  mutate anchor_renamed_job zaa zaa2
  mutate anchor_underived_conclusion zaa zaa2
  mutate wf_always_step zc4
  mutate wf_dispatch_not_on_rerun zc11
  mutate verdict_field_order zfo
  # WHICH condition fired, and how many of each. Four different failures set the same exit code, and
  # the old closing line named one of them - "A RULE HAS NO RED CASE" - for all four. On 1 Jan 2027 a
  # sweep failed with fifteen unclaimed reds and printed that sentence, which was not true of any of
  # them, while the individual BAD lines a screen above said what was. The summary is the line a
  # reader quotes, so it has to be the line that identifies the state: four counts, printed whether
  # they are zero or not, so a reader can tell "nothing went red" from "something went red unclaimed".
  if [ "$rc" = 0 ]; then
    echo "mutations: every rule has a red case ($named named-case green(s), $empty empty red set(s), $unclaimed unclaimed red(s), $stale stale baseline entr(ies))"
  else
    echo "mutations: FAILED - $named case(s) a line names stayed green, $empty mutant(s) reddened nothing, $unclaimed unclaimed red(s), $stale stale baseline entr(ies)"
  fi
  return $rc
}

# --- live mode ---------------------------------------------------------------
# Reads the API and writes the same three fixture files the self-test writes, so the code that
# runs in CI is the code the cases exercise.
# THE HEARTBEAT LIVES HERE, and this is the only place it can: one gate run is 22 API calls
# behind a single `bash tool/merge_gate.sh`, so a wrapper around merge_pr.sh would announce the
# gate and then say nothing for exactly as long as the gate says nothing. On 2026-12-22 that was
# 100 seconds, killed, with no evidence of which call it was in.
#
# net_call.sh prints the label before the call blocks, so a kill leaves the last line as the
# endpoint it died on. Every call through here is a read - the gate decides, it does not write -
# so they are all declared retry-safe: killed with no output, the call can be repeated at once.
#
# THAT FLAG IS A PROPERTY OF THE CALL SITES, NOT OF api(). It is true today because all 18
# invocations of api() in this file are reads - grepped for -X POST/PATCH/PUT/DELETE and for
# --data, and there are none. The day a write joins this function, the blanket --retry-safe is
# wrong at that one line: a write that printed nothing may already have been received. Read the
# flag as "every call through here is a read", and change it the day that stops being true.
#
# The child's own exit code and both streams pass through unchanged, which is what the callers
# below depend on: they branch on curl's exit status and on the HTTP code curl writes, and the
# self-test replaces this function outright (api() { stub_api "$@"; }), which still works because
# the replacement is a plain function and nothing here wraps it a second time.
GATE_API_TIMEOUT="${GATE_API_TIMEOUT:-90}"
NET_CALL="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/net_call.sh"
# THE 175 RETRY, which net_call.sh's header promises and this is the caller for.
# 175 means the call was killed with no output AND it was declared --retry-safe. Retry once, immediately,
# before deferring: in every observed case the first attempt wrote nothing, so repeating it is safe, and
# the retry has always succeeded. A second 175 is a finding to report, not a reason for a third attempt,
# so the refusal below says the call was killed twice rather than leaving the caller to read a bare code
# as a generic failure.
# 175 IS ONE CODE FOR TWO STATES, and the messages are what tell them apart: net_call returns 175 for
# "killed with no output, once, unread", and api() returns the same 175 after the retry for "killed
# twice, refused by name". Both mean the caller must refuse, which is why the code is unchanged - but a
# 175 out of api() is the end of the road, not the first silent death, so nothing above it retries again.
# Only 175 is retried, and net_call emits it only for a call that declared --retry-safe - so a call that
# was not declared cannot be retried here even by accident. The merge POST in merge_pr.sh is exactly that
# case: it is not declared, it gets 174 on a silent death, and it refuses instead of repeating a write.
gate_api_once() { # <label> <curl args...>
  local lbl=$1; shift
  "$NET_CALL" --label "$lbl" --timeout "$GATE_API_TIMEOUT" --retry-safe -- \
    curl -sS -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" "$@"
}
api() {
  local label="${!#}" lbl rc=0
  lbl="gate api ${label##*/repos/}"
  gate_api_once "$lbl" "$@" || rc=$?
  if [ "$MUTANT" = "no_api_retry" ]; then return "$rc"; fi
  if [ "$rc" != 175 ]; then return "$rc"; fi
  echo "RETRY: $lbl was killed with no output on its first attempt (175). Retrying the same call once, immediately: the first attempt wrote nothing, so there is nothing to repeat." >&2
  rc=0
  gate_api_once "$lbl" "$@" || rc=$?
  if [ "$rc" = 175 ]; then
    echo "REFUSED: $lbl was killed twice with no output (175 on both attempts). It was retried once, immediately, and the retry died the same way - a second silent death is a finding to report, not a reason for a third attempt." >&2
  fi
  return "$rc"
}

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
# unreadable, so a large PR refuses rather than passing unchecked. The default is 300, not 100: the
# cost measured at master on 2026-12-11 is 0.20-0.21s per pair of reads, so 600 reads is about two
# minutes serial and roughly 12% of the hourly REST quota - ugly, not dangerous, and no reason to
# refuse a check that would have finished. It stays a guard so a pathological diff cannot run
# unbounded; it is not a rate-limit guard, which is what the old default of 100 assumed.
detect_reverts() {
  local base_url=$1 base=$2 files=$3 path blob enc resp np prev pblob seen=0 cap=${REVERT_FILE_CAP:-300}
  local msha mblob plist psha hit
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
    if [ "$MUTANT" = "first_parent_blind" ] || [ "$np" = 1 ]; then
      prev=$(printf '%s' "$resp" | jq -r '.[0].parents[0].sha // empty')
      if [ -z "$prev" ]; then unread "$path" "the latest commit touching it has no readable parent"; continue; fi
      resp=$(rapi "$base_url/contents/$enc?ref=$prev") || { unread "$path" "the contents request failed"; continue; }
      pblob=$(printf '%s' "$resp" | jq -r 'if type == "object" then (.sha // empty) else empty end' 2>/dev/null)
      if [ -z "$pblob" ]; then
        if printf '%s' "$resp" | jq -e 'type == "object" and .message == "Not Found"' >/dev/null 2>&1; then continue; fi
        unread "$path" "the earlier version could not be read (rate limit, permission or truncated response)"; continue
      fi
      [ "$pblob" != "$blob" ] || printf 'revert\t%s\n' "$path"
      continue
    fi
    # A merge is resolved by comparison, not by a first-parent assumption: the first parent of a merge
    # is not necessarily the version before the change, and assuming it is refused every PR that
    # touched a file whose last change landed through a merge - AGENTS.md was one on 2026-12-11, and no
    # re-run could clear it. Three comparisons settle it: the merge's own tree is the base branch's
    # version now, so a head that carries it changed nothing in this file and restores nothing; a head
    # that carries one parent's version instead is restoring what the merge replaced. The parent
    # comparison has to come with the merge comparison, not instead of it, or an unchanged file on a
    # merge history reads as a revert.
    if [ "$np" -ge 2 ]; then
      msha=$(printf '%s' "$resp" | jq -r '.[0].sha // empty')
      plist=$(printf '%s' "$resp" | jq -r '.[0].parents[].sha // empty')
      [ -n "$msha" ] || { unread "$path" "the merge commit touching it has no readable sha"; continue; }
      resp=$(rapi "$base_url/contents/$enc?ref=$msha") || { unread "$path" "the merge's own version could not be read"; continue; }
      mblob=$(printf '%s' "$resp" | jq -r 'if type == "object" then (.sha // empty) else empty end' 2>/dev/null)
      if [ -z "$mblob" ]; then
        if printf '%s' "$resp" | jq -e 'type == "object" and .message == "Not Found"' >/dev/null 2>&1; then
          # The merge deleted the file, so there is no version of the merge's own to compare. That is
          # not "nothing to check": the parents are then the only versions that exist, and a head
          # carrying one of them restores what the merge deleted, which is exactly the case this
          # check exists for. Skipping the parents here let a deleted file be restored to a parent's
          # content and pass as clean.
          if [ "$MUTANT" = "merge_absent_skips_parents" ]; then continue; fi
          :
        else
          unread "$path" "the merge's own version could not be read (rate limit, permission or truncated response)"; continue
        fi
      elif [ "$mblob" = "$blob" ]; then
        continue
      fi
      # The negative control has to die somewhere too: a detector that refuses every head on a merge
      # history would catch every revert and block every clean change with it. v15 is that control.
      if [ "$MUTANT" = "merge_always_revert" ]; then printf 'revert\t%s\n' "$path"; continue; fi
      hit=0
      while IFS= read -r psha; do
        [ -n "$psha" ] || continue
        resp=$(rapi "$base_url/contents/$enc?ref=$psha") || { unread "$path" "a parent of the merge could not be read, so the version before the change is unknown"; hit=2; break; }
        pblob=$(printf '%s' "$resp" | jq -r 'if type == "object" then (.sha // empty) else empty end' 2>/dev/null)
        if [ -z "$pblob" ]; then
          if printf '%s' "$resp" | jq -e 'type == "object" and .message == "Not Found"' >/dev/null 2>&1; then continue; fi
          unread "$path" "a parent of the merge could not be read, so the version before the change is unknown"; hit=2; break
        fi
        if [ "$MUTANT" != "merge_parents_blind" ] && [ "$pblob" = "$blob" ]; then hit=1; break; fi
      done <<<"$plist"
      if [ "$hit" = 1 ] && printf 'revert\t%s\n' "$path"; then :; fi
      continue
    fi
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
# --- RESTORES-ON-PURPOSE: the one piece of evidence that can clear a revert refusal --------------
# The detector refuses because the pull request's blob equals the blob the base had before the base
# last changed the path. That comparison cannot tell two cases apart: someone undoing the base on
# purpose, and a base whose committed bytes are stale against the base's own tree. The second is not
# hypothetical - on 2026-12-25 regenerating two golden paths at the base head produced bytes the base
# did not have committed, so the branch carried the true render and the detector read it as a revert
# and printed "No verdict can clear this", which left no route at all.
#
# The route below is the evidence that separates the two, and it is deliberately narrow: a block in
# the pull request body naming every refused path, a regeneration run that actually ran at the base
# head and completed, and a lane GO at the head being merged. Anything less leaves the refusal
# absolute, with the sentence it printed before this route existed. The rule stays a rule: a detector
# that warns is a detector that gets ignored, and a silent revert of the base is the class of change
# nobody notices until a defect comes back.
#
# Nothing in the block is trusted as a claim. The body is read in live() from the API's own copy, the
# run id in it is resolved against the API there, and what the gate then judges is a comparison of
# facts it read - the run's head against the base, its status, its conclusion, its workflow - rather
# than text a person wrote. A run the gate cannot resolve is a refusal, not a pass: the route's whole
# value is that the base was rendered, and "probably" is not that.
restore_block() { # <body on stdin> -> the RESTORES-ON-PURPOSE block's own lines
  awk '
    BEGIN { inb = 0 }
    /^[[:space:]]*RESTORES-ON-PURPOSE[[:space:]]*:?[[:space:]]*$/ { inb = 1; next }
    inb == 1 && /^[[:space:]]*$/ { exit }
    inb == 1 { print }'
}

restore_paths() { # <block on stdin> -> one path per line
  awk '
    function emit(s,   n, i, parts, p) {
      n = split(s, parts, /[ ,]+/)
      for (i = 1; i <= n; i++) {
        p = parts[i]; gsub(/[`"*<>]/, "", p)
        if (p ~ /\// && p ~ /^[A-Za-z0-9_.\/-]+$/) print p
      }
    }
    { line = $0
      if (line ~ /^[[:space:]]*[A-Za-z][A-Za-z ]*:/) {
        k = line; sub(/:.*/, "", k); gsub(/^[[:space:]]+|[[:space:]]+$/, "", k); k = toupper(k)
        if (k == "PATHS" || k == "PATH" || k == "FILES") { sub(/^[^:]*:/, "", line); emit(line) }
        next
      }
      sub(/^[[:space:]]*[-*][[:space:]]*/, "", line); emit(line) }'
}

restore_run() { # <block on stdin> -> the run id it names, or nothing
  awk '
    { line = $0
      if (line ~ /^[[:space:]]*[A-Za-z][A-Za-z ]*:/) {
        k = line; sub(/:.*/, "", k); gsub(/^[[:space:]]+|[[:space:]]+$/, "", k); k = toupper(k)
        if (k == "RUN" || k == "RUN ID" || k == "WORKFLOW RUN" || k == "REGENERATION RUN") {
          v = line; sub(/^[^:]*:/, "", v); gsub(/[^0-9]/, "", v)
          if (v != "") { print v; exit }
        }
      } }'
}

# restore_run_files <api base url> <ref> <run id> -> one JSON object.
# Fields: present, path, entries (each a path and its digest), unreadable.
#
# The manifest is tool/restore_paths/<run-id>.txt, and this reads it at the HEAD THE GATE IS JUDGING,
# not from the run's artifact and not from the base. It is committed by the LANE that commits the
# accepted goldens, with the digests copied from the run's artifact - deliberately not by
# golden-regenerate.yml, whose read-only posture is its stated purpose: a workflow that commits is a
# machine that turns any bug into the expected output, and a workflow that commits its own evidence is
# the same machine with a smaller diff. So the route refuses a pull request that restores goldens with
# no manifest, which is pressure on the lane to produce evidence rather than a gap to be waived.
#
# Read at the head, not the base: the lane commits the manifest on the branch under review, so the
# commit that adds it moves the head past the run's head, and that is intended - the manifest does not
# have to sit in the commit the run ran on, it has to be in the tree being merged. Artifact retention
# is 14 days, which is why the artifact is not the record: a route that read it would refuse an older
# pull request for a reason nobody can act on. A manifest that is not at the head is absent, and
# absent refuses.
#
# Format: one line per regenerated file, "<64 hex sha256>  <path>" - the shape `sha256sum` prints, so
# it can be written with the tool that computed the digests. A line with no digest is not a record of
# anything, so it is unreadable here rather than skipped.
#
# What this proves, and what it does not: the digests are sha256 of file content and restore_digests()
# recomputes them at the head, which closes "the manifest describes files that are no longer there" -
# a contributor who edits a golden after the run gets a mismatch instead of a pass. It does not close
# "the lane lied": a manifest committed by the lane is the lane vouching for itself, and the digest
# check is what narrows that to "these exact bytes", not to "that run wrote them".
restore_run_files() {
  local api=$1 ref=$2 run=$3 path body enc decoded drc entries='[]' unread='' present=false
  local line digest file bad='' tab=$'\t'
  path="tool/restore_paths/$run.txt"
  body=$(rapi "$api/contents/$path?ref=$ref" 2>/dev/null) || body=''
  if [ -z "$body" ]; then
    jq -nc --arg p "$path" --arg r "$run" \
      '{present:false, path:$p, entries:[], unreadable:("the manifest for run " + $r + " at " + $p + " could not be read: the request failed")}'
    return 0
  fi
  if ! printf '%s' "$body" | jq -e 'has("content")' >/dev/null 2>&1; then
    # A 404 is the API's answer for "not on that ref", and that is the absent case. Anything else
    # without content is a read that did not answer.
    if printf '%s' "$body" | grep -q '"Not Found"'; then
      jq -nc --arg p "$path" '{present:false, path:$p, entries:[], unreadable:""}'
    else
      jq -nc --arg p "$path" --arg r "$run" \
        '{present:false, path:$p, entries:[], unreadable:("the manifest for run " + $r + " at " + $p + " could not be read: the answer carried no content")}'
    fi
    return 0
  fi
  enc=$(printf '%s' "$body" | jq -r '.encoding // ""' 2>/dev/null)
  if [ "$enc" != "base64" ]; then
    jq -nc --arg p "$path" --arg r "$run" --arg e "$enc" \
      '{present:false, path:$p, entries:[], unreadable:("the manifest for run " + $r + " at " + $p + " could not be read: its encoding is " + (if $e == "" then "not given" else $e end) + ", not base64")}'
    return 0
  fi
  decoded=$(printf '%s' "$body" | jq -r '.content' | tr -d '\n' | base64 -d 2>/dev/null); drc=$?
  if [ "$drc" != 0 ]; then
    jq -nc --arg p "$path" --arg r "$run" \
      '{present:false, path:$p, entries:[], unreadable:("the manifest for run " + $r + " at " + $p + " could not be decoded from base64")}'
    return 0
  fi
  # One line per file. A line that is not "<digest> <path>" with a 64-hex digest makes the whole
  # manifest unreadable: a list of names with a few digests is a record nobody can tell the shape of.
  while IFS= read -r line; do
    line=$(printf '%s' "$line" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
    [ -n "$line" ] || continue
    digest=$(printf '%s' "$line" | awk '{print $1}')
    file=$(printf '%s' "$line" | sed 's/^[^[:space:]][^[:space:]]*[[:space:]][[:space:]]*//; s/^\*//')
    if ! printf '%s' "$digest" | grep -Eq '^[0-9a-f]{64}$'; then
      bad="line \"$line\" carries no sha256 digest"; break
    fi
    if [ -z "$file" ]; then bad="line \"$line\" carries no path"; break; fi
    entries=$(printf '%s' "$entries" | jq -c --arg d "$digest" --arg f "$file" '. + [{digest:$d, path:$f}]')
  done < <(printf '%s\n' "$decoded")
  if [ -n "$bad" ]; then
    jq -nc --arg p "$path" --arg r "$run" --arg b "$bad" \
      '{present:false, path:$p, entries:[], unreadable:("the manifest for run " + $r + " at " + $p + " is not a record of digests: " + $b)}'
    return 0
  fi
  jq -nc --arg p "$path" --argjson e "$entries" '{present:true, path:$p, entries:$e, unreadable:""}'
}

# restore_digests <api base url> <ref> <entries json> -> {mismatch:[], unreadable:[]}
# Recomputes sha256 of each file's content at the head and compares it to the digest the manifest
# recorded. One content read per entry, capped by RESTORE_DIGEST_CAP: past the cap the entries are
# reported unreadable rather than unchecked, because "not checked" and "checked and fine" look the same
# in a pass and that is the defect every other check in this file exists to refuse.
restore_digests() {
  local api=$1 ref=$2 entries=$3 m='[]' u='[]' p want body got drc seen=0 cap=${RESTORE_DIGEST_CAP:-50}
  while IFS=$'\t' read -r p want; do
    [ -n "$p" ] || continue
    seen=$((seen+1))
    if [ "$seen" -gt "$cap" ]; then
      u=$(jq -c --arg p "$p" --argjson c "$cap" '. + [{path:$p, why:("the manifest lists more than " + ($c|tostring) + " files, so its digest was not checked (RESTORE_DIGEST_CAP)")}]' <<<"$u")
      continue
    fi
    body=$(rapi "$api/contents/$p?ref=$ref" 2>/dev/null) || body=''
    if [ -z "$body" ] || ! printf '%s' "$body" | jq -e 'has("content")' >/dev/null 2>&1; then
      u=$(jq -c --arg p "$p" '. + [{path:$p, why:"the file at the head could not be read, so its digest could not be checked"}]' <<<"$u")
      continue
    fi
    got=$(printf '%s' "$body" | jq -r '.content' | tr -d '\n' | base64 -d 2>/dev/null); drc=$?
    if [ "$drc" != 0 ]; then
      u=$(jq -c --arg p "$p" '. + [{path:$p, why:"the file at the head could not be decoded from base64, so its digest could not be checked"}]' <<<"$u")
      continue
    fi
    got=$(printf '%s' "$got" | sha256sum | awk '{print $1}')
    if [ "$got" != "$want" ]; then
      m=$(jq -c --arg p "$p" --arg w "$want" --arg g "$got" '. + [{path:$p, expected:$w, actual:$g}]' <<<"$m")
    fi
  done < <(printf '%s' "$entries" | jq -r '.[] | [.path, .digest] | @tsv' 2>/dev/null)
  jq -nc --argjson m "$m" --argjson u "$u" '{mismatch:$m, unreadable:$u}'
}

# restore_evidence <api base url> <base sha> <head> <body file> -> the block, one JSON object.
# Fields: block (whether the header line is there at all), paths, run, and what the API says about
# that run - run_head, run_status, run_conclusion, run_path - plus run_at_base (the run's head equals
# the base this pull request is judged against) and unreadable (why the block cannot be judged).
restore_evidence() {
  local api=$1 base=$2 head=$3 bodyfile=$4 blk paths pj run body rhead rstatus rconcl rpath rfiles rdig
  blk=$(restore_block < "$bodyfile" 2>/dev/null)
  if [ -z "$blk" ]; then
    jq -nc '{block:false, paths:[], run:"", unreadable:""}'; return 0
  fi
  paths=$(printf '%s\n' "$blk" | restore_paths | sed '/^[[:space:]]*$/d' | sort -u)
  pj=$(printf '%s\n' "$paths" | sed '/^[[:space:]]*$/d' | jq -R . | jq -s .)
  run=$(printf '%s\n' "$blk" | restore_run | head -1)
  if [ -z "$run" ]; then
    jq -nc --argjson p "$pj" '{block:true, paths:$p, run:"", unreadable:""}'; return 0
  fi
  body=$(api "$api/actions/runs/$run" 2>/dev/null) || body=''
  if [ -z "$body" ] || ! printf '%s' "$body" | jq -e '.id' >/dev/null 2>&1; then
    jq -nc --argjson p "$pj" --arg r "$run" \
      '{block:true, paths:$p, run:$r, unreadable:("run " + $r + " could not be read, so the block proves nothing")}'; return 0
  fi
  rhead=$(printf '%s' "$body" | jq -r '.head_sha // ""')
  rstatus=$(printf '%s' "$body" | jq -r '.status // ""')
  rconcl=$(printf '%s' "$body" | jq -r '.conclusion // ""')
  rpath=$(printf '%s' "$body" | jq -r '.path // ""')
  # The evidence half is read only after the run resolves: a run that could not be read has no
  # manifest to look for, and a manifest lookup for an unresolved run would report a second failure
  # for the same cause.
  rfiles=$(restore_run_files "$api" "$head" "$run")
  # The digests are checked against the bytes at the head being judged: the manifest says which files
  # the run wrote, and this says whether the bytes being merged are still those bytes.
  rdig=$(restore_digests "$api" "$head" "$(printf '%s' "$rfiles" | jq -c '.entries // []' 2>/dev/null)")
  rfiles=$(printf '%s' "$rfiles" | jq -c --argjson d "$rdig" '. + {mismatch:($d.mismatch // []), digest_unreadable:($d.unreadable // [])}')
  jq -nc --argjson p "$pj" --arg r "$run" --arg rh "$rhead" --arg st "$rstatus" --arg co "$rconcl" \
     --arg pa "$rpath" --arg base "$base" --argjson fl "$rfiles" \
    '{block:true, paths:$p, run:$r, run_head:$rh, run_status:$st, run_conclusion:$co, run_path:$pa,
      run_at_base:($rh != "" and $rh == $base), files:$fl, unreadable:""}'
}

# lane_go_at_head <comments.json> <head> -> 0 when a GO naming that head names a registered APPROVER.
# The route's third element, read the way every other verdict is read: the GO the way gos_at_head
# reads it, the HEAD line the way names_tree reads it, the lane the way lane_registered_any reads it
# in its approver mode.
#
# APPROVED BY only, and the producer is deliberately not read. A GO means an approver, and the gate
# already fixed this exact shape once: until 2026-12-10 it checked PRODUCED BY alone, so a money-path
# change was carried by one real lane and any string (tool/lanes.txt says so in its own header). The
# first draft of this route repeated it - a GO with PRODUCED BY: ci lane and APPROVED BY: a reader
# cleared the refusal - which handed the producing lane the key to the one refusal the gate says no
# verdict can clear. "Registered" and "registered as an approver" are two different tests, and this
# is the second: a name the registry lists in its producers-only appendix cannot approve here any
# more than it can approve anywhere else.
lane_go_at_head() { # <comments.json> <head> <run id> <refused paths file>
  local f=$1 head=$2 run=$3 pfile=$4 b hv av pv miss
  while IFS= read -r b; do
    [ -n "$b" ] || continue
    b=$(printf '%s' "$b" | base64 -d 2>/dev/null)
    hv=$(field_of "$b" HEAD)
    names_tree "$hv" "$head" || continue
    av=$(field_of "$b" 'APPROVED BY')
    if [ -n "$av" ] && lane_registered_any "$av" approver; then
      # The GO has to quote the run and every refused path. The block lives in a body that can be
      # edited after the fact, and revert_refusal() runs after the approvals are judged - so without
      # this a block added after the GO would clear the refusal with no lane ever having seen it.
      # Requiring the quote puts a named lane on the record asserting the link between this run and
      # these paths, which is the human judgement the route exists to route to a human.
      # Word boundary, not a substring: a block citing run 5173422846 must not be satisfied by a GO
      # quoting 51734228465.
      if [ -n "$run" ] && ! printf '%s' "$b" | grep -qE "(^|[^0-9])$run([^0-9]|$)"; then continue; fi
      miss=0
      if [ "$MUTANT" != "no_path_quote" ] && [ -n "$pfile" ] && [ -f "$pfile" ]; then
        while IFS= read -r p; do
          [ -z "$p" ] && continue
          printf '%s' "$b" | grep -qF -- "$p" || miss=1
        done < "$pfile"
      fi
      [ "$miss" = 0 ] && return 0
    fi
    # Mutant only: the producer branch this route carried in its first draft. It is here because
    # no_master_revert disables the whole refusal, so without a mutant that re-adds exactly this
    # rule the sweep cannot tell "the approver rule still holds" from "the refusal still exists".
    if [ "$MUTANT" = "producer_is_approver" ]; then
      pv=$(field_of "$b" 'PRODUCED BY')
      if [ -n "$pv" ] && lane_registered_any "$pv" producer; then return 0; fi
    fi
  done < <(jq -r '.[] | select(.body|test("(?m)^VERDICT:\\s*GO")) | .body | @base64' "$f" 2>/dev/null)
  return 1
}

# restore_refusal <dir> <head> -> prints why the block does not clear the refusal, and returns 0.
# Returns 1 when it does clear it: every refused path named and no path the refusal did not name, a
# run that ran at the base head and completed successfully as a golden regeneration, and a lane GO at
# the head being merged. Each element that is missing gets its own sentence, so a lane reading the
# refusal learns which one to fix instead of being told no.
restore_refusal() {
  local dir=$1 head=$2 c="$1/pr.json" run rh extra missing
  if [ "$(jq -r '.restores.block // false' "$c" 2>/dev/null)" != "true" ]; then
    echo "no RESTORES-ON-PURPOSE block in the pull request body"; return 0
  fi
  if [ -n "$(jq -r '.restores.unreadable // ""' "$c" 2>/dev/null)" ]; then
    echo "$(jq -r '.restores.unreadable' "$c")"; return 0
  fi
  jq -r '(.reverts // [])[]?' "$c" | sed '/^$/d' | sort -u > "$dir/refused_paths.txt"
  jq -r '(.restores.paths // [])[]?' "$c" | sed '/^$/d' | sort -u > "$dir/restored_paths.txt"
  if [ ! -s "$dir/restored_paths.txt" ]; then
    echo "the RESTORES-ON-PURPOSE block names no paths"; return 0
  fi
  extra=$(comm -13 "$dir/refused_paths.txt" "$dir/restored_paths.txt")
  if [ -n "$extra" ]; then
    echo "the block lists a path the refusal did not name: $(printf '%s' "$extra" | tr '\n' ' ')"; return 0
  fi
  missing=$(comm -23 "$dir/refused_paths.txt" "$dir/restored_paths.txt")
  if [ -n "$missing" ]; then
    echo "the block omits a path the refusal named: $(printf '%s' "$missing" | tr '\n' ' ')"; return 0
  fi
  run=$(jq -r '.restores.run // ""' "$c")
  if [ -z "$run" ]; then echo "the block names no regeneration run"; return 0; fi
  rh=$(jq -r '.restores.run_head // ""' "$c")
  if [ "$(jq -r '.restores.run_at_base // false' "$c")" != "true" ]; then
    echo "run $run ran at ${rh:-an unread head}, not at the base this pull request is judged against"; return 0
  fi
  if [ "$(jq -r '.restores.run_status // ""' "$c")" != "completed" ]; then
    echo "run $run is not a completed run"; return 0
  fi
  if [ "$(jq -r '.restores.run_conclusion // ""' "$c")" != "success" ]; then
    echo "run $run did not conclude successfully"; return 0
  fi
  # Exact equality, not a substring: a lookalike workflow path must not clear a refusal.
  if [ "$MUTANT" = "workflow_path_substring" ]; then
    case "$(jq -r '.restores.run_path // ""' "$c")" in
      *golden-regenerate*) ;;
      *) echo "run $run is not a golden regeneration run"; return 0 ;;
    esac
  elif [ "$(jq -r '.restores.run_path // ""' "$c")" != ".github/workflows/golden-regenerate.yml" ]; then
    echo "run $run is not a golden regeneration run"; return 0
  fi
  # The evidence half. A run at the base head proves a golden was stale there; it does not prove which
  # files this run regenerated. The manifest does, and it is refused in four ways - absent, unreadable,
  # empty, and a refused path it does not list. The empty case has its own sentence because an empty
  # list satisfies "no path is absent" if the comparison is made the wrong way round, which is the
  # defect this whole route keeps meeting.
  if [ -n "$(jq -r '.restores.files.unreadable // ""' "$c" 2>/dev/null)" ]; then
    echo "$(jq -r '.restores.files.unreadable' "$c")"; return 0
  fi
  if [ "$(jq -r '.restores.files.present // false' "$c" 2>/dev/null)" != "true" ]; then
    echo "run $run has no manifest at tool/restore_paths/$run.txt at this head, so nothing records which files it regenerated"; return 0
  fi
  if [ "$(jq -r '(.restores.files.entries // []) | length' "$c" 2>/dev/null)" = "0" ]; then
    echo "the manifest for run $run lists no files, so it proves nothing: an empty list satisfies 'no path is absent' if the comparison is made the wrong way round"; return 0
  fi
  if [ "$(jq -r '(.restores.files.mismatch // []) | length' "$c" 2>/dev/null)" != "0" ]; then
    echo "the manifest's digest does not match the bytes at this head: $(jq -r '(.restores.files.mismatch // []) | map(.path + " (manifest " + .expected + ", head " + .actual + ")") | join("; ")' "$c") - the bytes at this head are not the bytes the manifest records, which is what an edit to a golden after the manifest was committed looks like; the manifest is the lane's own record, and this compares it to the head, not to the run's artifact"; return 0
  fi
  if [ "$(jq -r '(.restores.files.digest_unreadable // []) | length' "$c" 2>/dev/null)" != "0" ]; then
    echo "a manifest digest could not be checked at this head: $(jq -r '(.restores.files.digest_unreadable // []) | map(.path + ": " + .why) | join("; ")' "$c")"; return 0
  fi
  jq -r '(.restores.files.entries // [])[] | .path' "$c" 2>/dev/null | sed '/^[[:space:]]*$/d' | sort -u > "$dir/manifest_paths.txt"
  missing=$(comm -23 "$dir/refused_paths.txt" "$dir/manifest_paths.txt")
  if [ -n "$missing" ]; then
    echo "the manifest for run $run does not list a path the refusal names: $(printf '%s' "$missing" | tr '\n' ' ')"; return 0
  fi
  if ! lane_go_at_head "$dir/comments.json" "$head" "$run" "$dir/refused_paths.txt"; then
    echo "no lane GO names $head: a GO clears nothing unless its APPROVED BY names a registered approver lane and its body quotes this run and every refused path"; return 0
  fi
  if [ "$MUTANT" = "no_restore_route" ]; then
    echo "the route is switched off in this run (MUTANT no_restore_route)"; return 0
  fi
  return 1
}

# revert_refusal <dir> <head> -> prints the refusal and returns 0 when pr.json says this head restores
# a file master changed, or that the check could not be read. It does not depend on a verdict, with
# one exception: a RESTORES-ON-PURPOSE block that carries the evidence above clears the revert half,
# and nothing else does. judge_head() calls it before the no-verdict path returns, so a refusal is a
# failure rather than a neutral, and a read failure is never cleared by any block.
revert_refusal() {
  [ "$MUTANT" != "no_master_revert" ] || return 1
  local dir=$1 head=$2 reverted unread_rv rc=1 why cleared=0
  reverted=$(jq -r '(.reverts // [])[]?' "$dir/pr.json")
  unread_rv=$(jq -r '(.revert_unreadable // [])[]?' "$dir/pr.json")
  if [ -n "$reverted" ]; then
    if why=$(restore_refusal "$dir" "$head"); then
      cleared=0
    else
      cleared=1; reverted=''
    fi
  fi
  if [ -n "$reverted" ]; then
    echo "REFUSED: this PR restores the previous version of files the base branch changed on purpose since. No verdict can clear this:"
    printf '%s\n' "$reverted" | sed 's/^/  /'
    if [ -n "${why:-}" ] && [ "$(jq -r '.restores.block // false' "$dir/pr.json" 2>/dev/null)" = "true" ]; then
      echo "  the RESTORES-ON-PURPOSE block does not clear it: $why"
    fi
    rc=0
  fi
  if [ -n "$unread_rv" ]; then
    echo "REFUSED: could not tell whether this PR restores the previous version of a file the base branch changed. This is a read failure, not a revert; re-run the gate:"
    printf '%s\n' "$unread_rv" | sed 's/^/  /'
    rc=0
  fi
  if [ "$cleared" = 1 ]; then
    echo "RESTORES-ON-PURPOSE: the revert refusal is cleared for $(jq -r '(.restores.paths // []) | length' "$dir/pr.json") path(s): run $(jq -r '.restores.run' "$dir/pr.json") ran at the base head and completed, its manifest at tool/restore_paths/$(jq -r '.restores.run' "$dir/pr.json").txt records $(jq -r '(.restores.files.entries // []) | length' "$dir/pr.json") file(s) with digests and lists every refused path, and a lane GO names $head."
  fi
  return $rc
}

# carry_refusal <dir> <head> -> prints why a carry cannot be honoured, and returns 0.
# Returns 1 when there is no carry block, or when the carry holds.
#
# A carry moves a verdict, never a head. The block is written by live() from the API and never by a
# person, so every field below is something the gate read rather than something it was told:
#   carry: {head, ancestor, first_parent, changed: [path], unreadable: [why]}
# The rules are the ones R3 has always described and the gate stopped enforcing when the old
# --carry-from path was removed: the carry head must be a full sha, an ancestor, the first parent of
# the head being merged (a merge-up, not a rebase), must carry a GO of its own, and every path this
# pull request touches must have the same blob at both heads. What it does not relax is anything
# downstream: the carried verdicts are judged at their own head by the same rules, so a money path
# still needs two distinct approvals there, one of them the security lane.
carry_refusal() {
  local dir=$1 head=$2 c csha anc fp unread moved
  c="$dir/pr.json"
  csha=$(jq -r '.carry.head // empty' "$c" 2>/dev/null)
  [ -n "$csha" ] || return 1
  if ! printf '%s' "$csha" | grep -Eq '^[0-9a-f]{40}$'; then
    echo "REFUSED: the carry head '$csha' is not a full 40-character lowercase commit sha. A branch or a short sha names a different commit tomorrow."
    return 0
  fi
  if [ "$csha" = "$head" ]; then
    echo "REFUSED: the carry head is the head being judged ($head). A carry from a head to itself approves nothing."
    return 0
  fi
  unread=$(jq -r '(.carry.unreadable // [])[]?' "$c" 2>/dev/null)
  if [ -n "$unread" ]; then
    echo "REFUSED: could not tell whether the verdicts at the carry head still apply to this head. This is a read failure, not a judgement: re-run the gate."
    printf '%s\n' "$unread" | sed 's/^/  /'
    return 0
  fi
  anc=$(jq -r '.carry.ancestor // false' "$c" 2>/dev/null)
  fp=$(jq -r '.carry.first_parent // empty' "$c" 2>/dev/null)
  if [ "$anc" != "true" ]; then
    echo "REFUSED: $csha is not an ancestor of $head, so the content the verdicts approved is not in this branch. A carry across a rebase or a force-push would apply a verdict to a tree nobody read."
    return 0
  fi
  if [ "$fp" != "$csha" ]; then
    echo "REFUSED: $head is not a merge of $csha (its first parent is ${fp:-not stated}). A carry is only for a merge-up, where the reviewed content is the first parent and everything else is the base branch arriving."
    return 0
  fi
  if [ "$(gos_at_head "$dir/comments.json" "$csha")" = 0 ]; then
    echo "REFUSED: no GO verdict names the carry head $csha, so there is nothing to carry. A carry is not a way to merge a head nobody approved."
    return 0
  fi
  jq -r '(.carry.changed // [])[]?' "$c" 2>/dev/null | sort -u > "$dir/carry_changed.txt"
  jq -r '(.files // [])[]?' "$c" 2>/dev/null | sort -u > "$dir/carry_files.txt"
  moved=$(comm -12 "$dir/carry_changed.txt" "$dir/carry_files.txt")
  if [ -n "$moved" ]; then
    echo "REFUSED: these paths this pull request touches differ between $csha and $head, so the verdicts at $csha did not read what would merge:"
    printf '%s\n' "$moved" | sed 's/^/  /'
    return 0
  fi
  return 1
}

judge_head() { # <dir> [approved] [produced_raw]
  local dir=$1 approved=${2:-} produced_raw=${3:-} head produced ngo vhead gate_dir
  head=$(jq -r .head "$dir/pr.json")
  echo "head: $head"
  # A carry moves the verdicts, not the head. Every rule below still decides; the only thing that
  # changes is which head the verdicts are read at, and the CARRY line says so in the run.
  vhead=$head; gate_dir=$dir
  if [ "$MUTANT" != "no_carry" ] && [ -n "$(jq -r '.carry.head // empty' "$dir/pr.json" 2>/dev/null)" ]; then
    if carry_refusal "$dir" "$head"; then echo "NOT MERGEABLE: 1 refusal(s)"; return 2; fi
    vhead=$(jq -r '.carry.head' "$dir/pr.json")
    gate_dir="$dir/carry"; mkdir -p "$gate_dir"
    jq --arg v "$vhead" '.head = $v' "$dir/pr.json" > "$gate_dir/pr.json"
    [ -f "$dir/comments.json" ] && cp "$dir/comments.json" "$gate_dir/comments.json"
    [ -f "$dir/checks.json" ] && cp "$dir/checks.json" "$gate_dir/checks.json"
    echo "CARRY: no verdict names $head. The verdicts at $vhead apply: $head is a merge of $vhead (first parent, and an ancestor), every path this pull request touches has the same blob at both heads, and a GO names $vhead. They are read at $vhead and judged by the same rules - a money path still needs two distinct approvals there, one of them $SECURITY_LANE."
  fi
  [ -n "$produced_raw" ] || produced_raw=$(producers_at_head "$dir/comments.json" "$vhead")
  produced=$(canon_set "$produced_raw")
  ngo=$(gos_at_head "$dir/comments.json" "$vhead")
  echo "produced by (read from the verdict text, not authenticated): ${produced_raw:-not stated}"
  # A producer spelling the alias map resolved is printed, not absorbed. The ambiguity stays visible
  # in the run, and the lanes get a signal that converges them on the canonical spelling without
  # anyone having to issue a rule: a mechanism that quietly tolerates both spellings forever never
  # stops needing the mechanism.
  if [ "$MUTANT" != "no_lane_alias" ]; then
    local ap ares
    while IFS= read -r ap; do
      [ -n "$ap" ] || continue
      if ares=$(lane_alias_hit "$ap"); then
        echo "ALIAS: producer '$ap' resolved to '$ares' via alias (tool/lanes.txt [section: aliases])"
      fi
    done < <(printf '%s\n' "$produced_raw" | tr '|' '\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  fi
  if revert_refusal "$dir" "$head"; then echo "NOT MERGEABLE: 1 refusal(s)"; return 2; fi
  # Nothing to judge: no GO names this head. A required context is satisfied by neutral, so this
  # must publish nothing rather than a failure a later run cannot clear. A GO that names this head
  # and states no producer is not this case - gate() refuses it and the lane re-posts.
  if [ -z "$produced" ] && [ "${ngo:-0}" = 0 ]; then
    echo "NO VERDICT YET: no GO verdict names a producing lane at this head, so there is nothing to judge. This is not a refusal - it is a head nobody has reviewed yet, and the verdicts are a response to the run that just happened."
    return 4
  fi
  # from_winners is 1 only when no caller supplied a producer. run_case drives this function with
  # an explicit PRODUCED BY to test a rule about that name; recomputing it there replaces the case's
  # own subject with the table it exists to be compared against, and the case then passes while
  # testing nothing. z4 is the case that caught it: "anyone at all" was replaced by the table's
  # registered lane, so the unregistered-producer refusal never fired and a money path passed.
  if [ -n "${3:-}" ]; then gate "$gate_dir" "$produced" "$approved" "$produced_raw" 0
  else gate "$gate_dir" "$produced" "$approved" "$produced_raw" 1; fi
}

# carry_evidence <api base url> <head> <carry head> -> the carry block, one JSON line.
#
# GitHub's compare semantics, read rather than assumed: for compare/A...B, "ahead" means B contains A
# and "identical" means the two trees match; "behind" and "diverged" both mean A is not an ancestor
# of B, which is the rebase and force-push shape a carry must refuse. The merge base is required to
# be A as well, so a status that says ahead for some other reason does not pass. A failed read is
# recorded in unreadable, never turned into an absence: a carry that could not be checked is a
# refusal with a reason, not a pass with a shrug.
carry_evidence() {
  local api=$1 head=$2 c=$3 ccom='' ccmp='' fp='' anc=false changed='[]' unread='[]'
  if ! ccom=$(api "$api/commits/$head" 2>/dev/null); then
    unread=$(jq -n --arg r "the parents of $head could not be read" '[$r]')
  fi
  fp=$(printf '%s' "$ccom" | jq -r '.parents[0].sha // empty' 2>/dev/null)
  if ! ccmp=$(api "$api/compare/$c...$head" 2>/dev/null); then
    unread=$(jq -n --arg r "the comparison $c...$head could not be read" '[$r]')
  else
    local st mb
    st=$(printf '%s' "$ccmp" | jq -r '.status // empty' 2>/dev/null)
    mb=$(printf '%s' "$ccmp" | jq -r '.merge_base_commit.sha // empty' 2>/dev/null)
    if { [ "$st" = ahead ] || [ "$st" = identical ]; } && [ "$mb" = "$c" ]; then anc=true; fi
    # The mutant that proves the cases above bite: force the reading true and the three not-an-ancestor
    # cases must go red. A status reader nobody has watched fail is the one thing in this feature that
    # decides, and it was the gap that held the first cut back.
    if [ "$MUTANT" = "carry_ancestor_always" ]; then anc=true; fi
    changed=$(printf '%s' "$ccmp" | jq -c '[.files[]?.filename]' 2>/dev/null) || changed='[]'
    [ -n "$changed" ] || changed='[]'
    # The comparison endpoint returns at most 300 files and says nothing when it cuts the list, so a
    # merge-up bigger than that hands back a partial changed set. The intersection in carry_refusal
    # would then pass a path this PR touches that the merge-up did change - the ride-through the
    # feature exists to stop, failing in the direction of allowing. A capped list is unreadable, not a
    # short one: measured 2026-12-20, a 464-file comparison returns exactly 300 with status ahead and
    # nothing in the payload saying it was cut, and page 2 returns no files at all.
    if [ "$(printf '%s' "$ccmp" | jq -r '(.files // []) | length' 2>/dev/null || echo 0)" -ge 300 ]; then
      unread=$(printf '%s' "$unread" | jq --arg r "the comparison $c...$head returned 300 files, which is the API's cap, so the changed set may be cut and cannot be intersected with this pull request" '. + [$r]')
    fi
  fi
  jq -n --arg h "$c" --argjson anc "$anc" --arg fp "${fp:-}" --argjson changed "$changed" \
        --argjson unread "$unread" \
     '{head:$h, ancestor:$anc, first_parent:$fp, changed:$changed, unreadable:$unread}'
}

live() {
  local n=$1 repo=$2 carry_from=${3:-} dir; dir=$(mktemp -d)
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

  # RESTORES-ON-PURPOSE: the block is read from the API's own copy of the body and the run it names
  # is resolved here, so the judge compares facts the gate read rather than text a person wrote.
  # Behind the refusal, not in front of it: a pull request that carries no refused path pays nothing,
  # and one that keeps a block after it cleared does not pay an actions/runs read on every gate run
  # forever. The route exists for a refusal, so it is resolved only when there is one.
  local restores_json='null'
  if [ "$(printf '%s' "${reverts:-[]}" | jq 'length' 2>/dev/null || echo 0)" -gt 0 ]; then
    printf '%s' "$pr" | jq -r '.body // ""' > "$dir/pr_body.txt"
    restores_json=$(restore_evidence "$api" "$base_sha" "$head" "$dir/pr_body.txt")
  fi

  # The carry is asked for explicitly, never inferred: --carry-from names the head whose verdicts the
  # operator says still apply, and carry_evidence records what the API says about that claim.
  local carry_json='null'
  if [ -n "$carry_from" ]; then
    if ! printf '%s' "$carry_from" | grep -Eq '^[0-9a-f]{40}$'; then
      echo "REFUSED: --carry-from '$carry_from' is not a full 40-character lowercase commit sha. A branch or a short sha names a different commit tomorrow."
      echo "NOT MERGEABLE: 1 refusal(s)"; return 2
    fi
    carry_json=$(carry_evidence "$api" "$head" "$carry_from")
  fi

  jq -n --arg h "$head" --argjson m "${mergeable:-null}" --slurpfile hits "$dir/rpc_hits.json" \
     --slurpfile fl "$dir/files.json" --argjson bt "${touched:-[]}" --argjson rv "${reverts:-[]}" --argjson ru "${unreadable:-[]}" \
     --argjson cy "${carry_json}" --argjson rs "${restores_json:-null}" \
     '{head:$h, mergeable:$m, files:[$fl[0][].filename], rpc_hits:($hits[0] // []), base_touched:$bt, reverts:$rv, revert_unreadable:$ru, carry:$cy, restores:$rs}' > "$dir/pr.json"

  api "$api/issues/$n/comments?per_page=100" |
    jq --arg login "$VERDICT_LOGIN" '[ .[] | select(.user.login == $login) | {author:.user.login, body:(.body // ""), at:(.created_at|fromdateiso8601), up:((.updated_at // .created_at)|fromdateiso8601), id:(.id // 0)} ]' \
    > "$dir/comments.json"

  # created_at is carried because "which run of this context is the latest" is a question the reader
  # asks: a cancelled run is history once a later run of the same context exists at this head, and
  # completed_at alone cannot order a cancelled run against the one that replaced it (a cancelled run
  # has a completed_at, but a run that never started has none).
  # The runs at this head, not the check runs: a workflow that is queued has no check runs yet -
  # GitHub creates them when a job starts - so check-runs alone cannot tell "queued" from "never
  # fired". Measured 2026-12-22 on #2076: CI/CD run 51047412434 was created at 11:36:09Z beside nine
  # guard runs, sat queued with zero jobs for 9m49s, and the head read as nine green workflows with
  # no CI at all. That is a head a lane cannot tell from a broken one.
  api "$api/actions/runs?head_sha=$head&per_page=100" |
    jq '[.workflow_runs[] | {id, name, status, conclusion, created_at, path}]' > "$dir/runs.json" || : > "$dir/runs.json"

  api "$api/commits/$head/check-runs?per_page=100" |
    jq '[.check_runs[] | {id, name, status, conclusion, completed_at, created_at, app: (.app.slug // "none")}]' > "$dir/checks.json"

  if [ "${mergeable:-null}" = "false" ]; then echo "REFUSED: GitHub reports the pull request as not mergeable"; echo "NOT MERGEABLE: 1 refusal(s)"; return 2; fi

  # The verdict decision - nothing to judge, who produced this head, whether the verdicts disagree
  # about it - is made by judge_head(), the same function the self-test's run_case() calls.
  local rc; publish_run "$dir" "$n" "$head"; rc=$?
  rm -rf "$dir"
  return $rc
}

# publish_run <dir> <pr number> <head> -> prints the judgement, writes the step summary, returns the
# judgement's status.
# ONE call to judge_head, captured once, used for both halves. It used to be called twice - once for
# rc, once inside the command substitution that filled GITHUB_STEP_SUMMARY - so the summary and the
# exit code could describe two different runs of the gate, and every run paid the API cost twice on a
# budget that has already refused a reviewer's comment. The summary line itself is master's: master
# already dropped the backticks that made `$head` inside them a command (the head sha executed as a
# program, "command not found", a summary naming no tree), so the head is interpolated here from a
# variable into that same line, with no backticks put back.
publish_run() {
  local dir=$1 n=$2 head=$3 out rc
  if [ "$MUTANT" = "double_judge_run" ]; then judge_head "$dir" >/dev/null 2>&1; fi
  out=$(judge_head "$dir" 2>&1); rc=$?
  printf '%s\n' "$out"
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    { printf '## merge gate: #%s at %s\n' "$n" "$head"; echo '```'; printf '%s\n' "$out"; echo '```'; } >> "$GITHUB_STEP_SUMMARY"
  fi
  return $rc
}

# fallback_decision <gate step outcome> -> PUBLISH|SKIP
# The workflow's last step ("Conclude the run if this job died before publishing") exists to stop an
# in_progress verdict-lanes check from looking like a job still working. Its condition was
# `always() && steps.gate.outcome != 'success'`, and the job's concurrency is per-PR per-event with
# cancel-in-progress, so a comment run superseded by a newer comment is cancelled - and a cancelled
# step's outcome is not 'success'. `always()` then published a hard failure on a head nobody judged:
# measured 2026-12-11 at 8466a031, eighteen seconds after the reviewer's verdict, on the comment path,
# where the pull_request run at the same head had already succeeded.
# A superseded run leaves the check exactly as it found it. Only a run that genuinely died may
# red-flag the head. The expression in the workflow now also carries !cancelled(); this function is
# the same rule in code, so it can be exercised and so a badly edited expression cannot republish the
# failure. Both halves are asserted in the self-test: zc1 cancelled, zc2 failure.
fallback_decision() {
  local outcome=${1:-}
  if [ "$MUTANT" = "no_cancelled_guard" ] && [ "$outcome" = cancelled ]; then outcome=failure; fi
  case "$outcome" in
    cancelled|skipped|success) echo SKIP ;;
    failure|timed_out|action_required|neutral|stale) echo PUBLISH ;;
    # Anything else - an empty outcome, a value the API has never sent - is a decision that could
    # not be made. It is not a skip: a check that cannot run is a check that did not pass, and
    # reading it as "nothing to do" leaves whatever conclusion was there before standing, which on a
    # previously green head is a stale green.
    *) echo ERROR ;;
  esac
}

# fallback_step_decision <script path> <gate step outcome> -> SKIP|PUBLISH|ERROR
# What the workflow step actually calls. The step runs when the job may be missing its checkout, so
# the failure modes are the interesting part: no script, a script too old to know the flag (it exits
# 9 on an unknown argument), or a command that errors. All three exit non-zero or print nothing, and
# all three are a run that died, not a run with nothing to do. Each one is ERROR, which the step
# publishes as a failure naming the reason. Measured shape, not assumed: the case with the script
# absent and the case with the flag rejected are both asserted in the self-test (zc5, zc6).
fallback_step_decision() {
  local script=${1:-} outcome=${2:-} out
  if [ "$MUTANT" = "error_reads_as_skip" ]; then
    out=$(bash "$script" --fallback-decide "$outcome" 2>/dev/null) || out=SKIP
    case "$out" in SKIP|PUBLISH|ERROR) echo "$out" ;; *) echo SKIP ;; esac
    return 0
  fi
  out=$(bash "$script" --fallback-decide "$outcome" 2>/dev/null) || out=ERROR
  case "$out" in SKIP|PUBLISH|ERROR) echo "$out" ;; *) echo ERROR ;; esac
}

lane_alias_load

# A --mutant= flag may come before the mode as well as after it. It was read at the top of the file,
# where it has to be read, so the dispatch drops it here rather than reading it as a mode.
while [ $# -gt 0 ]; do case "$1" in --mutant=*) shift ;; *) break ;; esac; done

case "${1:-}" in
  --self-test)
    if [ "${2:-}" = "--mutants" ]; then mutations; exit $?; fi
    self_test; exit $? ;;
  --fallback-decide)
    fallback_decision "${2:-}"; exit 0 ;;
  --fallback-step-decide)
    fallback_step_decision "${2:-}" "${3:-}"; exit 0 ;;
  --print-required-contexts)
    printf '%s\n' "${REQUIRED_CONTEXTS[@]}"; exit 0 ;;
  --print-mutant)
    printf '%s\n' "$MUTANT"; exit 0 ;;
  --pr)
    shift; PRN=$1; shift; REPO=${GITHUB_REPOSITORY:-} CARRY_FROM=''
    while [ $# -gt 0 ]; do case "$1" in
      --repo) REPO=$2; shift 2 ;;
      --carry-from) CARRY_FROM=${2:-}; shift 2 ;;
      --mutant=*) shift ;;
      *) shift ;;
    esac; done
    # A mutant that is on in a gate run is a rule that is off. It says so at the top of the run and in
    # the step summary, so a verdict published with a rule disabled cannot be read as a clean one. The
    # command line is the only way in: an inherited MUTANT is refused above.
    if [ "$MUTANT" != "none" ]; then
      printf 'MUTANT %s active: the rule is disabled in this run\n' "$MUTANT"
      if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
        printf '**MUTANT %s active: the rule is disabled in this run**\n' "$MUTANT" >> "$GITHUB_STEP_SUMMARY"
      fi
    fi
    live "$PRN" "$REPO" "$CARRY_FROM"; exit $? ;;
  "") echo "usage: merge_gate.sh --pr N --repo owner/name [--carry-from SHA] [--mutant=NAME] | --self-test [--mutants] [--mutant=NAME] | --print-mutant" >&2; exit 2 ;;
  *) echo "merge_gate.sh: merge-side mode is not wired; use --pr N or --self-test" >&2; exit 9 ;;
esac
