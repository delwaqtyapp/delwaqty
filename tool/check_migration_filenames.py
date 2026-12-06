#!/usr/bin/env python3
"""Migration filename guard: a file the CLI will not apply must not pass CI.

`supabase db start` applies a migration only when its filename matches the CLI's
own pattern, and skips the rest with one log line -

    Skipping migration 424a_hardening_acl_and_helpers.sql... (file name must match pattern "<timestamp>_name.sql")

- and the job still concludes success. Master run 47603017949 is the evidence:
job "pgTAP RLS negative tests" 145935358496 passed with two of those lines in
its log, so the two files they named were never applied to a database this chain
built, and nothing in CI said so.

THE PATTERN IS THE CLI'S, NOT OURS. CLI_PATTERN_SOURCE below is the upstream
pattern copied verbatim from supabase/cli's migration history module
(apps/cli/src/command-internal/migration-history.ts, MIGRATE_FILE_PATTERN) for
the CLI version this repo pins in .github/workflows (3.2.0). There is no second
regex here, because a second regex is how this guard grew two holes in one
afternoon: `\\d` accepted Arabic-Indic digits the CLI skips, and `[^/]*` accepted
a newline the CLI's `.` does not. A pattern written next to the real one drifts
from it, and every drift is silent in the same direction - we accept a name the
CLI refuses.

Two things keep it honest. It is matched with fullmatch, so Python's `$`
(which also matches before a trailing newline, unlike JavaScript's) cannot make
`749_x.sql\\n` pass. And the self-test asserts the vendored string itself and
then pins the behaviours that differ if anyone rewrites it: a non-ASCII digit,
a newline inside the name, a trailing newline, an empty name, a letter after
the digits.

What that cannot do, stated plainly: if upstream ever tightens the pattern, this
copy keeps the old one and the gate goes quiet again. The pin is the CLI version
in the workflows; bumping it means re-reading the upstream pattern and updating
this constant, and the self-test's first case fails the moment the string
changes.

The guard fails on five things, because they have five different fixes:

  * a .sql file whose name contains a control character or a Unicode line or
    paragraph separator. Rejected as a class, not as a list of characters: every
    C0 control, DEL, every C1 control, U+2028 and U+2029. The line terminators
    are exactly where the CLI's `.` stops, so a file named with one is skipped
    silently; the rest can forge a line in this log.
  * a .sql file whose name does not match the CLI pattern. The fix is not a
    rename (a rename reorders the chain); it is to carry the contents in a
    numbered migration and retire the file.
  * an exception entry whose file is gone. The exception has outlived its
    reason, and a gate that stays green after the fix has stopped watching.
    Delete the entry in the same PR that removes the file.
  * a ceiling or a granted set that no longer matches the list. The count stops
    an append; the granted set stops a swap, where one retired exception is
    replaced by a different bad file and the count never moves.
  * a tree too small to be the tree. A run that reads nothing and exits 0 is a
    green light for a check that did not happen.

Non-.sql files are not migrations and are not read at all: SUPERSEDED.txt draws
a skip line from the CLI too and is meant to sit there. The number of .sql files
read is printed on every run, so the size of the tree is never inferred from
prose, and names are printed with control characters escaped so a newline in a
filename cannot forge a log line.

Exit codes: 0 clean, 1 findings, 3 could not run.
"""

import argparse
import re
import sys
import tempfile
import unicodedata
from pathlib import Path

# Verbatim from supabase/cli (MIGRATE_FILE_PATTERN), CLI 3.2.0 as pinned in
# .github/workflows/ci.yml and harness-suites.yml. Do not edit this by hand
# except to follow an upstream change, and say which version you followed.
CLI_VERSION_MIRRORED = "3.2.0"
CLI_PATTERN_SOURCE = r"^([0-9]+)_(.*)\.sql$"
PATTERN = re.compile(CLI_PATTERN_SOURCE)
PATTERN_TEXT = "<digits>_<name>.sql"

# Each entry names its file, why it is still excused, and who owns removing it.
EXCEPTIONS = [
    {
        "file": "424a_hardening_acl_and_helpers.sql",
        "reason": "skipped by the CLI since it was added; its nine REVOKE EXECUTE statements are carried in a numbered migration instead of a rename",
        "owner": "cashier team, migration 905",
    },
    {
        "file": "424b_prod_backports.sql",
        "reason": "skipped by the CLI since it was added; a fresh build gets its effects from the numbered migration that carries them",
        "owner": "cashier team, migration 905",
    },
]
EXCEPTION_CEILING = 2

# The set the ceiling was granted for, as one line. The count alone lets one
# retired exception be swapped for a different bad file without the number
# moving; this makes that a second, visible edit that has to say why.
EXCEPTIONS_GRANTED = "424a_hardening_acl_and_helpers.sql,424b_prod_backports.sql"

# A floor, not a count. The guard's job is to prove the tree it read is the tree
# the CLI will read, and a run that reads nothing has proved nothing. 405 .sql
# files exist at the head this landed on; 300 is deliberately far enough below
# that ordinary work never touches it, and a real shrink below it is a decision
# someone makes here, with the number in front of them.
MIN_EXPECTED_SQL_FILES = 300


# Where the CLI version is pinned. Both workflows install the CLI and both name
# the version as a literal; nothing in the repo makes them agree, so this guard
# reads them and refuses a tree where they disagree with each other or with the
# version the pattern above was copied from. Two literals that drift are how the
# mirror goes quiet: one workflow upgrades, the pattern here does not, and the
# first sign is a skipped migration.
PINNED_IN = (".github/workflows/ci.yml", ".github/workflows/harness-suites.yml")

# The action, not the tag. A pin that moves to @v2, to a commit SHA, or to a
# different spelling of the same action is still the same pin, and a guard that
# reds on it teaches the next person to switch the guard off. What is read is the
# version value inside that step's block, wherever the block puts it.
SETUP_CLI_ACTION = "supabase/setup-cli@"


ACTION_REF = re.compile(r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+@[^\s@]+$")
SETUP_CLI_REPO = "supabase/setup-cli"


def _yaml():
    """Import PyYAML, installing it once if the job's Python has no copy.

    The workflows are YAML, and reading YAML by searching strings is the same
    mistake as hand-writing a filename pattern next to the CLI's: it is right
    until the file is written another valid way, and then it is wrong silently.
    A real parse is the answer; this only makes sure a parse can happen.
    """
    try:
        import yaml  # noqa: PLC0415 - deliberately lazy, so the filename check runs without it
    except ImportError:
        import subprocess  # noqa: PLC0415

        subprocess.run(
            [sys.executable, "-m", "pip", "install", "--quiet", "--disable-pip-version-check", "pyyaml"],
            check=False,
        )
        import yaml  # noqa: PLC0415
    return yaml


def pinned_version(text):
    """Return (version, problem) for the setup-cli step, read from parsed YAML.

    Key order does not matter because the file is parsed, not searched: `with:`
    may come before `uses:`, a comment may sit inside the block, the version may
    be quoted. What is required is a real action reference - owner/repo@ref - and
    a version value inside that step. Anything else is a problem with its own
    sentence, not a None that reads the same as "no pin at all".
    """
    yaml = _yaml()
    try:
        document = yaml.safe_load(text)
    except yaml.YAMLError as err:
        return None, f"it is not valid YAML, so its steps cannot be read ({str(err).splitlines()[0]})"
    if not isinstance(document, dict):
        return None, "it does not parse as a workflow (no top-level mapping)"
    jobs = document.get("jobs") or {}
    if not isinstance(jobs, dict):
        return None, "its jobs key is not a mapping"
    for job_name, job in jobs.items():
        steps = (job or {}).get("steps") or []
        if not isinstance(steps, list):
            continue
        for step in steps:
            if not isinstance(step, dict):
                continue
            uses = step.get("uses")
            if not isinstance(uses, str) or not uses.startswith(SETUP_CLI_REPO):
                continue
            if not ACTION_REF.match(uses):
                return None, (
                    f"the step in job {job_name!r} has uses: {uses!r}, which is not a real action "
                    f"reference - it has to be {SETUP_CLI_REPO}@<tag-or-sha>"
                )
            with_block = step.get("with") or {}
            if not isinstance(with_block, dict) or with_block.get("version") is None:
                return None, f"the {SETUP_CLI_REPO} step in job {job_name!r} names no version"
            return str(with_block["version"]).strip(), None
    return None, f"no step uses {SETUP_CLI_REPO}"


def pin_problems(root, paths=PINNED_IN, mirrored=CLI_VERSION_MIRRORED):
    """Return problems when the workflow pins disagree with each other or with us."""
    found, problems = {}, []
    for rel in paths:
        path = Path(root, rel)
        if not path.is_file():
            problems.append(("pin", f"{rel} is missing, so the CLI version this pattern mirrors cannot be checked"))
            continue
        version, problem = pinned_version(path.read_text())
        if problem is not None:
            problems.append(
                ("pin", f"{rel}: {problem}, so the CLI version this pattern mirrors cannot be checked. "
                        f"If the CLI is installed another way now, say so here and update PINNED_IN in "
                        f"the same change")
            )
            continue
        found[rel] = version
    distinct = sorted(set(found.values()))
    if len(distinct) > 1:
        problems.append(
            ("pin", f"the workflows pin different CLI versions - {found}. The pattern in this file mirrors one "
                    f"version; two pins means one of them is not the version the pattern was copied from")
        )
    elif distinct and distinct[0] != mirrored:
        problems.append(
            ("pin", f"the workflows pin the Supabase CLI {distinct[0]} and CLI_PATTERN_SOURCE was copied from "
                    f"{mirrored}. Re-read the upstream pattern for the new version, update the constant and the "
                    f"self-test's pattern cases, then update CLI_VERSION_MIRRORED")
        )
    return problems


# Everything a filename may print as. Anything else is escaped, so the printed
# form can carry no meaning to any log parser: no line break, no colon, no
# workflow-command prefix, no terminal escape.
SAFE_CHARS = frozenset("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")


def display(name):
    """Print a filename so it can only be read as a filename.

    The log is a protocol, not a text file: GitHub Actions parses a line that
    starts with `::` as a command (`::error::`, `::add-mask::`, `::stop-commands::`),
    and a contributor controls the filename this line prints. So the name is not
    prefixed, it is escaped into a closed character set - letters, digits, dot,
    underscore, hyphen - and everything else becomes \\xHH (or \\uHHHH above Latin-1).
    A prefix is a rule someone has to remember; a closed set is a property of the
    output, and it holds for parsers nobody has written yet.
    """
    out = []
    for c in name:
        if c in SAFE_CHARS:
            out.append(c)
        elif ord(c) < 0x100:
            out.append(f"\\x{ord(c):02x}")
        else:
            out.append(f"\\u{ord(c):04x}")
    return "".join(out)


def forbidden_char(name):
    """Return (char, label) for the first character no filename may contain, else None.

    One predicate over the class, not a list of characters: every C0 control
    (including CR), DEL, every C1 control, and the two Unicode separators. A list
    of characters grows by one finding per round and each round finds a new
    separator; the class does not.
    """
    for c in name:
        category = unicodedata.category(c)
        if category == "Cc":
            cp = ord(c)
            label = "a C0 control character" if cp < 0x20 else ("DEL" if cp == 0x7F else "a C1 control character")
            return c, label
        if category in ("Zl", "Zp"):
            return c, ("the line separator" if category == "Zl" else "the paragraph separator")
    return None


def matches_cli(name):
    """True when the CLI would apply this filename."""
    return PATTERN.fullmatch(name) is not None


def scan(directory):
    """Return (conforming, nonconforming, illegitimate, ignored) for *.sql under directory."""
    conforming, nonconforming, illegitimate, ignored = [], [], [], []
    for path in sorted(Path(directory).iterdir()):
        if not path.is_file():
            continue
        if not path.name.endswith(".sql"):
            ignored.append(path.name)
            continue
        if forbidden_char(path.name) is not None:
            illegitimate.append(path.name)
            continue
        if matches_cli(path.name):
            conforming.append(path.name)
        else:
            nonconforming.append(path.name)
    return conforming, nonconforming, illegitimate, ignored


def floor_problem(total, floor):
    """Return a problem when the tree is too small to be the tree, else None."""
    if floor is None or total >= floor:
        return None
    return (
        "floor",
        f"read {total} .sql file(s) under supabase/migrations and the floor is {floor}. A run that "
        f"reads nothing, or next to nothing, proves nothing: a guard that counts zero files and "
        f"exits 0 is a green light for a check that did not happen. If the tree really did shrink "
        f"this far, lower MIN_EXPECTED_SQL_FILES here, deliberately, in the same change.",
    )


def pin_summary_line(root, paths=PINNED_IN, mirrored=CLI_VERSION_MIRRORED):
    """One line saying what the pin check read, so a green run shows it ran.

    The success path printed only the .sql verdict. A pin check that returned no
    problems and one that never ran looked identical in the log, which is the
    failure this guard exists to catch in other people's configuration.
    """
    read = []
    for rel in paths:
        version, problem = pinned_version(Path(root, rel).read_text())
        read.append(f"{rel} {version}" if problem is None else f"{rel} unreadable")
    return (
        f"CLI pin: {', '.join(read)} - read from the setup-cli step of each workflow, "
        f"equal to each other and to CLI_VERSION_MIRRORED ({mirrored})"
    )


def check(directory, exceptions=None, ceiling=None, granted=None, floor=None, root=None):
    """Return (problems, lines). problems is a list of (kind, text) pairs."""
    exceptions = EXCEPTIONS if exceptions is None else exceptions
    ceiling = EXCEPTION_CEILING if ceiling is None else ceiling
    granted = EXCEPTIONS_GRANTED if granted is None else granted
    directory = Path(directory)
    if not directory.is_dir():
        return [("unreadable", f"{directory} is not a directory")], []

    conforming, nonconforming, illegitimate, ignored = scan(directory)
    excused_by_name = {e["file"]: e for e in exceptions}
    problems, lines = [], []

    total = len(conforming) + len(nonconforming) + len(illegitimate)
    lines.append(f"migration filenames: read {total} .sql files under {directory}")
    for name in ignored:
        lines.append(f"  ignored (not .sql): {display(name)}")

    for name in nonconforming:
        if name in excused_by_name:
            entry = excused_by_name[name]
            lines.append(f"  excused: {display(name)}  ({entry['owner']})")
            continue
        problems.append(
            (
                "nonconforming",
                f"{display(name)}: does not match the CLI pattern {CLI_PATTERN_SOURCE} "
                f"({PATTERN_TEXT}), so `supabase db start` prints "
                f'"Skipping migration {display(name)}... (file name must match pattern "<timestamp>_name.sql")" '
                f"and the job still concludes success. Carry its contents in a numbered migration; "
                f"do not rename it, a rename reorders the chain.",
            )
        )

    for name in illegitimate:
        char, label = forbidden_char(name)
        problems.append(
            (
                "illegitimate-name",
                f"{display(name)}: contains {label} U+{ord(char):04X}, and no migration filename "
                f"legitimately does. A line terminator (CR, U+2028, U+2029) is where the CLI's `.` "
                f"stops, so `supabase db start` skips the file and the job stays green; any other "
                f"control character lets a filename forge a line in this log. Name it with printable "
                f"characters only, and carry its contents in a numbered migration if the name cannot "
                f"change without reordering the chain.",
            )
        )

    present = set(conforming) | set(nonconforming)
    for name, entry in excused_by_name.items():
        if name not in present:
            problems.append(
                (
                    "stale-exception",
                    f"{display(name)}  ({entry['owner']}): the file is gone, so this exception is no "
                    f"longer excusing anything. Delete the entry in the same PR that removed the "
                    f"file, lower EXCEPTION_CEILING to the new count, and update EXCEPTIONS_GRANTED, "
                    f"all in that same edit.",
                )
            )

    if len(exceptions) != ceiling:
        problems.append(
            (
                "ceiling-mismatch",
                f"{len(exceptions)} exception(s) are listed and EXCEPTION_CEILING is {ceiling}. The "
                f"ceiling is what makes a new exception a decision rather than an append, so it has "
                f"to equal the list: retiring an entry lowers it in the same edit, and adding one "
                f"raises it deliberately.",
            )
        )

    granted_set = tuple(sorted(x.strip() for x in granted.split(",") if x.strip()))
    listed_set = tuple(sorted(excused_by_name))
    if granted_set != listed_set:
        problems.append(
            (
                "exception-set",
                f"the exceptions listed are {list(listed_set)} and EXCEPTIONS_GRANTED records "
                f"{list(granted_set)}. A ceiling only counts entries, so without this one retired "
                f"exception could be swapped for a different bad file and the count would never "
                f"move. If the set really did change, update EXCEPTIONS_GRANTED in the same edit and "
                f"say in the commit why that file is excused.",
            )
        )

    if root is not None:
        pin_issues = pin_problems(root)
        problems.extend(pin_issues)
        if not pin_issues:
            lines.append(pin_summary_line(root))

    floor_hit = floor_problem(total, floor)
    if floor_hit is not None:
        problems.append(floor_hit)

    unexcused = sum(1 for name in nonconforming if name not in excused_by_name)
    # The parts add up to the total read above, illegitimate files included, so
    # nobody has to wonder where the missing file went.
    lines.append(
        f"{len(conforming)} conform, {len(exceptions)} excused of a ceiling of {ceiling}, "
        f"{len(illegitimate)} illegitimate, {unexcused} unexcused"
    )
    return problems, lines


def report(problems, lines):
    for line in lines:
        print(line)
    if not problems:
        print(
            "OK: every .sql file under supabase/migrations matches the CLI pattern, "
            "or is an excused skip listed above"
        )
        return 0
    print("")
    groups = [
        ("illegitimate-name", "FAIL: {n} .sql file(s) whose name is not a legitimate filename:"),
        ("nonconforming", "FAIL: {n} .sql file(s) the CLI will skip and CI would call green:"),
        ("stale-exception", "FAIL: {n} exception(s) that name a file no longer in the tree:"),
        ("ceiling-mismatch", "FAIL: the exception ceiling does not match the list:"),
        ("exception-set", "FAIL: the exceptions are not the set the ceiling was granted for:"),
        ("floor", "FAIL: the tree read is too small to be the tree:"),
        ("pin", "FAIL: the CLI version this pattern mirrors cannot be trusted:"),
        ("unreadable", "FAIL: nothing was read:"),
    ]
    for kind, heading in groups:
        texts = [text for k, text in problems if k == kind]
        if not texts:
            continue
        print(heading.format(n=len(texts)))
        for text in texts:
            print(f"  {text}")
    return 1


def self_test():
    """Prove the pattern is the CLI's, and that every failure fires."""
    exc_a = {"file": "424a_hardening_acl_and_helpers.sql", "reason": "r", "owner": "o"}
    exc_b = {"file": "424b_prod_backports.sql", "reason": "r", "owner": "o"}
    granted_both = "424a_hardening_acl_and_helpers.sql,424b_prod_backports.sql"

    # The vendored pattern, pinned. If someone rewrites it, this fails first.
    pattern_cases = [
        ("749_settlement_fix.sql", True),
        ("20261206010101_x.sql", True),
        ("749_.sql", True),                       # upstream (.*) allows an empty name
        ("424a_hardening_acl_and_helpers.sql", False),   # a letter after the digits
        (".749_x.sql", False),                    # leading dot
        ("\u0667\u0664\u0669_fix.sql", False),    # Arabic-Indic digits: [0-9] only
        ("\uff17\uff14\uff19_fix.sql", False),    # full-width digits
        ("749_fix\nname.sql", False),             # newline inside the name: '.' stops at it
        ("749_fix.sql\n", False),                 # trailing newline: fullmatch, not $
        ("749_fix.sql", True),
    ]
    # One case per family, not one per character: a list of characters is what
    # made this finding come back in a new costume every round.
    forbidden_cases = [
        ("749_fix\x07name.sql", "a C0 control character"),   # C0, the BEL that started this
        ("749_fix\rname.sql", "a C0 control character"),     # CR: where the CLI's '.' stops
        ("749_fix\x7fname.sql", "DEL"),
        ("749_fix\x85name.sql", "a C1 control character"),
        ("749_fix\u2028name.sql", "the line separator"),
        ("749_fix\u2029name.sql", "the paragraph separator"),
        ("749_caf\u00e9_fix.sql", None),                     # printable non-ASCII stays legal
        ("749_settlement_fix.sql", None),
    ]
    failures = 0
    for name, want in forbidden_cases:
        hit = forbidden_char(name)
        got = None if hit is None else hit[1]
        if got != want:
            failures += 1
            print(f"  SELF-TEST FAIL forbidden {display(name)}: {got}, want {want}")
    if failures == 0:
        print(f"  self-test ok: the forbidden character class, {len(forbidden_cases)} cases")

    for name, want in pattern_cases:
        got = matches_cli(name)
        if got != want:
            failures += 1
            print(f"  SELF-TEST FAIL pattern {display(name)}: matches={got}, want {want}")
    if failures == 0:
        print(f"  self-test ok: the pattern is the CLI's, {len(pattern_cases)} cases")
    if PATTERN.flags & re.DOTALL:
        failures += 1
        print("  SELF-TEST FAIL: the pattern was compiled with DOTALL, which lets '.' match a newline")
    if PATTERN.pattern != CLI_PATTERN_SOURCE:
        failures += 1
        print("  SELF-TEST FAIL: the compiled pattern is not the vendored CLI pattern")

    tree_cases = [
        # name, files, exceptions, ceiling, granted, floor, expected kinds
        ("clean", ["749_settlement_fix.sql", "903_incremental_pull_one_snapshot.sql", "SUPERSEDED.txt"], [], 0, "", None, []),
        ("one bad name", ["749_settlement_fix.sql", "424c_extra.sql"], [], 0, "", None, ["nonconforming"]),
        ("bad name that is excused", [exc_a["file"]], [exc_a], 1, exc_a["file"], None, []),
        ("stale exception", ["749_settlement_fix.sql"], [exc_a], 1, exc_a["file"], None, ["stale-exception"]),
        ("ceiling above the list", [exc_a["file"]], [exc_a], 2, exc_a["file"], None, ["ceiling-mismatch"]),
        ("ceiling below the list", [exc_a["file"]], [exc_a], 0, exc_a["file"], None, ["ceiling-mismatch"]),
        # the count matches, the set does not: a retired exception swapped for another bad file
        ("exception swapped, count unchanged", ["749_settlement_fix.sql", exc_b["file"]], [exc_b], 1, exc_a["file"], None, ["exception-set"]),
        ("empty tree under a floor", [], [], 0, "", 300, ["floor"]),
        ("one file under a floor", ["749_settlement_fix.sql"], [], 0, "", 300, ["floor"]),
        # the class, through the whole check: a CR name the CLI would skip, and a
        # BEL name the CLI would apply but no filename should carry
        ("a name with CR", ["749_settlement_fix.sql", "749_fix\rname.sql"], [], 0, "", None, ["illegitimate-name"]),
        ("a name with a BEL", ["749_fix\x07name.sql"], [], 0, "", None, ["illegitimate-name"]),
        ("a printable non-ASCII name", ["749_caf\u00e9_fix.sql"], [], 0, "", None, []),
    ]
    for name, files, exceptions, ceiling, granted, floor, want_kinds in tree_cases:
        with tempfile.TemporaryDirectory() as tmp:
            for f in files:
                Path(tmp, f).write_text("-- fixture\n")
            problems, _ = check(tmp, exceptions, ceiling, granted, floor)
            kinds = [kind for kind, _ in problems]
            if sorted(kinds) != sorted(want_kinds):
                failures += 1
                print(f"  SELF-TEST FAIL {name}: got {kinds}, want {want_kinds}")
            else:
                print(f"  self-test ok: {name}")

    # The pin: both workflows name the CLI version, and the pattern above mirrors
    # one of them. These cases prove the guard refuses a tree where they drift.
    def workflow(version=None, ref="v1", extra="", uses_first=True):
        """A real workflow document, so the pin is read by a YAML parse."""
        step = []
        uses_line = f"      - uses: supabase/setup-cli@{ref}" if ref is not None else "      - uses: supabase/setup-cli"
        if version is not None:
            block = ["        with:"] + ([extra] if extra else []) + [f"          version: {version}"]
            if uses_first:
                step = [uses_line] + block
            else:
                step = ["      - with:"] + ([extra] if extra else []) + [f"          version: {version}", uses_line.replace("      - ", "        ", 1)]
        else:
            step = [uses_line]
        return "\n".join(["name: t", "on: [pull_request]", "jobs:", "  build:", "    runs-on: ubuntu-latest", "    steps:"] + step) + "\n"

    pin_cases = [
        # name, {filename: workflow body}, expected problems, use the repo's own path list
        ("pins agree", {"a.yml": workflow("3.2.0"), "b.yml": workflow("3.2.0")}, 0, False),
        ("pins disagree", {"a.yml": workflow("3.3.0"), "b.yml": workflow("3.2.0")}, 1, False),
        ("mirror is stale", {"a.yml": workflow("3.3.0"), "b.yml": workflow("3.3.0")}, 1, False),
        ("a pin names no version", {"a.yml": workflow(None), "b.yml": workflow("3.2.0")}, 1, False),
        # the ref moves, the version does not: not a finding. A red here would be a
        # red on an edit that changed nothing this guard is about.
        ("the pin reference moves, version unchanged",
         {"a.yml": workflow("3.2.0", ref="v2"), "b.yml": workflow("3.2.0", ref="0123abc")}, 0, False),
        # the value moves inside the block: still read
        ("the version moves inside the step",
         {"a.yml": workflow('"3.2.0"', extra="          # keep in step with harness-suites\n"),
          "b.yml": workflow("3.2.0")}, 0, False),
        # the step is gone entirely: cannot check, so it fails
        ("the setup-cli step is gone", {"a.yml": "      - uses: actions/checkout@v4\n", "b.yml": workflow("3.2.0")}, 1, False),
        # the repo's own path list, with one of the two workflow files absent
        ("one pin file missing", {"ci.yml": workflow("3.2.0")}, 1, True),
        # key order inside the step is a YAML detail, not a finding: with: before uses:
        ("with before uses", {"a.yml": workflow("3.2.0", uses_first=False), "b.yml": workflow("3.2.0")}, 0, False),
        # a reference with no tag is not a real action reference
        ("a uses with no tag", {"a.yml": workflow("3.2.0", ref=None), "b.yml": workflow("3.2.0")}, 1, False),
        # a workflow that does not parse cannot be read, and says so rather than passing
        ("a workflow that is not YAML", {"a.yml": "jobs: [unclosed\n", "b.yml": workflow("3.2.0")}, 1, False),
    ]
    for name, files, want, use_default in pin_cases:
        with tempfile.TemporaryDirectory() as tmp:
            rels = []
            for filename, body in files.items():
                rel = f".github/workflows/{filename}"
                Path(tmp, rel).parent.mkdir(parents=True, exist_ok=True)
                Path(tmp, rel).write_text(body)
                rels.append(rel)
            got = len(pin_problems(tmp) if use_default else pin_problems(tmp, tuple(rels)))
            if got != want:
                failures += 1
                print(f"  SELF-TEST FAIL pin {name}: {got} problems, want {want}")
            else:
                print(f"  self-test ok: pin {name}")

    # The green line, through check(): a run with clean pins must print what it
    # read, and a run with disagreeing pins must not print a green pin line.
    def pin_tree(tmp, second_version):
        Path(tmp, "749_settlement_fix.sql").write_text("-- fixture\n")
        for filename, version in (("ci.yml", "3.2.0"), ("harness-suites.yml", second_version)):
            rel = Path(tmp, ".github", "workflows", filename)
            rel.parent.mkdir(parents=True, exist_ok=True)
            rel.write_text(workflow(version))

    with tempfile.TemporaryDirectory() as tmp:
        pin_tree(tmp, "3.2.0")
        problems, lines = check(tmp, [], 0, "", None, root=tmp)
        got = [line for line in lines if line.startswith("CLI pin:")]
        if problems or len(got) != 1 or "ci.yml 3.2.0" not in got[0] or "harness-suites.yml 3.2.0" not in got[0]:
            failures += 1
            print(f"  SELF-TEST FAIL pin summary line: problems={problems}, lines={got}")
        else:
            print("  self-test ok: pin a clean run prints the pins it read")

    with tempfile.TemporaryDirectory() as tmp:
        pin_tree(tmp, "3.3.0")
        problems, lines = check(tmp, [], 0, "", None, root=tmp)
        got = [line for line in lines if line.startswith("CLI pin:")]
        if not problems or got:
            failures += 1
            print(f"  SELF-TEST FAIL pin no green line on drift: problems={problems}, lines={got}")
        else:
            print("  self-test ok: pin drift prints no green pin line")

    total_cases = len(pattern_cases) + len(forbidden_cases) + 2 + len(tree_cases) + len(pin_cases) + 2
    if failures:
        print(f"SELF-TEST FAILED: {failures} of {total_cases} cases")
        return 1
    print(f"self-test: {total_cases} of {total_cases} cases behaved as intended")
    return 0


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--dir", default="supabase/migrations")
    ap.add_argument("--floor", type=int, default=MIN_EXPECTED_SQL_FILES,
                    help="minimum .sql files a real run must read (default %(default)s)")
    ap.add_argument("--self-test", action="store_true")
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    if not Path(args.dir).is_dir():
        print(f"FAIL: {args.dir} is not a directory, so nothing was read", file=sys.stderr)
        return 3
    try:
        problems, lines = check(args.dir, floor=args.floor, root=Path(args.dir).parent.parent)
    except Exception as err:  # noqa: BLE001 - a guard that cannot run must not pass
        print(f"FAIL: the guard could not evaluate {args.dir}: {type(err).__name__}: {err}", file=sys.stderr)
        return 3
    return report(problems, lines)


if __name__ == "__main__":
    sys.exit(main())
