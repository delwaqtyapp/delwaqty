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

Every case is checked against the step as written, where it must pass, and against
mutants of the step: one with the re-read removed, where the race cases must go red,
and one with the HTTP status check removed, where the rejected-publish and
rejected-read cases must go red. A case that cannot fail is a case that proves
nothing, so the mutant halves are not optional - they are what make the first half
mean anything. The publish/read cases pin the checked API helpers: a rejection is
retried only on 403/429 (bounded, with backoff), any other non-2xx fails the step
loud with the body, a deciding read never parses an error object as "none", and a
2xx publish response must verify id/name/head_sha before the step may go green.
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
REAL_TOOL = os.path.join(ROOT, "tool")

HEAD = "21cd2e0e18b0a380467cb6b98f5442e0d2f45788"
SHORT = HEAD[:12]
OTHER = "deadbeefdeadbeefdeadbeefdeadbeefdeadbeef"
# The code that judged the head: master's tip at the moment of the checkout, not the pull
# request's base. It has to appear in the check run's own summary or the run is auditable only
# to a date.
CODE_SHA = "c0de0000c0de0000c0de0000c0de0000c0de0000"

NOVERDICT = "HEAD 21cd2e0e: no GO verdict states PRODUCED BY this head - NO VERDICT YET"
REFUSAL = "HEAD 21cd2e0e: REFUSED: security lane posted a HOLD and has not posted a GO of its own naming this head since"
PASSED = "HEAD 21cd2e0e: GATE PASS"


def step_run(workflow_text, step_name, occurrence=0):
    """The `run:` block of the step with this name, dedented, exactly as the runner sees it.

    `occurrence` exists because two jobs publish a verdict-lanes conclusion - the gate job on a
    push or a comment, and the dispatch job on a manual dispatch - and both steps are named the
    same on purpose: they are the same rule. Extracting only the first left the dispatch path
    with no case at all, which is why two HOLDs about it survived a green run on 2026-12-20.
    """
    lines = workflow_text.split("\n")
    seen = -1
    for i, line in enumerate(lines):
        if line.strip() == "- name: " + step_name:
            seen += 1
            if seen == occurrence:
                break
    else:
        raise SystemExit("no step named %r at occurrence %d in the workflow" % (step_name, occurrence))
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
# A stand-in for curl: answers the endpoints the step calls, records the writes, and
# honours -w '%{http_code}' so the checked helpers see the status they would live.
# SIM_PUBLISH_SEQ is a comma list of publish statuses (last repeats); a non-2xx body
# is an error object unless SIM_PUBLISH_BODY=valid, which answers a run that would
# verify - the case that proves the status check, not the verify, does the refusing.
# SIM_READ_ERROR names a read (comments|pull|runs) answered SIM_READ_STATUS with an
# error object, or with a valid body when SIM_READ_BODY_MODE=valid.
args="$*"
echo "CALL $args" >> "$SIM_DIR/calls.log"
url=""; method=GET; prev=""; writeout=""
for a in "$@"; do
  [ "$prev" = "-X" ] && method="$a"
  [ "$prev" = "-w" ] && writeout="$a"
  case "$a" in http*) url="$a" ;; esac
  prev="$a"
done
body=""; prev=""
for a in "$@"; do
  [ "$prev" = "-d" ] && body="$a"
  prev="$a"
done
emit() { # status body
  printf '%s' "$2"
  case "$writeout" in *'%{http_code}'*) printf '\n%s' "$1" ;; esac
  printf '\n'
}
read_error() { # kind valid-body
  [ "${SIM_READ_ERROR:-}" = "$1" ] || return 1
  if [ "${SIM_READ_BODY_MODE:-}" = "valid" ]; then emit "${SIM_READ_STATUS:-403}" "$2";
  else emit "${SIM_READ_STATUS:-403}" "{\"message\":\"stubbed read rejection\",\"status\":\"${SIM_READ_STATUS:-403}\"}"; fi
  exit 0
}
case "$url" in
  */commits/*/check-runs*)
    read_error runs "$SIM_RUNS"
    emit 200 "$SIM_RUNS"; exit 0 ;;
  */pulls/*)
    read_error pull "{\"head\":{\"sha\":\"$SIM_HEAD\"},\"base\":{\"sha\":\"$SIM_HEAD\"}}"
    printf '{"head":{"sha":"%s"},"base":{"sha":"%s"}}\n' "$SIM_HEAD" "$SIM_HEAD"
    case "$writeout" in *'%{http_code}'*) printf '200\n' ;; esac
    exit 0 ;;
  */comments*)
    read_error comments '[]'
    n=$(cat "$SIM_DIR/ncomments" 2>/dev/null || echo 0); n=$((n+1)); echo "$n" > "$SIM_DIR/ncomments"
    IFS='|' read -r -a lists <<< "$SIM_COMMENTS_SEQ"
    if [ "$n" -le "${#lists[@]}" ]; then chosen="${lists[$((n-1))]}"; else chosen="${lists[${#lists[@]}-1]}"; fi
    emit 200 "$chosen"; exit 0 ;;
  */check-runs/*|*/check-runs)
    b="${body#@}"
    if [ "$method" = "PATCH" ]; then
      echo "PATCHED $url $(cat "$b" 2>/dev/null | tr -d '\n')" >> "$SIM_DIR/patched.log"
      default_status=200; default_id="${url##*/}"
    else
      echo "CREATED $url $(cat "$b" 2>/dev/null | tr -d '\n')" >> "$SIM_DIR/created.log"
      default_status=201; default_id=333
    fi
    n=$(cat "$SIM_DIR/npublish" 2>/dev/null || echo 0); n=$((n+1)); echo "$n" > "$SIM_DIR/npublish"
    status="$default_status"
    if [ -n "${SIM_PUBLISH_SEQ:-}" ]; then
      IFS=',' read -r -a seq <<< "$SIM_PUBLISH_SEQ"
      if [ "$n" -le "${#seq[@]}" ]; then status="${seq[$((n-1))]}"; else status="${seq[${#seq[@]}-1]}"; fi
    fi
    case "$status" in
      2??) valid=1 ;;
      *) if [ "${SIM_PUBLISH_BODY:-}" = "valid" ]; then valid=1; else valid=0; fi ;;
    esac
    if [ "$valid" = 1 ]; then
      emit "$status" "{\"id\":${SIM_PUBLISH_ID:-$default_id},\"name\":\"${SIM_PUBLISH_NAME:-verdict-lanes}\",\"head_sha\":\"${SIM_PUBLISH_HEAD:-$SIM_HEAD}\"}"
    else
      emit "$status" "{\"message\":\"stubbed publish rejection\",\"status\":\"$status\"}"
    fi
    exit 0 ;;
esac
emit 200 '{}'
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
            "CODE_SHA": CODE_SHA, "CODE_BRANCH": "master",
            "SIM_RUNS": json.dumps(RUN["none"]),
            "SIM_PUBLISH_SEQ": "", "SIM_PUBLISH_ID": "", "SIM_PUBLISH_NAME": "",
            "SIM_PUBLISH_HEAD": "", "SIM_PUBLISH_BODY": "",
            "SIM_READ_ERROR": "", "SIM_READ_STATUS": "", "SIM_READ_BODY_MODE": "",
            "GATE_RC_SEQ": "0", "GATE_OUT_SEQ": PASSED}
    base.update(kw)
    return base


def created_in_progress(work, out):
    """The placeholder for the state it describes: nothing names this head yet."""
    made = bodies(work, "created.log")
    return (len(made) == 1 and made[0][1].get("status") == "in_progress"
            and "conclusion" not in made[0][1]
            and ("no verdict names %s yet (pull_request)" % SHORT) in made[0][1]["output"]["title"])


def created_names_code_sha(work, out):
    """Every summary starts with the code that judged the head.

    Without this the run says a head was judged and when, and not which rule judged it - which
    is the question a reviewer asks when two runs at the same head disagree, and the one thing
    a run pinned to a moving branch has to answer for itself.
    """
    made = bodies(work, "created.log")
    if len(made) != 1:
        return False
    summary = made[0][1]["output"]["summary"]
    # First, not merely present: this case is the no-verdict placeholder, and a code note buried
    # after the placeholder paragraph is not the summary naming its code at the top.
    return (summary.startswith("gate code: master@" + CODE_SHA)
            and "not the pull request base" in summary
            and summary.index("gate code:") < summary.index("No verdict names this head yet"))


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


def created_completed(conclusion=None, text=None):
    """A conclusion is published as a NEW run, in a new check suite.

    The measured fault this pins: GitHub's merge endpoint reads the newest check suite at the
    head, and a conclusion PATCHed onto the run created at push time stays in that push-time
    suite. Every later suite at the head then lacks verdict-lanes and the merge answers 405
    "Required status check verdict-lanes is expected" for a context that is green. Creating a
    run puts it in a new suite, which is the suite the merge reads.
    """
    def check(work, out):
        made = bodies(work, "created.log")
        if len(made) != 1:
            return False
        body = made[0][1]
        if conclusion is not None and body.get("conclusion") != conclusion:
            return False
        if body.get("status") != "completed":
            return False
        if text is not None and text not in json.dumps(body):
            return False
        return True
    return check


def note_and_nothing(work, out):
    """Several runs at one head: the newest is the one addressed, and here it is a placeholder.

    Placeholders are left exactly as they are, so the only evidence is the note naming the run
    the step addressed - which is the newest, not the earliest.
    """
    return "addressing the newest (222)" in out and nothing(work, out)


def twice_then(conclusion, text=None):
    def check(work, out):
        made = bodies(work, "created.log")
        if script_calls(work) != 2 or len(made) != 1:
            return False
        if made[0][1].get("conclusion") != conclusion:
            return False
        if text is not None and text not in json.dumps(made[0][1]):
            return False
        return True
    return check



def rc_of(out):
    m = re.search(r"__RC__=(\d+)", out)
    return int(m.group(1)) if m else -1


def publish_attempts(work):
    return len(bodies(work, "created.log")) + len(bodies(work, "patched.log"))


def sleeps(work):
    path = os.path.join(work, "sleep.log")
    return open(path).read().split() if os.path.exists(path) else []


def publish_failed(attempts, text):
    """A rejected publish is a red step naming the status and body, never a green
    job with the required check absent and never the success sentence."""
    def check(work, out):
        return (rc_of(out) != 0 and publish_attempts(work) == attempts
                and text in out and "stubbed publish rejection" in out
                and "posted as" not in out and "updated to" not in out)
    return check


def publish_rejected_despite_valid_body(work, out):
    return (rc_of(out) != 0 and publish_attempts(work) == 1
            and "HTTP 422" in out and "posted as" not in out)


def retried_then_published(attempts, text):
    def check(work, out):
        return (rc_of(out) == 0 and publish_attempts(work) == attempts
                and text in out and len(sleeps(work)) == attempts - 1)
    return check


def publish_unverified(text):
    """A 2xx whose run does not verify is still a red step."""
    def check(work, out):
        return (rc_of(out) != 0 and publish_attempts(work) == 1
                and "does not verify" in out and text in out
                and "posted as" not in out and "updated to" not in out)
    return check


def read_failed(text, attempts=None):
    """A deciding read that is rejected (or answers an error object) fails the step
    and publishes nothing: an error object is not "none"."""
    def check(work, out):
        if rc_of(out) == 0 or not nothing(work, out) or text not in out:
            return False
        if attempts is not None and calls(work).count("comments?per_page=100") != attempts:
            return False
        return True
    return check


CASES = [
    case("push, no run, no verdict: the placeholder is created",
         env(GATE_RC_SEQ="1", GATE_OUT_SEQ=NOVERDICT), created_in_progress),
    case("the created run names the code that judged the head, in its summary",
         env(GATE_RC_SEQ="1", GATE_OUT_SEQ=NOVERDICT), created_names_code_sha),
    case("push rerun on an unreviewed head: the placeholder is left alone",
         env(SIM_RUNS=json.dumps(RUN["placeholder"]), GATE_RC_SEQ="1", GATE_OUT_SEQ=NOVERDICT), nothing),
    case("push rerun on a head that was signed and is no longer: back to waiting, withdrawal recorded",
         env(SIM_RUNS=json.dumps(RUN["signed"]), GATE_RC_SEQ="1", GATE_OUT_SEQ=NOVERDICT),
         patched_with(status="in_progress", text="A verdict named this head and no longer does")),
    case("a comment naming the head with a GO completes the run",
         env(EVENT_NAME="issue_comment", EVENT_HEAD="", COMMENT_BODY=GO,
             SIM_RUNS=json.dumps(RUN["placeholder"]), SIM_COMMENTS_SEQ=GO_COMMENTS),
         created_completed("success")),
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
         created_completed("failure")),
    case("a run at another head is never touched",
         env(SIM_RUNS=json.dumps(RUN["other"]), GATE_RC_SEQ="1", GATE_OUT_SEQ=NOVERDICT),
         created_in_progress),
    case("several runs at one head: the newest is addressed, not the earliest",
         env(SIM_RUNS=json.dumps(RUN["duplicate"]), GATE_RC_SEQ="1", GATE_OUT_SEQ=NOVERDICT),
         note_and_nothing),
    case("several runs at one head and a GO names it: the conclusion is a NEW run, not a patch of an old one",
         env(SIM_RUNS=json.dumps(RUN["duplicate"]), SIM_COMMENTS_SEQ=GO_COMMENTS,
             GATE_RC_SEQ="0", GATE_OUT_SEQ=PASSED),
         created_completed("success")),
    case("a HOLD-only head is refused, not reported as unreviewed",
         env(SIM_RUNS=json.dumps(RUN["placeholder"]), SIM_COMMENTS_SEQ=HOLD_COMMENTS,
             GATE_RC_SEQ="4", GATE_OUT_SEQ=NOVERDICT),
         created_completed("failure", "security lane")),
    case("a HOLD-only head with no run publishes the refusal",
         env(SIM_COMMENTS_SEQ=HOLD_COMMENTS, GATE_RC_SEQ="4", GATE_OUT_SEQ=NOVERDICT),
         created_failure_naming("security lane")),
    case("a GO lands while the script runs: the gate is read again and it passes",
         env(SIM_RUNS=json.dumps(RUN["placeholder"]),
             SIM_COMMENTS_SEQ="|".join([comments((5, GO)), comments((6, GO)), comments((6, GO))]),
             GATE_RC_SEQ="1|0", GATE_OUT_SEQ=NOVERDICT + "|" + PASSED),
         twice_then("success")),
    case("a GO is present and the second read still refuses: the push run may say no",
         env(SIM_RUNS=json.dumps(RUN["placeholder"]),
             SIM_COMMENTS_SEQ="|".join([comments((5, GO)), comments((6, GO)), comments((6, GO))]),
             GATE_RC_SEQ="1|2", GATE_OUT_SEQ=NOVERDICT + "|" + REFUSAL),
         twice_then("failure", "REFUSED: security lane posted a HOLD")),
    case("the script says yes and a HOLD lands while it runs: green is not published",
         env(SIM_RUNS=json.dumps(RUN["placeholder"]),
             SIM_COMMENTS_SEQ="|".join([comments((5, GO)), comments((6, GO), (7, HOLD)), comments((6, GO), (7, HOLD))]),
             GATE_RC_SEQ="0|2", GATE_OUT_SEQ=PASSED + "|" + REFUSAL),
         twice_then("failure")),
    case("the script says yes and the second read also says yes: success, no harm",
         env(SIM_RUNS=json.dumps(RUN["placeholder"]),
             SIM_COMMENTS_SEQ="|".join([comments((5, GO)), comments((6, GO)), comments((6, GO))]),
             GATE_RC_SEQ="0|0", GATE_OUT_SEQ=PASSED + "|" + PASSED),
         twice_then("success")),
    case("a verdict lands again during the second read: no green from a stale read, run left for the comment path",
         env(SIM_RUNS=json.dumps(RUN["placeholder"]),
             SIM_COMMENTS_SEQ="|".join([comments((5, GO)), comments((6, GO)), comments((7, GO))]),
             GATE_RC_SEQ="0|0", GATE_OUT_SEQ=PASSED + "|" + PASSED),
         nothing),
    case("the same, with no run at the head: the push run creates the placeholder rather than nothing",
         env(SIM_RUNS=json.dumps(RUN["none"]),
             SIM_COMMENTS_SEQ="|".join([comments((5, GO)), comments((6, GO)), comments((7, GO))]),
             GATE_RC_SEQ="0|0", GATE_OUT_SEQ=PASSED + "|" + PASSED),
         created_in_progress_stale),
    case("an old-format GO with no PRODUCED BY is a refusal, not silence",
         env(SIM_RUNS=json.dumps(RUN["placeholder"]),
             SIM_COMMENTS_SEQ=comments((5, "VERDICT: GO\nHEAD: " + HEAD + "\nAPPROVED BY: code reviewer")),
             GATE_RC_SEQ="4", GATE_OUT_SEQ="HEAD 21cd2e0e: no GO verdict states PRODUCED BY a registered lane"),
         created_completed("failure", "no GO verdict states PRODUCED BY")),
    case("publish 403 then success: retried with backoff, then created and verified",
         env(GATE_RC_SEQ="1", GATE_OUT_SEQ=NOVERDICT, SIM_PUBLISH_SEQ="403,201"),
         retried_then_published(2, "posted as a new run, in_progress")),
    case("publish 429 then success on PATCH: retried with backoff, then updated",
         env(SIM_RUNS=json.dumps(RUN["signed"]), GATE_RC_SEQ="1", GATE_OUT_SEQ=NOVERDICT,
             SIM_PUBLISH_SEQ="429,200"),
         retried_then_published(2, "updated to in_progress")),
    case("publish persistent 403: bounded retries, then a red step with the body",
         env(GATE_RC_SEQ="1", GATE_OUT_SEQ=NOVERDICT, SIM_PUBLISH_SEQ="403"),
         publish_failed(3, "HTTP 403")),
    case("publish 422: no retry, a red step with the body",
         env(GATE_RC_SEQ="1", GATE_OUT_SEQ=NOVERDICT, SIM_PUBLISH_SEQ="422"),
         publish_failed(1, "HTTP 422")),
    case("publish 422 with a body that would verify: the status alone refuses it",
         env(GATE_RC_SEQ="1", GATE_OUT_SEQ=NOVERDICT, SIM_PUBLISH_SEQ="422",
             SIM_PUBLISH_BODY="valid"),
         publish_rejected_despite_valid_body),
    case("publish 2xx naming another head: verification refuses it",
         env(GATE_RC_SEQ="1", GATE_OUT_SEQ=NOVERDICT, SIM_PUBLISH_HEAD=OTHER),
         publish_unverified(OTHER)),
    case("publish 2xx naming another check: verification refuses it",
         env(GATE_RC_SEQ="1", GATE_OUT_SEQ=NOVERDICT, SIM_PUBLISH_NAME="not-verdict-lanes"),
         publish_unverified("not-verdict-lanes")),
    case("PATCH 2xx answering a different id: verification refuses it",
         env(SIM_RUNS=json.dumps(RUN["signed"]), GATE_RC_SEQ="1", GATE_OUT_SEQ=NOVERDICT,
             SIM_PUBLISH_ID="999"),
         publish_unverified('"id":999')),
    case("comments read persistent 403 with a valid body: red, nothing published",
         env(GATE_RC_SEQ="1", GATE_OUT_SEQ=NOVERDICT, SIM_READ_ERROR="comments",
             SIM_READ_STATUS="403", SIM_READ_BODY_MODE="valid"),
         read_failed("API read issue comments failed: HTTP 403", attempts=3)),
    case("comments read error object on a 200: red, not read as no verdict",
         env(GATE_RC_SEQ="1", GATE_OUT_SEQ=NOVERDICT, SIM_READ_ERROR="comments",
             SIM_READ_STATUS="200"),
         read_failed("returned an error object")),
    case("check-runs read error object: red, not read as no run exists",
         env(GATE_RC_SEQ="1", GATE_OUT_SEQ=NOVERDICT, SIM_READ_ERROR="runs",
             SIM_READ_STATUS="403"),
         read_failed("API read check runs failed: HTTP 403")),
    case("pull read error object on the comment path: red, head never guessed",
         env(EVENT_NAME="issue_comment", EVENT_HEAD="", COMMENT_BODY=GO,
             SIM_RUNS=json.dumps(RUN["placeholder"]), SIM_COMMENTS_SEQ=GO_COMMENTS,
             SIM_READ_ERROR="pull", SIM_READ_STATUS="404"),
         read_failed("API read pull request failed: HTTP 404")),
]

# The cases that must go red when the HTTP status check is removed: each answers a
# body that would otherwise pass (a run that verifies, a valid comment list), so only
# the status check can be what refused it.
STATUS_CASES = {"publish 422 with a body that would verify: the status alone refuses it",
                "comments read persistent 403 with a valid body: red, nothing published"}

# The dispatch job: the same rule as the gate job, and it had no case at all until 2026-12-20.
# Two reviewer lanes found the same hole there independently - the earliest run read, and the
# conclusion patched onto it - and both HOLDs survived a green run because this file only ever
# extracted the gate job's step. A dispatch is what an operator reaches for on the morning this
# whole area exists for, so it gets cases of its own rather than a note in a comment.
DISPATCH_CASES = [
    case("dispatch: a GO naming the head publishes the conclusion as a NEW run",
         env(EVENT_NAME="workflow_dispatch", EVENT_HEAD=HEAD, SIM_RUNS=json.dumps(RUN["placeholder"]),
             SIM_COMMENTS_SEQ=GO_COMMENTS, GATE_RC_SEQ="0", GATE_OUT_SEQ=PASSED),
         lambda work, out: created_completed("success")(work, out) and "(dispatch)" in out),
    case("dispatch: with a placeholder newer than a completed run, the newest is what is addressed",
         env(EVENT_NAME="workflow_dispatch", EVENT_HEAD=HEAD, SIM_RUNS=json.dumps(RUN["duplicate"]),
             GATE_RC_SEQ="1", GATE_OUT_SEQ=NOVERDICT),
         lambda work, out: "addressing the newest (222)" in out and nothing(work, out)),
    case("dispatch: a refusal over a completed run publishes failure as a NEW run",
         env(EVENT_NAME="workflow_dispatch", EVENT_HEAD=HEAD, SIM_RUNS=json.dumps(RUN["signed"]),
             SIM_COMMENTS_SEQ=HOLD_COMMENTS, GATE_RC_SEQ="4", GATE_OUT_SEQ=NOVERDICT),
         lambda work, out: created_completed("failure")(work, out) and "(dispatch)" in out),
]

def conclude_patched(check_run_id, conclusion=None, text=None):
    """The concluding step addresses one check run by id and PATCHes it, never creates one.

    A conclusion published by the fallback step belongs on the run that already exists at the
    head: creating one would be a second writer of verdict-lanes, which is the thing the single
    writer exists to prevent.
    """
    def check(work, out):
        made = bodies(work, "patched.log")
        if len(made) != 1 or not made[0][0].endswith("/check-runs/" + check_run_id):
            return False
        if bodies(work, "created.log"):
            return False
        body = made[0][1]
        if conclusion is not None and body.get("conclusion") != conclusion:
            return False
        if text is not None and text not in json.dumps(body):
            return False
        return rc_of(out) == 0
    return check


def conclude_nothing_read_nothing(work, out):
    """A cancelled outcome exits before the first API call, so there is not even a read."""
    return rc_of(out) == 0 and nothing(work, out) and calls(work) == ""


CONCLUDE_CASES = [
    # The four scenarios the concluding step exists for. zc11 only greps its spelling, and a case
    # that proves an expression is spelled correctly is not a case that proves what it publishes.
    case("conclude: a cancelled outcome publishes nothing, and does not even read",
         env(GATE_OUTCOME="cancelled", HEAD_SHA=HEAD), conclude_nothing_read_nothing),
    case("conclude: a dead run concludes the NEWEST verdict-lanes run at the head as failure",
         env(GATE_OUTCOME="failure", HEAD_SHA=HEAD, SIM_RUNS=json.dumps(RUN["duplicate"])),
         conclude_patched("222", conclusion="failure")),
    case("conclude: a decision that could not be made still concludes, and its title says so",
         env(GATE_OUTCOME="", HEAD_SHA=HEAD, SIM_RUNS=json.dumps(RUN["signed"])),
         conclude_patched("111", conclusion="failure",
                          text="the fallback decision could not be made")),
    case("conclude: no verdict-lanes run at the head, so there is nothing to conclude",
         env(GATE_OUTCOME="failure", HEAD_SHA=HEAD, SIM_RUNS=json.dumps(RUN["none"])),
         lambda work, out: rc_of(out) == 0 and nothing(work, out) and "nothing to conclude" in out),
]

RACE_CASES = {"a GO lands while the script runs: the gate is read again and it passes",
              "a GO is present and the second read still refuses: the push run may say no",
              "the script says yes and a HOLD lands while it runs: green is not published",
              "the script says yes and the second read also says yes: success, no harm"}


def prepare(tmp, real_gate=False):
    os.makedirs(os.path.join(tmp, "bin"))
    if real_gate:
        # The concluding step asks tool/merge_gate.sh for its decision, so these cases run against
        # the real decision function rather than a stub that would answer whatever it was told.
        shutil.copytree(REAL_TOOL, os.path.join(tmp, "tool"))
    else:
        os.makedirs(os.path.join(tmp, "tool"))
        # The extracted run block asks tool/merge_group_target.py which sha to publish at, so a
        # stub sandbox without it dies on the missing file before it tests anything: 25 cases failed
        # that way and every one of them reported only "Process completed with exit code 1". The
        # module is copied on its own rather than the whole real tool/ tree, because a stub case
        # must keep testing the stub gate - widening the real-tree copy would make these cases
        # exercise the real one and the stub would stop being a stub.
        shutil.copy(os.path.join(REAL_TOOL, "merge_group_target.py"),
                    os.path.join(tmp, "tool", "merge_group_target.py"))
    with open(os.path.join(tmp, "bin", "curl"), "w") as fh:
        fh.write(STUB_CURL)
    os.chmod(os.path.join(tmp, "bin", "curl"), 0o755)
    # Backoff is recorded, not slept: the retry cases assert the pauses happened
    # without the suite paying them.
    with open(os.path.join(tmp, "bin", "sleep"), "w") as fh:
        fh.write('#!/bin/bash\necho "$@" >> "$SIM_DIR/sleep.log"\n')
    os.chmod(os.path.join(tmp, "bin", "sleep"), 0o755)
    if not real_gate:
        with open(os.path.join(tmp, "tool", "merge_gate.sh"), "w") as fh:
            fh.write(STUB_GATE)
        os.chmod(os.path.join(tmp, "tool", "merge_gate.sh"), 0o755)


def fresh(tmp, tag, real_gate=False):
    work = os.path.join(tmp, tag)
    if os.path.exists(work):
        shutil.rmtree(work)
    os.makedirs(work)
    prepare(work, real_gate=real_gate)
    return work


def run_suite(step_script, tmp, tag, cases=None, real_gate=False, annotate=True):
    """Run every case in its own directory; return the names that failed.

    annotate is False for the mutant runs, whose failures are the point: a green run that annotates
    the case a mutant is supposed to kill hands the reader an error on a passing build.
    """
    failures = []
    for index, c in enumerate(CASES if cases is None else cases):
        work = fresh(tmp, "%s-%02d" % (tag, index), real_gate=real_gate)
        p = invoke(step_script, work, c["env"])
        ok = False
        try:
            ok = c["check"](work, p.stdout + p.stderr + "\n__RC__=%d" % p.returncode)
        except Exception as exc:  # a case that cannot even be evaluated is a failure
            print("  case %r raised %s" % (c["name"], exc))
            # An annotation as well as a line: a red that arrives as an exit code with nothing in
            # it cannot be acted on without reproducing it by hand, which is what a missing file in
            # the sandbox cost before this existed.
            if annotate:
                print("::error::case %r could not be evaluated: %s" % (c["name"], exc))
        if not ok:
            failures.append(c["name"])
            last = (p.stdout + p.stderr).strip().splitlines()[-1:] or ["no output"]
            print("FAIL  %s" % c["name"])
            print("      rc=%s last: %s" % (p.returncode, last))
            if annotate:
                print("::error::case %r failed (rc=%s): %s" % (c["name"], p.returncode, last[0][:300]))
    return failures


def main():
    workflow = open(WORKFLOW).read()
    # Every API call in the workflow goes through a checked helper: the only curl
    # lines are the two inside each api_call definition, and none discards its
    # output. A new bare call site - in a step this file does not extract - is red
    # here instead of green with the check absent.
    curl_lines = [l for l in workflow.splitlines() if "curl -sS" in l]
    if len(curl_lines) != 2 * workflow.count("api_call()"):
        raise SystemExit("curl outside a checked api_call helper: %r" % curl_lines)
    if any("> /dev/null" in l for l in curl_lines):
        raise SystemExit("a curl line discards its output: %r" % curl_lines)
    gate = step_run(workflow, "Gate the head and set the required check")
    dispatch = step_run(workflow, "Gate the head and set the required check", occurrence=1)
    # The dispatch step with the read flipped back to the earliest run. The newest-run case must go
    # red against it, or that case proves nothing about the line it was written for.
    dispatch_earliest = dispatch.replace('.[-1].id // ""', '.[0].id // ""')
    # And the dispatch step with the POST branch removed - every conclusion patched onto the run
    # that already exists, which is the shape that left the merge endpoint reading a suite the
    # conclusion was never published into. The two conclusion cases must go red against it.
    dispatch_patch_only = dispatch.replace('[ -n "$existing" ] && [ "$state" != "completed" ]',
                                            '[ -n "$existing" ]')
    if dispatch_earliest == dispatch:
        raise SystemExit("the dispatch read is not the newest-run form, so this test cannot check it")
    # The concluding step publishes the conclusion that zc1-zc4 only decide, and until now nothing
    # drove its run block: zc11 greps its spelling, which is the shape that let the wrong comment
    # through. Both jobs carry the step - the gate job's copy has been in production since zc1-zc4
    # and was never exercised either.
    conclude_gate = step_run(workflow, "Conclude the run if this job died before publishing")
    conclude_dispatch = step_run(workflow, "Conclude the run if this dispatch died before publishing")
    # The SKIP branch removed: a cancelled outcome then falls through to the ERROR default and
    # publishes, which is the fault the comment describes. The cancelled case must go red against it.
    conclude_no_skip = conclude_dispatch.replace('SKIP) echo "gate step outcome',
                                                 'SKIP_UNUSED) echo "gate step outcome')
    if conclude_no_skip == conclude_dispatch:
        raise SystemExit("the SKIP branch is not in the concluding step, so this test cannot check it")

    # The same step with the re-read removed. If the race cases still pass against this,
    # they are not testing the re-read and the green above means nothing.
    marker = 'if [ "$newest_now" != "$newest_before" ]'
    if marker not in gate:
        raise SystemExit("the re-read block is not in the step, so this test cannot check it")
    start = gate.index(marker)
    end = gate.index("\nfi\n", start) + len("\nfi\n")
    mutant = gate[:start] + gate[end:]

    # The same step with the HTTP status check removed. The STATUS_CASES answer
    # bodies that would verify/parse, so if they stay green here the status check
    # was never what refused them.
    status_marker = 'if [ "$http" -lt 200 ] || [ "$http" -ge 300 ]; then'
    if gate.count(status_marker) != 1:
        raise SystemExit("the status check is not in the step exactly once, so this test cannot check it")
    status_mutant = gate.replace(status_marker, "if false; then")

    tmp = tempfile.mkdtemp(prefix="merge-gate-publish-")
    try:
        print("the step as written: %d cases" % len(CASES))
        bad = run_suite(gate, tmp, "real")
        print("the dispatch step as written: %d cases" % len(DISPATCH_CASES))
        dispatch_bad = run_suite(dispatch, tmp, "dispatch", cases=DISPATCH_CASES)
        print("the dispatch step with the earliest-run read: the newest-run case must go red")
        dispatch_mutant_bad = run_suite(dispatch_earliest, tmp, "dispatch-mutant", cases=DISPATCH_CASES, annotate=False)
        print("the dispatch step that only ever PATCHes: the conclusion cases must go red")
        dispatch_patch_bad = run_suite(dispatch_patch_only, tmp, "dispatch-patch", cases=DISPATCH_CASES, annotate=False)
        print("the step with the re-read removed: the race cases must go red")
        mutant_bad = run_suite(mutant, tmp, "mutant", annotate=False)
        print("the step with the status check removed: the rejection cases must go red")
        status_bad = run_suite(status_mutant, tmp, "status-mutant", annotate=False)
        print("the gate job's concluding step as written: %d cases" % len(CONCLUDE_CASES))
        conclude_gate_bad = run_suite(conclude_gate, tmp, "conclude-gate", cases=CONCLUDE_CASES, real_gate=True)
        print("the dispatch concluding step as written: %d cases" % len(CONCLUDE_CASES))
        conclude_bad = run_suite(conclude_dispatch, tmp, "conclude-dispatch", cases=CONCLUDE_CASES, real_gate=True)
        print("the concluding step with the SKIP branch removed: the cancelled case must go red")
        conclude_mutant_bad = run_suite(conclude_no_skip, tmp, "conclude-mutant", cases=CONCLUDE_CASES, real_gate=True, annotate=False)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)

    survived = RACE_CASES - set(mutant_bad)
    for name in sorted(survived):
        print("FAIL  %s stayed green without the re-read, so it does not test it" % name)
    status_survived = STATUS_CASES - set(status_bad)
    for name in sorted(status_survived):
        print("FAIL  %s stayed green without the status check, so it does not test it" % name)

    # Each dispatch case has to die on the mutant it was written for, and at least one has to be
    # specific to the newest-run read: the conclusion cases are about the POST, and a single run at
    # the head makes earliest and newest the same run, so they cannot discriminate the read.
    dispatch_survived = []
    for c in DISPATCH_CASES:
        name = c["name"]
        if "NEW run" in name:
            if name not in dispatch_patch_bad:
                dispatch_survived.append("%s stayed green with the POST removed, so it does not test the POST" % name)
        elif name not in dispatch_mutant_bad:
            dispatch_survived.append("%s stayed green with the earliest-run read, so it does not test the read" % name)
    if not dispatch_mutant_bad:
        dispatch_survived.append("no dispatch case went red against the earliest-run read")
    conclude_unguarded = []
    cancelled_case = CONCLUDE_CASES[0]["name"]
    if cancelled_case not in conclude_mutant_bad:
        conclude_unguarded.append("%s stayed green without the SKIP branch, so it does not test it" % cancelled_case)
    for line in dispatch_survived:
        print("FAIL  %s" % line)
    for line in conclude_unguarded:
        print("FAIL  %s" % line)
    if bad or survived or status_survived or dispatch_bad or dispatch_survived or conclude_gate_bad or conclude_bad or conclude_unguarded:
        print("merge gate publication: %d case(s) failed, %d race case(s) unguarded, %d status case(s) unguarded, "
              "%d dispatch case(s) failed, %d dispatch case(s) unguarded by the earliest-run read"
              "%d concluding case(s) failed on the gate job's copy, %d on the dispatch copy, %d unguarded"
              % (len(bad), len(survived), len(status_survived), len(dispatch_bad), len(dispatch_survived),
                 len(conclude_gate_bad), len(conclude_bad), len(conclude_unguarded)))
        return 1
    print("merge gate publication: %d cases green, the %d race cases go red without the re-read, "
          "the %d status cases go red without the status check, and the %d dispatch cases are green "
          "with %d mutant deaths among them (the newest-run case against the earliest-run read, the "
          "two conclusion cases against a patch-only publish)"
          % (len(CASES), len(RACE_CASES), len(STATUS_CASES), len(DISPATCH_CASES), len(dispatch_mutant_bad) + len(dispatch_patch_bad)))
    print("the concluding step: %d cases green on the gate job's copy and %d on the dispatch copy, "
          "and the cancelled case goes red when the SKIP branch is removed"
          % (len(CONCLUDE_CASES) - len(conclude_gate_bad), len(CONCLUDE_CASES) - len(conclude_bad)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
