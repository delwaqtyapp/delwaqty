"""The cases for tool/gha.py: the population reaches the summary, and the annotations stop at the cap."""
import io
import os
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import gha  # noqa: E402


def _run(findings, summary_path=None, heading="check_x"):
    stream = io.StringIO()
    previous = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary_path is None:
        os.environ.pop("GITHUB_STEP_SUMMARY", None)
    else:
        os.environ["GITHUB_STEP_SUMMARY"] = summary_path
    try:
        n = gha.report(findings, heading=heading, stream=stream)
    finally:
        if previous is None:
            os.environ.pop("GITHUB_STEP_SUMMARY", None)
        else:
            os.environ["GITHUB_STEP_SUMMARY"] = previous
    return n, stream.getvalue().splitlines()


def main():
    failures = []

    def check(name, condition, detail=""):
        if not condition:
            failures.append("%s%s" % (name, (": " + detail) if detail else ""))

    # Twelve findings: twelve lines in the summary, ten annotations, and one line saying so.
    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "summary.md")
        findings = ["problem %d" % i for i in range(1, 13)]
        n, lines = _run(findings, summary_path=path, heading="check_rollback_restores")
        body = open(path, encoding="utf-8").read().splitlines()
        bullets = [l for l in body if l.startswith("- ")]
        annotations = [l for l in lines if l.startswith("::error::")]
        check("returns the finding count", n == 12, "got %r" % (n,))
        check("the summary holds every finding", len(bullets) == 12, "got %d" % len(bullets))
        check("the summary names the count", any("12 finding(s)" in l for l in body), repr(body[:2]))
        check("annotations stop at the cap", len(annotations) == gha.ANNOTATION_CAP,
              "got %d" % len(annotations))
        check("the cap line is the last annotation", annotations and "not the population" in annotations[-1],
              repr(annotations[-1:]))
        check("the withheld ones are announced", any("not the population" in l for l in lines),
              "no cap line in %r" % (lines[-1:] if lines else [],))
        # THE SENTENCE'S OWN NUMBER. Asserting the length of the annotation list proves the list
        # has that length; it does not prove the line describing it is true, and the first cut of
        # this module said ten were annotated when nine were.
        cap_line = [l for l in lines if "not the population" in l]
        check("the cap line counts the findings it annotated, not the slots it used",
              cap_line and ("%d annotated" % (gha.ANNOTATION_CAP - 1)) in cap_line[0],
              repr(cap_line[:1]))
        check("the cap line still states the cap itself",
              cap_line and ("cap is %d" % gha.ANNOTATION_CAP) in cap_line[0], repr(cap_line[:1]))

    # Under the cap: no cap line, and the annotations are the population.
    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "summary.md")
        n, lines = _run(["a", "b", "c"], summary_path=path)
        body = open(path, encoding="utf-8").read().splitlines()
        check("three findings annotate three", len([l for l in lines if l.startswith("::error::")]) == 3)
        check("no cap line under the cap", not any("not the population" in l for l in lines))
        check("three bullets in the summary", len([l for l in body if l.startswith("- ")]) == 3)

    # No summary path: annotations still work and nothing raises.
    n, lines = _run(["only one"], summary_path=None)
    check("no summary path still annotates", len([l for l in lines if l.startswith("::error::")]) == 1)
    check("no summary path returns the count", n == 1)

    # NO SUMMARY PATH, OVER THE CAP: every finding is printed. The cap is GitHub's annotation
    # limit, not a terminal's, and with no summary to point at a capped run would withhold the
    # rest from a local run - where a lane checks its own work. The single-finding case above
    # could not catch that, which is why this one exists at a size where the cap would bite.
    many = ["problem %d" % i for i in range(40)]
    n, lines = _run(many, summary_path=None)
    printed = [l for l in lines if l.startswith("::error::")]
    check("with no summary path every finding is printed", len(printed) == 40, "got %d" % len(printed))
    check("and no line claims a summary that does not exist",
          not any("step's summary" in l for l in lines), repr([l for l in lines if "summary" in l][:1]))

    # A finding holding a newline cannot break the annotation protocol.
    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "summary.md")
        _, lines = _run(["first line\nsecond line"], summary_path=path)
        annotations = [l for l in lines if l.startswith("::error::")]
        check("a newline in a finding stays on one annotation", len(annotations) == 1
              and "\n" not in annotations[0], repr(annotations))

    for f in failures:
        print("FAIL %s" % f)
    if failures:
        print("test_gha: %d failure(s)" % len(failures))
        return 1
    print("test_gha: 14 cases ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
