"""How a check reports its findings so CI cannot show fewer than it found.

A check that prints one `::error::` line per finding is subject to GitHub's annotation cap:
past it the run page renders some of them and the rest are invisible, on a step that is already
red. 1387's rollback check reported 24 problems and the page showed 16. The step summary has no
such cap, so this module writes the full list there and caps the annotations itself rather than
leaving the truncation to the platform, where it is silent.

Every check that emits findings calls `report()` instead of printing annotations in a loop. A
check added later gets the behaviour by calling it, which is the point: the rule is in one place
rather than in nine.

ONE EXCEPTION, and it is named here rather than left for a reader to find: check_secret_history
prints its own annotations, because each one carries file= and line= which only that form can
express. It takes the cap and the withheld line from this module by hand (CAP_HANDLED_BY_CALLER
below says which callers do that), so the rule still holds for it - it is just not one call.
"""
import os
import sys

# GitHub renders at most this many annotations of one kind per step. Measured: a step reporting
# 24 findings rendered 16 of them (11 errors and 5 warnings), and the number is the platform's,
# not ours - so this constant is a limit we reproduce, not one we chose.
ANNOTATION_CAP = 10

# The callers that print annotations themselves rather than through report(), and take the cap and
# the withheld line from here by hand. One name, so the sentence above can be checked against it.
CAP_HANDLED_BY_CALLER = ("check_secret_history",)


def report(findings, kind="error", heading="findings", cap=ANNOTATION_CAP, stream=None):
    """Annotate up to `cap` findings, say how many were withheld, and write all of them to the summary.

    WITH NO STEP SUMMARY, EVERY FINDING IS PRINTED. The cap is GitHub's, not a terminal's: a local
    run has no summary for a reader to fall back on, so capping there would withhold findings from
    the run a lane uses to check its own work - the exact failure this module exists to remove,
    moved from CI to the developer's terminal.

    Returns the number of findings reported, so a caller's total line and this one cannot drift.
    """
    findings = [str(f).replace("\n", " ") for f in findings]
    out = stream if stream is not None else sys.stdout
    if not os.environ.get("GITHUB_STEP_SUMMARY"):
        # NO SUMMARY, SO NOTHING IS WITHHELD. The cap exists to fit GitHub's annotation limit,
        # not a terminal: a local run has no summary to point at, and withholding findings there
        # would remove them from the run a lane uses to check its own work before pushing - a
        # worse truncation than the one this module was written for, and one no CI annotation
        # limit explains.
        for f in findings:
            print("::%s::%s" % (kind, f), file=out)
        return len(findings)
    truncated = len(findings) > cap
    # One slot of the cap is spent on the line that says the rest are withheld: an announcement
    # that is itself truncated away would leave a reader counting nine annotations and believing
    # nine findings.
    for f in findings[:cap - 1 if truncated else cap]:
        print("::%s::%s" % (kind, f), file=out)
    if truncated:
        # Said as a finding of its own rather than as a footnote: a reader who counts the
        # annotations and stops has read a sample, and this is the line that tells them so.
        # cap - 1, not cap: one of the cap's slots is the sentence itself, so the number of
        # FINDINGS annotated is one fewer. Saying ten when nine were shown is the same defect
        # this module exists to remove, one layer in.
        print("::%s::%d finding(s) reported, %d annotated: the annotation cap is %d. The full list "
              "is in this step's summary, and the annotations are not the population."
              % (kind, len(findings), cap - 1, cap), file=out)
    write_summary(findings, heading=heading, stream=out)
    return len(findings)


def write_summary(findings, heading="findings", stream=None):
    """Append every finding to the step summary, when there is one. Never raises.

    A summary that cannot be written is announced rather than swallowed: the annotations are then
    the whole of what a reader sees, which is the state this module exists to end.
    """
    findings = [str(f).replace("\n", " ") for f in findings]
    if not findings:
        return 0
    path = os.environ.get("GITHUB_STEP_SUMMARY")
    out = stream if stream is not None else sys.stdout
    if not path:
        return 0
    try:
        with open(path, "a", encoding="utf-8") as fh:
            fh.write("### %s: %d finding(s)\n\n" % (heading, len(findings)))
            for f in findings:
                fh.write("- %s\n" % f)
            fh.write("\n")
    except OSError as exc:
        print("::warning::the step summary at %s could not be written (%s), so only the annotated "
              "findings are visible" % (path, exc), file=out)
        return 0
    return len(findings)
