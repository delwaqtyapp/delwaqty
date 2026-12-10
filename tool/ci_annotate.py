#!/usr/bin/env python3
"""Turn a check's refusal into an annotation that carries the sentence.

When a step's run: block fails, GitHub annotates the line of the block, not the
line of the command that refused, and all the reader sees is "Process completed
with exit code 1". On 2026-12-10 that cost a night on #1750: the red check said
nothing, while its log held

    check_chain_registry: the derivation refused (exit 1): refusing:
    DEPENDENCIES.txt names migrations with no file in supabase/migrations: 1339

Usage:  python3 tool/ci_annotate.py -- <command> [args...]

Runs the command, prints its output unchanged so the log still has all of it, and
when the command exits non-zero prints one line

    ::error::<the refusing line>

then exits with the command's own status. The refusing line is the command's own
last non-empty line that reads as a refusal or an error, else its last non-empty
line: the annotation quotes the tool, never this wrapper. A command that succeeds
prints no annotation, so a green run stays quiet.
"""

import re
import subprocess
import sys

# A line that says why, in the words of the tool that refused. Checked in this
# order: an explicit refusal beats a bare error, and both beat "the last line",
# which on a psql failure is often a hint rather than the cause.
REFUSAL = re.compile(
    r"(\brefus\w*|\bREFUS\w*|\berror\b|\bERROR\b|\bfailed\b|\bFAILED\b|\bmissing\b|does not exist|not registered)"
)


def pick_line(text):
    lines = [ln.strip() for ln in text.splitlines() if ln.strip()]
    if not lines:
        return ""
    for ln in reversed(lines):
        if REFUSAL.search(ln):
            return ln
    return lines[-1]


def annotate(line):
    # GitHub reads everything after ::error:: as the message. A newline would end
    # the command, and a comma would start a second property, so neither survives.
    line = line.replace("::error::", "").replace("\r", " ").replace(",", ";")
    return "::error::" + line


def main(argv):
    if "--" in argv:
        cmd = argv[argv.index("--") + 1:]
    else:
        cmd = []
    if not cmd:
        print(annotate("ci_annotate: no command given, nothing ran"), flush=True)
        return 2
    proc = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    out = proc.stdout or ""
    if out:
        print(out, end="" if out.endswith("\n") else "\n", flush=True)
    if proc.returncode == 0:
        return 0
    line = pick_line(out)
    if not line:
        line = "the command exited %d and printed nothing" % proc.returncode
    print(annotate(line), flush=True)
    return proc.returncode


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
