#!/usr/bin/env bash
# Run every SQL test under supabase/tests, the loop the pgTAP job runs.
#
# This was the body of a `run: |` step in .github/workflows/ci.yml. It moved here
# so a second workflow can run exactly this loop instead of a copy of it that drifts:
# .github/workflows/branch-pgtap.yml runs it on a branch that has no pull request,
# which is the case that had no CI at all. Nothing in the loop changed in the move;
# the only edit is the loss of the ten-space block indentation YAML required.
#
# ONLY_TEST_FILE narrows it to one file, and only workflow_dispatch sets that.
# GITHUB_STEP_SUMMARY is written when it is set, and skipped when it is not.

set +e
set -uo pipefail

set +e
set -uo pipefail
# Assertions must be forced on, not inherited. plpgsql.check_asserts is a
# session setting, so an ASSERT in a file that does not set it is a comment
# whenever the setting is off - and 210 of the 215 test files that assert
# do not set it. 984, 985, 999, 1000 and 1001 set it themselves; every other
# file inherits whatever the session happened to have. PGOPTIONS is passed by
# libpq to every connection this shell opens, so the setting is on before the
# first file runs and cannot be inherited as off from a runner default.
# The control in supabase/tests/000_check_asserts_control_test.sql fails if
# this line is removed or stops taking effect.
export PGOPTIONS="-c plpgsql.check_asserts=on"
DB="postgresql://postgres:postgres@localhost:54322/postgres"
EXCLUSION_CEILING=12
# One entry per line, always <path>|<reason>. The reason is enforced.
exclusions=(
  "supabase/tests/392_staging_audit_repair.sql|staging repair script, marked STAGING ONLY, not a migration"
  "supabase/tests/395_platform_credit_concurrency_staging.sql|committed-fixture two-session race that needs a staging database"
  "supabase/tests/428_suggestions_concurrency_staging.sql|committed-fixture two-session race that needs a staging database"
  "supabase/tests/400_race_setup.sql|committed fixtures for the two-session POS race, not a test"
  "supabase/tests/400_race_sale.sql|losing session of that race, meaningless unless the winner holds its transaction"
  "supabase/tests/400_race_sale_winner.sql|winning session of that race, holds its transaction open with pg_sleep"
  "supabase/tests/400_race_verify_cleanup.sql|verify and cleanup half of that race"
  "supabase/tests/449_seed.sql|a fixture, not a test: applied in the same psql session as the 449 and 451 suites (see the prefix table below)"
  "supabase/tests/449_battery.sql|the 449 battery, run against two databases and diffed"
  "supabase/tests/reconcile_qa_wallets_reviewed.sql|one-off prod reconciliation from the Nov 23 ledger review"
)
if [ "${#exclusions[@]}" -gt "$EXCLUSION_CEILING" ]; then
  echo "::error::${#exclusions[@]} exclusions against a ceiling of $EXCLUSION_CEILING. A new exclusion needs its own PR and a raised ceiling, not a line here."
  exit 1
fi
excluded=()
for entry in "${exclusions[@]}"; do
  path="${entry%%|*}"
  why="${entry#*|}"
  if [ -z "$path" ] || [ -z "$why" ] || [ "$why" = "$entry" ]; then
    echo "::error::exclusion without a reason, or without a path: $entry"
    exit 1
  fi
  if [ ! -f "$path" ]; then
    echo "::error::an exclusion names a file that is not in the tree: $path"
    exit 1
  fi
  excluded+=("$path")
done
# Quarantine: files that exist, run, and still fail for a known reason. They are
# run on purpose, so a file that starts passing is caught and must leave this
# table. One entry per line: <path>|<class>|<owner>|<reason>. All four fields
# are enforced. QUARANTINE_CEILING must equal the number of lines exactly: the
# number only goes down, in the same commit that deletes the fixed file's line.
# Raising it needs the owner of this repo's word in the PR body, not an edit.
QUARANTINE_CEILING=24
quarantine=(
  "supabase/tests/400_pos_barcode_uniqueness_test.sql|STALE|cashier team|pos_create_sale raises at line 57 for the fixture sale"
  "supabase/tests/424_hardening_test.sql|STALE-PIN|cashier team|pos body md5 pin is older than the current body"
  "supabase/tests/445_cashier_type_gates_test.sql|STALE|cashier team|merchants.staff_settings column no longer exists"
  "supabase/tests/454_cashier_short_license_keys_test.sql|STALE|cashier team|legacy key path returns UNKNOWN_KEY"
  "supabase/tests/426_rls_wrap_merge_test.sql|SEC556|merchant team|reads merchants as authenticated, SELECT revoked by 556"
  "supabase/tests/merchant_order_contacts_regression.sql|BEHAVIOUR|merchant team|owning merchant cannot see customer contact"
  "supabase/tests/451_owner_surface_followups_test.sql|HARNESS|ci team|449_seed users survive the fixture drop, so a second consumer cannot re-seed"
  "supabase/tests/444_staff_admin_exec_test.sql|STALE|merchant team|type advertising is in neither or both partitions"
  "supabase/tests/notification_evidence_lockdown_regression.sql|SEC556|security reviewer|reads notification_destinations as authenticated, access revoked"
  "supabase/tests/service_table_lockdown_regression.sql|SEC556|security reviewer|reads whatsapp_otp_verifications as authenticated, access revoked"
  "supabase/tests/orders_rides_lockdown_regression.sql|SEC556|security reviewer|inserts public.rides as authenticated, INSERT no longer granted"
  "supabase/tests/405_storage_region_scope_test.sql|STALE|security reviewer|expects a region-scoped identity or driver or audio storage policy"
  "supabase/tests/412_provider_documents_bucket_test.sql|STALE|security reviewer|expects the provider_documents bucket to exist"
  "supabase/tests/413_redteam_r1_function_and_field_guards_test.sql|STALE|security reviewer|admin_effective_permissions now restricted to subject or active admin"
  "supabase/tests/418_product_featured_admin_only_test.sql|STALE|security reviewer|admin_effective_permissions now restricted to subject or active admin"
  "supabase/tests/414_otp_ip_cap_and_promo_read_lockdown_test.sql|STALE|security reviewer|414 function live check fails"
  "supabase/tests/443_whatsapp_otp_number_rebased_test.sql|STALE-PIN|security reviewer|source text check on request_whatsapp_otp"
  "supabase/tests/551_lookup_email_revoke_anon_test.sql|STALE|security reviewer|expects authenticated to keep lookup_email_by_phone"
  "supabase/tests/425_driver_locations_post_delivery_test.sql|STALE-PIN|security reviewer|staging policy not at expected target state"
  "supabase/tests/503_admin_order_hardening_test.sql|STALE|security reviewer|expects trigger orders_guard_sensitive, moved by 556"
  "supabase/tests/441_login_identifier_no_email_test.sql|BEHAVIOUR|security reviewer|phone resolution returns empty"
  "supabase/tests/campaign_region_admin_rpcs_regression.sql|BEHAVIOUR|security reviewer|admin RPC returns FORBIDDEN for the fixture admin"
  "supabase/tests/booking_commission_regression.sql|BEHAVIOUR|money chain|booking transition pending to inProgress is INVALID_TRANSITION: commission subject, so the money chain owns it"
  "supabase/tests/service_booking_lockdown_regression.sql|BEHAVIOUR|merchant team|provider completion pending to completed is INVALID_TRANSITION: the services vertical sits on the provider side of the merchant app"
)
if [ "${#quarantine[@]}" -ne "$QUARANTINE_CEILING" ]; then
  echo "::error::the quarantine has ${#quarantine[@]} lines but QUARANTINE_CEILING is $QUARANTINE_CEILING. Delete a fixed file's line and lower the ceiling in the same commit; raising it needs the repo owner's word in the PR body."
  exit 1
fi
declare -A quarantined=()
for entry in "${quarantine[@]}"; do
  IFS='|' read -r qpath qclass qowner qwhy <<< "$entry"
  if [ -z "$qpath" ] || [ -z "$qclass" ] || [ -z "$qowner" ] || [ -z "$qwhy" ]; then
    echo "::error::quarantine line needs path, class, owner and reason: $entry"
    exit 1
  fi
  if [ ! -f "$qpath" ]; then
    echo "::error::a quarantine line names a file that is not in the tree: $qpath"
    exit 1
  fi
  quarantined["$qpath"]="$qclass, owner $qowner"
done
# The vendor directory holds the pgTAP helper library, installed by its
# own step. It is out of scope here rather than excluded, so the exclusion
# table stays a list of tests we chose not to run.
mapfile -t all < <(find supabase/tests -name '*.sql' -not -path 'supabase/tests/vendor/*' -not -path 'supabase/tests/quarantine/*' | sort)
run=()
for f in "${all[@]}"; do
  keep=1
  for e in "${excluded[@]}"; do
    if [ "$f" = "$e" ]; then keep=0; break; fi
  done
  if [ "$keep" -eq 1 ]; then run+=("$f"); fi
done
echo "SQL files under supabase/tests (vendor out of scope): ${#all[@]}; excluded with a reason: ${#excluded[@]}; to run: ${#run[@]}"
# The counter that reports the counts below is tested here first: a counter
# that silently returns zero would look exactly like a suite that checks
# nothing, which is the defect the counts exist to make impossible. The step
# runs under `set +e` so one failing test file cannot hide the rest, so this
# check has to fail the job by hand or it would be a print and not a gate.
python3 tool/count_test_assertions.py --self-test || {
  echo "::error::the assertion counter's self-test failed, so the COUNT lines below cannot be trusted"
  exit 1
}
# The quarantine directory and the vendor directory are both skipped by
# discovery and appear on no list, so both are pinned BY NAME, not by a
# count: replacing the one file keeps a count the same and changes which
# test runs nowhere.
#
# Names come out of git NUL-delimited and are filtered here, never by a
# grep on line output: without -z git quotes any path with non-ASCII bytes
# ("caf\303\251.sql"), a `.sql$` match then misses it, and a file added to
# either directory would pass the pin. -z prints the name unquoted.
git_sql_files() {  # <path>; NUL-delimited, .sql only, sorted
  local p
  while IFS= read -r -d '' p; do
    case "$p" in *.sql) printf '%s\0' "$p" ;; esac
  done < <(git ls-files -z -- "$1") | sort -z
}
QUARANTINE_DIR_FILES=(
  "supabase/tests/quarantine/431_pharmacy_retirement_test.sql"
)
# vendor holds the pgTAP helper library and nothing else. It is skipped by
# discovery, so a test dropped here would run nowhere; hence the list.
VENDOR_FILES=(
  "supabase/tests/vendor/supabase_test_helpers_0_0_6.sql"
)
mapfile -d '' -t qdir_files < <(git_sql_files supabase/tests/quarantine)
mapfile -d '' -t vdir_files < <(git_sql_files supabase/tests/vendor)
if [ "${#qdir_files[@]}" -eq 0 ]; then qjoin=""; else qjoin=$(printf '%s|' "${qdir_files[@]}"); fi
qwant=$(printf '%s|' "${QUARANTINE_DIR_FILES[@]}")
if [ "$qjoin" != "$qwant" ]; then
  echo "::error::supabase/tests/quarantine must hold exactly the files pinned in QUARANTINE_DIR_FILES; found: ${qjoin:-none}. A file there does not run and is on no list: moving one in needs its own PR that changes this list, or add it to the quarantine array above, where it runs on purpose."
  exit 1
fi
if [ "${#vdir_files[@]}" -eq 0 ]; then vjoin=""; else vjoin=$(printf '%s|' "${vdir_files[@]}"); fi
vwant=$(printf '%s|' "${VENDOR_FILES[@]}")
if [ "$vjoin" != "$vwant" ]; then
  echo "::error::supabase/tests/vendor must hold only the pinned helper library; found: ${vjoin:-none}. A test placed there does not run."
  exit 1
fi
# Every tracked .sql under supabase/tests must land in exactly one bucket:
# run, excluded with a reason, quarantine, or vendor. Enumerated from git
# and not from the find above, because a check that starts from the buckets
# cannot fail: it would only re-examine files the buckets already produced.
accounted=("${run[@]}" "${excluded[@]}")
unaccounted=()
while IFS= read -r -d '' bucketf; do
  case "$bucketf" in
    supabase/tests/vendor/*|supabase/tests/quarantine/*) continue ;;
  esac
  bucketkeep=0
  for r in "${accounted[@]}"; do if [ "$bucketf" = "$r" ]; then bucketkeep=1; break; fi; done
  if [ "$bucketkeep" -eq 0 ]; then unaccounted+=("$bucketf"); fi
done < <(git_sql_files supabase/tests)
if [ "${#unaccounted[@]}" -gt 0 ]; then
  echo "::error::${#unaccounted[@]} SQL file(s) under supabase/tests are in no bucket, neither run nor excluded nor quarantine nor vendor: ${unaccounted[*]}"
  exit 1
fi
# A manual run can narrow this to one file. It runs AFTER the bucket check above,
# which asks whether every discovered file is in exactly one of run / excluded /
# quarantine / vendor: narrowing the run list before that check made 324 files look
# unaccounted for, which is a true statement about the narrowed list and a false one
# about the tree.
if [ -n "${ONLY_TEST_FILE:-}" ]; then
  # Three cases, not two. A file this job would run is narrowed to, as usual. A file
  # that is quarantined or excluded is ALSO accepted, alone, because that is the run
  # the quarantine triage needs: the evidence for a decision to promote it. Anything
  # else is refused by name, so the input can never name a path this job never
  # considered.
  narrowed=0
  for f in "${run[@]}"; do
    if [ "$f" = "$ONLY_TEST_FILE" ]; then narrowed=1; break; fi
  done
  note=""
  if [ "$narrowed" -ne 1 ]; then
    if [ -f "$ONLY_TEST_FILE" ] && [ -n "${quarantined[$ONLY_TEST_FILE]:-}" ]; then
      narrowed=1
      note="This file is quarantined (${quarantined[$ONLY_TEST_FILE]}): a green here does not unquarantine it, it is the evidence for a decision to."
      # Its verdict is the whole point of the run, so it is judged like any other
      # file - not excused as a known failure. Without this the job would report
      # QUARANTINED, as recorded, and pass, which is the opposite of what triage
      # asked for.
      unset 'quarantined[$ONLY_TEST_FILE]'
    else
      for e in "${excluded[@]}"; do
        if [ "$e" = "$ONLY_TEST_FILE" ] && [ -f "$ONLY_TEST_FILE" ]; then
          narrowed=1
          note="This file is on the exclusion list: a green here is evidence about the file, not a change to what this job runs."
          break
        fi
      done
    fi
  fi
  if [ "$narrowed" -ne 1 ]; then
    echo "::error::$ONLY_TEST_FILE is not a file this job would run: it is not under supabase/tests, or it does not exist. Name one of the ${#run[@]} files this job runs, or a quarantined or excluded file by its exact path, or leave the input empty for the full suite."
    exit 1
  fi
  {
    echo "## ONE FILE: \`$ONLY_TEST_FILE\` - this is NOT the full suite"
    echo ""
    echo "This run checked 1 of the ${#run[@]} files this job would otherwise run. A green here says nothing about the other $(( ${#run[@]} - 1 ))."
    if [ -n "$note" ]; then echo ""; echo "$note"; fi
  } >> "$GITHUB_STEP_SUMMARY"
  echo "manual run: only $ONLY_TEST_FILE, of ${#run[@]} this job would otherwise run. $note"
fi
# Fixtures a suite needs in the SAME session, applied in order:
# <pre-sql>|<fixture file>. 449_seed.sql creates public.zz449 and the
# personas the 449 and 451 suites read; a global seed step would leave
# those rows in a database every other file shares, which is a trap for
# the next suite someone writes. The pre-sql drops the fixture table
# first so a second consumer can apply it again in its own session, and
# the loop runs the same pre-sql again after the test, pass or fail, so
# the fixture cannot outlive the last consumer either.
declare -A prefix=(
  ["supabase/tests/449_customer_surface_hardening_test.sql"]="drop table if exists public.zz449 cascade|supabase/tests/449_seed.sql"
  ["supabase/tests/451_owner_surface_followups_test.sql"]="drop table if exists public.zz449 cascade|supabase/tests/449_seed.sql"
)
if [ $(( ${#run[@]} + ${#excluded[@]} )) -ne "${#all[@]}" ]; then
  echo "::error::files on disk (${#all[@]}) do not equal files to run (${#run[@]}) plus files excluded (${#excluded[@]})"
  exit 1
fi
# Each file gets its own psql session so one failure cannot hide the rest:
# the run reports every failing file, not just the first. Most of these
# files are not pgTAP, they fail by raising, so the exit code is the
# verdict; the pgTAP ones are caught by their own "not ok" lines.
failed=()
errored=()
still_failing=()
now_passing=()
passed=0
handed=0
# Print what a failing file actually captured. The reason sits in the
# middle as often as at the end: a raised exception carries its message
# on the ERROR line and its payload on DETAIL/CONTEXT, and a pgTAP
# assertion carries its message on a "# ..." diagnostic line under the
# "not ok". Printing only a tail, or only the not ok lines, is how a run
# came back saying two files failed with nothing in the log to say why.
# The ceiling keeps one noisy file from burying the rest of the run; past
# it every verdict-bearing line is printed in full.
OUTPUT_CEILING=400
dump_output() {
  local label=$1 file=$2 n
  n=$(wc -l < "$file")
  echo "    --- captured output of $label, $n lines ---"
  if [ "$n" -le "$OUTPUT_CEILING" ]; then
    sed 's/^/    /' "$file"
  else
    head -"$OUTPUT_CEILING" "$file" | sed 's/^/    /'
    echo "    ... $((n - OUTPUT_CEILING)) more lines omitted, verdict-bearing lines follow in full ..."
    grep -E '^[[:space:]]*not ok [0-9]+|^[[:space:]]*#|^ERROR:|^DETAIL:|^CONTEXT:|^HINT:|^psql:.*(ERROR|FATAL)' "$file" | sed 's/^/    /'
  fi
}
# A red job whose only content is an exit code is a job that gets worked
# around instead of fixed. The log needs auth to read and the annotations
# carried no SQL, so two lanes each spent a round trip finding out what a
# failing file said. Every failing file now annotates the line psql
# objected to, on the check itself. The exit code is unchanged.
annotate() {  # <file> <captured output>
  local line
  line=$(grep -m1 -E '(^|: )(ERROR|FATAL):' "$2" 2>/dev/null || true)
  if [ -z "$line" ]; then
    line=$(grep -m1 -E '^[[:space:]]*not ok [0-9]+' "$2" 2>/dev/null || true)
  fi
  if [ -z "$line" ]; then
    line=$(grep -m1 -vE '^[[:space:]]*$' "$2" 2>/dev/null || true)
  fi
  # One line, no "::" of its own: an annotation message that carries the
  # workflow-command delimiter would truncate itself.
  line=$(printf '%s' "$line" | tr '\n' ' ' | sed 's/::/#/g; s/^[[:space:]]*//')
  echo "::error file=${1},title=pgTAP ${1}::${line:-no output captured}"
}
for f in "${run[@]}"; do
  # A manual one-file run skips the rest HERE rather than narrowing the list: `run`
  # is what the bucket check above measures and what every count below is a claim
  # about, so a narrowed copy would rewrite those claims without touching them.
  if [ -n "${ONLY_TEST_FILE:-}" ] && [ "$f" != "$ONLY_TEST_FILE" ]; then continue; fi
  out="$RUNNER_TEMP/one_test.log"
  handed=$((handed + 1))
  if [ -n "${prefix[$f]:-}" ]; then
    pre="${prefix[$f]}"
    echo "psql <- ${pre#*|} then $f"
    psql "$DB" -v ON_ERROR_STOP=1 -q -c "${pre%%|*}" -f "${pre#*|}" -f "$f" > "$out" 2>&1
  else
    echo "psql <- $f"
    psql "$DB" -v ON_ERROR_STOP=1 -q -f "$f" > "$out" 2>&1
  fi
  rc=$?
  # Cleanup, unconditionally: a fixture that outlives the test that made
  # it contaminates every file after it. redteam_pgtap_negative_rls's
  # "RLS enabled on every public table" sweep tripped over zz449 exactly
  # that way, because the seed recreates the fixture table after the
  # pre-sql dropped it and nothing dropped it again. The pre-sql IS the
  # reset, so run it once more as the cleanup - and run it whether the
  # test passed or failed, because the failing case is exactly when the
  # fixture is left behind. Standing rule: a test that creates anything
  # in public removes it in the same session; if it cannot, this does.
  if [ -n "${prefix[$f]:-}" ]; then
    psql "$DB" -q -c "${prefix[$f]%%|*}" > /dev/null 2>&1 || true
  fi
  bad=0
  if [ "$rc" -ne 0 ]; then
    bad=1
  elif grep -qE '^[[:space:]]*not ok [0-9]+' "$out" || grep -qE '# Looks like you (failed|planned)' "$out"; then
    bad=1
  fi
  if [ -n "${quarantined[$f]:-}" ]; then
    if [ "$bad" -eq 1 ]; then
      still_failing+=("$f")
      echo "QUARANTINED $f (${quarantined[$f]}) still failing, as recorded"
    else
      now_passing+=("$f")
      echo "QUARANTINE-PASSES $f now passes: delete its line and lower QUARANTINE_CEILING in .github/workflows/ci.yml"
    fi
  elif [ "$bad" -eq 1 ] && [ "$rc" -ne 0 ]; then
    errored+=("$f")
    echo "ERROR $f (exit $rc)"
    annotate "$f" "$out"
    dump_output "$f" "$out"
  elif [ "$bad" -eq 1 ]; then
    failed+=("$f")
    echo "FAIL  $f"
    annotate "$f" "$out"
    grep -E '^[[:space:]]*not ok [0-9]+' "$out" | head -6 | sed 's/^/    /'
    dump_output "$f" "$out"
  else
    passed=$((passed + 1))
  fi
  # Green is one bit over 304 invocations, and it hid the count: a file that
  # ran forty assertions and a file that ran none printed the same thing,
  # which was nothing but its `psql <-` line. Every file now reports what it
  # checked. Where the run prints it (a TAP plan and its ok lines) the count
  # is read from the output; where the run cannot (a plpgsql assert prints
  # nothing when it holds) the line says source=file and the number is the
  # file's assert statements, not a claim that they executed. The tool's
  # --self-test runs in the same step, so a broken counter is a red here and
  # not a quiet zero in the log.
  python3 tool/count_test_assertions.py --output "$out" --record "$RUNNER_TEMP/assertion_counts.tsv" "$f" || true
done
# The run itself is checked against the computed list: the number of files
# psql was handed must equal the number the workflow worked out above. The
# old guard compared two numbers derived from the same hand-written list,
# so a mistake in the list was invisible to it; this one derives the list
# from the tree and then proves every file in it reached psql.
# One-file mode asks a different question and says so. The list is still the
# whole tree - every bucket above and every count below is a claim about the
# tree, and narrowing the list would quietly change what those claims measure.
# The work is one file, so the handoff is proven to be exactly that file, once,
# and the message names the mode instead of comparing two different questions.
if [ -n "${ONLY_TEST_FILE:-}" ]; then
  if [ "$handed" -ne 1 ] || ! printf '%s\n' "${run[@]}" | grep -qxF -- "$ONLY_TEST_FILE"; then
    echo "::error::ONE FILE, NOT THE FULL SUITE: asked for $ONLY_TEST_FILE, psql was handed $handed file(s) and the tree list has ${#run[@]}"
    exit 1
  fi
elif [ "$handed" -ne "${#run[@]}" ]; then
  echo "::error::psql was handed $handed files but the workflow computed ${#run[@]}"
  exit 1
fi
# The same counts on stdout, because the step summary is a page nobody greps.
python3 tool/count_test_assertions.py --summarize "$RUNNER_TEMP/assertion_counts.tsv" || true
{
  echo "### SQL tests under supabase/tests"
  echo ""
  echo "- files on disk (vendor out of scope): ${#all[@]}, excluded with a reason: ${#excluded[@]} of a ceiling of $EXCLUSION_CEILING, handed to psql: $handed"
  if [ -n "${ONLY_TEST_FILE:-}" ]; then
    echo "- **ONE FILE, NOT THE FULL SUITE**: $ONLY_TEST_FILE. The counts on this page describe the tree; this run executed that one file."
  fi
  echo "- $(python3 tool/count_test_assertions.py --summarize "$RUNNER_TEMP/assertion_counts.tsv" || true)"
  echo "- passed: $passed, files with failing assertions: ${#failed[@]}, files with errors: ${#errored[@]}"
  echo "- quarantined and still failing, as recorded: ${#still_failing[@]} of a ceiling of $QUARANTINE_CEILING; quarantined files that now pass: ${#now_passing[@]}"
  if [ "${#failed[@]}" -gt 0 ]; then
    echo ""
    echo "**Failing assertions**"
    printf -- '- %s\n' "${failed[@]}"
  fi
  if [ "${#errored[@]}" -gt 0 ]; then
    echo ""
    echo "**Errors**"
    printf -- '- %s\n' "${errored[@]}"
  fi
} >> "$GITHUB_STEP_SUMMARY"
if [ "${#now_passing[@]}" -gt 0 ]; then
  echo "::error::${#now_passing[@]} quarantined file(s) now pass. Delete their lines and lower QUARANTINE_CEILING: the quarantine only shrinks."
  printf '::error::%s\n' "${now_passing[@]}"
fi
if [ "${#failed[@]}" -gt 0 ] || [ "${#errored[@]}" -gt 0 ]; then
  echo "::error::${#failed[@]} file(s) with failing assertions and ${#errored[@]} file(s) with errors, not counting the ${#still_failing[@]} quarantined"
fi
if [ "${#failed[@]}" -gt 0 ] || [ "${#errored[@]}" -gt 0 ] || [ "${#now_passing[@]}" -gt 0 ]; then
  exit 1
fi
