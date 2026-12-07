#!/usr/bin/env python3
"""Map every function a migration pins to the migration that created it.

A migration that re-emits or guards a function usually pins the body it expects:
`pg_get_functiondef('public.foo(uuid)'::regprocedure)`, or `to_regprocedure('public.foo')`
followed by a `position(... in v_def)` test, or an `md5(prosrc)` comparison. The pin is
only meaningful against a body some other file wrote, and the manifest in
DEPENDENCIES.txt declares a handful of those relationships and nothing else.

That gap is not academic. 1022's postcheck requires 971's markers and 1022 declared
nothing, so on a target below 971 the file refused at its postcheck - correct, and
invisible to the recorded-dependency gate, which can only see declared lines. This tool
reads the pins instead of the declarations, so the next one of those is found before it
stops an apply.

What it reports, per pin:

  order-safe   the creator is numbered below the pinning file, so numeric order satisfies
               it on any target that has the files below it applied
  FORWARD      the creator is numbered above the pinning file. Numeric order cannot
               satisfy this: when the pinning file runs, the body it pins is whatever the
               earlier creator left, or nothing. A pin written against the later body
               refuses on a fresh replay, and a pin written against the earlier body goes
               stale silently the moment the later file lands. This is the class that
               matters, and it is why the tool has --fail-on-forward.
  re-emitted   more than one migration creates the function, so the pin names a body that
               has been rewritten somewhere; the signature in the pin decides which one

A pin freezes sentinels. A body pin hashes `prosrc`, so any marker string living inside the
body it hashes is frozen by that pin without the marker being named anywhere a search would
find it - and a later renumber of the migration that installs the marker then has to move the
pin and the marker together. Nothing in the tree shows that coupling; the person adding the
pin is the only one who can be warned in time, which is why it belongs here rather than in a
document.

A reference is not a defect. 534 names `_legacy_grant_admin_permission`, which only 554
creates, and it names it inside `IF to_regprocedure(...) IS NOT NULL THEN ... RAISE` - a
presence check used as an ordering guard, so the reference is the point rather than a
mistake. The tool reports references; whether a given one is a hazard is a reading of the
file that no regex should pretend to do.

Limits, stated rather than implied: functions are matched by name, not by signature, so
an overloaded name maps every overload to every creator of that name. A pin inside a
branch that only runs when the function already exists is still reported, because the
tool cannot know which branches run. And a pin on a function that no migration in this
tree creates is not reported at all - it is either baseline or a name this scanner cannot
see, and guessing which would make the output worse.

Usage:
  python3 tool/pin_map.py                       # the whole tree
  python3 tool/pin_map.py --above 877           # only files numbered above 877
  python3 tool/pin_map.py --fail-on-forward     # exit 1 when any forward pin exists
  python3 tool/pin_map.py --self-test
"""
import argparse
import collections
import os
import re
import sys
import tempfile

MIGRATIONS_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "supabase", "migrations")

FILE_RE = re.compile(r"^(\d+)_.*\.sql$")
CREATE_RE = re.compile(r"CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+(?:public\.)?\"?([a-z_][a-z0-9_]*)\"?\s*\(", re.I)
PIN_CAST_RE = re.compile(r"'public\.([a-z_][a-z0-9_]*)\s*\(([^']*)\)'\s*::\s*regprocedure", re.I)
PIN_TO_RE = re.compile(r"to_regprocedure\(\s*'public\.([a-z_][a-z0-9_]*)\s*\(", re.I)


def read(path):
    with open(path, encoding="utf-8", errors="replace") as handle:
        return handle.read()


def scan(directory):
    """({function: {migration numbers that create it}}, [(number, filename, {pinned})], {number: [declared]})"""
    creators = collections.defaultdict(set)
    pins = []
    declared = collections.defaultdict(list)
    names = sorted((n for n in os.listdir(directory) if FILE_RE.match(n)), key=lambda n: int(FILE_RE.match(n).group(1)))
    for name in names:
        number = int(FILE_RE.match(name).group(1))
        if name == "DEPENDENCIES.txt":
            continue
        source = read(os.path.join(directory, name))
        for match in CREATE_RE.finditer(source):
            creators[match.group(1).lower()].add(number)
        pinned = set(m.group(1).lower() for m in PIN_CAST_RE.finditer(source))
        pinned |= set(m.group(1).lower() for m in PIN_TO_RE.finditer(source))
        if pinned:
            pins.append((number, name, pinned))
    manifest = os.path.join(directory, "DEPENDENCIES.txt")
    if os.path.exists(manifest):
        for line in read(manifest).splitlines():
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            parts = line.split()
            if len(parts) >= 3 and parts[1] == "requires" and parts[0].isdigit():
                declared[int(parts[0])].extend(int(p) for p in parts[2:] if p.isdigit())
    return creators, pins, declared


def classify(creators, pins):
    """([row], counts). counts records every pin the scan saw and why each was left out, so an
    empty table and a table emptied by a filter cannot be read as the same result."""
    rows = []
    counts = collections.Counter()
    for number, name, pinned in pins:
        for function in sorted(pinned):
            counts["pins seen"] += 1
            found = creators.get(function, set())
            if not found:
                counts["excluded: no migration here creates it"] += 1
                continue
            if number in found:
                counts["excluded: the pinning file creates it"] += 1
                continue
            if found == {0}:
                # created by the baseline and never rewritten: every target has it first
                rows.append({"number": number, "file": name, "function": function,
                             "creators": [0], "forward": [], "re_emitted": False, "baseline": True})
                counts["excluded: only the baseline creates it"] += 1
                continue
            # A creator at or below this file satisfies the pin under numeric order, even if a
            # higher-numbered file re-creates the function later: the body exists when this file
            # runs. Only a function whose every creator is above this file is a forward reference.
            lower = [c for c in found if c < number]
            forward = [] if lower else sorted(found)
            rows.append({
                "number": number,
                "file": name,
                "function": function,
                "creators": sorted(found),
                "forward": forward,
                "re_emitted": len(found) > 1,
                "baseline": False,
            })
    counts["reported"] = len(rows) - counts["excluded: only the baseline creates it"]
    return rows, counts


def report(rows, counts=None, above=None):
    shown = [r for r in rows if above is None or r["number"] > above]
    baseline = [r for r in shown if r.get("baseline")]
    shown = [r for r in shown if not r.get("baseline")]
    print("pins on functions another migration created: %d%s" % (
        len(shown), "" if above is None else " (files above %d)" % above))
    if counts:
        if above is not None:
            print("  (scan counts are for the whole tree; the table below is filtered)")
        for label in ("pins seen", "excluded: the pinning file creates it",
                      "excluded: no migration here creates it", "excluded: only the baseline creates it"):
            print("  %-46s %d" % (label, counts.get(label, 0)))
        print("  %-46s %d" % ("reported (excluding baseline-only)", counts.get("reported", 0)))
    if baseline:
        print("  (plus %d pins on functions only the baseline creates, which are order-safe by "
              "construction and left out of the table)" % len(baseline))
    print("  order-safe: %d" % len([r for r in shown if not r["forward"]]))
    print("  FORWARD:    %d" % len([r for r in shown if r["forward"]]))
    print("  re-emitted: %d" % len([r for r in shown if r["re_emitted"]]))
    if not shown:
        return 0
    print()
    print("%6s  %-46s  %-40s  %-16s  %s" % ("file", "pinned function", "created by", "forward", "re-emitted"))
    for r in sorted(shown, key=lambda r: (r["number"], r["function"])):
        print("%6d  %-46s  %-40s  %-16s  %s" % (
            r["number"], r["function"][:46], str(r["creators"])[:40],
            str(r["forward"]) if r["forward"] else "-", "yes" if r["re_emitted"] else "-"))
    return len([r for r in shown if r["forward"]])


def self_test():
    with tempfile.TemporaryDirectory() as tmp:
        def write(name, body):
            with open(os.path.join(tmp, name), "w", encoding="utf-8") as handle:
                handle.write(body)

        write("100_a.sql", "CREATE OR REPLACE FUNCTION public.early() RETURNS int LANGUAGE sql AS $$ select 1 $$;\n")
        write("200_b.sql", "CREATE OR REPLACE FUNCTION public.late() RETURNS int LANGUAGE sql AS $$ select 2 $$;\n")
        write("150_c.sql",
              "select position('x' in pg_get_functiondef('public.early(integer)'::regprocedure));\n"
              "select position('y' in pg_get_functiondef('public.late(integer)'::regprocedure));\n"
              "select to_regprocedure('public.early(uuid)');\n")
        write("DEPENDENCIES.txt", "# a comment\n\n200 requires 100\n")
        creators, pins, declared = scan(tmp)
        rows, counts = classify(creators, pins)
        by_function = {r["function"]: r for r in rows}
        assert set(by_function) == {"early", "late"}, sorted(by_function)
        assert by_function["early"]["forward"] == [], by_function["early"]
        assert by_function["late"]["forward"] == [200], by_function["late"]
        assert declared == {200: [100]}, declared
        assert len(rows) == 2, rows

        # a file that pins a function it creates itself is not a finding
        write("300_d.sql", "CREATE OR REPLACE FUNCTION public.own() RETURNS int LANGUAGE sql AS $$ select 3 $$;\n"
                           "select position('z' in pg_get_functiondef('public.own(integer)'::regprocedure));\n")
        creators, pins, declared = scan(tmp)
        rows, counts = classify(creators, pins)
        assert all(r["function"] != "own" for r in rows), rows
        assert counts["excluded: the pinning file creates it"] == 1, counts

        # a name created by two files is reported as re-emitted
        write("400_e.sql", "CREATE OR REPLACE FUNCTION public.late() RETURNS int LANGUAGE sql AS $$ select 4 $$;\n")
        creators, pins, declared = scan(tmp)
        rows, counts = classify(creators, pins)
        late = [r for r in rows if r["function"] == "late"][0]
        assert late["re_emitted"] is True and late["creators"] == [200, 400], late
        assert late["forward"] == [200, 400], late

        # a lower creator makes a later re-creation order-safe: the body exists when the pin runs
        write("250_f.sql", "select position('q' in pg_get_functiondef('public.late(integer)'::regprocedure));\n")
        creators, pins, declared = scan(tmp)
        rows, counts = classify(creators, pins)
        early_pin = [r for r in rows if r["number"] == 250][0]
        assert early_pin["forward"] == [], early_pin
        assert early_pin["creators"] == [200, 400], early_pin
    print("self-test ok: pins are mapped to creators, forward pins are separated, self-pins are ignored, "
          "re-emitted names are flagged")
    return 0


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--directory", default=MIGRATIONS_DIR, help="directory of migration files")
    parser.add_argument("--above", type=int, help="only report files numbered above this")
    parser.add_argument("--fail-on-forward", action="store_true",
                        help="exit 1 when a file pins a function a higher-numbered file creates")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args(argv)
    if args.self_test:
        return self_test()
    creators, pins, _declared = scan(args.directory)
    rows, counts = classify(creators, pins)
    forward = report(rows, counts, args.above)
    if args.fail_on_forward and forward:
        print("\nrefused: %d forward pin(s). A pin on a body a later file creates cannot be satisfied by "
              "numeric order, and it goes stale the moment the later file lands." % forward, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except BrokenPipeError:
        # a reader that stops early (head, less) is not a failure of the scan
        os._exit(0)
