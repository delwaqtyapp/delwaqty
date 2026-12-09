#!/usr/bin/env python3
"""Mutation test for check-mockups.py — PERMANENT, repeatable.

Re-introduces three defects (the mutations) and REQUIRES the checker to
go red on each one. A test whose failure you have never seen is
indistinguishable from a test that never ran — so this script re-runs
the deliberately broken renders and asserts the checker FAILS on them.

Cases — the inputs are the broken renders from the 2026-12-09
negative-control investigation (~/workspace/delwaqty-check-negctrl/),
copied into cases/ here. Do NOT re-derive the defects from scratch;
the copies are byte-identical (md5 verified at setup):
  a) fallback font  — Cairo removed from the mockup.
     The checker must FAIL on D (body font-family is 'sans-serif').
  b) overflow 320dp — a 400px-wide div inside .phone.
     The checker must FAIL on F (phone clipped).
  c) order-id leak  — "order #1025 - ID: 526 - busy_until: ..." printed
     in the frame. The checker currently PASSES — KNOWN GAP (see below).

KNOWN GAP (c): check-mockups.py has NO condition for order numbers or
internal IDs (zero lines in evaluate() A-J search for one). A render
that leaks an order number passes every check A-J. This script reports
(c) as KNOWN GAP and does NOT pretend it passes. If the checker is
ever fixed to catch it, case (c) will go red and this script will
report GAP CLOSED — that is the day the KNOWN GAP line gets deleted.

How to run (one command, from anywhere):
    python3 mutation-test.py
It prints, per case, the runner's OWN output verbatim, then a verdict.
It also writes each case's verbatim runner output to outputs/.

Exit code:
    0  the checker behaves as expected — red on (a) and (b), and (c)
       is either the documented KNOWN GAP or GAP CLOSED.
    1  a mutation the checker should catch got through ((a) or (b)
       stayed green), or the runner itself errored (no RESULT line,
       Chrome failed to start, ...). That means the CHECK is broken,
       not the screen.

Environment notes (recorded, not hidden):
  - check-mockups.py needs headless Chrome (google-chrome on PATH)
    and websocket-client. PYTHONNOUSERSITE=1 is set in this
    environment, which disables ~/.local site-packages, so this script
    puts ~/.local/lib/python3.12/site-packages on PYTHONPATH when it
    invokes the checker. If that path moves, update USER_SITE below.
  - TMPDIR is set to this workspace's tmp/ so the checker's work dirs
    (screenshots) do not fill /tmp (tmpfs, 512M).
  - Each case gets its own free CDP port (found with socket.bind(0)),
    so the run never silently attaches to another Chrome's tab.
"""

import os
import socket
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
CHECKER = os.path.expanduser(
    "~/workspace/delwaqty-design-team/check-mockups.py")
USER_SITE = os.path.expanduser("~/.local/lib/python3.12/site-packages")
TMPDIR = os.path.join(HERE, "tmp")
OUTDIR = os.path.join(HERE, "outputs")

# (case id, label, case dir, what the checker must do)
CASES = [
    ("a-fallback-font",
     "fallback font — Cairo removed, body is 'sans-serif'",
     os.path.join(HERE, "cases", "a-fallback-font"),
     "red"),
    ("b-overflow-320dp",
     "overflow at 320dp — 400px-wide div inside .phone",
     os.path.join(HERE, "cases", "b-overflow-320dp"),
     "red"),
    ("c-order-id-leak",
     "order-id leak — 'order #1025 - ID: 526 - busy_until: ...' in frame",
     os.path.join(HERE, "cases", "c-order-id-leak"),
     "gap"),  # known gap: checker has no order-id condition
]


def free_port():
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.bind(("127.0.0.1", 0))
    port = s.getsockname()[1]
    s.close()
    return port


def run_checker(case_dir):
    """Run check-mockups.py on one case dir; return (returncode, output)."""
    env = dict(os.environ)
    env["TMPDIR"] = TMPDIR
    existing = env.get("PYTHONPATH", "")
    env["PYTHONPATH"] = USER_SITE + (":" + existing if existing else "")
    port = free_port()
    cmd = [sys.executable, CHECKER, case_dir, "--port", str(port)]
    proc = subprocess.run(cmd, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, env=env, text=True,
                          timeout=600)
    return proc.returncode, proc.stdout


def main():
    os.makedirs(TMPDIR, exist_ok=True)
    os.makedirs(OUTDIR, exist_ok=True)
    print("mutation test for check-mockups.py")
    print("checker: %s" % CHECKER)
    print("")

    verdicts = {}
    for case_id, label, case_dir, expected in CASES:
        print("=" * 70)
        print("CASE %s: %s" % (case_id, label))
        print("input: %s" % case_dir)
        print("-" * 70)
        try:
            rc, output = run_checker(case_dir)
        except Exception as exc:  # Chrome failed to start, timeout, ...
            print("RUNNER ERROR: %s" % exc)
            verdicts[case_id] = "runner-error"
            continue
        out_path = os.path.join(OUTDIR, case_id + "-run-output.txt")
        with open(out_path, "w", encoding="utf-8") as fh:
            fh.write(output)
        # The runner's OWN output, verbatim — this is the delivery.
        print(output, end="")
        print("runner exit code: %d" % rc)
        print("verbatim output saved to: %s" % out_path)

        went_red = ("== RESULT:" in output and "FAIL" in output
                    and rc != 0)
        stayed_green = ("== RESULT:" in output and "0 FAIL" in output
                        and rc == 0)
        if not (went_red or stayed_green):
            print("VERDICT: RUNNER ERROR — no clean RESULT line; "
                  "cannot tell whether the check caught the defect.")
            verdicts[case_id] = "runner-error"
        elif expected == "red":
            if went_red:
                print("VERDICT: CAUGHT — the checker went red on the "
                      "deliberately broken render, as required.")
                verdicts[case_id] = "caught"
            else:
                print("VERDICT: MISSED — the checker stayed GREEN on a "
                      "deliberately broken render. THE CHECK IS BROKEN.")
                verdicts[case_id] = "missed"
        else:  # expected == "gap"
            if stayed_green:
                print("VERDICT: KNOWN GAP — the checker stayed green on "
                      "a render that leaks an order number. It has no "
                      "order-id condition. This is the documented hole, "
                      "not a pass.")
                verdicts[case_id] = "known-gap"
            else:
                print("VERDICT: GAP CLOSED — the checker now goes red on "
                      "an order-id leak. Update the KNOWN GAP line.")
                verdicts[case_id] = "gap-closed"
        print("")

    print("=" * 70)
    print("SUMMARY")
    for case_id, _label, _d, _e in CASES:
        print("  %s: %s" % (case_id, verdicts.get(case_id, "?")))
    caught = sum(1 for v in verdicts.values() if v == "caught")
    missed = [c for c, v in verdicts.items() if v == "missed"]
    errors = [c for c, v in verdicts.items() if v == "runner-error"]
    gap = verdicts.get("c-order-id-leak")
    print("  mutations caught by the checker: %d / 2 (a, b)" % caught)
    print("  order-id leak: %s" % gap)
    if missed or errors:
        print("MUTATION TEST: FAIL — %s"
              % ", ".join("missed " + c for c in missed)
              + (", ".join("runner error " + c for c in errors)))
        return 1
    print("MUTATION TEST: PASS — the checker goes red on the two defects "
          "it is supposed to catch; the order-id gap is documented, "
          "not hidden.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
