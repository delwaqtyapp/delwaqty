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
# Harness suites is in this list because it is the only suite that covers the disposable-database
# harness, and it is the one context a workflow can fail to report on at all: harness-suites.yml
# filters on paths, so on a diff outside those paths no run exists and no check is posted. It is
# therefore judged in BOTH modes, and its exemption is decided by the diff read against the filter
# in the workflow file - never by the check's silence. A present check that is not a success refuses
# whatever the paths are; the exemption is for a check that never reported.
# How long the gate waits for its peers at a head before it says it could not judge. 20 minutes is
# the longest span measured for the five contexts at one head - 12m26s at c4339333b, 10:12:44Z to
# 10:25:10Z - plus about sixty per cent. Measured, not rounded.
WAIT_DEADLINE=${WAIT_DEADLINE:-1200}
WAIT_INTERVAL=${WAIT_INTERVAL:-20}
REQUIRED_CONTEXTS=("Analyze & Format" "Test" "Secret scan" "pgTAP RLS negative tests" "adr-convention" "Harness suites")

# The gate runs from a checkout of the BASE branch (merge-gate.yml checks the base out and runs this
# script from there), so the harness workflow read below is the base copy. Reading the head's copy
# would let a pull request narrow its own filter and exempt itself.
GATE_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." 2>/dev/null && pwd || printf '.')
SECURITY_LANE="security reviewer"
CODE_LANE="code reviewer"
VERDICT_LOGIN=${VERDICT_LOGIN:-delwaqtyapp}
TOKEN=${GITHUB_TOKEN:-${TOKEN:-}}
MUTANT=${MUTANT:-none}
# What a reader can do about a red. The counted context has one producer - the verdict-lanes job in
# merge-gate.yml, on a pull_request event - because a check posted from an issue_comment run lands in
# that run's suite and the merge API does not read it (#1380, and #1389 where a posted green sat
# beside the merge gate suite's red and the merge said the context was failing). A verdict comment
# therefore cannot re-judge a head, and a lane reading only "REFUSED" would go looking for a way to
# post a green, which is the thing that was removed. Say what does work.
REJUDGE="RE-JUDGE: this check is produced only by the merge gate job on a pull_request event. A verdict comment cannot produce it and a check posted from an issue_comment run is not counted. To judge this head again, add the gate-rerun label (any label event re-runs this job); a push also re-judges, but it moves the head and the verdicts on the old head do not carry."
# The highest changed-files page live() will fetch. The list is truncated when the producer had to
# stop here instead of stopping because a page came back short.
PAGE_LIMIT=30
# VERDICTS_ONLY=1 is the mode the required context `verdict-lanes` runs in. That check answers one
# question - do the lanes' verdicts cover this head - and skips exactly one block: the required
# contexts. Those are required contexts in their own right, and a context still running must not
# make the verdict check red. Staleness stays in this mode on purpose: a branch that went behind
# master after its GOs is a real refusal and it belongs in a check somebody can read. Unset (the
# default) keeps the full gate exactly as it was.
VERDICTS_ONLY=${VERDICTS_ONLY:-0}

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

# --- the clock -----------------------------------------------------------------
# The wait below is driven through these two so a test can run it on a fake clock instead of
# sleeping for twenty minutes. FAKE_NOW_FILE is set only by the self-test.
clock() { if [ -n "${FAKE_NOW_FILE:-}" ]; then cat "$FAKE_NOW_FILE"; else date +%s; fi; }
nap() {
  if [ -n "${FAKE_NOW_FILE:-}" ]; then
    echo $(( $(cat "$FAKE_NOW_FILE") + $1 )) > "$FAKE_NOW_FILE"
  else
    sleep "$1"
  fi
}

# --- the logic, over three fixture files -------------------------------------
# pr.json      { "head": "<sha>", "files": ["path", ...], "rpc_hits": [{file,rpc}], "base_touched": [path] }
# comments.json [{ "author": "login", "body": "HEAD: ...\nVERDICT: ...\n...", "at": 1 }]
# checks.json  [{ "name": "...", "status": "completed", "conclusion": "success", "app": "github-actions" }]
write_pr_json() {
  # The single place pr.json is built. live() calls it with API output and the self-test calls it
  # with fixtures, so a fixture cannot describe a shape the producer never writes - which is how
  # files_truncated came to be stored as 1 while the refusal compared it to the string "true".
  # truncated is the string true or false and --argjson stores a real boolean.
  local out=$1 head=$2 mergeable=$3 pathsfile=$4 hitsfile=$5 touched=$6 pages=$7
  # truncated is computed here, from the page count the producer reached, so the self-test drives
  # the same arithmetic live() drives instead of handing the builder a literal true. PAGE_LIMIT is
  # the highest page live() fetches; a producer that stopped because a page came back short is not
  # truncated, and one that stopped because it hit the limit is.
  local truncated=false
  case "${pages:-1}" in
    ''|*[!0-9]*)
      # A page count that is not a number cannot be compared, and a comparison that errors reads as
      # false - which would store "not truncated" for a list nobody counted. Fail closed instead.
      truncated=true ;;
    *) if [ "${pages:-1}" -gt "$PAGE_LIMIT" ]; then truncated=true; fi ;;
  esac
  # MUTANT=number_truncated puts back the shape this defect had: a number where the refusal reads
  # for the string true. It exists so the cases can be shown to go red if that ever comes back.
  if [ "${MUTANT:-}" = "number_truncated" ]; then
    if [ "$truncated" = "true" ]; then truncated=1; else truncated=0; fi
  fi
  jq -n --arg h "$head" --argjson m "${mergeable:-null}" --slurpfile hits "$hitsfile" \
     --slurpfile pl "$pathsfile" --argjson bt "${touched:-[]}" --argjson tr "$truncated" \
     '{head:$h, mergeable:$m, files:($pl[0] // []), files_truncated:$tr, rpc_hits:($hits[0] // []), base_touched:$bt}' > "$out"
}

harness_paths() {
  # One path filter per line, read from the pull_request trigger of the harness workflow. Exits
  # non-zero on anything this reader cannot reproduce exactly, and the caller then REQUIRES the
  # check: a matcher looser than GitHub over-requires and is merely annoying, a matcher tighter
  # than GitHub under-requires, and that is the fail-open direction.
  local wf=$1
  [ -f "$wf" ] || { echo "the workflow file is not in this checkout"; return 3; }
  python3 - "$wf" <<'PYEOF'
import os, re, sys
path = sys.argv[1]
try:
    text = open(path, encoding='utf-8').read()
except OSError as exc:
    print("unreadable: %s" % exc); sys.exit(3)
lines = text.split('\n')
start = None
for i, line in enumerate(lines):
    if re.match(r'^on:\s*$', line):
        start = i; break
if start is None:
    print("no top-level on: block"); sys.exit(4)
i = start + 1
pr = None
while i < len(lines):
    line = lines[i]
    if not line.strip() or line.lstrip().startswith('#'):
        i += 1; continue
    indent = len(line) - len(line.lstrip())
    if indent == 0:
        break
    if indent == 2 and re.match(r'^  pull_request:\s*$', line):
        pr = i; break
    if indent == 2 and re.match(r'^  pull_request:\s*\[', line):
        print("pull_request is a flow list, which this reader does not implement"); sys.exit(5)
    i += 1
if pr is None:
    print("no pull_request trigger"); sys.exit(6)
i = pr + 1
paths = None
while i < len(lines):
    line = lines[i]
    if not line.strip() or line.lstrip().startswith('#'):
        i += 1; continue
    indent = len(line) - len(line.lstrip())
    if indent <= 2:
        break
    if re.match(r'^\s*paths-ignore:\s*$', line):
        print("paths-ignore is present, which this reader does not implement"); sys.exit(7)
    if re.match(r'^\s*paths:\s*$', line):
        j = i + 1
        out = []
        while j < len(lines):
            m = re.match(r'^\s*-\s*(.+?)\s*$', lines[j])
            if not m:
                break
            v = m.group(1).split(' #')[0].strip()
            if len(v) >= 2 and v[0] == v[-1] and v[0] in "'\"":
                v = v[1:-1]
            out.append(v); j += 1
        paths = out
        break
    i += 1
if not paths:
    print("no paths: list under the pull_request trigger"); sys.exit(8)
def glob_to_re(g):
    # GitHub's path filters: * does not cross /, ** does, ? is one non-/ character, and a leading
    # **/ also matches zero directories. Translated here so the gate matches what GitHub matches.
    out = []
    i = 0
    if g.startswith('**/'):
        # POSIX ERE, because bash =~ cannot compile a non-capturing group: it returns 2 and a
        # non-match is read as an exemption. MUTANT=python_group puts that syntax back.
        if os.environ.get('MUTANT') == 'python_group':
            out.append('(?:.*/)?')
        else:
            out.append('(.*/)?')
        i = 3
    while i < len(g):
        if g.startswith('**/', i):
            # A mid-pattern **/ also matches zero directories: supabase/**/*.sql matches
            # supabase/a.sql, which a plain .*/ would not. Not reachable with today's filter, and
            # a trap for whoever edits it next. MUTANT=python_group puts the uncompilable syntax
            # back here too, so globmid has a red case of its own.
            if os.environ.get('MUTANT') == 'python_group':
                out.append('(?:.*/)?')
            else:
                out.append('(.*/)?')
            i += 3
        elif g.startswith('**', i):
            out.append('.*'); i += 2
        elif g[i] == '*':
            out.append('[^/]*'); i += 1
        elif g[i] == '?':
            out.append('[^/]'); i += 1
        else:
            out.append(re.escape(g[i])); i += 1
    return ''.join(out)

for v in paths:
    if v.startswith('!'):
        print("a negated pattern is present: %s" % v); sys.exit(9)
    if '{' in v or '[' in v:
        print("an unsupported glob construct is present: %s" % v); sys.exit(9)
    print("%s\t%s" % (v, glob_to_re(v)))
PYEOF
}

harness_required_reason() {
  # 0 = the check is required for this diff, 1 = exempt. The reason is printed either way, so a
  # green is never silent about a suite it skipped.
  local files=("$@") wf out rc pat f
  wf="$GATE_ROOT/.github/workflows/harness-suites.yml"
  if [ "${MUTANT:-}" = "no_harness_paths" ]; then
    echo "the path-aware requirement is off in this mutant build"
    return 1
  fi
  out=$(harness_paths "$wf" 2>&1); rc=$?
  if [ "$rc" != 0 ]; then
    echo "the paths filter in .github/workflows/harness-suites.yml cannot be read exactly ($out), so the check is required rather than exempt"
    return 0
  fi
  if [ "${MUTANT:-}" = "no_harness_exempt" ]; then
    echo "the exemption is off in this mutant build"
    return 0
  fi
  while IFS=$'\t' read -r pat re; do
    [ -n "$pat" ] || continue
    for f in "${files[@]}"; do
      if [[ "$f" =~ ^${re}$ ]]; then
        echo "the diff touches $f, which matches '$pat' in .github/workflows/harness-suites.yml"
        return 0
      fi
    done
  done <<< "$out"
  echo "the diff touches none of the paths .github/workflows/harness-suites.yml filters on ($(printf '%s' "$out" | cut -f1 | paste -sd ',' - | sed 's/,/, /g'))"
  return 1
}

ctx_row() {
  # One required context as "status|conclusion|app", from the same checks.json the gate reads. The
  # gate and the wait both call this, so there is one place that decides what a context's state is.
  jq -r --arg n "$2" '[.[]|select(.name==$n or (.name|startswith($n+" ")))]|sort_by(.completed_at//"")|last|"\(.status // "MISSING")|\(.conclusion // "-")|\(.app // "-")"' "$1/checks.json"
}

wait_for_peers() {
  # The gate starts from the same pull_request event as the contexts it judges, so it usually reads
  # them while they are still queued, prints PENDING for each, and reports failure - a red that
  # nothing re-runs when a peer completes. Waiting is the only way to tell "not finished yet" from
  # "failed". Returns 0 when every required context has completed, 3 when the deadline passed with
  # work still in flight, which is INCONCLUSIVE and is not a refusal.
  local dir=$1 deadline running ctx row headnow
  deadline=$(( $(clock) + WAIT_DEADLINE ))
  while :; do
    # A run whose head has been superseded has nothing left to judge: the contexts it is waiting for
    # belong to a commit that is no longer being built. Stopping here costs one poll interval. Left
    # to run, it would wait out the whole deadline and then report INCONCLUSIVE about a dead head -
    # and because this workflow never cancels a run (a cancelled run leaves a cancelled check at
    # the head), that wait would happen on every push. It cannot change a verdict: gate() refuses
    # on the same mismatch a moment later.
    if [ -n "${EXPECT_HEAD:-}" ] && [ -n "${PR_API:-}" ]; then
      headnow=$(api "$PR_API" | jq -r '.head.sha // empty' 2>/dev/null)
      if [ -n "$headnow" ] && [ "$headnow" != "$EXPECT_HEAD" ]; then
        echo "STOPPED: this run was created for $EXPECT_HEAD and the head is now $headnow, so it stopped waiting for contexts at a head that is no longer being built"
        return 2
      fi
    fi
    refresh_checks "$dir"
    running=""
    for ctx in "${REQUIRED_CONTEXTS[@]}"; do
      if [ "$ctx" = "Harness suites" ] && ! harness_required_reason "$(jq -r '.files[]?' "$dir/pr.json")" >/dev/null; then
        continue
      fi
      row=$(ctx_row "$dir" "$ctx")
      case "$row" in
        completed\|*) ;;
        *)
          # MUTANT=pending_is_failure is the behaviour this wait exists to replace: a context that
          # has not finished yet is reported as a failure of the head.
          if [ "${MUTANT:-}" = "pending_is_failure" ]; then
            echo "REFUSED: $ctx has not completed ($row)"
            return 2
          fi
          running="$running$ctx ($row) " ;;
      esac
    done
    if [ -z "$running" ]; then return 0; fi
    if [ "$(clock)" -ge "$deadline" ]; then
      echo "INCONCLUSIVE: the gate could not judge this head. After ${WAIT_DEADLINE}s these contexts had not completed: $running"
      echo "INCONCLUSIVE: this is not a refusal - the gate did not judge the change. Re-run it once those contexts have concluded."
      echo "$REJUDGE"
      return 3
    fi
    nap "$WAIT_INTERVAL"
  done
}

classify_red_context() {
  # What the jobs API can prove about a red required context. Three outcomes and no fourth:
  #   NO-JOB      the run posted no job under this name, so nothing ran under it at all
  #   FAILED-STEP the job exists and the step that failed is named, with how many steps after it
  #               never ran, so a reader can see whether a setup step stopped the job or a test
  #               step is what failed
  #   CANNOT-TELL the jobs could not be read, or the job has no steps, so the check run alone
  #               cannot tell a job that never started from a test that failed
  # It never guesses a cause. "Start local database failed" is a fact; "the runner had a port
  # collision" is not, and this function does not say it.
  local dir=$1 ctx=$2 jf="$1/jobs.json" job steps fname fnum after
  local CT="  CANNOT-TELL: the jobs of the failing run could not be read, so this check run alone cannot tell a job that never started from a test that failed. Open the run's job page for the step log, or re-run the failed jobs and see whether it recurs."
  if [ "${MUTANT:-}" = "blind_step_classification" ]; then echo "$CT"; return 1; fi
  if [ ! -s "$jf" ]; then echo "$CT"; return 1; fi
  job=$(jq -r --arg n "$ctx" '[.[] | select(.name == $n or (.name | startswith($n + " ")))] | last // empty' "$jf")
  if [ -z "$job" ]; then
    echo "  NO-JOB: the run that posted '$ctx' has no job of that name, so nothing ran under it and no test in it could have failed"
    return 0
  fi
  steps=$(jq -r '(.steps // []) | length' <<<"$job")
  if [ "$steps" = "0" ]; then echo "$CT"; return 1; fi
  # Two calls, not one read: a step name contains spaces ("Run flutter test"), and a read that split
  # on whitespace would name the step "Run".
  fname=$(jq -r '[(.steps // [])[] | select(.conclusion == "failure")] | last // {} | .name // "-"' <<<"$job")
  fnum=$(jq -r '[(.steps // [])[] | select(.conclusion == "failure")] | last // {} | .number // 0' <<<"$job")
  if [ "$fname" = "-" ]; then echo "$CT"; return 1; fi
  after=$(jq -r --argjson k "$fnum" '[(.steps // [])[] | select(.number > $k)] | length' <<<"$job")
  echo "  FAILED-STEP: job '$(jq -r '.name' <<<"$job")' failed at step '$fname' (step $fnum of $steps); $after step(s) after it never ran"
  echo "  That is what failed, not why. If the failing step is a setup step and the tests never ran, re-running the failed job is the first move; if it is a test step, the change is what failed."
  return 0
}

gate() {
  local dir=$1 produced=$2 approved=${3:-}
  local head; head=$(jq -r .head "$dir/pr.json")
  # A run is created for one head and posts a conclusion against it. If the head moved while this
  # run was working, the conclusion would describe a commit nothing here looked at. The caller that
  # knows which head it asked about passes it in EXPECT_HEAD; a mismatch refuses rather than judging.
  if [ -n "${EXPECT_HEAD:-}" ] && [ "$head" != "$EXPECT_HEAD" ]; then
    echo "REFUSED: this run was created for $EXPECT_HEAD and the head is now $head, so a conclusion here would describe a commit this run never judged"
    echo "NOT MERGEABLE: 1 refusal(s)"; return 2
  fi
  local files=(); mapfile -t files < <(jq -r '.files[]?' "$dir/pr.json")
  local pnorm; pnorm=$(norm "$produced")
  local fails=0

  # 0. an empty or unreadable file list is a refusal, never "not money"
  if [ "${#files[@]}" -eq 0 ]; then
    echo "REFUSED: the changed-file list is empty or unreadable, so the gate cannot tell what this PR touches"
    echo "NOT MERGEABLE: 1 refusal(s)"; return 2
  fi
  # 0b. a truncated list can hide the path that would have required a context
  if [ "$(jq -r '.files_truncated // false' "$dir/pr.json")" = "true" ]; then
    echo "REFUSED: the changed-file list hit the page limit and was truncated, so a path that would require a context may be missing from it"
    echo "NOT MERGEABLE: 1 refusal(s)"; return 2
  fi

  if [ "$VERDICTS_ONLY" = "1" ]; then
    echo "MODE: verdicts only - the required contexts are not judged here, except Harness suites, which is judged in both modes because a paths-filtered workflow can fail to report at all; the verdicts and the base staleness are"
  fi
  # 1. contexts, exact or matrix-suffixed, from Actions only. Harness suites is conditional on the
  # diff in both modes; every other context is judged only when this run is not in verdicts-only
  # mode, because the required context `verdict-lanes` runs there and cannot see the diff.
  local ctx missing=0
  for ctx in "${REQUIRED_CONTEXTS[@]}"; do
    if [ "$VERDICTS_ONLY" = "1" ] && [ "$ctx" != "Harness suites" ]; then continue; fi
    local row st cc app
    row=$(ctx_row "$dir" "$ctx")
    st=${row%%|*}; cc=${row#*|}; cc=${cc%%|*}; app=${row##*|}
    if [ "$app" != "-" ] && [ "$app" != "github-actions" ]; then
      echo "REFUSED: the required context '$ctx' comes from app '$app', not Actions, so it does not count"
      fails=$((fails+1)); continue
    fi
    case "$st|$cc" in
      completed\|success) ;;
      MISSING\|-)
        if [ "$ctx" = "Harness suites" ]; then
          local why
          if why=$(harness_required_reason "${files[@]}"); then
            echo "REFUSED: Harness suites is required for this diff and has not reported: $why"
            missing=1
          else
            echo "NOT APPLICABLE: Harness suites (exempt: $why)"
          fi
          continue
        fi
        echo "PENDING: $ctx (MISSING)"; missing=1 ;;
      *)
        # A check that exists and is not a success refuses whatever the paths are. The exemption is
        # for a check that never reported, never for one that reported a failure.
        echo "PENDING: $ctx ($st|$cc)"; missing=1
        if [ "$st" = "completed" ] && [ "$cc" = "failure" ]; then classify_red_context "$dir" "$ctx" || true; fi ;;
    esac
  done
  [ "$missing" = 0 ] || fails=$((fails+1))

  # 2. verdicts naming this head
  local idx n total go_lanes=() hold_lanes=() l diag=() other_sha=()
  total=$(jq 'length' "$dir/comments.json")
  for ((idx=0; idx<total; idx++)); do
    local body v lane ch tag
    body=$(jq -r --argjson i "$idx" '.[$i].body // ""' "$dir/comments.json")
    v=$(verdict_of "$body")
    lane=$(norm "$(field_of "$body" "APPROVED BY")")
    ch=$(field_of "$body" "HEAD" | tr -d ' ')
    tag=$(jq -r --argjson i "$idx" '.[$i].url // empty' "$dir/comments.json")
    [ -n "$tag" ] || tag="comment at $(jq -r --argjson i "$idx" '.[$i].at // 0' "$dir/comments.json")"
    case "$v" in
      GO)
        # A refusal has to say which field is missing. "no GO naming the head" told a lane that had
        # written a real review that it had reviewed nothing, and it had to come back and ask.
        if [ -z "$ch" ]; then diag+=("$tag: VERDICT: GO with no HEAD line, so nothing says which head it approves")
        elif [ "$ch" != "$head" ]; then diag+=("$tag: HEAD $ch, which is not this head $head")
        elif [ -z "$lane" ]; then diag+=("$tag: HEAD $head but no APPROVED BY line, so no lane is named")
        else go_lanes+=("$lane"); fi ;;
      HOLD) hold_lanes+=("$lane|$(jq -r --argjson i "$idx" '.[$i].at // 0' "$dir/comments.json")") ;;
      NOGO) echo "REFUSED: a lane posted VERDICT: NO-GO, which approves nothing"; fails=$((fails+1)) ;;
      *) if printf '%s' "$body" | grep -qE '[0-9a-f]{40}'; then other_sha+=("$tag"); fi ;;
    esac
  done

  why_verdicts() {
    [ "${#diag[@]}" -gt 0 ] || [ "${#other_sha[@]}" -gt 0 ] || return 0
    echo "WHY: a verdict is three lines at the start of the comment - HEAD: <full 40-char sha>, VERDICT: GO, APPROVED BY: <lane>. Here is what the comments on this pull request were missing:"
    local d
    for d in "${diag[@]:-}"; do [ -n "$d" ] && echo "  $d"; done
    if [ "${#other_sha[@]}" -gt 0 ]; then
      echo "  ${#other_sha[@]} comment(s) name a head but are not in verdict form at all (no line starting VERDICT: GO), e.g. ${other_sha[0]}"
    fi
    return 0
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
      echo "REFUSED: a money-path change needs two distinct APPROVED BY values, neither the producing lane. A verdict is HEAD: <full sha>, VERDICT: GO, APPROVED BY: <lane>. Found: ${nonproducing[*]:-none}"
      why_verdicts
      fails=$((fails+1))
    fi
    if [ "$MUTANT" = "no_security" ]; then
      :
    elif grep -qx "$(norm "$SECURITY_LANE")" <<<"$(printf '%s\n' "${nonproducing[@]:-}")"; then
      :
    else
      echo "REFUSED: a money-path change needs a GO naming the head with APPROVED BY: $SECURITY_LANE. A verdict is HEAD: <full sha>, VERDICT: GO, APPROVED BY: <lane>. Found: ${nonproducing[*]:-none}"
      why_verdicts
      fails=$((fails+1))
    fi
  else
    if [ "${#nonproducing[@]}" -lt 1 ]; then
      echo "REFUSED: no GO naming the head from a lane other than the producing lane ($produced). A verdict is HEAD: <full sha>, VERDICT: GO, APPROVED BY: <lane>."
      why_verdicts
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
    echo "$REJUDGE"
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
  jq -nc --argjson names "$(printf '%s\n' "${CH[@]}" | jq -R . | jq -s .)" '$names|map({name:.,status:"completed",conclusion:(if .=="Harness suites" then "failure" else "success" end),app:"github-actions"})' > "$tmp/checks_harness_red.json"
  printf '%s' "{\"head\":\"$head\",\"files\":[\"lib/features/cart/presentation/cart_page.dart\",\"supabase/harness/1262_old_name.sh\"]}" > "$tmp/rename.json"
  printf '%s' "{\"head\":\"$head\",\"files\":[\"lib/features/cart/presentation/cart_page.dart\"],\"files_truncated\":true}" > "$tmp/trunc.json"
  # The jobs API behind a red context. Three shapes and nothing else: a run with no job under the
  # context's name, a job that stopped at a named step, and no jobs file at all because the call
  # could not be read.
  jq -nc --argjson names "$(printf '%s\n' "${CH[@]}" | jq -R . | jq -s .)" '$names|map({name:.,status:"completed",conclusion:(if .=="Test" then "failure" else "success" end),app:"github-actions",details_url:"https://github.com/o/r/actions/runs/1/job/2"})' > "$tmp/checks_test_red.json"
  printf '%s' '[{"name":"Test","conclusion":"failure","steps":[{"name":"Set up job","number":1,"status":"completed","conclusion":"success"},{"name":"Run flutter test","number":2,"status":"completed","conclusion":"failure"},{"name":"Upload report","number":3,"status":"completed","conclusion":"skipped"}]}]' > "$tmp/jobs_teststep.json"
  printf '%s' '[{"name":"Harness suites","conclusion":"failure","steps":[{"name":"Set up job","number":1,"status":"completed","conclusion":"success"}]}]' > "$tmp/jobs_nojob.json"
  # The producer's own construction, used here too. A fixture written by hand to match a guard proves
  # the guard agrees with the fixture, not with live(). files_truncated is passed as the string the
  # producer passes and --argjson stores a boolean, so the stored type and the comparison are the
  # same thing by construction rather than by agreement.
  printf '[]' > "$tmp/nohits.json"
  printf '%s' '["lib/features/cart/presentation/cart_page.dart"]' > "$tmp/p_code.json"
  printf '%s' '["supabase/migrations/1256_qr_shortfall_insurance_closed.sql"]' > "$tmp/p_supa.json"
  printf '%s' '["lib/features/cart/presentation/cart_page.dart","supabase/harness/1262_old_name.sh"]' > "$tmp/p_rename.json"
  write_pr_json "$tmp/code_live.json" "$head" null "$tmp/p_code.json" "$tmp/nohits.json" '[]' 1
  write_pr_json "$tmp/supa_live.json" "$head" null "$tmp/p_supa.json" "$tmp/nohits.json" '[]' 1
  write_pr_json "$tmp/rename_live.json" "$head" null "$tmp/p_rename.json" "$tmp/nohits.json" '[]' 1
  write_pr_json "$tmp/trunc_live.json" "$head" null "$tmp/p_code.json" "$tmp/nohits.json" '[]' "$((PAGE_LIMIT+1))"

  cmt() { jq -nc --arg b "$1" --argjson at "${2:-1}" '{author:"delwaqtyapp", body:$b, at:$at}'; }
  body() { printf 'HEAD: %s\nVERDICT: %s\nAPPROVED BY: %s\nPRODUCED BY: %s' "$1" "$2" "$3" "$4"; }

  run_case() { # name want dir produced approved commentsfile [checks] [text] [jobs] [not text]
    local name=$1 want=$2 dir=$3 produced=$4 approved=$5 cf=$6 checksf=${7:-} wanttext=${8:-} jobsf=${9:-} nottext=${10:-}
    local d2 out got ok=1
    d2=$(mktemp -d); cp "$dir" "$d2/pr.json"; cp "$cf" "$d2/comments.json"
    if [ -n "$checksf" ]; then cp "$checksf" "$d2/checks.json"; else cp "$tmp/checks_ok.json" "$d2/checks.json"; fi
    if [ -n "$jobsf" ]; then cp "$jobsf" "$d2/jobs.json"; fi
    out=$(gate "$d2" "$produced" "$approved" 2>&1); got=$?
    [ "$got" = "$want" ] || ok=0
    if [ -n "$wanttext" ] && ! grep -qF -- "$wanttext" <<<"$out"; then ok=0; fi
    if [ -n "$nottext" ] && grep -qF -- "$nottext" <<<"$out"; then ok=0; echo "      (found text that must not appear: $nottext)"; fi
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
  run_case "f verdict naming another head" 2 "$tmp/code.json" "CI lane" "" "$tmp/f.json" "" "no GO naming the head"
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
  # A red that does not say how to clear it invites the one fix that was removed: posting a green.
  run_case "z0 a refusal says how to re-judge this head" 2 "$tmp/money.json" "CI lane" "" "$tmp/a.json" "" "RE-JUDGE: this check is produced only by the merge gate job on a pull_request event"
  # One lane posting GO twice is still one lane. If the dedupe stops deduping, distinct holds the lane
  # twice and the two-lane count is met by a single reviewer, silently.
  w "$(cmt "$(body "$head" GO 'security reviewer' 'CI lane')" 2)" "$(cmt "$(body "$head" GO 'security reviewer' 'CI lane')" 3)" > "$tmp/dup.json"
  run_case "z2 the security lane posts GO twice on a money PR" 2 "$tmp/money.json" "CI lane" "" "$tmp/dup.json" "" "needs two distinct APPROVED BY values"
  w "$(cmt "$(body "$head" GO 'Security  Reviewer' 'CI lane')" 2)" "$(cmt "$(body "$head" GO 'security reviewer' 'CI lane')" 3)" > "$tmp/dup2.json"
  run_case "z3 the same lane written with different spacing and case is still one lane" 2 "$tmp/money.json" "CI lane" "" "$tmp/dup2.json" "" "needs two distinct APPROVED BY values"
  # The verdicts-only mode the required context runs in: contexts and staleness must not make it
  # red, and it must still refuse on the two things that are its own - no verdict naming this head,
  # and an unanswered HOLD.
  VERDICTS_ONLY=1
  run_case "z4 verdicts-only, contexts still running, verdicts at the head, diff outside the harness paths" 0 "$tmp/code.json" "CI lane" "" "$tmp/b.json" "$tmp/checks_none.json" "GATE PASS"
  # Harness suites is judged in both modes, and the diff decides whether a MISSING check is exempt.
  run_case "z11 verdicts-only, a supabase diff with Harness suites missing refuses" 2 "$tmp/supa_live.json" "CI lane" "" "$tmp/b.json" "$tmp/checks_none.json" "Harness suites is required for this diff"
  run_case "z12 verdicts-only, a supabase diff with Harness suites red refuses" 2 "$tmp/supa_live.json" "CI lane" "" "$tmp/b.json" "$tmp/checks_harness_red.json" "PENDING: Harness suites"
  run_case "z13 verdicts-only, a client-only diff passes without Harness suites and names the paths it looked at" 0 "$tmp/code_live.json" "CI lane" "" "$tmp/b.json" "$tmp/checks_none.json" "NOT APPLICABLE: Harness suites"
  run_case "z5 verdicts-only, no verdict naming this head" 2 "$tmp/code.json" "CI lane" "" "$tmp/f.json" "" "no GO naming the head"
  run_case "z6 verdicts-only, unanswered security HOLD" 2 "$tmp/money.json" "CI lane" "" "$tmp/d.json" "" "posted a HOLD"
  run_case "z7 verdicts-only, base moved over a file this PR changes" 2 "$tmp/stale.json" "CI lane" "" "$tmp/a.json" "" "the base branch moved"
  VERDICTS_ONLY=0
  EXPECT_HEAD=$other
  run_case "z8 a run created for another head refuses rather than judging this one" 2 "$tmp/code.json" "CI lane" "" "$tmp/a.json" "" "this run was created for"
  unset EXPECT_HEAD
  # A refusal must name the field, not just say the verdict is not there.
  w "$(cmt "VERDICT: GO
APPROVED BY: code reviewer
PRODUCED BY: CI lane" 2)" > "$tmp/nohead.json"
  w "$(cmt "code reviewer GO - reviewed $head, all paths read" 2)" > "$tmp/house.json"
  run_case "z9 a GO with no HEAD line names the missing field" 2 "$tmp/code.json" "CI lane" "" "$tmp/nohead.json" "" "no HEAD line"
  run_case "z10 the old house style is named as not in verdict form" 2 "$tmp/code.json" "CI lane" "" "$tmp/house.json" "" "not in verdict form"
  # The exemption is for a check that never reported. A check that reported a failure refuses
  # whatever the paths are, so a red Harness suites on a client-only diff must not slip through.
  run_case "z14 a client-only diff with Harness suites red still refuses" 2 "$tmp/code_live.json" "CI lane" "" "$tmp/a.json" "$tmp/checks_harness_red.json" "PENDING: Harness suites"
  # The three shapes a red context can have when the gate goes to the API for the reason. The middle
  # case is the one that matters: a test step that failed must read as a test step that failed, not
  # as "cannot tell", because a real red dressed as an inconclusive is the failure mode this block
  # exists to avoid.
  run_case "z17 a red context whose run has no job of that name" 2 "$tmp/code_live.json" "CI lane" "" "$tmp/a.json" "$tmp/checks_test_red.json" "NO-JOB" "$tmp/jobs_nojob.json"
  run_case "z18 a red context that stopped at a test step is named, not called cannot-tell" 2 "$tmp/code_live.json" "CI lane" "" "$tmp/a.json" "$tmp/checks_test_red.json" "FAILED-STEP: job 'Test' failed at step 'Run flutter test' (step 2 of 3); 1 step(s) after it never ran" "$tmp/jobs_teststep.json" "CANNOT-TELL"
  run_case "z19 a red context whose jobs could not be read says cannot-tell" 2 "$tmp/code_live.json" "CI lane" "" "$tmp/a.json" "$tmp/checks_test_red.json" "CANNOT-TELL"
  run_case "z15 a truncated changed-file list refuses, built by the producer" 2 "$tmp/trunc_live.json" "CI lane" "" "$tmp/a.json" "" "truncated"
  run_case "z16 a rename out of supabase/ still requires Harness suites, because previous_filename is in the list" 2 "$tmp/rename_live.json" "CI lane" "" "$tmp/a.json" "$tmp/checks_none.json" "Harness suites is required for this diff"
  local rep=0 rc
  for i in $(seq 1 20); do
    is_money $(jq -r '.files[]' "$tmp/bigmoney.json") ; rc=$?
    [ "$rc" = 0 ] || rep=$((rep+1))
  done
  if [ "$rep" = 0 ] && ! is_money lib/features/cart/presentation/cart_page.dart; then pass=$((pass+1)); echo "  OK:  is_money answers money for 300 paths 20 of 20 times, and non-money for a client path"
  else failn=$((failn+1)); echo "FAIL  is_money lost $rep of 20 calls on 300 money paths, or called a client path money"; fi

  # live()'s own pagination, with api() stubbed: the producer stops at the page limit on a full
  # page and writes a boolean that says so, and stops on a short page and writes one that says it
  # did not. This is the seam the last two rounds missed - the fixture never touched live().
  stub_live() {
    local out=$1 last=$2
    (
      TOKEN=stub PR_JSON_OUT="$out" STUB_LAST="$last"
      api() {
        case "$1" in
          */pulls/999) printf '{"head":{"sha":"%s"},"base":{"sha":"%s"},"mergeable":true}' "$head" "$head" ;;
          */files*)
            local pg=${1##*page=}
            if [ "$pg" -lt "$STUB_LAST" ]; then
              jq -nc --arg p "$pg" '[range(100)|{filename:("lib/f\($p)/\(.).dart"),patch:""}]'
            else
              jq -nc --arg p "$pg" '[range(3)|{filename:("lib/f\($p)/\(.).dart"),patch:""}]'
            fi ;;
          *) printf '[]' ;;
        esac
      }
      live 999 stub/repo >/dev/null 2>&1
    )
  }
  stub_live "$tmp/live31.json" "$((PAGE_LIMIT+1))"
  if [ -f "$tmp/live31.json" ]; then
    lt31=$(jq -r '.files_truncated|type' "$tmp/live31.json"); lv31=$(jq -r '.files_truncated' "$tmp/live31.json")
    if [ "$lt31" = "boolean" ] && [ "$lv31" = "true" ]; then pass=$((pass+1)); echo "  OK:  livetrunc: live() stopped at the page limit and wrote files_truncated as a boolean true"
    else failn=$((failn+1)); echo "FAIL  livetrunc: live() stopped at the page limit and wrote $lt31 ($lv31), wanted boolean true"; fi
  else failn=$((failn+1)); echo "FAIL  livetrunc: live() wrote no pr.json"; fi
  stub_live "$tmp/live3.json" 2
  if [ -f "$tmp/live3.json" ]; then
    st=$(jq -r '.files_truncated|type' "$tmp/live3.json"); sv=$(jq -r '.files_truncated' "$tmp/live3.json")
    if [ "$st" = "boolean" ] && [ "$sv" = "false" ]; then pass=$((pass+1)); echo "  OK:  liveshort: live() stopped on a short page and wrote files_truncated as a boolean false"
    else failn=$((failn+1)); echo "FAIL  liveshort: live() stopped on a short page and wrote $st ($sv), wanted boolean false"; fi
  else failn=$((failn+1)); echo "FAIL  liveshort: live() wrote no pr.json"; fi

  # The stored type is the comparison's type. If this ever goes back to a number the refusal is dead,
  # and z15 is the only thing that would notice. The producer's own arithmetic is exercised here: a
  # producer that stopped at the page limit is truncated, one that stopped on a short page is not.
  write_pr_json "$tmp/limit_live.json" "$head" null "$tmp/p_code.json" "$tmp/nohits.json" '[]' "$PAGE_LIMIT"
  lt=$(jq -r '.files_truncated|type' "$tmp/limit_live.json"); lv=$(jq -r '.files_truncated' "$tmp/limit_live.json")
  if [ "$lt" = "boolean" ] && [ "$lv" = "false" ]; then pass=$((pass+1)); echo "  OK:  a producer that stopped at page $PAGE_LIMIT on a short page is not truncated"
  else failn=$((failn+1)); echo "FAIL  a producer that stopped at page $PAGE_LIMIT on a short page stored $lt ($lv), wanted boolean false"; fi
  tt=$(jq -r '.files_truncated|type' "$tmp/trunc_live.json"); tv=$(jq -r '.files_truncated' "$tmp/trunc_live.json")
  if [ "$tt" = "boolean" ] && [ "$tv" = "true" ]; then pass=$((pass+1)); echo "  OK:  the producer stores files_truncated as a boolean ($tv), which is what the refusal compares"
  else failn=$((failn+1)); echo "FAIL  the producer stored files_truncated as $tt ($tv), and the refusal compares it to the string true"; fi

  # GitHub's glob semantics through the reader: * does not cross /, ** does. A filter of supabase/*
  # must not match a path two directories deeper, or the gate refuses for a run that never existed.
  local save_root=$GATE_ROOT
  mkdir -p "$tmp/root/.github/workflows"
  printf 'on:\n  pull_request:\n    paths:\n      - "supabase/*"\n' > "$tmp/root/.github/workflows/harness-suites.yml"
  GATE_ROOT="$tmp/root"
  if harness_required_reason "supabase/harness/deep/x.sh" >/dev/null; then failn=$((failn+1)); echo "FAIL  supabase/* matched supabase/harness/deep/x.sh, which GitHub would not match"
  else pass=$((pass+1)); echo "  OK:  supabase/* does not match supabase/harness/deep/x.sh, as GitHub does not"; fi
  if harness_required_reason "supabase/x.sh" >/dev/null; then pass=$((pass+1)); echo "  OK:  supabase/* matches supabase/x.sh, as GitHub does"
  else failn=$((failn+1)); echo "FAIL  supabase/* did not match supabase/x.sh"; fi
  # A leading **/ must match a path at the root as well as one under a directory. The translation
  # for it is a group, and a group in the wrong syntax fails to compile - bash returns 2 from =~ and
  # the non-match is read as an exemption, which is the dangerous direction.
  printf 'on:\n  pull_request:\n    paths:\n      - "**/*.sql"\n' > "$tmp/root/.github/workflows/harness-suites.yml"
  if harness_required_reason "supabase/tests/1262_x.sql" >/dev/null; then pass=$((pass+1)); echo "  OK:  globdeep: **/*.sql matches supabase/tests/1262_x.sql, as GitHub does"
  else failn=$((failn+1)); echo "FAIL  globdeep: **/*.sql did not match supabase/tests/1262_x.sql - the group did not compile, and a non-match is an exemption"; fi
  if harness_required_reason "x.sql" >/dev/null; then pass=$((pass+1)); echo "  OK:  globroot: **/*.sql matches a path at the root, as GitHub does"
  else failn=$((failn+1)); echo "FAIL  globroot: **/*.sql did not match x.sql at the root"; fi
  if harness_required_reason "docs/readme.md" >/dev/null; then failn=$((failn+1)); echo "FAIL  globdoc: **/*.sql matched docs/readme.md"
  else pass=$((pass+1)); echo "  OK:  globdoc: **/*.sql does not match docs/readme.md"; fi
  # A mid-pattern **/ matches zero directories too, which neither * case reaches.
  printf 'on:\n  pull_request:\n    paths:\n      - "supabase/**/*.sql"\n' > "$tmp/root/.github/workflows/harness-suites.yml"
  if harness_required_reason "supabase/a.sql" >/dev/null; then pass=$((pass+1)); echo "  OK:  globmid: supabase/**/*.sql matches supabase/a.sql, as GitHub does"
  else failn=$((failn+1)); echo "FAIL  globmid: supabase/**/*.sql did not match supabase/a.sql - a mid-pattern **/ must match zero directories"; fi
  if harness_required_reason "supabase/x/y.sql" >/dev/null; then pass=$((pass+1)); echo "  OK:  globmid: supabase/**/*.sql matches supabase/x/y.sql"
  else failn=$((failn+1)); echo "FAIL  globmid: supabase/**/*.sql did not match supabase/x/y.sql"; fi
  GATE_ROOT=$save_root

  # The list the gate reasons about must carry both sides of a rename: a rename out of supabase/
  # would otherwise read as a client-only diff and exempt the harness suite it used to need.
  printf '%s' '[{"filename":"lib/a.dart"},{"filename":"pos/b.dart","previous_filename":"supabase/tests/c.sql"}]' > "$tmp/ren.json"
  ren=$(jq -r '[.[] | .filename, (.previous_filename // empty)] | unique | length' "$tmp/ren.json")
  if [ "$ren" = 3 ]; then pass=$((pass+1)); echo "  OK:  the path list carries both sides of a rename (3 paths from 2 files)"
  else failn=$((failn+1)); echo "FAIL  the path list dropped a rename side: got $ren paths, wanted 3"; fi

  # --- the wait, on a fake clock -------------------------------------------
  # A real deadline is twenty minutes; the clock and the sleep are the two things the wait reads,
  # so the test drives both and the deadline cases run in milliseconds.
  mkdir -p "$tmp/wd"
  write_pr_json "$tmp/wd/pr.json" "$head" null "$tmp/p_code.json" "$tmp/nohits.json" '[]' 1
  w_pending() {
    printf '%s' '[{"name":"Analyze & Format","status":"completed","conclusion":"success","completed_at":"a","app":"github-actions"},{"name":"Test","status":"in_progress","conclusion":null,"completed_at":null,"app":"github-actions"}]' > "$tmp/wd/checks.json"
  }
  w_done() {
    printf '%s' '[{"name":"Analyze & Format","status":"completed","conclusion":"success","completed_at":"a","app":"github-actions"},{"name":"Test","status":"completed","conclusion":"success","completed_at":"b","app":"github-actions"},{"name":"Secret scan","status":"completed","conclusion":"success","completed_at":"c","app":"github-actions"},{"name":"pgTAP RLS negative tests","status":"completed","conclusion":"success","completed_at":"d","app":"github-actions"},{"name":"adr-convention","status":"completed","conclusion":"success","completed_at":"e","app":"github-actions"}]' > "$tmp/wd/checks.json"
  }
  printf '1000' > "$tmp/now"; wpolls=0
  refresh_checks() { wpolls=$((wpolls+1)); if [ "$wpolls" -lt 3 ]; then w_pending; else w_done; fi; }
  FAKE_NOW_FILE="$tmp/now" WAIT_DEADLINE=300 WAIT_INTERVAL=20 wait_for_peers "$tmp/wd" > "$tmp/w1.out" 2>&1; w1=$?
  if [ "$w1" = 0 ] && [ "$wpolls" = 3 ]; then pass=$((pass+1)); echo "  OK:  waitgreen: the wait returned 0 after $wpolls polls, when the last context completed"
  else failn=$((failn+1)); echo "FAIL  waitgreen: the wait returned $w1 after $wpolls polls, wanted 0 after 3"; fi
  printf '1000' > "$tmp/now"
  refresh_checks() {
    printf '%s' '[{"name":"Analyze & Format","status":"completed","conclusion":"success","completed_at":"a","app":"github-actions"},{"name":"Test","status":"completed","conclusion":"failure","completed_at":"b","app":"github-actions"},{"name":"Secret scan","status":"completed","conclusion":"success","completed_at":"c","app":"github-actions"},{"name":"pgTAP RLS negative tests","status":"completed","conclusion":"success","completed_at":"d","app":"github-actions"},{"name":"adr-convention","status":"completed","conclusion":"success","completed_at":"e","app":"github-actions"}]' > "$tmp/wd/checks.json"
  }
  FAKE_NOW_FILE="$tmp/now" WAIT_DEADLINE=300 WAIT_INTERVAL=20 wait_for_peers "$tmp/wd" > "$tmp/w2.out" 2>&1; w2=$?
  if [ "$w2" = 0 ]; then pass=$((pass+1)); echo "  OK:  waitred: a completed failure ends the wait with 0 and is left to the gate to refuse"
  else failn=$((failn+1)); echo "FAIL  waitred: the wait returned $w2 on a completed failure, wanted 0 so the gate refuses it"; fi
  printf '1000' > "$tmp/now"
  refresh_checks() { w_pending; }
  FAKE_NOW_FILE="$tmp/now" WAIT_DEADLINE=60 WAIT_INTERVAL=20 wait_for_peers "$tmp/wd" > "$tmp/w3.out" 2>&1; w3=$?
  if [ "$w3" = 3 ] && grep -q "INCONCLUSIVE" "$tmp/w3.out" && grep -q "Test" "$tmp/w3.out" && ! grep -q "REFUSED" "$tmp/w3.out"; then
    pass=$((pass+1)); echo "  OK:  waitdeadline: at the deadline the wait returned 3, named Test, and did not say REFUSED"
  else failn=$((failn+1)); echo "FAIL  waitdeadline: returned $w3, wanted 3 with INCONCLUSIVE naming Test and no REFUSED: $(head -1 "$tmp/w3.out")"; fi
  unset -f refresh_checks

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
  mutate no_sticky_hold d
  mutate no_money_paths a
  mutate no_rpc_rule n
  mutate no_staleness u
  # Both directions of the path-aware harness rule: without the requirement a supabase diff passes
  # with the suite silent, and without the exemption every client-only diff is refused.
  mutate no_harness_paths z11
  mutate no_harness_exempt z13
  # The defect that started this: the producer stored a number and the refusal compared it to the
  # string true. Without the boolean, the type assertion and z15 both have to go red.
  mutate number_truncated z15
  # The translation group in Python syntax: bash =~ cannot compile it, returns 2, and the non-match
  # is read as an exemption, so a **/ filter stops requiring the suite it exists to require.
  mutate python_group globdeep globroot globmid
  # The race itself: a context still running reported as a failure of the head.
  mutate pending_is_failure waitdeadline
  # A red context reported as an unreadable one: without the classification a test step that failed
  # reads as "cannot tell", which dresses a real red as an inconclusive.
  mutate blind_step_classification z18
  echo "mutations: $([ "$rc" = 0 ] && echo 'every rule has a red case' || echo 'A RULE HAS NO RED CASE')"
  return $rc
}

# --- live mode ---------------------------------------------------------------
# Reads the API and writes the same three fixture files the self-test writes, so the code that
# runs in CI is the code the cases exercise.
api() { curl -sS -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" "$@"; }

refresh_checks() {
  # Re-read the check runs at the head. CHECKS_URL is set by live(); the self-test replaces this
  # function, which is how the wait is driven without a network or a real clock.
  api "$CHECKS_URL" | jq '[.check_runs[] | {id, name, status, conclusion, completed_at, details_url, app: (.app.slug // "none")}]' > "$1/checks.json"
}

refresh_jobs() {
  # The jobs and their steps for every run that posted a red required context. A check run's own
  # conclusion says a job failed; it does not say which step failed or whether the tests in it ran
  # at all. This is the call that can say so, and it needs actions: read, which the workflow asks
  # for and which reads nothing else.
  local dir=$1 run jobs_all='[]' rid ctx row url jf
  for ctx in "${REQUIRED_CONTEXTS[@]}"; do
    row=$(ctx_row "$dir" "$ctx")
    case "$row" in completed\|failure) ;; *) continue ;; esac
    url=$(jq -r --arg n "$ctx" '[.[] | select(.name == $n or (.name | startswith($n + " ")))] | last | .details_url // empty' "$dir/checks.json")
    rid=$(printf '%s' "$url" | sed -n 's#.*/actions/runs/\([0-9]\{1,\}\).*#\1#p')
    [ -n "$rid" ] || continue
    jf="$dir/jobs_$rid.json"
    if [ ! -s "$jf" ]; then api "https://api.github.com/repos/$REPO/actions/runs/$rid/jobs?per_page=100" > "$jf" 2>/dev/null || : ; fi
    [ -s "$jf" ] || continue
    jobs_all=$(jq -c --slurpfile j "$jf" '. + [ ($j[0].jobs // [])[] | {name, conclusion, html_url, steps: [(.steps // [])[] | {name, number, status, conclusion}]} ]' <<<"$jobs_all")
  done
  printf '%s' "$jobs_all" > "$dir/jobs.json"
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
    page=$((page+1))
    if [ "$page" -gt "$PAGE_LIMIT" ]; then break; fi
  done
  if [ ! -f "$dir/page_1.json" ]; then
    echo "REFUSED: the changed-file list could not be read for #$n, so the gate cannot tell what it touches"
    echo "NOT MERGEABLE: 1 refusal(s)"; return 2
  fi
  jq -s 'add // []' "$dir"/page_*.json > "$dir/files.json"
  # A rename moves a path. previous_filename is where the file was, and GitHub's path filters see
  # the old path too, so both go into the list the gate reasons about - the money rule as well as
  # the harness requirement.
  jq '[.[] | .filename, (.previous_filename // empty)] | unique' "$dir/files.json" > "$dir/paths.json"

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
    touched=$(api "$api/compare/$mb...$base_sha" | jq -r --slurpfile prf "$dir/paths.json" \
      '[.files[]?.filename] as $b | [$prf[0][]] as $p | $b[] | select(. as $x | $p | index($x))' | jq -R . | jq -s .)
  else
    touched='[]'
  fi

  write_pr_json "$dir/pr.json" "$head" "$mergeable" "$dir/paths.json" "$dir/rpc_hits.json" "${touched:-[]}" "$page"
  # The self-test drives live() with a stubbed api() and reads the pr.json the producer wrote, so
  # the producer path is exercised and not only the builder.
  if [ -n "${PR_JSON_OUT:-}" ]; then cp "$dir/pr.json" "$PR_JSON_OUT"; fi

  api "$api/issues/$n/comments?per_page=100" |
    jq --arg login "$VERDICT_LOGIN" '[ .[] | select(.user.login == $login) | {author:.user.login, body:(.body // ""), at:(.created_at|fromdateiso8601), url:(.html_url // "")} ]' \
    > "$dir/comments.json"

  CHECKS_URL="$api/commits/$head/check-runs?per_page=100"
  refresh_checks "$dir"
  refresh_jobs "$dir"

  local produced
  produced=$(jq -r '[.[] | select((.body|test("(?m)^VERDICT:\\s*GO"))) | .body | capture("(?m)^PRODUCED BY:[ ]*(?<p>.+)$").p] | unique | join(" | ")' "$dir/comments.json" 2>/dev/null || true)
  echo "head: $head"
  echo "produced by (read from the verdict text, not authenticated): ${produced:-not stated}"
  if [ -z "$produced" ]; then
    echo "REFUSED: no GO verdict states PRODUCED BY, so the gate cannot tell whether the approving lane produced the change"
    echo "NOT MERGEABLE: 1 refusal(s)"; return 2
  fi
  case "$produced" in *" | "*) echo "REFUSED: the GO verdicts disagree about PRODUCED BY: $produced"; echo "NOT MERGEABLE: 1 refusal(s)"; return 2 ;; esac
  if [ "${mergeable:-null}" = "false" ]; then echo "REFUSED: GitHub reports the pull request as not mergeable"; echo "NOT MERGEABLE: 1 refusal(s)"; return 2; fi

  # Full mode judges the required contexts, so it has to wait for them: it starts from the same
  # event they start from, and reading them while they are queued is what made it report PENDING
  # and then failure at a head nothing re-ran. Verdicts-only mode judges the verdicts and the base,
  # not the contexts, so it does not wait.
  PR_API="$api/pulls/$n"
  if [ "$VERDICTS_ONLY" != "1" ]; then
    local w; wait_for_peers "$dir"; w=$?
    if [ "$w" = 3 ]; then
      if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
        { echo "## merge gate: #$n at \`$head\` - INCONCLUSIVE"; echo '```'; echo "the gate waited ${WAIT_DEADLINE}s and could not judge this head; the contexts still running are named in the log above. This is not a refusal."; echo '```'; } >> "$GITHUB_STEP_SUMMARY"
      fi
      rm -rf "$dir"
      return 3
    fi
  fi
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
    while [ $# -gt 0 ]; do case "$1" in --repo) REPO=$2; shift 2 ;; --verdicts-only) VERDICTS_ONLY=1; shift ;; *) shift ;; esac; done
    live "$PRN" "$REPO"; exit $? ;;
  "") echo "usage: merge_gate.sh --pr N --repo owner/name [--verdicts-only] | --self-test [--mutants]" >&2; exit 2 ;;
  *) echo "merge_gate.sh: merge-side mode is not wired; use --pr N or --self-test" >&2; exit 9 ;;
esac
