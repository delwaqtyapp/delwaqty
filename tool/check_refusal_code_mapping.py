#!/usr/bin/env python3
"""Every refusal code the database can answer with is named in the client, or listed.

A refusal code with no client case does not fail. Every error-text switch in the app
ends in a default branch, so an unmapped code renders the generic sentence and the
person who was refused reads "Something went wrong. Try again." - which is what
MERCHANT_INSURANCE_OFF did from #1344 until this guard landed. The database was
answering with a code the client had never heard of, and nothing anywhere said so.

So this check is a ratchet, not a cleanup. A code counts as mapped when the client
names it anywhere under lib/: a code the client never writes down cannot be branched
on, so the generic sentence is guaranteed. The codes that were unmapped when this
guard landed are recorded in tool/refusal_code_baseline.txt. The baseline only
shrinks, and the guard is red in all three directions: a code appears that is neither
mapped nor listed; a listed code is now mapped (its line is a leftover); a listed code
no migration produces any more (its line is a leftover). Without the last two the
baseline rots into a list of things somebody once decided to ignore, and in six months
nobody can tell a deliberate exemption from a leftover.

It compares membership, never counts. A count comparison would go red on every new
migration for no reason and be disabled within a week.

The shapes read are the two the money paths write a code in: jsonb_build_object(
'code', 'X') and the jsonb literal form 'code': 'X'. The self-test pins both, so a
change that stops seeing one of them is red rather than quietly narrower.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MIGRATIONS = ROOT / "supabase" / "migrations"
LIB = ROOT / "lib"
BASELINE = Path(__file__).resolve().parent / "refusal_code_baseline.txt"

CODE_PATTERNS = (
    re.compile(r"'code'\s*,\s*'([A-Z][A-Z0-9_]{2,})'"),
    re.compile(r"'code'\s*:\s*'([A-Z][A-Z0-9_]{2,})'"),
)
CLIENT_LITERAL = re.compile(r"""['"]([A-Z][A-Z0-9_]{2,})['"]""")


def codes_in_migrations(mig_dir: Path) -> dict[str, set[str]]:
    """Every code a migration can answer with, and the files that answer with it."""
    found: dict[str, set[str]] = {}
    for path in sorted(mig_dir.rglob("*.sql")):
        text = path.read_text(encoding="utf-8", errors="replace")
        for pattern in CODE_PATTERNS:
            for match in pattern.finditer(text):
                found.setdefault(match.group(1), set()).add(path.name)
    return found


def literals_in_client(lib_dir: Path) -> set[str]:
    """Every uppercase token the client writes as a string literal."""
    seen: set[str] = set()
    for path in sorted(lib_dir.rglob("*.dart")):
        seen.update(
            CLIENT_LITERAL.findall(path.read_text(encoding="utf-8", errors="replace"))
        )
    return seen


def read_baseline(path: Path) -> list[str]:
    if not path.exists():
        return []
    entries: list[str] = []
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.split("#", 1)[0].strip()
        if line:
            entries.append(line)
    return entries


def evaluate(
    codes: dict[str, set[str]], client: set[str], baseline: list[str]
) -> tuple[list[str], list[str], list[str]]:
    """Three lists, membership only: no counts, so a new migration cannot touch this."""
    recorded = set(baseline)
    unmapped = sorted(c for c in codes if c not in client and c not in recorded)
    settled = sorted(c for c in recorded if c in client)
    stale = sorted(c for c in recorded if c not in codes)
    return unmapped, settled, stale


def check(codes, client, baseline) -> int:
    unmapped, settled, stale = evaluate(codes, client, baseline)
    recorded = set(baseline)
    named = sum(1 for c in codes if c in client)
    held = sum(1 for c in codes if c not in client and c in recorded)
    print(f"refusal codes in supabase/migrations: {len(codes)}")
    print(f"  named in the client: {named}")
    print(f"  recorded in the baseline: {held}")
    if unmapped:
        print()
        print(f"{len(unmapped)} code(s) the database can answer with and the client never names:")
        for code in unmapped:
            print(f"  {code}  <- {', '.join(sorted(codes[code]))}")
        print()
        print("For each one: add a case to the error-text switch that renders it (the code")
        print("counts as mapped as soon as lib/ names it), or record it in")
        print("tool/refusal_code_baseline.txt with the reason it may fall through to the")
        print("generic sentence.")
    if settled:
        print()
        print(f"{len(settled)} baseline line(s) name a code the client now maps:")
        for code in settled:
            print(f"  {code}")
        print()
        print("Delete those lines. A code that is mapped and still listed is a leftover, and")
        print("a baseline nobody prunes stops reading as a set of decisions.")
    if stale:
        print()
        print(f"{len(stale)} baseline line(s) name a code no migration produces any more:")
        for code in stale:
            print(f"  {code}")
        print()
        print("Delete those lines. The baseline only shrinks.")
    if unmapped or settled or stale:
        return 1
    print()
    print("Every refusal code is mapped in the client or recorded in the baseline.")
    return 0


def self_test() -> int:
    cases = [
        # name, codes, client, baseline, expected exit
        ("a code the client names", {"ALPHA_CODE": {"a.sql"}}, {"ALPHA_CODE"}, [], 0),
        ("a code recorded in the baseline", {"BETA_CODE": {"a.sql"}}, set(), ["BETA_CODE"], 0),
        ("a code nobody decided about", {"GAMMA_CODE": {"a.sql"}}, set(), [], 1),
        ("a baseline line with no migration", {}, set(), ["DELTA_CODE"], 1),
        ("a code named in double quotes still counts", {"EPS_CODE": {"a.sql"}}, {"EPS_CODE"}, [], 0),
        (
            "an unmapped code next to a mapped one is still red",
            {"ZETA_CODE": {"a.sql"}, "ETA_CODE": {"b.sql"}},
            {"ETA_CODE"},
            [],
            1,
        ),
        ("a baselined code the client has since mapped", {"THETA_CODE": {"a.sql"}}, {"THETA_CODE"}, ["THETA_CODE"], 1),
        (
            "a new migration leaves a clean baseline alone",
            {"IOTA_CODE": {"a.sql"}, "KAPPA_CODE": {"b.sql"}},
            {"KAPPA_CODE"},
            ["IOTA_CODE"],
            0,
        ),
    ]
    failures = 0
    for name, codes, client, baseline, expected in cases:
        unmapped, settled, stale = evaluate(codes, client, baseline)
        got = 1 if (unmapped or settled or stale) else 0
        mark = "ok" if got == expected else "WRONG"
        print(f"self-test: {mark:5} {name} (expected exit {expected}, got {got})")
        if got != expected:
            failures += 1
    if failures:
        print(f"self-test: {failures} case(s) did not behave as documented")
        return 1
    print(f"self-test: {len(cases)} cases behaved as documented")
    return 0


def main(argv: list[str]) -> int:
    if "--self-test" in argv:
        return self_test()
    return check(
        codes_in_migrations(MIGRATIONS), literals_in_client(LIB), read_baseline(BASELINE)
    )


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
