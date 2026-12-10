#!/usr/bin/env python3
"""One verdict reader, and it is the gate's.

A verdict comment is read by the thing that decides a merge, or it is read by a copy of it. This
repository spent 2026-12-10 finding copies: the required-check workflow carried an awk function that
claimed to match tool/merge_gate.sh, and inside merge_gate.sh the counters matched `^VERDICT: GO`
anywhere in a body while the decision read the opening line. The measured cost of the second one:
with two `VERDICT: go` comments at a head, `gate()` printed GATE PASS and `judge_head()` - the entry
point production uses - returned NO VERDICT YET, so a signed head was published as unreviewed.

So this test does three things:

  1. pins the gate's own reading of a corpus of real comment shapes (tool/data/verdict_bodies.jsonl),
     through `merge_gate.sh --verdict-record`, which is the mode every other consumer calls;
  2. runs the same corpus through the workflow's `verdict_record()` when that function exists, and
     fails on any disagreement with the gate - the parity half, which starts biting at the head that
     switches the workflow over;
  3. runs whole fixtures through `judge_head` (--fixtures, the published path) and through `gate()`
     (--gate, the decision), and fails when the two disagree about a head that carries a verdict.

Run: python3 tool/test_verdict_record.py
Exit 0 when every case agrees, 1 when one does not, 2 when the test cannot run at all (no gate, no
corpus) - a test that cannot run must not read as a pass.
"""

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GATE = os.path.join(ROOT, "tool", "merge_gate.sh")
CORPUS = os.path.join(ROOT, "tool", "data", "verdict_bodies.jsonl")
WORKFLOW = os.path.join(ROOT, ".github", "workflows", "merge-gate.yml")

REQUIRED_CONTEXTS = [
    "Analyze & Format",
    "Test",
    "Secret scan",
    "pgTAP RLS negative tests",
    "adr-convention",
    "Harness suites",
]


def fail(msg):
    print("FAIL  " + msg)
    return 1


def read_corpus():
    if not os.path.isfile(CORPUS):
        print("cannot run: %s is missing" % CORPUS, file=sys.stderr)
        sys.exit(2)
    cases = []
    with open(CORPUS) as f:
        for line in f:
            line = line.strip()
            if line:
                cases.append(json.loads(line))
    if not cases:
        print("cannot run: the corpus is empty, and an empty corpus agrees with everything",
              file=sys.stderr)
        sys.exit(2)
    return cases


def gate_record(body, head):
    """The gate's record for one comment body: kind=, applies=, head=, produced_by=."""
    p = subprocess.run(
        ["bash", GATE, "--verdict-record", "--head", head],
        input=body, text=True, capture_output=True, cwd=ROOT,
    )
    if p.returncode != 0:
        return None, p.stderr.strip() or p.stdout.strip()
    out = {}
    for line in p.stdout.splitlines():
        key, _, value = line.partition("=")
        out[key] = value
    return out, ""


def workflow_function():
    """The workflow's verdict_record()/verdict_applies(), dedented, or None when absent.

    Absent is the state on master before the switch: the workflow has no verdict reader of its own
    yet. Present, it must call the gate - the structural check below refuses a copy.
    """
    if not os.path.isfile(WORKFLOW):
        return None
    with open(WORKFLOW) as f:
        text = f.read()
    if "verdict_record()" not in text:
        return None
    blocks = []
    for name in ("verdict_record", "verdict_applies"):
        m = re.search(r"^(\s*)%s\(\) \{\n(.*?)^\1\}" % name, text, re.S | re.M)
        if not m:
            return {"error": "%s() is called but not defined in %s" % (name, WORKFLOW)}
        body = "\n".join(line[len(m.group(1)):] if line.startswith(m.group(1)) else line
                         for line in m.group(2).splitlines())
        blocks.append("%s() {\n%s\n}" % (name, body))
    return {"source": "\n\n".join(blocks), "raw": text}


def workflow_record(source, body, head):
    script = source + """
head=$HEAD_VALUE
mapfile -t record < <(verdict_record "$BODY_VALUE")
kind=${record[0]:-other}
if verdict_applies "$kind" "${record[1]:-}"; then applies=yes; else applies=no; fi
printf 'kind=%s\\napplies=%s\\n' "$kind" "$applies"
"""
    p = subprocess.run(
        ["bash", "-c", script],
        text=True, capture_output=True, cwd=ROOT,
        env=dict(os.environ, BODY_VALUE=body, HEAD_VALUE=head),
    )
    if p.returncode != 0:
        return None, p.stderr.strip() or p.stdout.strip()
    out = {}
    for line in p.stdout.splitlines():
        key, _, value = line.partition("=")
        out[key] = value
    return out, ""


def fixture_dir(head, comments):
    d = tempfile.mkdtemp(prefix="vr-")
    with open(os.path.join(d, "pr.json"), "w") as f:
        json.dump({"head": head, "files": ["supabase/migrations/1275_x.sql"],
                   "rpc_hits": [], "base_touched": []}, f)
    with open(os.path.join(d, "checks.json"), "w") as f:
        json.dump([{"name": n, "status": "completed", "conclusion": "success",
                    "app": "github-actions"} for n in REQUIRED_CONTEXTS], f)
    with open(os.path.join(d, "comments.json"), "w") as f:
        json.dump([{"author": "delwaqtyapp", "body": b, "id": i + 1}
                   for i, b in enumerate(comments)], f)
    return d


def run_mode(mode, d, *args):
    p = subprocess.run(["bash", GATE, mode, d, *args], text=True, capture_output=True, cwd=ROOT)
    return p.returncode, p.stdout + p.stderr


def main():
    failures = 0
    cases = read_corpus()
    print("corpus: %d comment shapes in %s" % (len(cases), os.path.relpath(CORPUS, ROOT)))

    # 1. the gate's own reading, pinned.
    for c in cases:
        got, err = gate_record(c["body"], c["head"])
        if got is None:
            failures += fail("%s: --verdict-record failed: %s" % (c["name"], err))
            continue
        if got.get("kind") != c["kind"] or got.get("applies") != c["applies"]:
            failures += fail("%s: gate read kind=%s applies=%s, the corpus says kind=%s applies=%s"
                             % (c["name"], got.get("kind"), got.get("applies"),
                                c["kind"], c["applies"]))
    print("1. gate reader: %d shapes, %d disagreement(s)" % (len(cases), failures))

    # 2. the workflow, when it has a reader at all: it must be the gate's.
    before = failures
    wf = workflow_function()
    if wf is None:
        print("2. workflow: no verdict_record() in merge-gate.yml yet, so there is no second "
              "reader to compare (the switch lands after this mode is on master)")
    elif "error" in wf:
        failures += fail(wf["error"])
    else:
        src = wf["source"]
        if "merge_gate.sh" not in src or "--verdict-record" not in src:
            failures += fail("the workflow's verdict_record() does not call "
                             "merge_gate.sh --verdict-record: it reads verdicts itself")
        if re.search(r"\bawk\b", src):
            failures += fail("the workflow's verdict_record() carries an awk parser. Two readers "
                             "that agree because someone keeps them in step are two readers")
        for c in cases:
            got, err = workflow_record(src, c["body"], c["head"])
            if got is None:
                failures += fail("%s: the workflow's reader failed: %s" % (c["name"], err))
                continue
            gk, _ = gate_record(c["body"], c["head"])
            if gk is None or got.get("kind") != gk.get("kind") or got.get("applies") != gk.get("applies"):
                failures += fail("%s: the workflow reads kind=%s applies=%s, the gate reads "
                                 "kind=%s applies=%s"
                                 % (c["name"], got.get("kind"), got.get("applies"),
                                    (gk or {}).get("kind"), (gk or {}).get("applies")))
    print("2. workflow parity: %d disagreement(s)" % (failures - before))

    # 3. judge_head and gate() must agree about a head that carries a verdict. This is the case
    #    that was live on master: a lowercase value was GATE PASS to gate() and NO VERDICT YET to
    #    judge_head(), and judge_head() is what publishes the required check.
    H = cases[0]["head"]
    canonical = "HEAD: %s\nVERDICT: GO\nAPPROVED BY: %s\nPRODUCED BY: ci lane\n"
    bundles = {
        "E two lowercase GOs at this head": [
            "HEAD: %s\nVERDICT: go\nAPPROVED BY: code reviewer\nPRODUCED BY: ci lane\n" % H,
            "HEAD: %s\nVERDICT: go\nAPPROVED BY: security reviewer\nPRODUCED BY: ci lane\n" % H,
        ],
        "C two canonical GOs at this head": [
            canonical % (H, "code reviewer"),
            canonical % (H, "security reviewer"),
        ],
    }
    before = failures
    for name, comments in bundles.items():
        d = fixture_dir(H, comments)
        try:
            frc, fout = run_mode("--fixtures", d)
            grc, gout = run_mode("--gate", d, "ci lane", "")
            if frc != 0:
                failures += fail("%s: judge_head exit %d, wanted 0 (GATE PASS): %s"
                                 % (name, frc, fout.strip().splitlines()[-1:]))
            if grc != 0:
                failures += fail("%s: gate() exit %d, wanted 0: %s"
                                 % (name, grc, gout.strip().splitlines()[-1:]))
            if frc != grc:
                failures += fail("%s: judge_head says %d and gate() says %d about one head"
                                 % (name, frc, grc))
        finally:
            shutil.rmtree(d, ignore_errors=True)

    # D: an opening line that is not a verdict, with no PRODUCED BY. Nothing was judged, so the
    # published answer is the neutral one - not a refusal naming a field the lane never wrote.
    d = fixture_dir(H, ["VERDICT GO\nHEAD: %s\nAPPROVED BY: code reviewer\n" % H])
    try:
        frc, fout = run_mode("--fixtures", d)
        if frc != 4:
            failures += fail("D malformed opening: judge_head exit %d, wanted 4 (nothing judged): %s"
                             % (frc, fout.strip().splitlines()[-1:]))
        if "is not a registered lane" in fout:
            failures += fail("D malformed opening: the published answer names PRODUCED BY, which "
                             "the comment never wrote: %s" % fout.strip().splitlines()[-1:])
    finally:
        shutil.rmtree(d, ignore_errors=True)
    print("3. judge_head vs gate(): %d disagreement(s)" % (failures - before))

    if failures:
        print("FAILED: %d disagreement(s)" % failures)
        return 1
    print("OK: one reader. %d shapes, the workflow and the gate agree, judge_head and gate() agree"
          % len(cases))
    return 0


if __name__ == "__main__":
    sys.exit(main())
