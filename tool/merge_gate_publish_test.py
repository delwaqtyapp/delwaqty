#!/usr/bin/env python3
"""The publication logic of the merge gate, driven case by case.

merge_gate.sh decides what a verdict has to be, and merge_gate.sh --self-test covers
that. What it cannot cover is the step in .github/workflows/merge-gate.yml that turns
that decision into the `verdict-lanes` check run: whether a placeholder is created,
whether a placeholder is left alone, which direction a withdrawal goes, what a comment
path may and may not do, and what happens when a verdict lands while the script is
running. That logic is shell inside a YAML block, so nothing in the repository ran it -
three defects in this area shipped tonight with no test that could have failed.

So this file extracts the step's own `run:` block out of the workflow and runs it, with
curl and merge_gate.sh stubbed, against cases that pin each branch. It is the same code
the runner executes: extraction is textual, by indentation, with no YAML parser, so the
test needs nothing installed.

Every case is checked twice: once against the step as written, where it must pass, and
once against a mutant of the step with the re-read removed, where the race cases must go
red. A case that cannot fail is a case that proves nothing, so the mutant half is not
optional - it is what makes the first half mean anything.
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
OTHER = "deadbeefdeadbeefdeadbeefdeadbeefdeadbeef"

NOVERDICT = "HEAD 21cd2e0e: no GO verdict states PRODUCED BY this head - NO VERDICT YET"
REFUSAL = "HEAD 21cd2e0e: REFUSED: security lane posted a HOLD and has not posted a GO of its own naming this head since"
PASSED = "HEAD 21cd2e0e: GATE PASS"


def step_run(workflow_text, step_name):
    """The `run:` block of the step with this name, dedented, exactly as the runner sees it."""
    lines = workflow_text.split("\n")
    for i, line in enumerate(lines):
        if line.strip() == "- name: " + step_name:
            break
    else:
        raise SystemExit("no step named %r in the workflow" % step_name)
    for j in range(i, len(lines)):
        if lines[j].strip().startswith("run: |"):
            run_line = j
            break
    else:
        raise SystemExit("the step %r has no run: block" % step_name)
    run_indent = len(lines[run_line]) - len(lines[run_line].lstrip())
    body = []
    for line in lines[run_line + 1:]:
        if line.strip() and (len(line) - len(line.lstrip())) <= run_indent:
            break
        body.append(line)
    while body and not body[-1].strip():
        body.pop()
    indent = min((len(l) - len(l.lstrip())) for l in body if l.strip())
    return "\n".join(l[indent:] if l.strip() else "" for l in body) + "\n"


STUB_CURL = r"""#!/bin/bash
# A stand-in for curl: answers the five endpoints the step calls and records the writes.
args="$*"
echo "CALL $args" >> "$SIM_DIR/calls.log"
url=""; method=GET; prev=""
for a in "$@"; do
  [ "$prev" = "-X" ] && method="$a"
  case "$a" in http*) url="$a" ;; esac
  prev="$a"
done
body=""; prev=""
for a in "$@"; do
  [ "$prev" = "-d" ] && body="$a"
  prev="$a"
done
case "$url" in
  */pulls/*)
    printf '{"head":{"sha":"%s"},"base":{"sha":"%s"}}\n' "$SIM_HEAD" "$SIM_HEAD"; exit 0 ;;
  */comments*)
    n=$(cat "$SIM_DIR/ncomments" 2>/dev/null || echo 0); n=$((n+1)); echo "$n" > "$SIM_DIR/ncomments"
    IFS='|' read -r -a lists <<< "$SIM_COMMENTS_SEQ"
    if [ "$n" -le "${#lists[@]}" ]; then printf '%s\n' "${lists[$((n-1))]}"; else printf '%s\n' "${lists[${#lists[@]}-1]}"; fi
    exit 0 ;;
  */check-runs/*)
    b="${body#@}"; echo "PATCHED $url $(cat "$b" 2>/dev/null | tr -d '\n')" >> "$SIM_DIR/patched.log"
    printf '{}\n'; exit 0 ;;
  */check-runs)
    b="${body#@}"; echo "CREATED $url $(cat "$b" 2>/dev/null | tr -d '\n')" >> "$SIM_DIR/created.log"
    printf '{}\n'; exit 0 ;;
  */commits/*/check-runs*)
    printf '%s\n' "$SIM_RUNS"; exit 0 ;;
esac
printf '{}\n'
"""

STUB_GATE = r"""#!/bin/bash
n=$(cat "$SIM_DIR/ncalls" 2>/dev/null || echo 0); n=$((n+1)); echo "$n" > "$SIM_DIR/ncalls"
echo "call $n" >> "$SIM_DIR/script.log"
IFS='|' read -r -a rcs <<< "$GATE_RC_SEQ"
IFS='|' read -r -a outs <<< "$GATE_OUT_SEQ"
rc=${rcs[$((n-1))]:-0}
out=${outs[$((n-1))]:-}
printf '%s\n' "$out"
exit "$rc"
"""


def run_block(bin_dir):
    """A PATH that finds the stubbed curl and nothing that talks to the network."""
    return bin_dir + ":" + "/usr/local/bin:/usr/bin:/bin"


def invoke(step_script, work, env):
    path = os.path.join(work, "step.sh")
    with open(path, "w") as fh:
        fh.write(step_script)
    full = dict(os.environ)
    full.update(env)
    full["PATH"] = run_block(os.path.join(work, "bin"))
    full["SIM_DIR"] = work
    return subprocess.run(["bash", path], cwd=work, env=full, capture_output=True, text=True)


def bodies(work, name):
    path = os.path.join(work, name)
    out = []
    if not os.path.exists(path):
        return out
    for line in open(path):
        m = re.match(r"^(PATCHED|CREATED) (\S+)(?: (.*))?$", line.strip(), re.S)
        if not m:
            continue
        try:
            out.append((m.group(2), json.loads(m.group(3) or "")))
        except Exception:
            out.append((m.group(2), {}))
    return out


def calls(work):
    path = os.path.join(work, "calls.log")
    return open(path).read() if os.path.exists(path) else ""


def script_calls(work):
    path = os.path.join(work, "script.log")
    return len(open(path).read().splitlines()) if os.path.exists(path) else 0


RUN = {
    "placeholder": {"check_runs": [{"id": 111, "name": "verdict-lanes", "head_sha": HEAD,
                                    "status": "in_progress", "conclusion": None,
                                    "started_at": "2026-12-10T04:00:00Z",
                                    "app": {"slug": "github-actions"}}]},
    "signed": {"check_runs": [{"id": 111, "name": "verdict-lanes", "head_sha": HEAD,
                               "status": "completed", "conclusion": "success",
                               "started_at": "2026-12-10T04:00:00Z",
                               "completed_at": "2026-12-10T04:30:00Z",
                               "app": {"slug": "github-actions"}}]},
    "none": {"check_runs": []},
    "other": {"check_runs": [{"id": 999, "name": "verdict-lanes", "head_sha": OTHER,
                              "status": "completed", "conclusion": "success",
                              "started_at": "2026-12-10T04:00:00Z",
                              "app": {"slug": "github-actions"}}]},
    "duplicate": {"check_runs": [
        {"id": 111, "name": "verdict-lanes", "head_sha": HEAD, "status": "completed",
         "conclusion": "success", "started_at": "2026-12-10T04:00:00Z",
         "app": {"slug": "github-actions"}},
        {"id": 222, "name": "verdict-lanes", "head_sha": HEAD, "status": "in_progress",
         "conclusion": None, "started_at": "2026-12-10T05:00:00Z",
         "app": {"slug": "github-actions"}}]},
}

GO = "VERDICT: GO\nHEAD: " + HEAD + "\nAPPROVED BY: code reviewer\nPRODUCED BY: code lane"
HOLD = "HEAD: " + HEAD + "\nVERDICT: HOLD\nAPPROVED BY: security reviewer\nPRODUCED BY: security lane"
NO_COMMENTS = "[]"


def comments(*pairs):
    """A comment list, each entry with the id the snapshot reads: (id, body)."""
    return json.dumps([{"id": i, "body": b} for i, b in pairs])


GO_COMMENTS = comments((5, GO))
HOLD_COMMENTS = comments((6, HOLD))
GO_AND_HOLD = comments((6, GO), (7, HOLD))


def case(name, env, check):
    return {"name": name, "env": env, "check": check}


def env(**kw):
    base = {"GITHUB_TOKEN": "t", "GITHUB_REPOSITORY": "delwaqtyapp/delwaqty",
            "PR_NUMBER": "1600", "EVENT_HEAD": HEAD, "EVENT_NAME": "pull_request",
            "COMMENT_BODY": "", "SIM_HEAD": HEAD, "SIM_COMMENTS_SEQ": NO_COMMENTS,
            "SIM_RUNS": json.dumps(RUN["none"]),
            "GATE_RC_SEQ": "0", "GATE_OUT_SEQ": PASSED}
    base.update(kw)
    return base


def created_in_progress(work, out):
    """The placeholder for the state it describes: nothing names this head yet."""
    made = bodies(work, "created.log")
    return (len(made) == 1 and made[0][1].get("status") == "in_progress"
            and "conclusion" not in made[0][1]
            and ("no verdict names %s yet (pull_request)" % SHORT) in made[0][1]["output"]["title"])


def created_in_progress_stale(work, out):
    """The placeholder for the other state: a verdict arrived and the read is stale.

    It must not say that no verdict names the head - one may well name it, and this run could not
    read it. A test that pinned the generic sentence here is what would make the false one
    permanent, so this asserts the opposite: the stale sentence, and the generic one absent.
    """
    made = bodies(work, "created.log")
    if len(made) != 1 or made[0][1].get("status") != "in_progress" or "conclusion" in made[0][1]:
        return False
    title = made[0][1]["output"]["title"]
    summary = made[0][1]["output"]["summary"]
    return ("a verdict arrived while the gate read" in title
            and "no verdict names" not in title
            and "cannot conclude from a read that is already stale" in summary
            and "found no verdict naming it" not in summary)


def patched_with(conclusion=None, status=None, text=None):
    def check(work, out):
        made = bodies(work, "patched.log")
        if len(made) != 1 or not made[0][0].endswith("/check-runs/111"):
            return False
        body = made[0][1]
        if conclusion is not None and body.get("conclusion") != conclusion:
            return False
        if status is not None and body.get("status") != status:
            return False
        if text is not None and text not in json.dumps(body):
            return False
        return True
    return check


def nothing(work, out):
    return not bodies(work, "patched.log") and not bodies(work, "created.log")


def created_failure_naming(lane):
    def check(work, out):
        made = bodies(work, "created.log")
        return (len(made) == 1 and made[0][1].get("conclusion") == "failure"
                and "A verdict refuses this head" in made[0][1]["output"]["summary"]
                and lane in made[0][1]["output"]["summary"])
    return check


def warning_and_patch(work, out):
    return "::warning::more than one" in out and len(bodies(work, "patched.log")) == 1


def thrice_then(conclusion, text=None):
    """The gate ran three times and exactly one conclusion was published.

    Three is the bound: the first read, then two re-reads while the record moved. Asserting the
    count matters - a publisher that re-read once and published would satisfy the conclusion and
    not the rule.
    """
    def check(work, out):
        made = bodies(work, "patched.log")
        if script_calls(work) != 3 or len(made) != 1:
            return False
        if made[0][1].get("conclusion") != conclusion:
            return False
        if text is not None and text not in json.dumps(made[0][1]):
            return False
        return True
    return check


def bounded_then(conclusion):
    """Four gate runs - the first read and the three re-reads - then the last decision, and a warning.

    The bound is the whole point of this case: an unbounded re-read loop is a job that never
    finishes, and a publisher that stops without publishing is the abandon path back again.
    """
    def check(work, out):
        made = bodies(work, "patched.log")
        return (script_calls(work) == 4 and len(made) == 1
                and made[0][1].get("conclusion") == conclusion
                and "still changing after 3 re-reads" in out)
    return check


def created_completed(conclusion):
    """A run created at this head with a conclusion, because the last read settled it."""
    def check(work, out):
        made = bodies(work, "created.log")
        return (len(made) == 1 and made[0][1].get("status") == "completed"
                and made[0][1].get("conclusion") == conclusion)
    return check


def twice_then(conclusion, text=None):
    def check(work, out):
        made = bodies(work, "patched.log")
        if script_calls(work) != 2 or len(made) != 1:
            return False
        if made[0][1].get("conclusion") != conclusion:
            return False
        if text is not None and text not in json.dumps(made[0][1]):
            return False
        return True
    return check


CASES = [
    case("push, no run, no verdict: the placeholder is created",
         env(GATE_RC_SEQ="1", GATE_OUT_SEQ=NOVERDICT), created_in_progress),
    case("push rerun on an unreviewed head: the placeholder is left alone",
         env(SIM_RUNS=json.dumps(RUN["placeholder"]), GATE_RC_SEQ="1", GATE_OUT_SEQ=NOVERDICT), nothing),
    case("push rerun on a head that was signed and is no longer: back to waiting, withdrawal recorded",
         env(SIM_RUNS=json.dumps(RUN["signed"]), GATE_RC_SEQ="1", GATE_OUT_SEQ=NOVERDICT),
         patched_with(status="in_progress", text="A verdict named this head and no longer does")),
    case("a comment naming the head with a GO completes the run",
         env(EVENT_NAME="issue_comment", EVENT_HEAD="", COMMENT_BODY=GO,
             SIM_RUNS=json.dumps(RUN["placeholder"]), SIM_COMMENTS_SEQ=GO_COMMENTS),
         patched_with(conclusion="success")),
    case("a comment that does not name the head touches nothing",
         env(EVENT_NAME="issue_comment", EVENT_HEAD="", COMMENT_BODY="thanks, looking now",
             SIM_RUNS=json.dumps(RUN["placeholder"]), SIM_COMMENTS_SEQ=GO_COMMENTS,
             GATE_RC_SEQ="1", GATE_OUT_SEQ=NOVERDICT),
         nothing),
    case("a comment may not create a run",
         env(EVENT_NAME="issue_comment", EVENT_HEAD="", COMMENT_BODY=GO, SIM_COMMENTS_SEQ=GO_COMMENTS),
         nothing),
    case("a refusal over a placeholder is published as failure",
         env(SIM_RUNS=json.dumps(RUN["placeholder"]), SIM_COMMENTS_SEQ=GO_COMMENTS,
             GATE_RC_SEQ="2", GATE_OUT_SEQ=REFUSAL),
         patched_with(conclusion="failure")),
    case("a run at another head is never touched",
         env(SIM_RUNS=json.dumps(RUN["other"]), GATE_RC_SEQ="1", GATE_OUT_SEQ=NOVERDICT),
         created_in_progress),
    case("duplicates at one head are warned about, and the earliest is updated",
         env(SIM_RUNS=json.dumps(RUN["duplicate"]), GATE_RC_SEQ="1", GATE_OUT_SEQ=NOVERDICT),
         warning_and_patch),
    case("a HOLD-only head is refused, not reported as unreviewed",
         env(SIM_RUNS=json.dumps(RUN["placeholder"]), SIM_COMMENTS_SEQ=HOLD_COMMENTS,
             GATE_RC_SEQ="4", GATE_OUT_SEQ=NOVERDICT),
         patched_with(conclusion="failure", text="security lane")),
    case("a HOLD-only head with no run publishes the refusal",
         env(SIM_COMMENTS_SEQ=HOLD_COMMENTS, GATE_RC_SEQ="4", GATE_OUT_SEQ=NOVERDICT),
         created_failure_naming("security lane")),
    # The race cases below all assert a published decision, because there is no abandon path any
    # more: a publisher that gives up when the record moves strands the check, and a check left
    # unfinished on a head that carries a GO blocks a merge that was approved. What changes with the
    # record is the decision, so each case pins the decision from the LAST read and the number of
    # reads it took to get there.
    case("a GO lands while the script runs: the record settles on the second read and the pass is published",
         env(SIM_RUNS=json.dumps(RUN["placeholder"]),
             SIM_COMMENTS_SEQ="|".join([comments((5, GO)), comments((6, GO)), comments((6, GO))]),
             GATE_RC_SEQ="1|0", GATE_OUT_SEQ=NOVERDICT + "|" + PASSED),
         twice_then("success")),
    case("the record settles on a refusal: the push run says no, from the settled read",
         env(SIM_RUNS=json.dumps(RUN["placeholder"]),
             SIM_COMMENTS_SEQ="|".join([comments((5, GO)), comments((6, GO)), comments((6, GO))]),
             GATE_RC_SEQ="1|2", GATE_OUT_SEQ=NOVERDICT + "|" + REFUSAL),
         twice_then("failure", "REFUSED: security lane posted a HOLD")),
    case("a HOLD lands while the script runs and settles there: green is not published",
         env(SIM_RUNS=json.dumps(RUN["placeholder"]),
             SIM_COMMENTS_SEQ="|".join([comments((5, GO)), comments((6, GO), (7, HOLD)), comments((6, GO), (7, HOLD))]),
             GATE_RC_SEQ="0|2", GATE_OUT_SEQ=PASSED + "|" + REFUSAL),
         twice_then("failure")),
    case("the record moves on every read: the third read decides, and the check is concluded rather than stranded",
         env(SIM_RUNS=json.dumps(RUN["placeholder"]),
             SIM_COMMENTS_SEQ="|".join([comments((5, GO)), comments((6, GO)), comments((7, GO))]),
             GATE_RC_SEQ="0|2|0", GATE_OUT_SEQ=PASSED + "|" + REFUSAL + "|" + PASSED),
         thrice_then("success")),
    case("the same, with no run at the head: the push run creates the concluded run rather than a placeholder",
         env(SIM_RUNS=json.dumps(RUN["none"]),
             SIM_COMMENTS_SEQ="|".join([comments((5, GO)), comments((6, GO)), comments((7, GO))]),
             GATE_RC_SEQ="1|2|0", GATE_OUT_SEQ=NOVERDICT + "|" + REFUSAL + "|" + PASSED),
         created_completed("success")),
    case("the record never settles: three re-reads, then the last decision is published with a warning",
         env(SIM_RUNS=json.dumps(RUN["placeholder"]),
             SIM_COMMENTS_SEQ="|".join([comments((5, GO)), comments((6, GO)), comments((7, GO)),
                                        comments((8, GO)), comments((9, GO))]),
             GATE_RC_SEQ="0|2|2|0", GATE_OUT_SEQ=PASSED + "|" + REFUSAL + "|" + REFUSAL + "|" + PASSED),
         bounded_then("success")),
    case("an old-format GO with no PRODUCED BY is a refusal, not silence",
         env(SIM_RUNS=json.dumps(RUN["placeholder"]),
             SIM_COMMENTS_SEQ=comments((5, "VERDICT: GO\nHEAD: " + HEAD + "\nAPPROVED BY: code reviewer")),
             GATE_RC_SEQ="4", GATE_OUT_SEQ="HEAD 21cd2e0e: no GO verdict states PRODUCED BY a registered lane"),
         patched_with(conclusion="failure", text="no GO verdict states PRODUCED BY")),
]

# The cases that must go red when the re-read is removed. They are the ones where the number of
# reads, or the decision from the last one, differs from what a single read would produce - a case
# whose outcome is the same either way proves nothing about the re-read and is kept as a plain case.
RACE_CASES = {"the record moves on every read: the third read decides, and the check is concluded rather than stranded",
              "the same, with no run at the head: the push run creates the concluded run rather than a placeholder",
              "the record never settles: three re-reads, then the last decision is published with a warning"}


def prepare(tmp):
    os.makedirs(os.path.join(tmp, "bin"))
    os.makedirs(os.path.join(tmp, "tool"))
    with open(os.path.join(tmp, "bin", "curl"), "w") as fh:
        fh.write(STUB_CURL)
    os.chmod(os.path.join(tmp, "bin", "curl"), 0o755)
    with open(os.path.join(tmp, "tool", "merge_gate.sh"), "w") as fh:
        fh.write(STUB_GATE)
    os.chmod(os.path.join(tmp, "tool", "merge_gate.sh"), 0o755)


def fresh(tmp, tag):
    work = os.path.join(tmp, tag)
    if os.path.exists(work):
        shutil.rmtree(work)
    os.makedirs(work)
    prepare(work)
    return work


def run_suite(step_script, tmp, tag):
    """Run every case in its own directory; return the names that failed."""
    failures = []
    for index, c in enumerate(CASES):
        work = fresh(tmp, "%s-%02d" % (tag, index))
        p = invoke(step_script, work, c["env"])
        ok = False
        try:
            ok = c["check"](work, p.stdout + p.stderr)
        except Exception as exc:  # a case that cannot even be evaluated is a failure
            print("  case %r raised %s" % (c["name"], exc))
        if not ok:
            failures.append(c["name"])
            print("FAIL  %s" % c["name"])
            print("      rc=%s last: %s" % (p.returncode, (p.stdout + p.stderr).strip().splitlines()[-1:] or ""))
    return failures


def main():
    workflow = open(WORKFLOW).read()
    gate = step_run(workflow, "Gate the head and set the required check")

    # The same step with the re-read removed. If the race cases still pass against this,
    # they are not testing the re-read and the green above means nothing.
    #
    # The anchor is the loop, not the old `if` block: when the publisher abandoned on a changed
    # digest, cutting the `if` removed the abandon. The abandon is gone and the loop is what the
    # race cases now test, so cutting anything else would leave the re-read in place and report the
    # race cases as weak when they are not.
    marker = 'while [ "$newest_now" != "$newest_before" ] && [ "$reread" -lt 3 ]'
    if marker not in gate:
        raise SystemExit("the re-read loop is not in the step, so this test cannot check it")
    start = gate.index(marker)
    end = gate.index("\ndone\n", start) + len("\ndone\n")
    mutant = gate[:start] + gate[end:]

    tmp = tempfile.mkdtemp(prefix="merge-gate-publish-")
    try:
        print("the step as written: %d cases" % len(CASES))
        bad = run_suite(gate, tmp, "real")
        print("the step with the re-read removed: the race cases must go red")
        mutant_bad = run_suite(mutant, tmp, "mutant")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)

    survived = RACE_CASES - set(mutant_bad)
    for name in sorted(survived):
        print("FAIL  %s stayed green without the re-read, so it does not test it" % name)

    if bad or survived:
        print("merge gate publication: %d case(s) failed, %d race case(s) unguarded" % (len(bad), len(survived)))
        return 1
    print("merge gate publication: %d cases green, and the %d race cases go red without the re-read"
          % (len(CASES), len(RACE_CASES)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
