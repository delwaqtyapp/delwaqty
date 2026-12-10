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


def step_run(workflow_text, step_name, occurrence=1):
    """The `run:` block of the step with this name, dedented, exactly as the runner sees it."""
    lines = workflow_text.split("\n")
    for i, line in enumerate(lines):
        if line.strip() == "- name: " + step_name:
            occurrence -= 1
            if occurrence == 0:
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
    if [ "$n" = "${SIM_FAIL_COMMENTS:-}" ]; then echo "unavailable"; exit 22; fi
    IFS='|' read -r -a lists <<< "$SIM_COMMENTS_SEQ"
    if [ "$n" -le "${#lists[@]}" ]; then printf '%s\n' "${lists[$((n-1))]}"; else printf '%s\n' "${lists[${#lists[@]}-1]}"; fi
    exit 0 ;;
  */check-suites/*)
    sid=${url##*/}
    if [ "$sid" = "${SIM_SUITE_READ_FAIL:-}" ]; then exit 22; fi
    if [ "$sid" = "${SIM_CANCELLED_SUITE:-}" ]; then
      printf '{"id":%s,"conclusion":"cancelled"}\n' "$sid"
    else
      printf '{"id":%s,"conclusion":null}\n' "$sid"
    fi
    exit 0 ;;
  */check-runs/*)
    if [ -n "${SIM_FAIL_PATCH:-}" ] && [[ "$url" == *"/check-runs/$SIM_FAIL_PATCH" ]]; then
      echo "refused"; exit 22
    fi
    b="${body#@}"; echo "PATCHED $url $(cat "$b" 2>/dev/null | tr -d '\n')" >> "$SIM_DIR/patched.log"
    printf '{}\n'; exit 0 ;;
  */check-runs)
    b="${body#@}"; echo "CREATED $url $(cat "$b" 2>/dev/null | tr -d '\n')" >> "$SIM_DIR/created.log"
    printf '{"id":1234}\n'; exit 0 ;;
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
    full["GITHUB_OUTPUT"] = os.path.join(work, "outputs")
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
    "orphan": {"check_runs": [
        {"id": 111, "name": "verdict-lanes", "head_sha": HEAD, "status": "in_progress",
         "conclusion": None, "started_at": "2026-12-10T04:00:00Z",
         "app": {"slug": "github-actions"}},
        {"id": 222, "name": "verdict-lanes", "head_sha": HEAD, "status": "completed",
         "conclusion": "success", "started_at": "2026-12-10T05:00:00Z",
         "completed_at": "2026-12-10T05:30:00Z",
         "app": {"slug": "github-actions"}},
        {"id": 333, "name": "verdict-lanes", "head_sha": HEAD, "status": "in_progress",
         "conclusion": None, "started_at": "2026-12-10T03:00:00Z",
         "app": {"slug": "github-actions"}}]},
    "duplicate_late_done": {"check_runs": [
        {"id": 111, "name": "verdict-lanes", "head_sha": HEAD, "status": "in_progress",
         "conclusion": None, "started_at": "2026-12-10T04:00:00Z",
         "app": {"slug": "github-actions"}},
        {"id": 222, "name": "verdict-lanes", "head_sha": HEAD, "status": "completed",
         "conclusion": "success", "started_at": "2026-12-10T05:00:00Z",
         "completed_at": "2026-12-10T05:30:00Z",
         "app": {"slug": "github-actions"}}]},
    "duplicate": {"check_runs": [
        {"id": 111, "name": "verdict-lanes", "head_sha": HEAD, "status": "completed",
         "conclusion": "success", "started_at": "2026-12-10T04:00:00Z",
         "app": {"slug": "github-actions"}},
        {"id": 222, "name": "verdict-lanes", "head_sha": HEAD, "status": "in_progress",
         "conclusion": None, "started_at": "2026-12-10T05:00:00Z",
         "app": {"slug": "github-actions"}}]},
}

# The checks response identifies the run's parent suite by numeric ID.
for group in RUN.values():
    for run in group["check_runs"]:
        run["check_suite"] = {"id": run["id"] + 1000}


GO = "VERDICT: GO\nHEAD: " + HEAD + "\nAPPROVED BY: code reviewer\nPRODUCED BY: code lane"
HOLD = "HEAD: " + HEAD + "\nVERDICT: HOLD\nAPPROVED BY: security reviewer\nPRODUCED BY: security lane"
# A GO for another head whose body names this one in prose, which is how the lanes void an
# earlier signature: "it supersedes my HOLD at <sha>". Read by substring, this comment is a GO
# for HEAD; read by its HEAD: field, it is not a verdict about HEAD at all.
GO_OTHER = ("VERDICT: GO\nHEAD: " + OTHER + "\nAPPROVED BY: code reviewer\nPRODUCED BY: code lane\n\n"
            "Signed at " + OTHER + ". It supersedes my HOLD at " + HEAD + ": item 1 of that HOLD is void here.")
NO_COMMENTS = "[]"


def comments(*pairs, login="delwaqtyapp"):
    """A comment list, each entry with the id and the author the snapshot reads: (id, body)."""
    return json.dumps([{"id": i, "user": {"login": login}, "body": b} for i, b in pairs])


GO_COMMENTS = comments((5, GO))
HOLD_COMMENTS = comments((6, HOLD))
GO_AND_HOLD = comments((6, GO), (7, HOLD))


def case(name, env, check, rc=None):
    return {"name": name, "env": env, "check": check, "rc": rc}


def env(**kw):
    base = {"GITHUB_TOKEN": "t", "GITHUB_REPOSITORY": "delwaqtyapp/delwaqty",
            "PR_NUMBER": "1600", "EVENT_HEAD": HEAD, "EVENT_NAME": "pull_request",
            "COMMENT_BODY": "", "COMMENT_LOGIN": "delwaqtyapp", "SIM_HEAD": HEAD, "SIM_COMMENTS_SEQ": NO_COMMENTS,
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


def orphans_closed(chosen, orphans):
    """The chosen run takes the verdict and every other open run at the head is closed with it."""
    def check(work, out):
        made = bodies(work, "patched.log")
        ids = [u.rsplit("/", 1)[-1] for u, _ in made]
        if sorted(ids) != sorted([str(chosen)] + [str(o) for o in orphans]):
            return False
        return all(b.get("conclusion") == "success" for _, b in made)
    return check


def orphan_close_failed():
    def check(work, out):
        return ("could not be closed and still block the head" in out
                and open(os.path.join(work, "outputs")).read().strip() == "handled=true")
    return check


def warned_and_untouched(work, out):
    """The latest is a placeholder and no verdict names the head: it is left alone, not withdrawn.

    The earliest in this pair is a completed success, and the step before this change would have
    taken it and moved it back to waiting. That is the wrong run: it is the older of the two, and
    the placeholder is the one a reader sees.
    """
    return ("::warning::more than one" in out and not bodies(work, "patched.log")
            and not bodies(work, "created.log"))


def warning_and_patch(work, out, run_id=222):
    """The duplicate is warned about, and the LATEST run is the one updated - the same choice
    gate_readfail_publish.sh makes, so the two writers cannot pick different runs of one check."""
    made = bodies(work, "patched.log")
    return ("::warning::more than one" in out and len(made) == 1
            and made[0][0].endswith("/check-runs/%d" % run_id))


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


def selected_only(run_id, *, status="completed", conclusion="success"):
    def check(work, out):
        patched = bodies(work, "patched.log")
        return (len(patched) == 1 and patched[0][0].endswith("/%s" % run_id)
                and patched[0][1].get("status") == status
                and patched[0][1].get("conclusion") == conclusion)
    return check


def recovery_attempt(has_create):
    def check(work, out):
        return (open(os.path.join(work, "outputs")).read().strip() == "handled=true"
                and open(os.path.join(work, "recover.log")).read().rstrip().endswith("--create") == has_create)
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
    case("a comment that does not name the head, on a head nobody judged, leaves the placeholder alone",
         env(EVENT_NAME="issue_comment", EVENT_HEAD="", COMMENT_BODY="thanks, looking now",
             SIM_RUNS=json.dumps(RUN["placeholder"]), SIM_COMMENTS_SEQ=NO_COMMENTS,
             GATE_RC_SEQ="4", GATE_OUT_SEQ=NOVERDICT),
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
    case("an orphan left open by a dead run is closed with the same verdict",
         env(SIM_RUNS=json.dumps(RUN["orphan"]), GATE_RC_SEQ="0", GATE_OUT_SEQ=PASSED),
         orphans_closed(222, [111, 333])),
    case("an orphan that cannot be closed fails the step rather than leaving the door shut",
         env(SIM_RUNS=json.dumps(RUN["orphan"]), GATE_RC_SEQ="0", GATE_OUT_SEQ=PASSED, SIM_FAIL_PATCH="333"),
         orphan_close_failed(), rc=1),
    case("duplicates at one head are warned about, and a latest placeholder is left alone",
         env(SIM_RUNS=json.dumps(RUN["duplicate"]), GATE_RC_SEQ="1", GATE_OUT_SEQ=NOVERDICT),
         warned_and_untouched),
    case("duplicates at one head: the verdict goes to the latest, not the earliest",
         env(SIM_RUNS=json.dumps(RUN["duplicate_late_done"]), GATE_RC_SEQ="0", GATE_OUT_SEQ=PASSED),
         orphans_closed(222, [111])),
    case("a HOLD-only head is refused, not reported as unreviewed",
         env(SIM_RUNS=json.dumps(RUN["placeholder"]), SIM_COMMENTS_SEQ=HOLD_COMMENTS,
             GATE_RC_SEQ="4", GATE_OUT_SEQ=NOVERDICT),
         patched_with(conclusion="failure", text="security lane")),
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
         patched_with(conclusion="failure", text="no GO verdict states PRODUCED BY")),
    # The two cases below fail against the reads this step used before 2026-12-10, which asked
    # whether the head sha appeared anywhere in a comment body and never asked who wrote it.
    case("a GO for another head that mentions this head in prose is not a GO for this head",
         env(SIM_RUNS=json.dumps(RUN["none"]), SIM_COMMENTS_SEQ=comments((5, GO_OTHER)),
             GATE_RC_SEQ="1", GATE_OUT_SEQ=NOVERDICT),
         created_in_progress),
    case("a comment from an account that is not the verdict bot is not a verdict",
         env(SIM_RUNS=json.dumps(RUN["none"]), SIM_COMMENTS_SEQ=comments((5, GO), login="coderabbitai[bot]"),
             GATE_RC_SEQ="1", GATE_OUT_SEQ=NOVERDICT),
         created_in_progress),
    case("CRLF and a fenced example do not hide the actual verdict",
         env(EVENT_NAME="issue_comment", EVENT_HEAD="", COMMENT_BODY="```\r\nHEAD: " + OTHER + "\r\n```\r\n" + GO.replace("\n", "\r\n"),
             SIM_RUNS=json.dumps(RUN["placeholder"]), SIM_COMMENTS_SEQ=GO_COMMENTS),
         selected_only(111)),
    case("a trusted headless NO-GO reaches reconciliation and removes stale success",
         env(EVENT_NAME="issue_comment", EVENT_HEAD="", COMMENT_BODY="VERDICT: NO-GO\nDo not merge " + HEAD,
             SIM_RUNS=json.dumps(RUN["signed"]), SIM_COMMENTS_SEQ=comments((7, "VERDICT: NO-GO\nDo not merge " + HEAD)),
             GATE_RC_SEQ="4", GATE_OUT_SEQ=NOVERDICT),
         patched_with(conclusion="failure", text="A verdict refuses this head")),
    case("a headless NO-GO from another account cannot itself refuse the head",
         env(EVENT_NAME="issue_comment", EVENT_HEAD="", COMMENT_LOGIN="other-account", COMMENT_BODY="VERDICT: NO-GO",
             SIM_RUNS=json.dumps(RUN["signed"]), SIM_COMMENTS_SEQ=GO_COMMENTS),
         selected_only(111)),
    case("an unrelated reply survives a replaced refusal run and publishes the refusal",
         env(EVENT_NAME="issue_comment", EVENT_HEAD="", COMMENT_BODY="thanks, looking now",
             SIM_RUNS=json.dumps(RUN["signed"]), SIM_COMMENTS_SEQ=HOLD_COMMENTS,
             GATE_RC_SEQ="4", GATE_OUT_SEQ=NOVERDICT),
         patched_with(conclusion="failure", text="A verdict refuses this head")),
    case("an edit moving a verdict off this head reconciles its old check",
         env(EVENT_NAME="issue_comment", EVENT_HEAD="", COMMENT_BODY=GO_OTHER, COMMENT_PREVIOUS_BODY=GO,
             SIM_RUNS=json.dumps(RUN["signed"]), SIM_COMMENTS_SEQ=comments((5, GO_OTHER)), GATE_RC_SEQ="4", GATE_OUT_SEQ=NOVERDICT),
         selected_only(111, status="in_progress", conclusion=None)),
    case("trusted edit during judgement re-reads the same comment ID",
         env(SIM_RUNS=json.dumps(RUN["placeholder"]), SIM_COMMENTS_SEQ="|".join([comments((5, GO)), comments((5, HOLD)), comments((5, HOLD))]),
             GATE_RC_SEQ="0|4", GATE_OUT_SEQ=PASSED + "|" + NOVERDICT),
         twice_then("failure", "A verdict refuses this head")),
    case("CRLF HOLD is reported as a refusal",
         env(SIM_RUNS=json.dumps(RUN["placeholder"]), SIM_COMMENTS_SEQ=comments((5, HOLD.replace("\n", "\r\n"))),
             GATE_RC_SEQ="4", GATE_OUT_SEQ=NOVERDICT),
         patched_with(conclusion="failure", text="security lane")),
    case("a cancelled newest suite does not hide a usable older run",
         env(SIM_RUNS=json.dumps(RUN["duplicate_late_done"]), SIM_CANCELLED_SUITE="1222"),
         selected_only(111)),
    case("a pull_request can replace a run in a cancelled suite",
         env(SIM_RUNS=json.dumps(RUN["placeholder"]), SIM_CANCELLED_SUITE="1111", GATE_RC_SEQ="4", GATE_OUT_SEQ=NOVERDICT),
         created_in_progress),
    case("an unverified suite is not writable and does not justify a replacement",
         env(SIM_RUNS=json.dumps(RUN["placeholder"]), SIM_SUITE_READ_FAIL="1111"),
         nothing),
    case("cleanup leaves cancelled-suite orphans untouched",
         env(SIM_RUNS=json.dumps(RUN["duplicate_late_done"]), SIM_CANCELLED_SUITE="1111"),
         selected_only(222)),
    case("an unfinished publication does not touch duplicates",
         env(SIM_RUNS=json.dumps(RUN["duplicate_late_done"]), GATE_RC_SEQ="4", GATE_OUT_SEQ=NOVERDICT),
         selected_only(222, status="in_progress", conclusion=None)),
    case("comment read recovery keeps comments update-only and suppresses fallback",
         env(EVENT_NAME="issue_comment", EVENT_HEAD="", COMMENT_BODY=GO, SIM_FAIL_COMMENTS="2"),
         recovery_attempt(False), rc=1),
    case("pull_request read recovery can create and suppresses fallback",
         env(SIM_FAIL_COMMENTS="2"), recovery_attempt(True), rc=1),
    case("a pre-helper base reports recovery unavailable but never runs fallback",
         env(SIM_FAIL_COMMENTS="2", SIM_NO_RECOVERY_HELPER="1"),
         lambda work, out: (nothing(work, out) and "no read-failure recovery helper" in out
                            and open(os.path.join(work, "outputs")).read().strip() == "handled=true"), rc=1),

]

RACE_CASES = {"a GO lands while the script runs: the gate is read again and it passes",
              "a GO is present and the second read still refuses: the push run may say no",
              "the script says yes and a HOLD lands while it runs: green is not published",
              "the script says yes and the second read also says yes: success, no harm",
              "trusted edit during judgement re-reads the same comment ID"}

DISPATCH_CASES = {"a cancelled newest suite does not hide a usable older run",
                  "an unverified suite is not writable and does not justify a replacement",
                  "cleanup leaves cancelled-suite orphans untouched",
                  "an unfinished publication does not touch duplicates",
                  "CRLF HOLD is reported as a refusal"}



def prepare(tmp):
    os.makedirs(os.path.join(tmp, "bin"))
    os.makedirs(os.path.join(tmp, "tool"))
    with open(os.path.join(tmp, "bin", "curl"), "w") as fh:
        fh.write(STUB_CURL)
    os.chmod(os.path.join(tmp, "bin", "curl"), 0o755)
    with open(os.path.join(tmp, "tool", "merge_gate.sh"), "w") as fh:
        fh.write(STUB_GATE)
    os.chmod(os.path.join(tmp, "tool", "merge_gate.sh"), 0o755)
    with open(os.path.join(tmp, "tool", "gate_readfail_publish.sh"), "w") as fh:
        fh.write('printf "%s\\n" "$*" >> "$SIM_DIR/recover.log"\n')


def fresh(tmp, tag):
    work = os.path.join(tmp, tag)
    if os.path.exists(work):
        shutil.rmtree(work)
    os.makedirs(work)
    prepare(work)
    return work


def run_suite(step_script, tmp, tag, cases=CASES):
    """Run every case in its own directory; return the names that failed."""
    failures = []
    for index, c in enumerate(cases):
        work = fresh(tmp, "%s-%02d" % (tag, index))
        if c["env"].get("SIM_NO_RECOVERY_HELPER"):
            os.remove(os.path.join(work, "tool", "gate_readfail_publish.sh"))
        p = invoke(step_script, work, c["env"])
        ok = False
        try:
            matches_rc = c["rc"] is None or p.returncode == c["rc"]
            ok = matches_rc and c["check"](work, p.stdout + p.stderr)
        except Exception as exc:  # a case that cannot even be evaluated is a failure
            print("  case %r raised %s" % (c["name"], exc))
        if not ok:
            failures.append(c["name"])
            print("FAIL  %s" % c["name"])
            print("      rc=%s last: %s" % (p.returncode, (p.stdout + p.stderr).strip().splitlines()[-1:] or ""))
    return failures


def eval_if(expr, ctx):
    """Evaluate the small subset of a GitHub `if:` expression these steps use: always(), &&, ||, !,
    ==, !=, parentheses, 'strings' and dotted context names. Anything else raises, so a condition
    this reader does not understand fails the test instead of being guessed at."""
    toks = re.findall(r"always\(\)|&&|\|\||==|!=|!|\(|\)|'[^']*'|[A-Za-z_][\w.]*", expr)
    if "".join(toks) != re.sub(r"\s+", "", expr):
        raise ValueError("unreadable condition: %r" % expr)
    pos = [0]

    def peek():
        return toks[pos[0]] if pos[0] < len(toks) else None

    def take():
        t = toks[pos[0]]
        pos[0] += 1
        return t

    def atom():
        t = take()
        if t == "(":
            v = orr()
            if take() != ")":
                raise ValueError("unbalanced")
            return v
        if t == "!":
            return not atom()
        if t == "always()":
            return True
        if t.startswith("'"):
            return t[1:-1]
        if t in ctx:
            return ctx[t]
        raise ValueError("unknown name %r" % t)

    def cmp_():
        v = atom()
        while peek() in ("==", "!="):
            op = take()
            w = atom()
            v = (v == w) if op == "==" else (v != w)
        return v

    def andd():
        v = cmp_()
        while peek() == "&&":
            take()
            w = cmp_()
            v = bool(v) and bool(w)
        return v

    def orr():
        v = andd()
        while peek() == "||":
            take()
            w = andd()
            v = bool(v) or bool(w)
        return v

    out = orr()
    if pos[0] != len(toks):
        raise ValueError("trailing tokens in %r" % expr)
    return bool(out)


def fallback_condition(workflow_text):
    pos = workflow_text.index("- name: Conclude the run if this job died before publishing")
    line = workflow_text[pos:].splitlines()[1].strip()
    if not line.startswith("if: "):
        raise SystemExit("the fallback step has no if: on its second line")
    return line[4:]


# (event, gate step outcome, handled output) -> does the generic fallback run?
# It is for a pull_request run whose own gate step did not finish. A comment or dispatch run
# that was cancelled or superseded, or whose gate step never ran, has not examined any head.
FALLBACK_CONDITION_CASES = [
    ("pull_request", "failure", "", True),
    ("pull_request", "cancelled", "", True),
    ("pull_request", "success", "", False),
    ("pull_request", "failure", "true", False),
    ("issue_comment", "cancelled", "", False),
    ("issue_comment", "skipped", "", False),
    ("issue_comment", "failure", "", False),
    ("workflow_dispatch", "cancelled", "", False),
    ("workflow_dispatch", "skipped", "", False),
]


def fallback_condition_failures(workflow_text):
    cond = fallback_condition(workflow_text)
    bad = []
    for event, outcome, handled, want in FALLBACK_CONDITION_CASES:
        ctx = {"github.event_name": event, "steps.gate.outcome": outcome,
               "steps.gate.outputs.handled": handled}
        if eval_if(cond, ctx) != want:
            bad.append("fallback if: %s on %s, gate %s, handled %r: expected %s"
                       % ("runs" if not want else "skips", event, outcome, handled,
                          "to run" if want else "to skip"))
    return bad


FALLBACK_CASES = [
    case("the fallback of a pull_request run concludes its own head's open check as failure",
         env(HEAD_SHA=HEAD, SIM_RUNS=json.dumps(RUN["placeholder"])), patched_with("failure")),
    case("the fallback of a cancelled comment run writes nothing to the head's check",
         env(EVENT_NAME="issue_comment", HEAD_SHA="", SIM_RUNS=json.dumps(RUN["placeholder"])), nothing),
    case("the fallback of a skipped dispatch run writes nothing to the head's check",
         env(EVENT_NAME="workflow_dispatch", HEAD_SHA="", SIM_RUNS=json.dumps(RUN["placeholder"])), nothing),
]
FALLBACK_SCRIPT_CASES = {"the fallback of a cancelled comment run writes nothing to the head's check",
                         "the fallback of a skipped dispatch run writes nothing to the head's check"}


def main():
    workflow = open(WORKFLOW).read()
    gate = step_run(workflow, "Gate the head and set the required check")
    dispatch = step_run(workflow, "Gate the head and set the required check", occurrence=2)
    fallback_pos = workflow.index("- name: Conclude the run if this job died before publishing")
    fallback_guard = workflow[fallback_pos:].splitlines()[1]
    if "steps.gate.outputs.handled != 'true'" not in fallback_guard:
        raise SystemExit("the generic fallback can overwrite a handled publication")
    fallback = step_run(workflow, "Conclude the run if this job died before publishing")
    bad_condition = fallback_condition_failures(workflow)
    # The condition as it shipped, which every case above must catch. It skipped nothing but success.
    old_cond = fallback_condition(workflow)
    old_workflow = workflow.replace(old_cond, "always() && steps.gate.outcome != 'success'", 1)
    old_condition_bad = fallback_condition_failures(old_workflow)
    # The script without its own event check: only the condition then stands between a comment run
    # and the live check.
    ev_start = fallback.index('if [ "${EVENT_NAME:-}" != "pull_request" ]')
    ev_end = fallback.index("\nfi\n", ev_start) + len("\nfi\n")
    fallback_mutant = fallback[:ev_start] + fallback[ev_end:]
    dispatch_cases = [dict(c, env=dict(c["env"], EVENT_NAME="workflow_dispatch"))
                      for c in CASES if c["name"] in DISPATCH_CASES]
    dispatch_cases.append(case("dispatch cannot replace a run in a cancelled suite",
                               env(EVENT_NAME="workflow_dispatch", SIM_RUNS=json.dumps(RUN["placeholder"]),
                                   SIM_CANCELLED_SUITE="1111"), nothing))

    # The same step with the re-read removed. If the race cases still pass against this,
    # they are not testing the re-read and the green above means nothing.
    marker = 'if [ "$newest_now" != "$newest_before" ]'
    if marker not in gate:
        raise SystemExit("the re-read block is not in the step, so this test cannot check it")
    start = gate.index(marker)
    end = gate.index("\nfi\n", start) + len("\nfi\n")
    mutant = gate[:start] + gate[end:]

    tmp = tempfile.mkdtemp(prefix="merge-gate-publish-")
    try:
        print("the step as written: %d cases" % len(CASES))
        bad = run_suite(gate, tmp, "real")
        print("the dispatch step as written: %d cases" % len(dispatch_cases))
        bad += run_suite(dispatch, tmp, "dispatch", dispatch_cases)
        print("the fallback step as written: %d cases" % len(FALLBACK_CASES))
        bad += run_suite(fallback, tmp, "fallback", FALLBACK_CASES)
        print("the fallback step without its own event check: the comment and dispatch cases must go red")
        fallback_mutant_bad = run_suite(fallback_mutant, tmp, "fbmutant", FALLBACK_CASES)
        print("the step with the re-read removed: the race cases must go red")
        mutant_bad = run_suite(mutant, tmp, "mutant")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)

    survived = RACE_CASES - set(mutant_bad)
    for name in sorted(survived):
        print("FAIL  %s stayed green without the re-read, so it does not test it" % name)

    for line in bad_condition:
        print("FAIL  %s" % line)
    if not old_condition_bad:
        print("FAIL  the old fallback condition passes every condition case, so they test nothing")
    else:
        print("the old condition `always() && steps.gate.outcome != 'success'` fails %d condition case(s):" % len(old_condition_bad))
        for line in old_condition_bad:
            print("      red: %s" % line)
    script_survived = FALLBACK_SCRIPT_CASES - set(fallback_mutant_bad)
    for name in sorted(script_survived):
        print("FAIL  %s stayed green without the script's event check, so it does not test it" % name)

    if bad or survived or bad_condition or not old_condition_bad or script_survived:
        print("merge gate publication: %d case(s) failed, %d race case(s) unguarded, %d condition case(s) failed"
              % (len(bad), len(survived), len(bad_condition)))
        return 1
    print("merge gate publication: %d cases green, the %d race cases go red without the re-read, "
          "%d fallback condition cases hold and %d of them go red on the old condition"
          % (len(CASES) + len(dispatch_cases) + len(FALLBACK_CASES), len(RACE_CASES),
             len(FALLBACK_CONDITION_CASES), len(old_condition_bad)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
