#!/usr/bin/env python3
"""Fail on a comment that claims an owner decision without saying where it came from.

Why this exists
---------------
A comment in a migration or in the POS that says "owner decision" is a claim
that a named person ruled on something. If it carries no wamid and no dated
source, a reader cannot tell a real decision whose citation was dropped from a
behaviour somebody invented and dressed up as an instruction. Both look the
same, and the second one ships to production as if it had been approved.

What it checks
--------------
Comments only, in supabase/migrations/**.sql and pos/**.{cs,xaml}. A comment
line that matches an owner-decision phrase, or that asserts an approval with no
person named ("The approved buy/renew screen (Dec 3 2026)"), passes only when
the same line carries a WhatsApp wamid (``wamid.HBgM...`` or a bare ``HBgM...``).

Nothing else counts. A date is not a citation, with or without a source word:
"owner decision 2026-12-03 (owner WhatsApp 21:51)" cannot be looked up any more
than "owner decision 2026-12-05" can, and the first is the shape that was wrong
23 times.

What it cannot do
-----------------
It reads comments, never statements, so it can never fail on DDL. Dollar-quoted
bodies (``$$ ... $$``) are treated as code rather than as opaque strings, so the
comments inside a function body are checked too; the cost is that a ``--``
inside a dollar-quoted *string constant* is read as a comment. That can only
produce a false failure, never a false pass, and the pragma below clears it.

Escapes, both visible in the diff
---------------------------------
``owner-cite: ignore``  anywhere on the line skips it (a genuine false positive,
                        e.g. "an owner approved" meaning a merchant's owner).
Negated or still-open phrasing ("not an owner decision", "still an owner
decision", "requires an owner decision") is not a claim that a decision was
made, so it does not fail.

Ratchet
-------
With ``--baseline PATH`` (default: scripts/owner-citations-baseline.txt when it
exists) lines already uncited on master are known and do not fail the build;
anything new does. Entries are keyed by file plus a hash of the line's text, so
moving a line does not break the baseline and editing it re-opens the finding.
``--write-baseline`` regenerates it; ``--no-baseline`` checks every line.

Exit codes: 0 clean, 1 violations, 2 usage error.
"""

from __future__ import annotations

import argparse
import hashlib
import os
from collections import Counter
import re
import sys

# --- what counts as an owner-decision claim -------------------------------

PHRASES = [
    r"\bowner'?s?\s+decisions?\b",
    r"\bowner'?s?\s+rulings?\b",
    r"\bowner'?s?\s+call\b",
    r"\bowner'?s?\s+approval\b",
    r"\bowner'?s?\s+instructions?\b",
    r"\bowner\s+(?:has\s+|had\s+)?approved\b",
    r"\bapproved\s+by\s+(?:the\s+)?owner\b",
    r"\bowner\s+(?:decided|ruled|confirmed|said|asked|requested|wants|wanted|instructed|directed|chose|agreed)\b",
    r"\bper\s+the\s+owner\b",
    r"\bhe\s+approved\b",
    r"\bowner-approved\b",
    # The fourth class: an approval asserted with no person named at all.
    # "The approved buy/renew screen (Dec 3 2026)" never says owner, and is the
    # same defect: a reader cannot find who approved it or where it was said.
    r"\bapproved\s+(?:mock-?ups?|designs?|screens?|dialogs?|layouts?|copy|wording|flows?|looks?|panels?|prompts?|versions?)\b",
    r"\bthe\s+approved\s+\w+",
    r"\b(?:mock-?ups?|designs?|screens?|dialogs?|layouts?|flows?),?\s+approved\b",
    r"\bapproved\s+(?:on\s+)?(?:20\d{2}-\d{2}-\d{2}|\d{1,2}\s+(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)"
    r"|(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\.?\s+\d{1,2})\b",
]
PHRASE_RE = re.compile("|".join(PHRASES), re.IGNORECASE)

# The structural rule, which is the one that survives: a line that names the
# owner and carries a date is claiming an attribution whether or not it uses any
# of the words above. A word list is a thing people learn to avoid; a structural
# rule is not. This is how 749:2202 read as cited - "Q2 (owner 2026-12-05
# 12:19:44," with the broken wamid two lines below it.
OWNER_WORD_RE = re.compile(r"\bowner'?s?\b", re.IGNORECASE)
DATE_ANY_RE = re.compile(
    r"\b20\d{2}-\d{2}-\d{2}\b"
    r"|\b\d{1,2}\s+(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\.?,?\s+20\d{2}\b"
    r"|\b(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\.?\s+\d{1,2},?\s+20\d{2}\b",
    re.IGNORECASE,
)


def claims(text):
    """Does this comment line assert an owner attribution?"""
    if PHRASE_RE.search(text):
        return True
    return bool(OWNER_WORD_RE.search(text) and DATE_ANY_RE.search(text))

# A claim that no decision was made, or that one is still owed, is the opposite
# of the defect this check is for.
EXEMPT_RES = [
    re.compile(r"\b(?:not|no|never|isn'?t|is\s+not|wasn'?t|was\s+not)\s+(?:an?\s+)?(?:the\s+)?owner'?s?\s+"
               r"(?:decision|ruling|call|approval)\b", re.IGNORECASE),
    re.compile(r"\b(?:still|pending|awaiting|open|owed)\b[^.;]{0,24}\bowner'?s?\s+"
               r"(?:decision|ruling|call|approval)\b", re.IGNORECASE),
    re.compile(r"\bowner'?s?\s+(?:decision|ruling|approval)\s+(?:is\s+|was\s+)?"
               r"(?:pending|still\s+(?:pending|open|owed)|required|needed|not\s+yet)\b", re.IGNORECASE),
    re.compile(r"\b(?:requires?|needs?|needing|await(?:s|ing)?|pending)\s+(?:an?\s+)?(?:the\s+)?owner'?s?\s+"
               r"(?:decision|ruling|approval)\b", re.IGNORECASE),
    # An approval said to be absent, refused or still owed is not a claim that
    # one happened.
    re.compile(r"\b(?:not|never|isn'?t|wasn'?t|is\s+not|was\s+not)\s+(?:been\s+)?approved\b", re.IGNORECASE),
    re.compile(r"\bapproved\s+(?:is\s+|was\s+)?(?:pending|not\s+yet|never)\b", re.IGNORECASE),
    # "is being confirmed with him", "to be confirmed" - the decision is open.
    re.compile(r"\bowner'?s?\s+(?:decision|ruling|call|approval)\b[^.;]{0,40}"
               r"\b(?:being\s+confirmed|to\s+be\s+confirmed|not\s+yet\s+(?:made|decided|confirmed))\b", re.IGNORECASE),
]
PRAGMA_RE = re.compile(r"owner-cite:\s*ignore", re.IGNORECASE)

# --- what counts as a citation --------------------------------------------

WAMID_RE = re.compile(r"wamid\.[A-Za-z0-9+/=]{8,}|\bHBgM[A-Za-z0-9+/=]{8,}")
TIME_RE = re.compile(r"\b\d{1,2}:\d{2}(?::\d{2})?\b")

# --- comment extraction ----------------------------------------------------

SQL_SUFFIXES = (".sql",)
CS_SUFFIXES = (".cs", ".xaml")


def _blank(chars, i, n):
    for k in range(i, min(i + n, len(chars))):
        chars[k] = " "


def sql_comment_map(text):
    """Return {lineno: [comment text, ...]} for one SQL file."""
    chars = list(text)
    out = {}
    n = len(text)
    i = 0
    line = 1
    dollar = None  # open $tag$ delimiter, e.g. "$$" or "$q$"

    def record(start, end):
        chunk = text[start:end]
        ln = text.count("\n", 0, start) + 1
        out.setdefault(ln, []).append(chunk)
        # a comment can itself span lines
        extra = chunk.count("\n")
        if extra:
            parts = chunk.split("\n")
            for k, part in enumerate(parts[1:], start=1):
                out.setdefault(ln + k, []).append(part)

    while i < n:
        c = text[i]
        if c == "\n":
            line += 1
            i += 1
            continue
        # line comment
        if text.startswith("--", i):
            j = text.find("\n", i)
            if j < 0:
                j = n
            record(i + 2, j)
            i = j
            continue
        # block comment
        if text.startswith("/*", i):
            j = text.find("*/", i + 2)
            j = n if j < 0 else j
            record(i + 2, j)
            i = j + 2
            continue
        # single-quoted string (opaque)
        if c == "'":
            j = i + 1
            while j < n:
                if text[j] == "'":
                    if j + 1 < n and text[j + 1] == "'":
                        j += 2
                        continue
                    j += 1
                    break
                j += 1
            i = j
            continue
        # double-quoted identifier (opaque)
        if c == '"':
            j = i + 1
            while j < n:
                if text[j] == '"':
                    if j + 1 < n and text[j + 1] == '"':
                        j += 2
                        continue
                    j += 1
                    break
                j += 1
            i = j
            continue
        # dollar quote delimiters: transparent, so comments inside bodies count
        if c == "$":
            m = re.match(r"\$[A-Za-z_][A-Za-z0-9_]*\$|\$\$", text[i:])
            if m:
                tag = m.group(0)
                if dollar is None:
                    dollar = tag
                elif tag == dollar:
                    dollar = None
                i += len(tag)
                continue
        i += 1
    return out


def cs_comment_map(text):
    """Return {lineno: [comment text, ...]} for one C# or XAML file."""
    out = {}
    n = len(text)
    i = 0

    def record(start, end):
        chunk = text[start:end]
        ln = text.count("\n", 0, start) + 1
        out.setdefault(ln, []).append(chunk)
        if "\n" in chunk:
            for k, part in enumerate(chunk.split("\n")[1:], start=1):
                out.setdefault(ln + k, []).append(part)

    while i < n:
        if text.startswith("<!--", i):
            j = text.find("-->", i + 4)
            j = n if j < 0 else j
            record(i + 4, j)
            i = j + 3
            continue
        if text.startswith("//", i):
            j = text.find("\n", i)
            if j < 0:
                j = n
            record(i + 2, j)
            i = j
            continue
        if text.startswith("/*", i):
            j = text.find("*/", i + 2)
            j = n if j < 0 else j
            record(i + 2, j)
            i = j + 2
            continue
        c = text[i]
        if c == "@" and i + 1 < n and text[i + 1] == '"':
            j = i + 2
            while j < n:
                if text[j] == '"':
                    if j + 1 < n and text[j + 1] == '"':
                        j += 2
                        continue
                    j += 1
                    break
                j += 1
            i = j
            continue
        if c == '"' or c == "'":
            q = c
            j = i + 1
            while j < n:
                if text[j] == "\\":
                    j += 2
                    continue
                if text[j] == q:
                    j += 1
                    break
                if text[j] == "\n" and q == "'":
                    break
                j += 1
            i = j
            continue
        i += 1
    return out


def iter_files(root):
    for base, dirs, files in os.walk(root):
        dirs[:] = [d for d in dirs if d not in (".git", "bin", "obj", "node_modules")]
        for name in files:
            if name.endswith(SQL_SUFFIXES) or name.endswith(CS_SUFFIXES):
                yield os.path.join(base, name)


def is_comment_file(path):
    return path.endswith(SQL_SUFFIXES + CS_SUFFIXES)


def comment_map(path):
    with open(path, "r", encoding="utf-8", errors="replace") as fh:
        text = fh.read()
    if path.endswith(SQL_SUFFIXES):
        return sql_comment_map(text)
    return cs_comment_map(text)


def line_key(path, comment_text):
    norm = " ".join(comment_text.split()).lower()
    return path.replace(os.sep, "/"), hashlib.sha1(norm.encode()).hexdigest()[:12]


def cited(comment_text):
    """A wamid AND a time, on the same line.

    The wamid is the precise pointer. The time is the floor under it, because a
    wamid is 76 characters of base64 that a person copies by eye, and the record
    shows two of the eleven citations in this repository are wrong by exactly one
    character. A citation should fail soft:

      * right time, wrong wamid  - a bad pointer; the message can still be found.
      * wrong wamid, no time     - a dead end that reads like provenance.

    So a wamid alone is not enough. Neither is a date and a source word
    ("owner decision 2026-12-03 (owner WhatsApp 21:51)"): that cannot be looked
    up at all.
    """
    return bool(WAMID_RE.search(comment_text) and TIME_RE.search(comment_text))


def scan(paths, root, baseline, show_pass=False):
    violations = []
    checked = 0
    for path in paths:
        rel = os.path.relpath(path, root).replace(os.sep, "/")
        for lineno, chunks in sorted(comment_map(path).items()):
            for chunk in chunks:
                if not chunk.strip():
                    continue
                if not claims(chunk):
                    continue
                if PRAGMA_RE.search(chunk):
                    continue
                if any(r.search(chunk) for r in EXEMPT_RES):
                    continue
                checked += 1
                if cited(chunk):
                    if show_pass:
                        print(f"  pass  {rel}:{lineno}: {' '.join(chunk.split())[:110]}")
                    continue
                key = line_key(rel, chunk)
                if baseline.get(key, 0) > 0:
                    baseline[key] -= 1
                    continue
                violations.append((rel, lineno, " ".join(chunk.split())[:160]))
    return violations, checked


def load_baseline(path):
    """Return Counter of (path, hash) -> how many live lines that entry covers."""
    counts = Counter()
    if not path or not os.path.exists(path):
        return counts
    with open(path, "r", encoding="utf-8") as fh:
        for raw in fh:
            raw = raw.rstrip("\n")
            if not raw.strip() or raw.lstrip().startswith("#"):
                continue
            parts = raw.split("\t")
            if len(parts) < 2:
                continue
            n = 1
            if len(parts) >= 3 and parts[2].isdigit():
                n = int(parts[2])
            counts[(parts[0], parts[1])] += n
    return counts


def write_baseline(path, root, paths):
    rows = Counter()
    first_line = {}
    for p in paths:
        rel = os.path.relpath(p, root).replace(os.sep, "/")
        for lineno, chunks in sorted(comment_map(p).items()):
            for chunk in chunks:
                if not claims(chunk) or PRAGMA_RE.search(chunk):
                    continue
                if any(r.search(chunk) for r in EXEMPT_RES) or cited(chunk):
                    continue
                key = line_key(rel, chunk)
                rows[key] += 1
                first_line.setdefault(key, (lineno, " ".join(chunk.split())[:90]))
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    with open(path, "w", encoding="utf-8") as fh:
        fh.write("# Owner-decision comment lines already uncited on master.\n")
        fh.write("# path <TAB> sha1(comment text)[:12] <TAB> count <TAB> line and excerpt when recorded\n")
        fh.write("# Regenerate with --write-baseline. Drop an entry when the line is fixed;\n")
        fh.write("# a fixed line whose entry stays is reported as stale, not as a failure.\n")
        for key in sorted(rows):
            ln, ex = first_line[key]
            fh.write(f"{key[0]}\t{key[1]}\t{rows[key]}\t{ln}: {ex}\n")
    return sum(rows.values())


def main(argv=None):
    ap = argparse.ArgumentParser(description="Owner-decision comments must carry a citation.")
    ap.add_argument("--root", default=".", help="repository root (default: .)")
    ap.add_argument("--paths", nargs="*", default=["supabase/migrations", "pos"],
                    help="directories or files to scan")
    ap.add_argument("--baseline", default=None, help="baseline file of known uncited lines")
    ap.add_argument("--no-baseline", action="store_true", help="ignore the baseline")
    ap.add_argument("--write-baseline", action="store_true", help="record current uncited lines")
    ap.add_argument("--verbose", action="store_true", help="also print every phrase line that passed")
    args = ap.parse_args(argv)

    root = os.path.abspath(args.root)
    targets = []
    for p in args.paths:
        full = p if os.path.isabs(p) else os.path.join(root, p)
        if os.path.isdir(full):
            targets.extend(sorted(iter_files(full)))
        elif os.path.isfile(full) and is_comment_file(full):
            targets.append(full)
        elif not os.path.exists(full):
            print(f"warning: nothing at {p}", file=sys.stderr)

    baseline_path = None
    if not args.no_baseline:
        baseline_path = args.baseline or os.path.join(root, "scripts", "owner-citations-baseline.txt")
        if not os.path.exists(baseline_path):
            baseline_path = None

    if args.write_baseline:
        if not baseline_path:
            baseline_path = args.baseline or os.path.join(root, "scripts", "owner-citations-baseline.txt")
        count = write_baseline(baseline_path, root, targets)
        print(f"wrote {count} baseline entries to {os.path.relpath(baseline_path, root)}")
        return 0

    baseline = load_baseline(baseline_path)
    loaded = Counter(baseline)
    violations, checked = scan(targets, root, baseline, args.verbose)

    print(f"scanned {len(targets)} files under {', '.join(args.paths)}")
    print(f"owner-decision comment lines: {checked}; uncited and not in the baseline: {len(violations)}")
    if baseline_path:
        print(f"baseline: {os.path.relpath(baseline_path, root)} ({sum(loaded.values())} entries)")
        stale = sum(n for n in baseline.values() if n > 0)
        if stale:
            print(f"note: {stale} baseline entries no longer match a live line; drop them when convenient")
    if violations:
        print("")
        for rel, lineno, text in violations:
            print(f"{rel}:{lineno}: owner-decision or approval claim with no wamid")
            print(f"    {text}")
        print("")
        print("Add the wamid of the message that decided it AND the time, both on this line.")
        print("The wamid is the pointer; the time is what lets a reader find the message")
        print("when the pointer is one character off. A date and a source word are not enough.")
        print("If the line is not a claim that the owner decided or approved anything, reword")
        print("it or add \"owner-cite: ignore\".")
        return 1
    print("ok: every owner-decision comment carries a citation")
    return 0


if __name__ == "__main__":
    sys.exit(main())
