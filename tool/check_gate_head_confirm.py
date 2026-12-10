#!/usr/bin/env python3
"""The merge gate's publisher must refuse to publish a verdict for a head the evaluator did not judge.

Why this exists
---------------
The workflow passes `--expected-head <sha>` to `tool/merge_gate.sh`, but the script it runs is the
pull request's BASE branch's copy, and a base that predates the flag does not reject it. Measured on
`df6c4a83c`: the arg loop is `while [ $# -gt 0 ]; do case "$1" in --repo) ... ;; *) shift ;; esac; done`,
so `--expected-head 242092ad...` was shifted away, the script judged `1ffca208e...`, printed
`NO VERDICT YET` and exited 4. Nothing in that run complained about the argument it never honoured.

So the flag is a request and the confirmation is the evidence. `confirm_head()` in
`.github/workflows/merge-gate.yml`, between the `gate-evaluator-head-confirmation` markers, reads the
`head: <sha>` line the script prints and refuses unless it names the head this run asked for.

What this checks
----------------
1. The markers exist exactly once and enclose the function. Zero pairs, a single marker, or two pairs
   is a refusal: a checker that cannot find what it checks must not report success - that is the
   shape of a scan that read zero commits and went green.
2. Every other copy of `confirm_head()` in the workflow is byte-identical to the marked one, so a
   second job cannot quietly carry a laxer copy.
3. The function itself, run against stub evaluator output: honoured, silently-ignored (the base's
   real behaviour), no head line, malformed head line, and two head lines where the last one is not
   the requested head.
"""

import pathlib
import re
import subprocess
import sys
import tempfile

WORKFLOW = pathlib.Path(".github/workflows/merge-gate.yml")
BEGIN = "# >>> gate-evaluator-head-confirmation"
END = "# <<< gate-evaluator-head-confirmation"

EXPECTED = "a" * 40
OTHER = "b" * 40
BASE = "df6c4a83c4ebdfb51dc424ad1953957c72a972ab"

failures = []


def ok(name):
    print("PASS  " + name)


def bad(name, detail):
    failures.append(name)
    print("FAIL  " + name + ": " + detail)


def dedent(lines):
    indents = [len(l) - len(l.lstrip()) for l in lines if l.strip()]
    cut = min(indents) if indents else 0
    return "\n".join(l[cut:] if l.strip() else "" for l in lines)


def extract(path):
    """Return the marked block, or raise ValueError explaining why it is not usable."""
    text = pathlib.Path(path).read_text().splitlines()
    begins = [i for i, l in enumerate(text) if l.strip() == BEGIN]
    ends = [i for i, l in enumerate(text) if l.strip() == END]
    if len(begins) == 0 and len(ends) == 0:
        raise ValueError("no marker pair in %s: the confirmation block is gone" % path)
    if len(begins) != 1 or len(ends) != 1:
        raise ValueError(
            "%s carries %d begin marker(s) and %d end marker(s); exactly one pair is required"
            % (path, len(begins), len(ends)))
    if ends[0] < begins[0]:
        raise ValueError("%s has the end marker before the begin marker" % path)
    block = dedent(text[begins[0] + 1:ends[0]])
    if "confirm_head()" not in block:
        raise ValueError("%s has the markers but no confirm_head() between them" % path)
    return block


def copies(text):
    """Every confirm_head() definition in the workflow, dedented, for the identity check."""
    lines = text.splitlines()
    out = []
    i = 0
    while i < len(lines):
        if lines[i].strip().startswith("confirm_head()"):
            indent = len(lines[i]) - len(lines[i].lstrip())
            j = i
            while j < len(lines) and lines[j].strip() != "}" * 1:
                j += 1
            # walk to the closing brace at the same indentation
            j = i
            while j < len(lines):
                if lines[j].strip() == "}" and (len(lines[j]) - len(lines[j].lstrip())) == indent:
                    break
                j += 1
            out.append(dedent(lines[i:j + 1]))
            i = j + 1
            continue
        i += 1
    return out


def run_confirm(block, output, expected, base):
    script = block + '\nconfirm_head "$1" "$2" "$3"\n'
    p = subprocess.run(["bash", "-c", script, "-", output, expected, base],
                       capture_output=True, text=True)
    return p.returncode, (p.stdout + p.stderr).strip()


CALL_SITES_EXPECTED = 5


def call_site_report(text):
    """Every evaluator call site must be followed by exactly one confirmation.

    The identity check proves the two definitions agree; it does not prove either one is called.
    A later edit can delete a `confirm_head` invocation and the checker would stay green while that
    site publishes on the evaluator's exit code alone - the original defect, restored, with a green
    light on it. So the number of sites is stated, the way the coverage tool states its denominator:
    "5 call sites, 5 confirmed". A site that disappears is named rather than missed.
    """
    lines = text.splitlines()
    sites = [i for i, l in enumerate(lines) if "out=$(bash tool/merge_gate.sh" in l]
    problems = []
    for n, i in enumerate(sites):
        end = sites[n + 1] if n + 1 < len(sites) else len(lines)
        for j in range(i + 1, end):
            if re.match(r"^\s*- name: ", lines[j]):
                end = j
                break
        window = lines[i + 1:end]
        calls = sum(1 for l in window if "confirm_head \"" in l)
        if calls != 1:
            problems.append("line %d: %d confirmation call(s), wanted exactly 1" % (i + 1, calls))
    if len(sites) != CALL_SITES_EXPECTED:
        problems.append("%d evaluator call site(s), wanted %d - a site was added or removed and this "
                        "checker's count must be updated with it" % (len(sites), CALL_SITES_EXPECTED))
    return len(sites), problems


def main():
    try:
        block = extract(WORKFLOW)
    except ValueError as e:
        bad("the marked confirmation block is readable", str(e))
        return 1

    text = WORKFLOW.read_text()
    defs = copies(text)
    if len(defs) < 2:
        bad("the workflow defines confirm_head in every job that publishes",
            "found %d definition(s); the gate and dispatch jobs each call it" % len(defs))
    else:
        fn = block[block.index("confirm_head()"):]
        odd = [d for d in defs if d != fn]
        if odd:
            bad("every copy of confirm_head is identical to the marked one",
                "%d of %d copies differ from the marked block" % (len(odd), len(defs)))
        else:
            ok("every copy of confirm_head is identical to the marked one (%d copies)" % len(defs))

    nsites, problems = call_site_report(text)
    if problems:
        bad("every evaluator call site confirms the head it published", "; ".join(problems))
    else:
        ok("%d call sites, %d confirmed" % (nsites, nsites))

    rc, msg = run_confirm(block, "head: %s\nGATE PASS\n" % EXPECTED, EXPECTED, BASE)
    if rc == 0 and "confirmed it judged" in msg:
        ok("a head the evaluator honoured is accepted")
    else:
        bad("a head the evaluator honoured is accepted", "rc=%s msg=%s" % (rc, msg))

    rc, msg = run_confirm(block, "head: %s\nGATE PASS\n" % OTHER, EXPECTED, BASE)
    if rc != 0 and EXPECTED in msg and OTHER in msg and BASE in msg:
        ok("a head the evaluator judged instead of the one asked for is refused, and both are named")
    else:
        bad("a head the evaluator judged instead of the one asked for is refused",
            "rc=%s msg=%s" % (rc, msg))

    rc, msg = run_confirm(block, "NO VERDICT YET: nothing names this head\n", EXPECTED, BASE)
    if rc != 0 and "printed no head" in msg and BASE in msg:
        ok("an evaluator that printed no head is refused, and the evaluator base is named")
    else:
        bad("an evaluator that printed no head is refused", "rc=%s msg=%s" % (rc, msg))

    rc, msg = run_confirm(block, "head: %s\nGATE PASS\n" % EXPECTED[:8], EXPECTED, BASE)
    if rc != 0 and "malformed" in msg and BASE in msg:
        ok("a head line that is not 40 hex is refused as malformed")
    else:
        bad("a head line that is not 40 hex is refused as malformed", "rc=%s msg=%s" % (rc, msg))

    two = "head: %s\nhead: %s\nGATE PASS\n" % (EXPECTED, OTHER)
    rc, msg = run_confirm(block, two, EXPECTED, BASE)
    if rc != 0 and OTHER in msg:
        ok("two head lines are decided by the last one, not the first")
    else:
        bad("two head lines are decided by the last one, not the first", "rc=%s msg=%s" % (rc, msg))

    # The base's real behaviour, run rather than described: a stub with the same arg loop swallows
    # --expected-head, judges another head, and exits 4. The publisher must refuse its output.
    with tempfile.TemporaryDirectory() as td:
        stub = pathlib.Path(td) / "stub_evaluator.sh"
        stub.write_text(
            "#!/usr/bin/env bash\n"
            "set +e\n"
            "while [ $# -gt 0 ]; do case \"$1\" in --repo) shift 2 ;; *) shift ;; esac; done\n"
            'echo "head: %s"\n'
            'echo "NO VERDICT YET: nothing names this head"\n'
            "exit 4\n" % OTHER)
        p = subprocess.run(["bash", str(stub), "--pr", "1694", "--repo", "o/r",
                            "--expected-head", EXPECTED], capture_output=True, text=True)
        rc, msg = run_confirm(block, p.stdout, EXPECTED, BASE)
        if p.returncode == 4 and rc != 0 and OTHER in msg:
            ok("a stub evaluator that swallows --expected-head and exits 4 is refused")
        else:
            bad("a stub evaluator that swallows --expected-head and exits 4 is refused",
                "stub rc=%s publisher rc=%s msg=%s" % (p.returncode, rc, msg))

    # The call-site count must be able to fail, or it is decoration: remove one confirmation and the
    # report must name that site rather than stay green.
    dropped = text.replace('            if ! cmsg=$(confirm_head "$out" "$head" "$eval_base"); then\n'
                           '              echo "::error::$cmsg"\n'
                           '              rc=2\n'
                           "              out=$(printf '%s\\n%s' \"$out\" \"$cmsg\")\n"
                           '            fi\n', '', 1)
    if dropped == text:
        bad("a deleted confirmation call is caught", "the fixture could not remove a call; the test proves nothing")
    else:
        _, probs = call_site_report(dropped)
        if probs:
            ok("a deleted confirmation call is caught, and the site is named")
        else:
            bad("a deleted confirmation call is caught", "the report stayed clean with a call removed")

    # A checker that cannot find its block must refuse, not pass. Three ways to be unreadable.
    with tempfile.TemporaryDirectory() as td:
        for name, body in (
            ("with both markers deleted", text.replace(BEGIN, "# markers removed").replace(END, "# markers removed")),
            ("with only the end marker", text.replace(BEGIN, "# markers removed")),
            ("with a second pair added", text + "\n" + BEGIN + "\nconfirm_head() { :; }\n" + END + "\n"),
        ):
            f = pathlib.Path(td) / "wf.yml"
            f.write_text(body)
            try:
                extract(f)
            except ValueError:
                ok("a workflow %s is refused" % name)
            else:
                bad("a workflow %s is refused" % name, "the extraction accepted it")

    print("check_gate_head_confirm: %d passed, %d failed" % (7 + 3 - len(failures), len(failures)))
    return 1 if failures else 0


if __name__ == "__main__":
    if "--self-test" in sys.argv:
        sys.exit(main())
    try:
        extract(WORKFLOW)
    except ValueError as e:
        print("REFUSED: " + str(e))
        sys.exit(1)
    print("the confirmation block is present and the publisher refuses a head it did not ask for")
    sys.exit(0)
