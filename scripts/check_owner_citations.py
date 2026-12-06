#!/usr/bin/env python3
"""Fail on a comment that claims an owner decision without saying where it came from.

Why this exists
---------------
A comment in a migration or in the POS that says "owner decision" is a claim
that a named person ruled on something. If it carries no wamid and no time, a
reader cannot tell a real decision whose citation was dropped from a behaviour
somebody invented and dressed up as an instruction. Both look the same, and the
second one ships to production as if it had been approved.

What it checks
--------------
Comments only, in supabase/migrations/**.sql and pos/**.{cs,xaml}. A comment
that matches an owner-decision phrase, or that asserts an approval with no
person named ("The approved buy/renew screen (Dec 3 2026)"), passes only when
it carries a WhatsApp wamid (``wamid.HBgM...`` or a bare ``HBgM...``) **and** a
time.

A claim is a physical line of a ``--`` or ``//`` comment, or a whole ``/* */``
or ``<!-- -->`` block. A block comment is one claim: the citation must be inside
the block, and a citation on the line after the block does not count. That is
deliberate. A block is one thing a person reads as a unit, and the alternative -
judging each of its lines alone - turns a header that cites once into a pile of
findings.

Nothing else counts. A date is not a citation, with or without a source word:
"owner decision 2026-12-03 (owner WhatsApp 21:51)" cannot be looked up any more
than "owner decision 2026-12-05" can, and the first is the shape that was wrong
23 times. An abbreviated or truncated wamid is not a citation either: a pointer
that cannot be resolved is the same defect as no pointer, because it reads as
provenance and leads nowhere.

What it cannot do
-----------------
It reads comments, never statements, so it can never fail on DDL. Dollar-quoted
bodies (``$$ ... $$``) are treated as code rather than as opaque strings, so the
comments inside a function body are checked too; the cost is that a ``--``
inside a dollar-quoted *string constant* is read as a comment. That can only
produce a false failure, never a false pass, and the pragma below clears it.

Escapes, both visible in the diff
---------------------------------
``owner-cite: ignore``  anywhere in the comment skips it (a genuine false
                        positive, e.g. "an owner approved" meaning a merchant's
                        owner).
Negated or still-open phrasing ("not an owner decision", "still an owner
decision", "requires an owner decision") is not a claim that a decision was
made, so it does not fail. The exemption is judged per clause, not per comment:
a comment that says one thing is pending and another thing was decided still
needs a citation for the decided one.

Ratchet
-------
With ``--baseline PATH`` (default: scripts/owner-citations-baseline.txt when it
exists) lines already uncited on master are known and do not fail the build;
anything new does. Entries are keyed by file plus a hash of the comment text, so
moving a line does not break the baseline and editing it re-opens the finding.

The baseline may only ever shrink. ``--ceiling N`` is the pinned number of
entries the file is allowed to hold, and ``--base-ref REF`` is the target
branch: the run fails if the file holds more entries than the ceiling, or more
than the target branch holds. Raising the ceiling is a deliberate edit in
``.github/workflows/ci.yml`` with the reason beside it, never something a pull
request can do by growing the file.

``--write-baseline`` regenerates the file and refuses to exceed the ceiling;
``--no-baseline`` checks every comment.

Exit codes: 0 clean, 1 violations, 2 usage or baseline-integrity error.
"""

from __future__ import annotations

import argparse
import hashlib
import io
import os
from collections import Counter
import re
import subprocess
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
    """Does this comment assert an owner attribution?"""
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

# A real wamid is 76 characters of base64: the literal ``wamid.``, then a
# payload that begins ``HBgM`` and runs on. The length floor is what makes an
# abbreviation fail. ``wamid ...QUNBNTMyOUIw...`` carries the tail of a real id
# and none of its head, cannot be resolved by anyone, and is the same defect as
# a citation that was dropped.
# The shortest id this record holds has 56 characters of payload after
# ``wamid.`` and the longest 72, so the floor is set at the short end: an id
# below it is an abbreviation, not a short message. Both branches use the same
# floor, because a bare ``HBgM`` token is the same 76-character id with its
# prefix trimmed by whoever pasted it.
WAMID_RE = re.compile(
    r"(?<![A-Za-z0-9+/])wamid\.HBgM[A-Za-z0-9+/]{52,}={0,2}(?![A-Za-z0-9+/=])"
    r"|(?<![A-Za-z0-9+/])HBgM[A-Za-z0-9+/]{52,}={0,2}(?![A-Za-z0-9+/=])"
)

# A record reference is the public-safe form: the observation record id and the
# message time. It is the citation the corrections document uses, because a
# public repository should not carry the message id, and a gate that refuses
# what the policy permits gets disabled by the first person it blocks.
RECORD_RE = re.compile(
    r"\brecord\s+`?([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})`?",
    re.IGNORECASE,
)
TIME_RE = re.compile(r"\b\d{1,2}:\d{2}(?::\d{2})?\b")
ELLIPSIS = ("\u2026", "...")


def wamid_hits(text):
    """Full wamid tokens in text, with an ellipsis on either side ruled out.

    A token that is followed by an ellipsis was truncated by the person who
    wrote it, whatever its length looks like, so it is not a pointer.
    """
    out = []
    for m in WAMID_RE.finditer(text):
        start, end = m.span()
        before = text[max(0, start - 3):start]
        after = text[end:end + 3]
        if any(before.endswith(e) for e in ELLIPSIS):
            continue
        if any(after.startswith(e) for e in ELLIPSIS):
            continue
        out.append(m.group(0))
    return out


# --- comment extraction ----------------------------------------------------

SQL_SUFFIXES = (".sql",)
CS_SUFFIXES = (".cs", ".xaml")

# A clause is what an exemption is judged against: a sentence, or a piece of one
# split on a semicolon, or a line of a block comment.
CLAUSE_SPLIT_RE = re.compile(r"(?<=[.;!?])\s+|\n")


def clauses(text):
    return [c for c in CLAUSE_SPLIT_RE.split(text) if c and c.strip()]


def needs_citation(text):
    """Does this comment carry an affirmative owner claim that is not exempt?

    The exemption is per clause. A comment that says "the refund rule is still
    pending; the fee was waived by the owner" claims a decision in its second
    half, and the first half being open does not excuse the second.
    """
    for clause in clauses(text):
        if not claims(clause):
            continue
        # Remove the exempt assertion and judge what is left. Skipping the
        # whole clause lets "the refund is pending approval and the owner
        # approved the waiver" through on the strength of its first half.
        residue = clause
        for r in EXEMPT_RES:
            residue = r.sub(" ", residue)
        if claims(residue):
            return True
    return False


def sql_comment_map(text):
    """Return {lineno: [comment text, ...]} for one SQL file."""
    chars = list(text)
    out = {}
    n = len(text)
    i = 0
    dollar = None  # open $tag$ delimiter, e.g. "$$" or "$q$"

    def record_line(start, end):
        chunk = text[start:end]
        ln = text.count("\n", 0, start) + 1
        out.setdefault(ln, []).append(chunk)

    def record_block(start, end):
        # A block comment is one claim. It is recorded once, at its first line,
        # with its whole text, so a citation anywhere inside it covers it and a
        # citation after it does not.
        chunk = text[start:end]
        ln = text.count("\n", 0, start) + 1
        out.setdefault(ln, []).append(chunk)

    while i < n:
        c = text[i]
        if c == "\n":
            i += 1
            continue
        # line comment
        if text.startswith("--", i):
            j = text.find("\n", i)
            if j < 0:
                j = n
            record_line(i + 2, j)
            i = j
            continue
        # block comment
        if text.startswith("/*", i):
            j = text.find("*/", i + 2)
            j = n if j < 0 else j
            record_block(i + 2, j)
            i = j + 2
            continue
        # single-quoted string (opaque). An apostrophe with no closing quote -
        # inside a dollar-quoted body, say - must not consume the rest of the
        # file: that would swallow every comment below it and the gate would go
        # quiet rather than loud. An unterminated quote is treated as an
        # ordinary character.
        if c == "'":
            j = i + 1
            closed = False
            while j < n:
                if text[j] == "'":
                    if j + 1 < n and text[j + 1] == "'":
                        j += 2
                        continue
                    j += 1
                    closed = True
                    break
                j += 1
            i = j if closed else i + 1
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


def cs_comment_map(text, is_xaml=False):
    """Return {lineno: [comment text, ...]} for one C# or XAML file.

    XAML has no backslash escapes in attributes, so a backslash is ordinary
    text there and the matching quote closes the attribute. Treating it as an
    escape swallows the closing quote and the comment after it.
    """
    out = {}
    n = len(text)
    i = 0

    def record_line(start, end):
        chunk = text[start:end]
        ln = text.count("\n", 0, start) + 1
        out.setdefault(ln, []).append(chunk)

    def record_block(start, end):
        chunk = text[start:end]
        ln = text.count("\n", 0, start) + 1
        out.setdefault(ln, []).append(chunk)

    while i < n:
        if text.startswith("<!--", i):
            j = text.find("-->", i + 4)
            j = n if j < 0 else j
            record_block(i + 4, j)
            i = j + 3
            continue
        if text.startswith("//", i):
            j = text.find("\n", i)
            if j < 0:
                j = n
            record_line(i + 2, j)
            i = j
            continue
        if text.startswith("/*", i):
            j = text.find("*/", i + 2)
            j = n if j < 0 else j
            record_block(i + 2, j)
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
                if text[j] == "\\" and not is_xaml:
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
    return cs_comment_map(text, is_xaml=path.endswith(".xaml"))


def line_key(path, comment_text):
    norm = " ".join(comment_text.split()).lower()
    return path.replace(os.sep, "/"), hashlib.sha1(norm.encode()).hexdigest()[:12]


def cited(comment_text):
    """A full wamid AND a time, in the same claim.

    The wamid is the precise pointer. The time is the floor under it, because a
    wamid is 76 characters of base64 that a person copies by eye, and the record
    shows two of the eleven citations in this repository are wrong by exactly one
    character. A citation should fail soft:

      * right time, wrong wamid  - a bad pointer; the message can still be found.
      * wrong wamid, no time     - a dead end that reads like provenance.

    So a wamid alone is not enough. Neither is a date and a source word
    ("owner decision 2026-12-03 (owner WhatsApp 21:51)"): that cannot be looked
    up at all. Neither is an abbreviated wamid, for the same reason.
    """
    if not TIME_RE.search(comment_text):
        return False
    return bool(wamid_hits(comment_text) or RECORD_RE.search(comment_text))


def scan(paths, root, baseline, show_pass=False):
    violations = []
    checked = 0
    for path in paths:
        rel = os.path.relpath(path, root).replace(os.sep, "/")
        for lineno, chunks in sorted(comment_map(path).items()):
            for chunk in chunks:
                if not chunk.strip():
                    continue
                if PRAGMA_RE.search(chunk):
                    continue
                if not needs_citation(chunk):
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


def parse_baseline(fh):
    """Return Counter of (path, hash) -> how many live lines that entry covers."""
    counts = Counter()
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


def load_baseline(path):
    if not path or not os.path.exists(path):
        return Counter()
    with open(path, "r", encoding="utf-8") as fh:
        return parse_baseline(fh)


def baseline_at_ref(root, ref, rel_path):
    """The baseline file as the target branch holds it.

    Returns ``(ref_ok, counter)``. ``ref_ok`` is False when the ref itself
    cannot be resolved, which is the case that has to fail closed: a run that
    cannot see the target branch cannot tell whether the baseline grew.
    ``counter`` is None when the ref resolves but holds no baseline file, which
    is the installation case - the target branch has nothing to grow from, so
    only the ceiling applies.

    Read from git rather than from the checkout, because the checkout is the
    candidate: counting the candidate against itself is how a baseline grows
    into a check that can be satisfied by editing its own expectation.
    """
    try:
        res = subprocess.run(
            ["git", "-C", root, "rev-parse", "--verify", "--quiet", ref],
            capture_output=True, text=True, timeout=60,
        )
    except Exception:
        return False, None
    if res.returncode != 0 or not res.stdout.strip():
        return False, None
    try:
        exists = subprocess.run(
            ["git", "-C", root, "cat-file", "-e", f"{ref}:{rel_path}"],
            capture_output=True, text=True, timeout=60,
        )
    except Exception:
        return False, None
    if exists.returncode != 0:
        # The ref resolves and the path does not exist on it: the target branch
        # genuinely has no baseline, which is the installation case. A ref that
        # resolves but whose baseline cannot be read is a different thing, and
        # the caller has to see it as a failure rather than as an installation.
        return True, None
    try:
        res = subprocess.run(
            ["git", "-C", root, "show", f"{ref}:{rel_path}"],
            capture_output=True, text=True, timeout=60,
        )
    except Exception:
        return False, None
    if res.returncode != 0:
        return False, None
    return True, parse_baseline(io.StringIO(res.stdout))


def safe_excerpt(text):
    """An excerpt with any message id cut out of it.

    The baseline is committed to a public repository. A fragment of an id
    beside its timestamp is the same disclosure as the id, only harder to
    notice, so the excerpt stops at the first id-shaped token.
    """
    for token in ("wamid", "HBgM"):
        at = text.find(token)
        if at >= 0:
            text = text[:at].rstrip(" ,;:-") + " [id]"
    text = RECORD_RE.sub("[record]", text)
    return text


def write_baseline(path, root, paths):
    rows = Counter()
    first_line = {}
    for p in paths:
        rel = os.path.relpath(p, root).replace(os.sep, "/")
        for lineno, chunks in sorted(comment_map(p).items()):
            for chunk in chunks:
                if PRAGMA_RE.search(chunk) or not needs_citation(chunk) or cited(chunk):
                    continue
                key = line_key(rel, chunk)
                rows[key] += 1
                first_line.setdefault(key, (lineno, safe_excerpt(" ".join(chunk.split())[:90])))
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    with open(path, "w", encoding="utf-8") as fh:
        fh.write("# Owner-decision comment lines already uncited on master.\n")
        fh.write("# path <TAB> sha1(comment text)[:12] <TAB> count <TAB> line and excerpt when recorded\n")
        fh.write("# Regenerate with --write-baseline. Drop an entry when the line is fixed;\n")
        fh.write("# a fixed line whose entry stays is reported as stale, not as a failure.\n")
        fh.write("# This list only ever shrinks. See --ceiling in scripts/check_owner_citations.py.\n")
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
    ap.add_argument("--ceiling", type=int, default=None,
                    help="the most entries the baseline file may hold (pinned in ci.yml)")
    ap.add_argument("--base-ref", default=None,
                    help="target branch ref; the baseline may not hold more entries than it does")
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
        if args.ceiling is not None and count > args.ceiling:
            print(f"error: {count} entries is above the pinned ceiling of {args.ceiling}. "
                  f"The baseline only shrinks; if this is a deliberate installation "
                  f"correction, raise OWNER_CITATIONS_BASELINE_CEILING in "
                  f".github/workflows/ci.yml in the same commit and say why.",
                  file=sys.stderr)
            return 2
        return 0

    baseline = load_baseline(baseline_path)
    loaded = Counter(baseline)
    current_entries = sum(loaded.values())

    # The ratchet, before any scanning: a baseline that grew is a check that
    # bought itself room, whatever the comments underneath it look like.
    if args.ceiling is not None and current_entries > args.ceiling:
        print(f"error: the baseline holds {current_entries} entries and the pinned "
              f"ceiling is {args.ceiling}. It may only shrink. If this is a deliberate "
              f"installation correction, raise OWNER_CITATIONS_BASELINE_CEILING in "
              f".github/workflows/ci.yml in the same commit, with the reason beside it.",
              file=sys.stderr)
        return 2

    if args.base_ref:
        rel_baseline = (os.path.relpath(baseline_path, root).replace(os.sep, "/")
                        if baseline_path else "scripts/owner-citations-baseline.txt")
        ref_ok, base = baseline_at_ref(root, args.base_ref, rel_baseline)
        if not ref_ok:
            print(f"error: could not resolve {args.base_ref}, so this run cannot tell "
                  f"whether the baseline grew. Fetch the target branch (fetch-depth: 0) "
                  f"or pass a ref that exists. Failing closed.", file=sys.stderr)
            return 2
        if base is None:
            print(f"note: {args.base_ref} holds no {rel_baseline}; this is the "
                  f"installation base, so only the ceiling applies ({current_entries} entries here)")
        else:
            base_entries = sum(base.values())
            print(f"baseline at {args.base_ref}: {base_entries} entries; here: {current_entries}")
            # Compare the keys, not the totals. A total cannot see a
            # substitution: remove one entry, add another, and the count is
            # unchanged while a new uncited claim has bought itself an
            # exemption. An aggregate that hides a change in composition is the
            # same defect as a report that counts only what it found.
            grew = sorted((k, v) for k, v in loaded.items() if v > base.get(k, 0))
            if grew:
                print(f"error: {len(grew)} baseline entr{'y' if len(grew) == 1 else 'ies'} "
                      f"{'is' if len(grew) == 1 else 'are'} new or increased against "
                      f"{args.base_ref}. The list only shrinks, and a substitution is not a "
                      f"shrink: cite the line, or drop the claim.", file=sys.stderr)
                for (bpath, bhash), n in grew[:10]:
                    print(f"    {bpath} {bhash}: {n} here, {base.get((bpath, bhash), 0)} there",
                          file=sys.stderr)
                return 2

    violations, checked = scan(targets, root, baseline, args.verbose)

    print(f"scanned {len(targets)} files under {', '.join(args.paths)}")
    print(f"owner-decision comment claims: {checked}; uncited and not in the baseline: {len(violations)}")
    if baseline_path:
        print(f"baseline: {os.path.relpath(baseline_path, root)} ({current_entries} entries)")
        stale = sum(n for n in baseline.values() if n > 0)
        if stale:
            print(f"note: {stale} baseline entries no longer match a live line; drop them when convenient")
    if violations:
        print("")
        for rel, lineno, text in violations:
            print(f"{rel}:{lineno}: owner-decision or approval claim with no wamid")
            print(f"    {text}")
        print("")
        print("Add the wamid of the message that decided it AND the time, in this comment.")
        print("The wamid is the pointer; the time is what lets a reader find the message")
        print("when the pointer is one character off. A date and a source word are not enough,")
        print("and an abbreviated wamid is not a pointer.")
        print("If the line is not a claim that the owner decided or approved anything, reword")
        print("it or add \"owner-cite: ignore\".")
        return 1
    print("ok: every owner-decision comment carries a citation")
    return 0


if __name__ == "__main__":
    sys.exit(main())
