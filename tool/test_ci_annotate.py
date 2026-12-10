#!/usr/bin/env python3
"""The annotation must carry the refusing tool's own sentence.

The defect this covers is not "no annotation" - GitHub always annotates the step
line. It is an annotation that points at the wrapper instead of the cause, which
is what #1750's red check did on 2026-12-10. So each case here asserts on the
sentence, not on the exit code.
"""

import subprocess
import sys

HERE = __file__.rsplit("/", 1)[0]
ANNOTATE = HERE + "/ci_annotate.py"

CASES = []


def case(fn):
    CASES.append(fn)
    return fn


def run(cmd):
    p = subprocess.run([sys.executable, ANNOTATE, "--"] + cmd,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    return p.returncode, p.stdout


@case
def a_refusal_annotates_its_own_sentence():
    code, out = run([sys.executable, "-c",
                     "print('check_chain_registry: the derivation refused (exit 1): refusing: "
                     "DEPENDENCIES.txt names migrations with no file in supabase/migrations: 1339')\n"
                     "raise SystemExit(1)"])
    assert code == 1, "exit status must be the command's own, got %r" % code
    errs = [ln for ln in out.splitlines() if ln.startswith("::error::")]
    assert len(errs) == 1, "expected exactly one annotation, got %r" % errs
    assert "refusing: DEPENDENCIES.txt names migrations with no file" in errs[0], errs[0]
    assert "1339" in errs[0], errs[0]


@case
def the_annotation_is_the_last_refusal_not_the_last_line():
    # A psql failure ends with a hint; the cause is the line above it.
    code, out = run([sys.executable, "-c",
                     "print('ERROR: 1350 requires 1339: public.merchant_penalties does not exist')\n"
                     "print('HINT: apply the migration that creates it first')\n"
                     "raise SystemExit(1)"])
    assert code == 1, code
    err = [ln for ln in out.splitlines() if ln.startswith("::error::")][-1]
    assert "1350 requires 1339" in err, err


@case
def a_silent_failure_still_annotates():
    code, out = run([sys.executable, "-c", "raise SystemExit(3)"])
    assert code == 3, code
    errs = [ln for ln in out.splitlines() if ln.startswith("::error::")]
    assert len(errs) == 1 and "exited 3" in errs[0], errs


@case
def a_green_command_prints_no_annotation():
    code, out = run([sys.executable, "-c", "print('ok')"])
    assert code == 0, code
    assert "::error::" not in out, out
    assert "ok" in out, out


@case
def the_output_is_kept():
    code, out = run([sys.executable, "-c",
                     "print('first line')\nprint('second line')\nraise SystemExit(1)"])
    assert code == 1, code
    assert "first line" in out and "second line" in out, out


@case
def a_newline_in_the_refusal_cannot_break_the_annotation():
    code, out = run([sys.executable, "-c",
                     "print('refusing: a, b::error::c')\nraise SystemExit(1)"])
    assert code == 1, code
    errs = [ln for ln in out.splitlines() if ln.startswith("::error::")]
    assert len(errs) == 1, errs
    assert errs[0].count("::error::") == 1, errs[0]


@case
def no_command_is_a_refusal_not_a_crash():
    p = subprocess.run([sys.executable, ANNOTATE], stdout=subprocess.PIPE,
                       stderr=subprocess.STDOUT, text=True)
    assert p.returncode == 2, p.returncode
    assert "::error::" in p.stdout, p.stdout


def main():
    failed = 0
    for fn in CASES:
        try:
            fn()
            print("ok   %s" % fn.__name__)
        except AssertionError as e:
            failed += 1
            print("FAIL %s: %s" % (fn.__name__, e))
    print("cases: %d, failed: %d" % (len(CASES), failed))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
