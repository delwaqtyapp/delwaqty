#!/usr/bin/env python3
"""Every `run:` block in every workflow has to be valid shell.

Why this exists, in one line of history: #1476 at a2d465e64 was syntactically perfect YAML and
carried an orphan `echo` and an unmatched `fi` left over from a replaced block. YAML parses a
`run:` block as a string, so "Every workflow parses, with no duplicate keys" stayed green while the
step could not execute at all - bash parses a whole script before running any of it, so nothing in
that step ran, no check run was posted, and every merge was blocked by an absent context. A gate
that is dead and a gate that is green look the same to a YAML parser.

This runs `bash -n` on each block, which parses without executing. It catches syntax errors, not
semantics: a block that parses and does the wrong thing is a different check's job.

Usage: python3 tool/check_workflow_run_blocks.py [--self-test]
"""
import glob
import os
import subprocess
import sys
import tempfile

try:
    import yaml
except ImportError:  # pragma: no cover - CI has PyYAML; this is the honest answer if it does not
    print("FAIL: PyYAML is not installed, so the run blocks cannot be found. This is not a pass.")
    sys.exit(2)


# A `run:` block is only shell when the step's effective shell is a POSIX one. pos-windows.yml runs
# PowerShell on windows runners, where `bash -n` reports seven syntax errors that are not errors -
# so the shell is read from the step, then from the job's defaults, then from the workflow's, and
# anything that is not bash/sh is skipped and counted rather than guessed at.
POSIX_SHELLS = ("bash", "sh")


def effective_shell(doc, job, step):
    shell = step.get("shell")
    if not shell:
        shell = ((job.get("defaults") or {}).get("run") or {}).get("shell")
    if not shell:
        shell = (((doc or {}).get("defaults") or {}).get("run") or {}).get("shell")
    if not shell:
        return "bash"  # GitHub's default on ubuntu runners, which is where the parse jobs run
    return str(shell).strip().split()[0]


def blocks(doc):
    for job_name, job in ((doc or {}).get("jobs") or {}).items():
        if not isinstance(job, dict):
            continue
        for index, step in enumerate(job.get("steps") or []):
            if not isinstance(step, dict):
                continue
            run = step.get("run")
            if isinstance(run, str) and run.strip():
                yield job_name, index, (step.get("name") or "").strip(), run, effective_shell(doc, job, step)


def check_text(text):
    """Return (ok, stderr) for one shell block."""
    handle, path = tempfile.mkstemp(suffix=".sh")
    try:
        with os.fdopen(handle, "w", encoding="utf-8") as fh:
            fh.write(text)
        proc = subprocess.run(["bash", "-n", path], capture_output=True, text=True)
        return proc.returncode == 0, proc.stderr.strip().replace(path, "<block>")
    finally:
        os.unlink(path)


def self_test():
    good = "set -e\necho hi\nif true; then echo yes; fi\n"
    bad = 'set -e\necho hi\nif true; then echo yes; fi\necho "posted"\nfi\n'
    failures = 0
    ok, _ = check_text(good)
    if ok:
        print("PASS  a block that parses is accepted")
    else:
        print("FAIL  a block that parses was rejected")
        failures += 1
    ok, err = check_text(bad)
    if not ok:
        print("PASS  an orphan fi is rejected (%s)" % err.splitlines()[-1])
    else:
        print("FAIL  an orphan fi was accepted - the checker cannot see the defect it exists for")
        failures += 1
    print("self-test: %s" % ("ok" if failures == 0 else "%d failed" % failures))
    return 0 if failures == 0 else 1


def main():
    if "--self-test" in sys.argv[1:]:
        return self_test()
    paths = sorted(glob.glob(".github/workflows/*.yml")) + sorted(glob.glob(".github/workflows/*.yaml"))
    if not paths:
        print("FAIL: no workflow files found, so nothing was checked. This is not a pass.")
        return 2
    checked = 0
    skipped = []
    bad = []
    for path in paths:
        try:
            with open(path, encoding="utf-8") as fh:
                doc = yaml.safe_load(fh)
        except Exception as exc:
            bad.append((path, "-", "-", "unreadable YAML: %s" % str(exc)[:160]))
            continue
        for job_name, index, step_name, run, shell in blocks(doc):
            if shell not in POSIX_SHELLS:
                skipped.append((path, job_name, index, shell))
                continue
            checked += 1
            ok, err = check_text(run)
            if not ok:
                bad.append((path, job_name, "step %d %s" % (index, ("(%s)" % step_name) if step_name else ""), err.splitlines()[0] if err else "bash -n failed"))
    for path, job_name, where, err in bad:
        print("FAIL  %s :: %s :: %s :: %s" % (path, job_name, where, err))
    for path, job_name, index, shell in skipped:
        print("SKIP  %s :: %s :: step %d :: shell %s, not bash" % (path, job_name, index, shell))
    print("checked %d run block(s) in %d workflow file(s), skipped %d non-bash block(s): %s" % (
        checked, len(paths), len(skipped), "all parse" if not bad else "%d do not parse" % len(bad)))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
