#!/usr/bin/env python3
"""The verdict-lanes conclusion, driven case by case.

The gate used to publish its verdict as a check run through the API. That is the shape GitHub
documents as broken - a row created with GITHUB_TOKEN lands in whichever suite the API picks, and
required checks evaluate only the latest suite for each workflow - so the required check is now the
job's own conclusion, and the verdict reaches it through the job's exit code and its step summary.

What this file tests is that mapping, because it is shell inside a YAML block and nothing else in
the repository runs it:

  * success -> exit 0, and the summary says the verdicts pass;
  * no verdict naming the head -> exit 1, and the summary says so in words a lane can act on;
  * the verdicts refuse the head -> exit 1, and the summary says that instead.

The two reds are different sentences on purpose. A lane that cannot tell "nobody has signed this
yet" from "a lane refused it" reads every fresh head as a broken pull request.

It also tests the re-run job, which exists because an issue_comment run is attached to the DEFAULT
branch: a verdict arriving as a comment cannot write the row at the head, so it re-executes the
verdict-lanes job on the pull_request run at the head the verdict names. The cases are that a
verdict comment re-runs that job, that a comment which is not a verdict does nothing and says so,
and that a head with no pull_request run is red rather than silent.

It also tests the property the change exists to state, which is not about the step's text at all: a
skipped job satisfies a required check, so the verdict-lanes job must run on every path that can
produce a mergeable head. That means an if: that consults the event name and nothing else, no needs:
on a job that can fail, and no continue-on-error anywhere in the job - a step that is allowed to fail
makes the job green when the gate itself is red. Those three are asserted on the job's own keys, and
each has a mutant that edits the workflow and must redden exactly its own case.

Every claim is checked against the step as written, where it must pass, and against a mutant where
it must go red. A case that cannot fail proves nothing, so the mutant half is not optional.
"""

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WORKFLOW = os.path.join(ROOT, ".github", "workflows", "merge-gate.yml")

HEAD = "21cd2e0e18b0a380467cb6b98f5442e0d2f45788"
SHORT = HEAD[:12]
PR = "2313"

PASSED = "HEAD 21cd2e0e: GATE PASS"
NOVERDICT = "HEAD 21cd2e0e: no GO verdict states PRODUCED BY this head - NO VERDICT YET"
REFUSAL = "HEAD 21cd2e0e: REFUSED: the security lane posted a HOLD naming this head"


def step_run(workflow_text, step_name):
    """The `run:` block of the step with this name, dedented, exactly as the runner sees it.

    Extracted textually, by indentation, so this test needs nothing installed and cannot drift
    from a YAML parser's idea of the block.
    """
    lines = workflow_text.splitlines()
    for i, line in enumerate(lines):
        if line.strip() == "- name: " + step_name:
            indent = len(line) - len(line.lstrip())
            out = []
            for rest in lines[i + 1:]:
                if rest.strip() and (len(rest) - len(rest.lstrip())) <= indent:
                    break
                out.append(rest)
            block = "\n".join(out)
            marker = "run: |"
            j = block.find(marker)
            if j < 0:
                raise SystemExit("step %r has no run: | block" % step_name)
            body = block[j + len(marker):]
            body = body.split("\n", 1)[1] if "\n" in body else ""
            strip = min((len(l) - len(l.lstrip()) for l in body.splitlines() if l.strip()),
                        default=0)
            return "\n".join(l[strip:] if l.strip() else "" for l in body.splitlines())
    raise SystemExit("no step named %r in the workflow" % step_name)


def job_block(workflow_text, job_id):
    """One job's lines, keyed on its id under jobs:, by indentation.

    Same textual approach as step_run: this test reads the file the runner reads, and a YAML
    library would make the assertions depend on a dependency the CI image does not guarantee.
    """
    lines = workflow_text.splitlines()
    head = "  %s:" % job_id
    for i, line in enumerate(lines):
        if line.rstrip() == head:
            out = [line]
            for rest in lines[i + 1:]:
                if rest.strip() and (len(rest) - len(rest.lstrip())) <= 2:
                    break
                out.append(rest)
            return "\n".join(out)
    raise SystemExit("no job %r in the workflow" % job_id)


VERDICT_JOB = "gate"


def job_if(job):
    for line in job.splitlines():
        m = re.match(r"^    if:[ \t]*(.*)$", line)
        if m:
            return m.group(1).strip()
    return None


def if_is_event_based(job):
    """The if: may consult the event NAME and nothing else.

    Anything else is a condition on state that a mergeable head can be in: a path filter, a branch
    name, a needs: result, an always() that makes the job run where it should not. The one thing
    this job is allowed to ask is which event woke it, because that decides whether its row lands
    on the head at all.
    """
    expr = job_if(job)
    if not expr:
        return False, "the job has no if:, so what decides whether it runs is not stated here"
    refs = set(re.findall(r"github\.[A-Za-z_][A-Za-z0-9_.]*", expr))
    foreign = sorted(r for r in refs if r != "github.event_name")
    if foreign:
        return False, "the if: consults %s, which is not the event name" % ", ".join(foreign)
    if "github.event_name" not in refs:
        return False, "the if: does not consult the event name, so it tests something else"
    for fn in ("always(", "success(", "failure(", "cancelled(", "needs."):
        if fn in expr:
            return False, "the if: uses %s" % fn
    return True, ""


def has_no_needs(job):
    for line in job.splitlines():
        if re.match(r"^    needs:[ \t]*", line):
            return False, "the job has a needs: (%s), so a job that can fail decides whether it runs" % line.strip()
    return True, ""


def has_no_continue_on_error(job):
    for line in job.splitlines():
        if re.match(r"^[ \t]*continue-on-error:[ \t]*", line):
            return False, "the job carries %s, so a red step leaves the job green" % line.strip()
    return True, ""


SKIP_CASES = [
    ("the verdict-lanes job's if: is event-based only", if_is_event_based),
    ("the verdict-lanes job has no needs:", has_no_needs),
    ("the verdict-lanes job has no continue-on-error", has_no_continue_on_error),
]


def run_skip_cases(job, tag, cases):
    bad = []
    for name, predicate in cases:
        ok, why = predicate(job)
        if not ok:
            bad.append(name)
            print("FAIL  %s\n      %s" % (name, why))
    return bad


STUB_CURL = r"""#!/bin/bash
# Answers the endpoints these two steps call and records every write, so a case can assert what
# was asked for as well as what came back. -w '%{http_code}' is honoured because the checked
# helpers read the status off the end of the body.
args="$*"
echo "CALL $args" >> "$SIM_DIR/calls.log"
url=""; method=GET; prev=""; writeout=""
for a in "$@"; do
  [ "$prev" = "-X" ] && method="$a"
  [ "$prev" = "-w" ] && writeout="$a"
  case "$a" in http*) url="$a" ;; esac
  prev="$a"
done
emit() { # status body
  printf '%s' "$2"
  case "$writeout" in *'%{http_code}'*) printf '\n%s' "$1" ;; esac
  printf '\n'
}
# Defaults assigned before the match: a ${VAR:-{...}} expansion ends at the first closing brace
# inside the default, which silently truncates every JSON body written that way.
comments=${SIM_COMMENTS-}; [ -n "$comments" ] || comments='[]'
pull=${SIM_PULL-}; [ -n "$pull" ] || pull='{"head":{"sha":"'"$SIM_HEAD"'"}}'
runs=${SIM_RUNS-}; [ -n "$runs" ] || runs='{"workflow_runs":[]}'
jobs=${SIM_JOBS-}; [ -n "$jobs" ] || jobs='{"jobs":[]}'
case "$method $url" in
  "GET "*"/issues/$SIM_PR/comments?per_page=100")
    emit 200 "$comments" ;;
  "GET "*"/pulls/$SIM_PR")
    emit 200 "$pull" ;;
  "GET "*"/actions/workflows/merge-gate.yml/runs?"*)
    emit 200 "$runs" ;;
  "GET "*"/actions/runs/"*"/jobs?"*)
    emit 200 "$jobs" ;;
  "POST "*"/actions/jobs/"*"/rerun")
    echo "RERUN $url" >> "$SIM_DIR/rerun.log"
    emit 201 '{"id": 1}' ;;
  *)
    emit 404 '{"message":"Not Found"}' ;;
esac
"""

STUB_GATE = r"""#!/bin/bash
# The gate's decision, told to this test rather than computed: the decision itself is
# merge_gate.sh's own self-test. This stub answers the two things the step reads - the output and
# the exit code - so the case is about the mapping, not about the rule.
printf '%s\n' "${SIM_GATE_OUT:-}"
exit "${SIM_GATE_RC:-0}"
"""


def prepare(work):
    os.makedirs(os.path.join(work, "bin"))
    os.makedirs(os.path.join(work, "tool"))
    for name, body in (("curl", STUB_CURL), ("sleep", '#!/bin/bash\necho "$@" >> "$SIM_DIR/sleep.log"\n')):
        path = os.path.join(work, "bin", name)
        with open(path, "w") as fh:
            fh.write(body)
        os.chmod(path, 0o755)
    gate = os.path.join(work, "tool", "merge_gate.sh")
    with open(gate, "w") as fh:
        fh.write(STUB_GATE)
    os.chmod(gate, 0o755)


def invoke(script, work, env):
    path = os.path.join(work, "step.sh")
    with open(path, "w") as fh:
        fh.write(script)
    summary = os.path.join(work, "summary.md")
    open(summary, "w").close()
    full = dict(os.environ)
    full.update({
        "PATH": os.path.join(work, "bin") + os.pathsep + os.environ.get("PATH", ""),
        "SIM_DIR": work,
        "SIM_PR": PR,
        "SIM_HEAD": HEAD,
        "GITHUB_TOKEN": "stub-token",
        "GITHUB_REPOSITORY": "delwaqtyapp/delwaqty",
        "GITHUB_STEP_SUMMARY": summary,
        "EVENT_NAME": "pull_request",
        "PR_NUMBER": PR,
        "EVENT_HEAD": HEAD,
        "CODE_SHA": "c0de0000c0de0000c0de0000c0de0000c0de0000",
        "CODE_BRANCH": "master",
    })
    full.update(env)
    p = subprocess.run(["bash", path], cwd=work, env=full, capture_output=True, text=True)
    with open(summary) as fh:
        text = fh.read()
    return p, text


def first_line(summary):
    for line in summary.splitlines():
        if line.strip():
            return line.strip()
    return ""


def out_of(p):
    return p.stdout + p.stderr


def case(name, env, check):
    return {"name": name, "env": env, "check": check}


GATE_CASES = [
    case("the verdicts pass: exit 0, and the summary says so",
         {"SIM_GATE_RC": "0", "SIM_GATE_OUT": PASSED},
         lambda p, s: p.returncode == 0
         and first_line(s) == "## verdict-lanes: success at %s (pull_request)" % SHORT
         and "The verdicts at this head pass" in s),
    case("no verdict names the head: exit 1, and the summary says which red it is",
         {"SIM_GATE_RC": "4", "SIM_GATE_OUT": NOVERDICT},
         lambda p, s: p.returncode == 1
         and first_line(s) == "## verdict-lanes: waiting at %s (pull_request)" % SHORT
         and "No verdict names this head yet" in s),
    case("the verdicts refuse the head: exit 1, and the summary says that instead",
         {"SIM_GATE_RC": "1", "SIM_GATE_OUT": REFUSAL},
         lambda p, s: p.returncode == 1
         and first_line(s) == "## verdict-lanes: failure at %s (pull_request)" % SHORT
         and "refuse it" in s),
]

RERUN_CASES = [
    case("a verdict comment naming the head re-runs the verdict-lanes job",
         {"EVENT_NAME": "issue_comment",
          "COMMENT_BODY": "VERDICT: GO\nHEAD: %s\nAPPROVED BY: CI lane\n" % HEAD,
          "ISSUE_NUMBER": PR,
          "SIM_RUNS": json.dumps({"workflow_runs": [{"id": 777, "head_sha": HEAD}]}),
          "SIM_JOBS": json.dumps({"jobs": [{"id": 999, "name": "verdict-lanes"}]})},
         lambda p, s: p.returncode == 0 and "re-ran verdict-lanes job 999" in out_of(p)
         and "re-run at %s" % HEAD in s),
    case("a comment that is not a verdict does nothing, and says so",
         {"EVENT_NAME": "issue_comment",
          "COMMENT_BODY": "looks good to me, merging after lunch",
          "ISSUE_NUMBER": PR},
         lambda p, s: p.returncode == 0 and "not a verdict" in s
         and not os.path.exists(os.path.join("", "rerun.log"))),
    case("a head with no pull_request run is red, not silent",
         {"EVENT_NAME": "issue_comment",
          "COMMENT_BODY": "VERDICT: GO\nHEAD: %s\nAPPROVED BY: CI lane\n" % HEAD,
          "ISSUE_NUMBER": PR,
          "SIM_RUNS": json.dumps({"workflow_runs": []})},
         lambda p, s: p.returncode == 1 and "no gate run at %s" % HEAD in s),
]


def run_cases(script, tmp, tag, cases):
    bad = []
    for index, c in enumerate(cases):
        work = os.path.join(tmp, "%s-%02d" % (tag, index))
        if os.path.exists(work):
            shutil.rmtree(work)
        os.makedirs(work)
        prepare(work)
        p, summary = invoke(script, work, c["env"])
        try:
            ok = c["check"](p, summary)
        except Exception as exc:
            ok = False
            print("  case %r raised %s" % (c["name"], exc))
        if not ok:
            bad.append(c["name"])
            print("FAIL  %s" % c["name"])
            print("      rc=%s summary=%r" % (p.returncode, first_line(summary)))
    return bad


def main():
    workflow = open(WORKFLOW).read()
    gate = step_run(workflow, "Gate the head and set the required check")
    rerun = step_run(workflow, "Re-run the gate at the head this verdict names")
    tmp = tempfile.mkdtemp(prefix="merge-gate-conclusion-")
    failures = []
    try:
        print("the conclusion step as written: %d cases" % len(GATE_CASES))
        failures += run_cases(gate, tmp, "gate", GATE_CASES)

        print("the re-run step as written: %d cases" % len(RERUN_CASES))
        failures += run_cases(rerun, tmp, "rerun", RERUN_CASES)

        print("the verdict-lanes job's skip properties: %d cases" % len(SKIP_CASES))
        job = job_block(workflow, VERDICT_JOB)
        failures += run_skip_cases(job, "skip", SKIP_CASES)

        # THE MUTANTS. Each claim above has a mutant that must make it fail, so no case can pass
        # because it asserts whatever the code happened to do.
        waiting_zero = gate.replace("""  waiting)
    echo "verdict-lanes: failure at $short - no verdict names this head yet"
    exit 1 ;;""", """  waiting)
    echo "verdict-lanes: failure at $short - no verdict names this head yet"
    exit 0 ;;""")
        if waiting_zero == gate:
            raise SystemExit("the waiting branch is not in the step, so this mutant cannot be built")
        print("mutant: waiting exits 0 (the case that says it must not, must go red)")
        bad = run_cases(waiting_zero, tmp, "mut-waiting", GATE_CASES[:2])
        if not bad:
            failures.append("a waiting head that exits 0 must be a failure, and no case caught it")
        elif len(bad) != 1 or "no verdict names the head" not in bad[0]:
            failures.append("the waiting mutant must redden exactly its own case, got %s" % bad)

        refusal_zero = gate.replace("""  *)
    echo "verdict-lanes: failure at $short - the verdicts at this head refuse it ($want)"
    exit 1 ;;""", """  *)
    echo "verdict-lanes: failure at $short - the verdicts at this head refuse it ($want)"
    exit 0 ;;""")
        if refusal_zero == gate:
            raise SystemExit("the refusal branch is not in the step, so this mutant cannot be built")
        print("mutant: a refusal exits 0 (the case that says it must not, must go red)")
        bad = run_cases(refusal_zero, tmp, "mut-refusal", GATE_CASES)
        if not bad:
            failures.append("a refusal that exits 0 must be a failure, and no case caught it")
        elif bad != ["the verdicts refuse the head: exit 1, and the summary says that instead"]:
            failures.append("the refusal mutant must redden exactly its own case, got %s" % bad)

        no_summary = gate.replace('} >> "${GITHUB_STEP_SUMMARY:-/dev/null}"',
                                  '} >> "${SIM_DIR}/discarded-summary"')
        if no_summary == gate:
            raise SystemExit("the summary write is not in the step, so this mutant cannot be built")
        print("mutant: the summary is written somewhere else (every case must go red)")
        bad = run_cases(no_summary, tmp, "mut-summary", GATE_CASES)
        if len(bad) != len(GATE_CASES):
            failures.append("a step that writes no summary must redden every case, got %s" % bad)

        no_run_ok = rerun.replace("""  exit 1
fi
api_get_checked "jobs of run $run""", """  exit 0
fi
api_get_checked "jobs of run $run""")
        if no_run_ok == rerun:
            raise SystemExit("the no-run refusal is not in the step, so this mutant cannot be built")
        print("mutant: a head with no run exits 0 (its case must go red)")
        bad = run_cases(no_run_ok, tmp, "mut-norun", RERUN_CASES)
        if "a head with no pull_request run is red, not silent" not in bad:
            failures.append("a head with no run that exits 0 must be a failure, got %s" % bad)
        # THE SKIP-PROPERTY MUTANTS. Each edits the workflow itself, not this test, because the
        # claim is about the job a later edit could change. The replacement is asserted to have
        # landed first: a mutant built by a replace() that matched nothing would leave the workflow
        # untouched and its case green, which is a mutant that proves the opposite of what it says.
        ifline = [l for l in job.splitlines() if re.match(r"^    if:", l)]
        if len(ifline) != 1:
            raise SystemExit("the job has %d if: lines, so the if: mutant cannot be built" % len(ifline))
        skip_mutants = [
            ("always_if",
             workflow.replace(ifline[0], "    if: ${{ always() }}"),
             "the verdict-lanes job's if: is event-based only"),
            ("needs",
             workflow.replace("  %s:\n" % VERDICT_JOB,
                              "  %s:\n    needs: [changes]\n" % VERDICT_JOB, 1),
             "the verdict-lanes job has no needs:"),
            ("continue_on_error",
             workflow.replace("  %s:\n" % VERDICT_JOB,
                              "  %s:\n    continue-on-error: true\n" % VERDICT_JOB, 1),
             "the verdict-lanes job has no continue-on-error"),
        ]
        for tag, mutated, own in skip_mutants:
            if mutated == workflow:
                raise SystemExit("the %s mutant did not change the workflow, so it proves nothing" % tag)
            print("mutant: %s (its own case must go red, and no other)" % tag)
            bad = run_skip_cases(job_block(mutated, VERDICT_JOB), "mut-" + tag, SKIP_CASES)
            if not bad:
                failures.append("the %s mutant must be a failure, and no case caught it" % tag)
            elif bad != [own]:
                failures.append("the %s mutant must redden exactly its own case, got %s" % (tag, bad))
    finally:
        shutil.rmtree(tmp, ignore_errors=True)

    if failures:
        print("\nFAILURES: %d" % len(failures))
        for f in failures:
            print("  - %s" % f)
        return 1
    print("\nevery case as expected: %d conclusion cases, %d re-run cases, %d skip-property cases,"
          " 7 mutants reddened"
          % (len(GATE_CASES), len(RERUN_CASES), len(SKIP_CASES)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
