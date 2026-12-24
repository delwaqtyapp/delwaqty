#!/usr/bin/env python3
"""The branch-protection read at the merge call site, driven case by case.

tool/merge_pr.sh reads branch protection immediately before it sends the merge POST and
refuses when the live required-context list differs from tool/required_contexts_baseline.txt
(exit 1) or cannot be read at all (exit 2). tool/check_required_contexts.py, which does the
comparison, has its own self-test. The call site had nothing: deleting the read, moving it
above the hold check, or taking it out of the path before the POST all left every run green.

A unit case cannot reach that, because the read only means something as the thing standing
between the run and the merge request. So this file drives the real script against a stubbed
API - a `curl` on PATH that answers the endpoints and records every write - and asserts the
thing that is actually at stake: whether the merge POST was sent. The exit code is asserted
too, and separately, because an exit code can come from half a dozen places and the absence
of the POST is the only evidence that the guard fired.

WHAT THIS DOES PROVE ABOUT THE GATE, and what it does not: the invocation is covered. The stub
appends a line to the same log the curl shim writes, so a run that never calls the gate is a
failure, and so is a run that calls it before the protection read has passed. What is NOT
covered is the gate's verdict - the stub prints GATE PASS and exits 0, so this says nothing
about whether the real tool/merge_gate.sh would pass at that head. What it proves is the call-site structure - that
the protection read happens, that it is the real comparison being run against a real baseline,
and that a mismatch stops the merge POST. It also cannot prove that GitHub's protection
endpoint answers the way the stub does.

The inputs this harness never supplies, named so the gap is written down rather than discovered:
merge_pr.sh is only ever run with --pr, so --carry-from, --dry-run and --method are untested
paths here, and --carry-from is the one that exists to relax the gate. The case list carries one
--carry-from case for that reason; it does not carry one per flag.

The comparison is not stubbed. tool/check_required_contexts.py and
tool/required_contexts_baseline.txt are copied out of this tree at run time, never committed
into the fixture as a snapshot: a snapshot is a copy of the guard that stops being the guard
the day someone edits the original.

Run: python3 tool/merge_pr_test.py
"""

import json
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MERGE_PR = os.path.join(ROOT, "tool", "merge_pr.sh")
BASE = "master"
HEAD = "21cd2e0e18b0a380467cb6b98f5442e0d2f45788"
PARTS = [
    "tool/check_required_contexts.py",
    "tool/required_contexts_baseline.txt",
    "tool/lanes.txt",
    "tool/net_call.sh",
]

# A curl that answers the five endpoints merge_pr.sh and check_required_contexts.py call, and
# records every call it answered. It honours -w '%{http_code}' so the checked helpers see the
# status they would see live, and it logs before answering so a call that the script abandons
# half way is still recorded.
STUB_CURL = r"""#!/bin/bash
args="$*"
echo "CALL $args" >> "$SIM_DIR/calls.log"
url=""; method=GET; prev=""; writeout=""
for a in "$@"; do
  [ "$prev" = "-X" ] && method="$a"
  [ "$prev" = "-w" ] && writeout="$a"
  case "$a" in http*) url="$a" ;; esac
  prev="$a"
done
emit() { # status body - curl appends -w output to the body with no trailing newline
  printf '%s' "$2"
  case "$writeout" in *'%{http_code}'*) printf '\n%s' "$1" ;; esac
}
case "$method $url" in
  "PUT "*"/merge")
    # SIM_MERGE_SLEEP makes the merge POST hang so the wrapper's bound kills it: the case that
    # proves a killed POST is refused as UNKNOWN rather than parsed as a refusal by the endpoint.
    if [ -n "${SIM_MERGE_SLEEP:-}" ]; then sleep "$SIM_MERGE_SLEEP"; fi
    if [ "${SIM_MERGE:-accept}" = "refuse" ]; then
      echo "REFUSED-MERGE $url" >> "$SIM_DIR/merge.log"
      emit 405 '{"message":"Head branch is not up to date with base branch"}'; exit 0
    fi
    echo "MERGED $url" >> "$SIM_DIR/merge.log"
    emit 200 '{"merged":true}'; exit 0 ;;
  "GET "*"/branches/$SIM_BRANCH/protection")
    if [ "${SIM_PROTECTION:-match}" = "unreadable" ]; then
      emit 500 '{"message":"stubbed protection read failure"}'; exit 0
    fi
    emit 200 "$(cat "$SIM_DIR/protection.json")"; exit 0 ;;
  "GET "*"/pulls/"*)
    # SIM_GET_HANG makes the FIRST n answers to this endpoint hang past the wrapper's bound, so the
    # 175 retry in get() can be driven: once with a first attempt that dies and a second that
    # answers, once with both attempts dying.
    if [ -n "${SIM_GET_HANG:-}" ]; then
      n=$(cat "$SIM_DIR/getcount" 2>/dev/null || echo 0)
      n=$((n+1)); printf '%s' "$n" > "$SIM_DIR/getcount"
      if [ "$n" -le "$SIM_GET_HANG" ]; then sleep "${SIM_GET_SLEEP:-3}"; fi
    fi
    emit 200 "{\"head\":{\"sha\":\"$SIM_HEAD\"},\"base\":{\"ref\":\"$SIM_BRANCH\"},\"merged\":true,\"mergeStateStatus\":\"${SIM_STATE:-CLEAN}\"}"; exit 0 ;;
  "GET "*"/git/ref/heads/"*)
    emit 200 "{\"object\":{\"sha\":\"$SIM_HEAD\"}}"; exit 0 ;;
esac
emit 404 '{"message":"unstubbed endpoint"}'
"""

# The gate is stubbed. merge_gate.sh has its own self-test and its own cases; what is under
# test here is where the protection read and the gate invocation sit, not what the gate decides.
# IT RECORDS THAT IT RAN, in the same log the curl stub writes, because a stub that only prints
# cannot tell "the gate ran and passed" from "the gate was never called": deleting the invocation
# at merge_pr.sh:165-168 left every case green until this line existed.
STUB_GATE = """#!/bin/bash
echo "GATE ${HEAD_SHORT} $*" >> "$SIM_DIR/calls.log"
echo "HEAD ${HEAD_SHORT}: GATE PASS"
exit 0
"""


def git(*args):
    return subprocess.run(["git"] + list(args), capture_output=True, text=True)


def baseline_contexts():
    path = os.path.join(ROOT, "tool", "required_contexts_baseline.txt")
    with open(path) as fh:
        lines = [l.strip() for l in fh]
    return sorted({l for l in lines if l and not l.startswith("#")})


def build(work, hold=False):
    """A repository whose origin carries the four parts merge_pr.sh insists on."""
    repo = os.path.join(work, "repo_hold" if hold else "repo")
    origin = os.path.join(work, "origin_hold.git" if hold else "origin.git")
    os.makedirs(os.path.join(repo, "tool"))
    for part in PARTS:
        shutil.copy2(os.path.join(ROOT, part), os.path.join(repo, part))
    with open(os.path.join(repo, "tool", "merge_gate.sh"), "w") as fh:
        fh.write(STUB_GATE.replace("${HEAD_SHORT}", HEAD[:12]))
    os.chmod(os.path.join(repo, "tool", "merge_gate.sh"), 0o755)
    git("init", "-q", "-b", BASE, repo)
    git("-C", repo, "config", "user.email", "test@example.invalid")
    git("-C", repo, "config", "user.name", "merge_pr_test")
    git("-C", repo, "add", "-A")
    git("-C", repo, "commit", "-q", "-m", "fixture: the parts merge_pr.sh reads")
    git("init", "-q", "--bare", origin)
    git("-C", repo, "remote", "add", "origin", origin)
    git("-C", repo, "push", "-q", "origin", BASE)
    if hold:
        with open(os.path.join(repo, "tool", "MERGE_HOLD"), "w") as fh:
            fh.write("owner: merge_pr_test\nreason: a hold in force for this case\nsince: 2026-12-23\n")
        git("-C", repo, "add", "tool/MERGE_HOLD")
        git("-C", repo, "commit", "-q", "-m", "fixture: a hold")
        git("-C", repo, "push", "-q", "origin", BASE)
    return repo


def write_stub(work):
    bin_dir = os.path.join(work, "bin")
    os.makedirs(bin_dir, exist_ok=True)
    path = os.path.join(bin_dir, "curl")
    with open(path, "w") as fh:
        fh.write(STUB_CURL)
    os.chmod(path, 0o755)
    return bin_dir


def run(work, repo, script, contexts, hold=False, unreadable=False, extra=(),
        merge_sleep=None, api_timeout=None, get_hang=None, merge_refused=False, state="CLEAN"):
    for name in ("calls.log", "merge.log", "getcount"):
        with open(os.path.join(work, name), "w"):
            pass
    with open(os.path.join(work, "protection.json"), "w") as fh:
        json.dump({"required_status_checks": {"contexts": contexts}}, fh)
    env = dict(os.environ)
    env.update({
        "PATH": os.path.join(work, "bin") + ":/usr/local/bin:/usr/bin:/bin",
        "SIM_DIR": work,
        "SIM_HEAD": HEAD,
        "SIM_BRANCH": BASE,
        "SIM_PROTECTION": "unreadable" if unreadable else "match",
        "SIM_MERGE": "refuse" if merge_refused else "accept",
        "SIM_STATE": state,
        "GITHUB_TOKEN": "test-token",
        "GITHUB_REPOSITORY": "delwaqtyapp/delwaqty",
        "BASE_BRANCH": BASE,
    })
    if merge_sleep:
        env["SIM_MERGE_SLEEP"] = str(merge_sleep)
    if get_hang:
        env["SIM_GET_HANG"] = str(get_hang)
    if api_timeout:
        env["MERGE_API_TIMEOUT"] = str(api_timeout)
    env.pop("TOKEN", None)
    return subprocess.run(["bash", script, "--pr", "1600"] + list(extra), cwd=repo, env=env,
                          capture_output=True, text=True)


def calls(work):
    path = os.path.join(work, "calls.log")
    if not os.path.exists(path):
        return []
    return [l for l in open(path).read().splitlines() if l.strip()]


def protection_reads(work):
    return [l for l in calls(work) if "/protection" in l]


def gate_runs(work):
    return [l for l in calls(work) if l.startswith("GATE ")]


def merge_sent(work):
    path = os.path.join(work, "merge.log")
    if not os.path.exists(path):
        return False
    return "MERGED" in open(path).read()


PASSED = [0]


def report(name, proc, sent, want_sent, want_rc):
    """Both facts, separately: the POST and the exit code are different claims."""
    ok = True
    if sent != want_sent:
        ok = False
        print("FAIL  %s: the merge POST %s, and it must %s be sent"
              % (name, "was sent" if sent else "was not sent", "" if want_sent else "not"))
    if proc.returncode != want_rc:
        ok = False
        print("FAIL  %s: exit %d, and the case is written for %d"
              % (name, proc.returncode, want_rc))
    if ok:
        PASSED[0] += 1
        print("PASS  %s: the merge POST %s and exit %d"
              % (name, "was sent" if sent else "was not sent", proc.returncode))
    else:
        tail = (proc.stderr or proc.stdout or "").strip().splitlines()[-6:]
        for line in tail:
            print("        " + line)
    return ok


def main():
    if not os.path.exists(MERGE_PR):
        print("REFUSED: %s is missing, so there is no call site to test" % MERGE_PR)
        return 2
    contexts = baseline_contexts()
    if not contexts:
        print("REFUSED: the baseline records no contexts, so every case below would be "
              "testing a comparison against nothing")
        return 2
    one_short = contexts[:-1]
    failures = 0
    with tempfile.TemporaryDirectory() as work:
        write_stub(work)
        repo = build(work)
        print("fixture: origin/%s carries the four parts; %d required contexts in the real "
              "baseline; the gate is a stub that prints GATE PASS" % (BASE, len(contexts)))

        proc = run(work, repo, MERGE_PR, contexts)
        failures += not report("protection matches the baseline", proc, merge_sent(work), True, 0)
        # THE CAPTURE PATH. merge_pr.sh reads the head and base with `read -r head base < <(get ...)`
        # and the readback with `merged=$(get ...)`. A wrapper that hands those back asynchronously
        # empties the fields, and the script then reports a correct API answer as unreadable - a
        # refusal about the API when the API was fine. These assert the values themselves, because
        # the exit code alone cannot tell a captured answer from a lost one.
        if HEAD in (proc.stdout or ""):
            print("PASS  the API answer survives the capture: the full head %s reached stdout through "
                  "read -r a b < <(...)" % HEAD)
        else:
            print("FAIL  the API answer did not survive the capture: head %s is not in the output, "
                  "which is what a caller reads when the value arrives after it reads" % HEAD)
            failures += 1
        if "PR merged: True" in (proc.stdout or ""):
            print("PASS  the readback survives the capture: merged=True arrived through $(get ...)")
        else:
            print("FAIL  the readback did not survive the capture: 'PR merged: True' is not in the "
                  "output")
            failures += 1
        sequence = calls(work)
        gate = [i for i, l in enumerate(sequence) if l.startswith("GATE ")]
        if gate:
            print("PASS  protection matches the baseline: the gate was invoked (%s)"
                  % sequence[gate[0]][:60])
        else:
            print("FAIL  protection matches the baseline: no gate invocation was recorded, so "
                  "merge_pr.sh would merge without the gate")
            failures += 1
        if gate and gate[0] > 0 and "/protection" in sequence[gate[0] - 1]:
            print("PASS  protection matches the baseline: the protection read is the last API "
                  "call before the gate")
        else:
            print("FAIL  protection matches the baseline: the call before the gate is %r, not the "
                  "protection read - the read has been moved away from it"
                  % (sequence[gate[0] - 1][:100] if gate and gate[0] else "<none>",))
            failures += 1
        if gate and merge_sent(work):
            post = [i for i, l in enumerate(sequence) if "PUT" in l and "/merge" in l]
            if post and post[0] > gate[0]:
                print("PASS  protection matches the baseline: the merge POST comes after the gate")
            else:
                print("FAIL  protection matches the baseline: the merge POST was sent before the "
                      "gate, or not at all")
                failures += 1

        proc = run(work, repo, MERGE_PR, one_short)
        failures += not report("protection is one context short", proc, merge_sent(work), False, 1)
        if gate_runs(work):
            print("FAIL  protection is one context short: the gate was invoked, and it must not be - the protection read "
                  "has to refuse before the gate runs")
            failures += 1
        else:
            print("PASS  protection is one context short: the gate was not invoked")

        proc = run(work, repo, MERGE_PR, contexts + ["A context nobody recorded"])
        failures += not report("protection carries a context the baseline does not", proc,
                               merge_sent(work), False, 1)
        if gate_runs(work):
            print("FAIL  protection carries a context the baseline does not: the gate was invoked, and it must not be - the protection read "
                  "has to refuse before the gate runs")
            failures += 1
        else:
            print("PASS  protection carries a context the baseline does not: the gate was not invoked")

        # THE FLAG THE HARNESS NEVER PASSES. --carry-from is the documented way to relax the gate,
        # so it is the shape a future edit takes: "the protection read is unnecessary when
        # carrying". A bypass conditioned on it would leave every other case green, because none
        # of them supplies it. One case, not one per flag.
        proc = run(work, repo, MERGE_PR, one_short, extra=["--carry-from", "0" * 40])
        failures += not report("a mismatched protection with --carry-from", proc,
                               merge_sent(work), False, 1)
        if gate_runs(work):
            print("FAIL  a mismatched protection with --carry-from: the gate was invoked, and it must not be - the protection read "
                  "has to refuse before the gate runs")
            failures += 1
        else:
            print("PASS  a mismatched protection with --carry-from: the gate was not invoked")

        proc = run(work, repo, MERGE_PR, contexts, unreadable=True)
        failures += not report("the protection read fails", proc, merge_sent(work), False, 2)
        if gate_runs(work):
            print("FAIL  the protection read fails: the gate was invoked, and it must not be - the protection read "
                  "has to refuse before the gate runs")
            failures += 1
        else:
            print("PASS  the protection read fails: the gate was not invoked")

        repo_hold = build(work, hold=True)
        proc = run(work, repo_hold, MERGE_PR, contexts)
        failures += not report("a hold is in force", proc, merge_sent(work), False, 1)
        if protection_reads(work):
            print("FAIL  a hold is in force: the protection read ran even though the hold "
                  "refuses first, so the read has been moved above the hold check")
            failures += 1
        else:
            print("PASS  a hold is in force: the protection read did not run, so it still "
                  "sits after the hold check")
        if gate_runs(work):
            print("FAIL  a hold is in force: the gate was invoked for a run a hold refuses")
            failures += 1
        else:
            print("PASS  a hold is in force: the gate was not invoked")

        # THE MUTANT. A case that has never been seen to fail proves nothing, so the same
        # mismatched protection is run against a copy of the script with the read deleted. If
        # the POST is still not sent, the case above is not what is stopping it.
        text = open(MERGE_PR).read()
        mutant = text.replace("python3 tool/check_required_contexts.py\nprc=$?", "prc=0\n")
        if mutant == text or "python3 tool/check_required_contexts.py" in mutant:
            print("FAIL  mutant: the protection read could not be deleted from a copy of the "
                  "script, so the case above has not been shown to be able to fail")
            failures += 1
        else:
            mutant_path = os.path.join(work, "merge_pr_mutant.sh")
            with open(mutant_path, "w") as fh:
                fh.write(mutant)
            proc = run(work, repo, mutant_path, one_short)
            sent = merge_sent(work)
            if sent:
                print("MUTANT the merge POST WAS SENT for a protection list missing %r when the "
                      "read is deleted from the script (exit %d) - that is the finding the case "
                      "above exists to prevent" % (contexts[-1], proc.returncode))
            else:
                print("FAIL  mutant: with the protection read deleted the merge POST was still "
                      "not sent (exit %d), so something other than the read is what stops it "
                      "and the case above proves nothing" % proc.returncode)
                failures += 1

        # THE SECOND MUTANT: the read moved above the hold check. The hold case above asserts
        # that the protection read does not run when a hold refuses first; this shows that
        # assertion can fail, which is the only thing that makes it worth having.
        marker = 'if git cat-file -e "origin/$BRANCH:tool/MERGE_HOLD" 2>/dev/null; then'
        if marker not in text:
            print("FAIL  mutant: the hold check could not be found in the script, so the "
                  "ordering assertion has not been shown to be able to fail")
            failures += 1
        else:
            moved = text.replace(marker, "python3 tool/check_required_contexts.py >/dev/null 2>&1 || true\n" + marker, 1)
            moved_path = os.path.join(work, "merge_pr_reordered.sh")
            with open(moved_path, "w") as fh:
                fh.write(moved)
            proc = run(work, repo_hold, moved_path, contexts)
            if protection_reads(work):
                print("MUTANT with the protection read moved above the hold check it RAN for a "
                      "run a hold refuses (exit %d) - that is what the ordering assertion above "
                      "catches" % proc.returncode)
            else:
                print("FAIL  mutant: with the read moved above the hold check it still did not "
                      "run, so the ordering assertion above proves nothing")
                failures += 1

        # THE THIRD MUTANT: the read moved away from the POST. The match case above asserts the
        # protection read is the last call before the merge request; this deletes the read from
        # its place and runs it earlier in the script, so the POST goes out with the read
        # somewhere behind it. If that still passes, the ordering assertion is decoration.
        block = ('echo "== 1. protection on $BRANCH, read now"\n'
                 "python3 tool/check_required_contexts.py\nprc=$?")
        if block not in text:
            print("FAIL  mutant: the protection block could not be found verbatim in the script, "
                  "so the ordering assertion has not been shown to be able to fail")
            failures += 1
        else:
            away = text.replace(block, "prc=0", 1).replace(
                marker, "python3 tool/check_required_contexts.py >/dev/null 2>&1 || true\n" + marker, 1)
            away_path = os.path.join(work, "merge_pr_moved_away.sh")
            with open(away_path, "w") as fh:
                fh.write(away)
            proc = run(work, repo, away_path, contexts)
            sequence = calls(work)
            post = [i for i, l in enumerate(sequence) if "PUT" in l and "/merge" in l]
            before = sequence[:post[0]] if post else []
            if post and not (before and "/protection" in before[-1]):
                print("MUTANT with the read moved earlier in the script the merge POST still went "
                      "out (exit %d) and the call before it is %r, not the protection read - that "
                      "is what the ordering assertion above catches"
                      % (proc.returncode, before[-1][:70] if before else "<none>"))
            else:
                print("FAIL  mutant: with the read moved away from the POST the ordering "
                      "assertion still passed, so it is decoration")
                failures += 1

        # THE LINE THIS PR EXISTS FOR, and until this case existed nothing would have noticed its
        # removal: a merge POST killed at its limit must be refused as UNKNOWN with exit 3, and must
        # never reach the %{http_code} parse, where a partial body reads as "the endpoint refused" -
        # a different and much more comfortable claim than "whether it landed is not known".
        proc = run(work, repo, MERGE_PR, contexts, merge_sleep=3, api_timeout=1)
        failures += not report("the merge POST is killed at its limit", proc, merge_sent(work),
                               False, 3)
        if "UNKNOWN" in (proc.stderr or "") and "not known" in (proc.stderr or ""):
            print("PASS  the merge POST is killed at its limit: the refusal says UNKNOWN and exits 3")
        else:
            print("FAIL  the merge POST is killed at its limit: the refusal does not say UNKNOWN, so "
                  "a killed POST would be reported as a refusal by the endpoint")
            failures += 1
        if "did not accept the merge" in (proc.stderr or ""):
            print("FAIL  the merge POST is killed at its limit: it reached the http_code parse, which "
                  "is the fall-through this case exists to prevent")
            failures += 1
        else:
            print("PASS  the merge POST is killed at its limit: it never reaches the http_code parse")

        # THE 175 RETRY, which the wrapper's header promises and get() performs. A GET killed with
        # no output is retried once; the retry's answer is what comes back; and a stub that hangs
        # twice stops at two attempts, because "a second 175 is a finding, not a reason for a third
        # attempt" is a promise in the wrapper's own words and nothing else holds it.
        proc = run(work, repo, MERGE_PR, contexts, get_hang=1, api_timeout=1)
        pulls = [l for l in calls(work) if "/pulls/" in l]
        if proc.returncode == 0 and merge_sent(work) and "retrying it once" in (proc.stderr or ""):
            print("PASS  a GET killed with no output is retried once and the second answer is used: "
                  "exit 0, %d /pulls/ call(s) in all, merge sent" % len(pulls))
        else:
            print("FAIL  a GET killed with no output is not retried once: exit %d, %d attempt(s), "
                  "merge sent=%s" % (proc.returncode, len(pulls), merge_sent(work)))
            failures += 1
        if "retry after 175" in (proc.stderr or ""):
            print("PASS  the retry announces itself as one, so a stall reads as a retry rather than "
                  "as a second unexplained call")
        else:
            print("FAIL  the retry does not announce itself: a lane reading the output cannot tell a "
                  "retry from a second call")
            failures += 1
        proc = run(work, repo, MERGE_PR, contexts, get_hang=2, api_timeout=1)
        pulls = [l for l in calls(work) if "/pulls/" in l]
        if proc.returncode == 2 and len(pulls) == 2 and "a second 175 is a finding" in (proc.stderr or ""):
            print("PASS  a GET killed twice stops at two attempts, says so, and lands in the "
                  "could-not-run path (exit 2)")
        else:
            print("FAIL  a GET killed twice: exit %d, %d attempt(s) - the retry must be one attempt "
                  "and the second 175 a finding" % (proc.returncode, len(pulls)))
            failures += 1

        # THE FOURTH MUTANT, and the one the security reviewer found missing: the gate
        # invocation deleted while the banner above it stays, so the output still reads as if the
        # step happened. Until the gate stub recorded that it ran, this was green on every case -
        # a merge_pr.sh that merged with no gate at all.
        gate_block = ('if ! bash tool/merge_gate.sh "${gate_args[@]}"; then\n'
                      '  echo "REFUSED: the gate did not pass at $head. Nothing merged." >&2\n'
                      '  exit 1\nfi')
        if gate_block not in text:
            print("FAIL  mutant: the gate invocation could not be found verbatim in the script, "
                  "so the gate assertion has not been shown to be able to fail")
            failures += 1
        else:
            no_gate = text.replace(gate_block, "true  # the gate invocation, deleted", 1)
            no_gate_path = os.path.join(work, "merge_pr_no_gate.sh")
            with open(no_gate_path, "w") as fh:
                fh.write(no_gate)
            proc = run(work, repo, no_gate_path, contexts)
            if merge_sent(work) and not gate_runs(work):
                print("MUTANT with the gate invocation deleted the merge POST WAS SENT and no gate "
                      "call was recorded (exit %d) - the banner still prints, so the output reads "
                      "as if the step ran; that is what the gate assertion above catches"
                      % proc.returncode)
            else:
                print("FAIL  mutant: with the gate invocation deleted the case still recorded a "
                      "gate run or no POST, so the gate assertion proves nothing")
                failures += 1

        # The refusal path. The merge endpoint answers 405 when the head is behind the base, and a
        # refusal that says only "not accepted" sends a reader to the gate, the verdicts and the
        # checks when the answer is one merge-up away. The state has to be named, and named in
        # words: BEHIND and BLOCKED are the same status code and different next steps.
        proc = run(work, repo, MERGE_PR, contexts, merge_refused=True, state="BEHIND")
        text = (proc.stdout or "") + (proc.stderr or "")
        if proc.returncode != 3 or merge_sent(work):
            print("FAIL  a refused merge: exit %d and the POST %s, and the case is written for "
                  "exit 3 and no POST"
                  % (proc.returncode, "was sent" if merge_sent(work) else "was not sent"))
            failures += 1
        elif "mergeStateStatus: BEHIND" not in text or "behind the base branch" not in text:
            print("FAIL  a refused merge: the run does not name the head's state - it has to print "
                  "'mergeStateStatus: BEHIND' and say the head is behind the base branch")
            failures += 1
        else:
            PASSED[0] += 1
            print("PASS  a refused merge: exit 3, no POST, and the state is named "
                  "(BEHIND - the head is behind the base branch)")

        # UNKNOWN is a real value, not a fallback: GitHub computes mergeStateStatus lazily and a
        # head that was just pushed reads UNKNOWN. It has its own arm, so a refusal that is only
        # "GitHub has not computed this yet" does not read as an unrecognised state.
        proc = run(work, repo, MERGE_PR, contexts, merge_refused=True, state="UNKNOWN")
        text = (proc.stdout or "") + (proc.stderr or "")
        if proc.returncode != 3 or merge_sent(work):
            print("FAIL  an UNKNOWN state: exit %d and the POST %s, and the case is written for "
                  "exit 3 and no POST"
                  % (proc.returncode, "was sent" if merge_sent(work) else "was not sent"))
            failures += 1
        elif "GitHub has not finished computing the state" not in text:
            print("FAIL  an UNKNOWN state: the refusal does not say GitHub has not finished "
                  "computing it, so the value is falling through to a catch-all")
            failures += 1
        else:
            PASSED[0] += 1
            print("PASS  an UNKNOWN state: exit 3, no POST, and the refusal says GitHub has not "
                  "finished computing the state")

        src = open(MERGE_PR).read()
        arm = '    UNKNOWN) meaning="GitHub has not finished computing the state, so this refusal is not yet attributable to the head" ;;\n'
        if arm not in src:
            print("FAIL  mutant: the UNKNOWN arm is not in merge_pr.sh, so the case above cannot be "
                  "shown to be attached to it")
            failures += 1
        else:
            muted2 = os.path.join(work, "merge_pr_no_unknown.sh")
            with open(muted2, "w") as fh:
                fh.write(src.replace(arm, ""))
            proc = run(work, repo, muted2, contexts, merge_refused=True, state="UNKNOWN")
            text = (proc.stdout or "") + (proc.stderr or "")
            if "GitHub has not finished computing the state" in text:
                print("FAIL  mutant: with the UNKNOWN arm deleted the refusal still explains the "
                      "state, so the case above proves nothing")
                failures += 1
            else:
                print("MUTANT with the UNKNOWN arm deleted the refusal falls to the catch-all, "
                      "which is what the case above catches")
        line = '  echo "   mergeStateStatus: ${state:-unreadable} - $meaning"\n'
        if line not in src:
            print("FAIL  mutant: the state line is not in merge_pr.sh, so the case above cannot be "
                  "shown to catch its removal")
            failures += 1
        else:
            muted = os.path.join(work, "merge_pr_no_state.sh")
            with open(muted, "w") as fh:
                fh.write(src.replace(line, ""))
            proc = run(work, repo, muted, contexts, merge_refused=True, state="BEHIND")
            text = (proc.stdout or "") + (proc.stderr or "")
            if "mergeStateStatus" in text:
                print("FAIL  mutant: with the state line deleted the refusal still names a state, "
                      "so the assertion above proves nothing")
                failures += 1
            else:
                print("MUTANT with the state line deleted the refusal no longer says why, which "
                      "is what the case above catches")

    if failures:
        print("merge_pr_test: %d case(s) wrong" % failures)
        return 1
    print("merge_pr_test: %d cases passed, the two capture assertions, the killed-POST case and "
          "the 175-retry cases, the merge POST is sent only when the protection matches, and a "
          "refusal names the head's state" % PASSED[0])
    return 0


if __name__ == "__main__":
    sys.exit(main())
