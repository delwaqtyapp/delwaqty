#!/usr/bin/env python3
"""Every harness is named by a workflow, or excused with a reason.

A harness is a script, and a script is not a check: nothing in this repository
fails when a workflow stops calling one, so a harness that runs and a harness
that runs nothing look identical in the tree. This check makes the difference
visible in both directions.

Red when:
  * a supabase/harness/*_harness.sh is named by no workflow and excused by no
    line of tool/harness_exclusions.txt
  * a name appears in a workflow and no such file exists
  * an excused name has no file, an empty reason, or an empty "covered by"
  * an excused name is also named by a workflow (a stale excuse)

Green only when every harness on disk is in exactly one of the two sets.
"""
import argparse
import glob
import os
import re
import sys
import tempfile

NAME = re.compile(r"(?<![\w.-])([A-Za-z0-9_.-]+_harness)(?![\w-])")
EXCLUSIONS = os.path.join("tool", "harness_exclusions.txt")


def harnesses_on_disk(root):
    out = {}
    for path in sorted(glob.glob(os.path.join(root, "supabase", "harness", "*_harness.sh"))):
        out[os.path.basename(path)[: -len(".sh")]] = os.path.relpath(path, root)
    return out


def names_in_workflows(root):
    found = {}
    pattern = os.path.join(root, ".github", "workflows", "*.y*ml")
    for path in sorted(glob.glob(pattern)):
        with open(path, encoding="utf-8", errors="replace") as handle:
            for line in handle:
                if line.lstrip().startswith("#"):
                    continue
                for name in NAME.findall(line):
                    found.setdefault(name, os.path.relpath(path, root))
    return found


def read_exclusions(root):
    path = os.path.join(root, EXCLUSIONS)
    rows, errors = {}, []
    if not os.path.exists(path):
        return rows, errors
    with open(path, encoding="utf-8") as handle:
        for number, line in enumerate(handle, 1):
            line = line.rstrip("\n")
            if not line.strip() or line.lstrip().startswith("#"):
                continue
            parts = [p.strip() for p in line.split("|")]
            if len(parts) != 3:
                errors.append("%s:%d: needs three fields, name|reason|covered by, got %d"
                              % (EXCLUSIONS, number, len(parts)))
                continue
            name, reason, covered = parts
            if not name:
                errors.append("%s:%d: empty name" % (EXCLUSIONS, number))
                continue
            if not reason:
                errors.append("%s:%d: %s has an empty reason. An excuse without a reason is not an excuse."
                              % (EXCLUSIONS, number, name))
            if not covered:
                errors.append("%s:%d: %s does not say what covers the behaviour instead. Write "
                              "'nothing covers this' if that is the truth." % (EXCLUSIONS, number, name))
            if name in rows:
                errors.append("%s:%d: %s is excused twice" % (EXCLUSIONS, number, name))
            rows[name] = (reason, covered)
    return rows, errors


def run(root):
    disk = harnesses_on_disk(root)
    named = names_in_workflows(root)
    excused, errors = read_exclusions(root)

    for name, path in sorted(named.items()):
        if name not in disk:
            errors.append("%s names %s, and there is no supabase/harness/%s.sh"
                          % (path, name, name))
    for name in sorted(disk):
        if name not in named and name not in excused:
            errors.append("supabase/harness/%s.sh is named by no workflow and excused by no line. "
                          "Either a workflow runs it, or tool/harness_exclusions.txt says why not "
                          "and what covers the behaviour instead." % name)
    for name in sorted(excused):
        if name not in disk:
            errors.append("%s excuses %s, and there is no supabase/harness/%s.sh"
                          % (EXCLUSIONS, name, name))
        if name in named:
            errors.append("%s excuses %s, but %s runs it. Delete the line: the excuse is stale."
                          % (EXCLUSIONS, name, named[name]))
    return disk, named, excused, errors


def self_test():
    """Both directions, on a tree built for it. A check that only proves the
    directory is not empty is not this check."""
    failures = 0

    def case(label, harness_files, workflow_body, table, expect_red):
        nonlocal failures
        with tempfile.TemporaryDirectory() as tmp:
            os.makedirs(os.path.join(tmp, "supabase", "harness"))
            os.makedirs(os.path.join(tmp, ".github", "workflows"))
            os.makedirs(os.path.join(tmp, "tool"))
            for name in harness_files:
                open(os.path.join(tmp, "supabase", "harness", name + ".sh"), "w").close()
            if workflow_body is not None:
                open(os.path.join(tmp, ".github", "workflows", "x.yml"), "w").write(workflow_body)
            open(os.path.join(tmp, EXCLUSIONS), "w").write(table)
            _, _, _, errors = run(tmp)
            got_red = bool(errors)
            if got_red != expect_red:
                print("SELF-TEST FAIL: %s (expected %s, got %s)" % (
                    label, "red" if expect_red else "green", "red" if got_red else "green"))
                for error in errors:
                    print("   ", error)
                failures += 1
            else:
                print("self-test ok: %s -> %s" % (label, "red" if got_red else "green"))

    case("a harness nothing names", ["111_harness"], "jobs: {}\n", "", True)
    case("the same harness excused with a reason", ["111_harness"], "jobs: {}\n",
         "111_harness|the 111 check|nothing covers this\n", False)
    case("a workflow naming a harness that does not exist", [], "run: bash supabase/harness/222_harness.sh\n",
         "", True)
    case("a workflow naming a harness that exists", ["222_harness"],
         "run: bash supabase/harness/222_harness.sh\n", "", False)
    case("an excuse with an empty reason", ["111_harness"], "jobs: {}\n", "111_harness||nothing covers this\n", True)
    case("an excuse that does not say what covers it", ["111_harness"], "jobs: {}\n", "111_harness|the check|\n", True)
    case("a stale excuse for a harness a workflow runs", ["222_harness"],
         "run: bash supabase/harness/222_harness.sh\n", "222_harness|the check|nothing covers this\n", True)
    case("an excuse for a file that is not there", [], "jobs: {}\n",
         "333_harness|the check|nothing covers this\n", True)

    if failures:
        print("self-test: %d case(s) did not behave" % failures)
        return 1
    print("self-test: all 8 cases behaved")
    return 0


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", default=".")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    disk, named, excused, errors = run(args.root)
    print("harnesses on disk: %d, named by a workflow: %d, excused: %d"
          % (len(disk), len(named), len(excused)))
    for name in sorted(set(disk) & set(excused)):
        print("  excused  %s  <- %s" % (name, excused[name][1]))
    for error in errors:
        print("::error::" + error)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
