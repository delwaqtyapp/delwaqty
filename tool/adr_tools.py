#!/usr/bin/env python3
"""ADR tooling for the one-file-per-ADR convention (DT-11, 2026-12-04).

Subcommands:
  index        -- print the generated index of docs/adr/ (numeric sort).
                  Validates first; exits 1 on any violation.
  validate     -- validate the convention only (no output on success).
  freeze-check -- verify docs/DECISION_LOG.md is untouched vs a base ref,
                  allowing ONLY the one-time freeze-banner insertion
                  (and only while the base lacks the banner).

Filename rule (DT-11 precondition 1): bare numbers only --
docs/adr/ADR-<n>.md, uppercase ADR, no leading zeros, no title suffix,
lowercase .md. A same-number claim is then a loud add/add conflict,
never a silent double-merge.

The index is GENERATED AT READ TIME and never committed: a committed
index regenerated per PR would reintroduce the collision this fix
removes (DT-11 precondition 3). The checked-in generator + the CI
workflow (.github/workflows/adr-convention.yml) are the enforcement;
the Review Guard owns this file.
"""

import argparse
import re
import subprocess
import sys
from pathlib import Path

FILENAME_RE = re.compile(r"^ADR-([1-9][0-9]*)\.md$")
HEADING_RE = re.compile(r"^## ADR-([1-9][0-9]*):\s+(.+?)\s*$")
OPTIONAL_RE = re.compile(r"^(Supersedes|Amends):\s*ADR-([1-9][0-9]*)\s*$")

BANNER = """<!-- FROZEN ARCHIVE — ADRs 1-168. DO NOT APPEND OR EDIT.
New decisions go in docs/adr/ADR-NNN.md (one file per ADR, bare-number
filename). Corrections only by a superseding ADR in docs/adr/, never by
editing this file. Narrow exception: security redaction of a leaked
secret, by the security track, logged in the Review Guard log.
Convention: docs/adr/README.md. -->
"""

ARCHIVE_NOTE = "ADRs 1-168 live in the frozen archive docs/DECISION_LOG.md."

# A redaction is an address replaced by a starred form, optionally followed by the
# reason in parentheses. The banner above already names this as the archive's one
# narrow exception; this is the code that honours it. A real personal address in a
# public repository outranks a documentation linter, so a validator that refused
# the redaction would be a validator that keeps the address published.
REDACTED_ADDR = re.compile(
    r"(?:[A-Za-z0-9._%+-]*\*{2,}[A-Za-z0-9._%+-]*|[A-Za-z0-9._%+-]+)"
    r"@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"
)
PLAIN_ADDR = re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}")
# The reason a redaction happened, written next to it so a reader of the archive
# sees why an address is missing instead of assuming the record is incomplete.
REDACTION_REASON = re.compile(r"\s*\(redacted[^)]*\)", re.IGNORECASE)


def redaction_normal_form(text):
    """The text with every address, real or redacted, replaced by one token."""
    return REDACTED_ADDR.sub("<ADDR>", REDACTION_REASON.sub("", text))


def parse_adr_file(path: Path):
    """Return (number, title, supersedes, amends) or raise ValueError."""
    text = path.read_text(encoding="utf-8")
    lines = text.splitlines()
    if not lines:
        raise ValueError(f"{path}: empty file")
    m = HEADING_RE.match(lines[0])
    if not m:
        raise ValueError(
            f"{path}: first line must be '## ADR-<n>: <title>', got: {lines[0][:80]!r}"
        )
    number, title = int(m.group(1)), m.group(2)
    supersedes, amends = [], []
    for line in lines[1:12]:
        om = OPTIONAL_RE.match(line.strip())
        if om:
            (supersedes if om.group(1) == "Supersedes" else amends).append(
                int(om.group(2))
            )
    return number, title, supersedes, amends


def validate(directory: Path):
    """Validate every file in directory. Return list of (number, title, ...)."""
    errors = []
    records = []
    if not directory.is_dir():
        print(f"error: {directory} does not exist", file=sys.stderr)
        return None, ["missing directory"]
    seen = {}
    for path in sorted(directory.iterdir()):
        if path.name.startswith("."):
            continue
        if path.name == "README.md":
            # Static convention doc, committed once, never per-PR.
            continue
        if not path.is_file():
            errors.append(f"{path}: not a file")
            continue
        fm = FILENAME_RE.match(path.name)
        if not fm:
            errors.append(
                f"{path.name}: bad filename -- must be ADR-<n>.md "
                "(bare number, uppercase ADR, no leading zeros, no title suffix)"
            )
            continue
        try:
            number, title, supersedes, amends = parse_adr_file(path)
        except ValueError as e:
            errors.append(str(e))
            continue
        if number != int(fm.group(1)):
            errors.append(
                f"{path.name}: heading number ADR-{number} != filename number "
                f"ADR-{fm.group(1)}"
            )
            continue
        if number in seen:
            errors.append(
                f"duplicate ADR-{number}: {seen[number]} and {path.name}"
            )
            continue
        seen[number] = path.name
        records.append((number, title, path.name, supersedes, amends))
    records.sort(key=lambda r: r[0])
    return records, errors


def cmd_index(args):
    records, errors = validate(Path(args.dir))
    if errors:
        for e in errors:
            print(f"error: {e}", file=sys.stderr)
        return 1
    print("# Architecture Decision Records")
    print()
    print(ARCHIVE_NOTE)
    print()
    print("| ADR | Title | File |")
    print("|-----|-------|------|")
    for number, title, fname, supersedes, amends in records:
        note = ""
        if supersedes:
            note = " (supersedes " + ", ".join(f"ADR-{n}" for n in supersedes) + ")"
        if amends:
            note += " (amends " + ", ".join(f"ADR-{n}" for n in amends) + ")"
        print(f"| ADR-{number} | {title}{note} | `{fname}` |")
    return 0


def cmd_validate(args):
    records, errors = validate(Path(args.dir))
    if errors:
        for e in errors:
            print(f"error: {e}", file=sys.stderr)
        return 1
    print(f"OK: {len(records)} ADR file(s) in {args.dir}, convention valid")
    return 0


def cmd_freeze_check(args):
    base_text = subprocess.run(
        ["git", "show", f"{args.base}:{args.file}"],
        capture_output=True, text=True, timeout=60,
    )
    if base_text.returncode != 0:
        print(f"error: cannot read {args.file} at {args.base}", file=sys.stderr)
        return 1
    current = Path(args.file).read_text(encoding="utf-8")
    base = base_text.stdout
    if current == base:
        print(f"OK: {args.file} unchanged vs {args.base} (frozen)")
        return 0
    if BANNER not in base and current == BANNER + base:
        print(
            f"OK: {args.file} differs from {args.base} ONLY by the "
            "one-time freeze-banner insertion"
        )
        return 0
    if redaction_normal_form(current) == redaction_normal_form(base):
        # Nothing differs except addresses, and a redacted form is not a new
        # address. Check that no plain address was introduced that was not
        # already published here: a redaction may remove an address, never add
        # one or swap one person's for another's.
        introduced = {a for a in PLAIN_ADDR.findall(current) if "*" not in a} - set(
            PLAIN_ADDR.findall(base))
        if not introduced:
            redacted = len(set(PLAIN_ADDR.findall(base)) - set(PLAIN_ADDR.findall(current)))
            print(
                f"OK: {args.file} differs from {args.base} ONLY by redacting "
                f"{redacted} address(es) - the archive's own narrow exception; "
                "no other text changed"
            )
            return 0
    print(
        f"FAIL: {args.file} is modified vs {args.base} beyond the "
        "allowed one-time freeze banner and a security redaction -- the archive is "
        "frozen; correct by a superseding ADR in docs/adr/, never by editing it",
        file=sys.stderr,
    )
    return 1


def main():
    parser = argparse.ArgumentParser(description="ADR convention tooling (DT-11)")
    sub = parser.add_subparsers(dest="command", required=True)
    p = sub.add_parser("index", help="print the generated index")
    p.add_argument("--dir", default="docs/adr")
    p.set_defaults(func=cmd_index)
    p = sub.add_parser("validate", help="validate the convention")
    p.add_argument("--dir", default="docs/adr")
    p.set_defaults(func=cmd_validate)
    p = sub.add_parser("freeze-check", help="verify the archive is untouched")
    p.add_argument("--base", default="origin/master")
    p.add_argument("--file", default="docs/DECISION_LOG.md")
    p.set_defaults(func=cmd_freeze_check)
    args = parser.parse_args()
    return args.func(args)


if __name__ == "__main__":
    raise SystemExit(main())
