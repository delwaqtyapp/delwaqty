#!/usr/bin/env python3
"""Rollback preflight: every rollback file must be runnable by the applier we use.

Two shapes break a rollback at the worst possible moment, and neither is caught
by anything else in CI, because CI applies migrations and never runs rollbacks.

  1. DO-BLOCK SPLIT
     A `CREATE OR REPLACE FUNCTION` inside a `DO $tag$ ... $tag$` block. The
     Management API splits the request on statement boundaries, so the block is
     cut in half and Postgres answers
         ERROR 42601: unexpected end of function definition at end of input
     A pin assertion and a restore must be two statements (or two files), never
     one wrapped inside the other.

  2. SIGNATURE-PIN PARSE
     `to_regprocedure()` fed a signature that carries parameter names, e.g.
         to_regprocedure('public.fn(p_actor uuid, p_reason text)')
     It takes a type list only:
         to_regprocedure('public.fn(uuid,text)')
     With parameter names it raises `invalid type name "p_actor uuid"`, and a pin
     loop written that way dies on its first iteration, leaving every body behind
     it unchecked and unrestored. Migration 803's rollback shipped in exactly
     this state.

Both checks run over the current tree of every ref, not over one checkout and not
over history. A master-only scan misses rollbacks that live only on branches,
which is how 803 stayed invisible while it was broken.

The scan is per-ref tip (`git ls-tree -r <ref>`), not `git rev-list --all
--objects`. The first version of this tool scanned every blob reachable from any
ref, which includes every superseded version of every file: it reported rollbacks
that had already been fixed at the tip, and every branch that fixed one in a later
commit added another historical blob the baseline had never seen. The question is
not whether a broken rollback has ever existed - it has, and those are fixed - but
whether one sits in a tree a branch would actually merge. A file broken at one
branch's tip is still reported, on that branch; a file broken and later fixed on
the same branch clears itself.

Known offenders are listed in tool/rollback_preflight_baseline.txt. A baseline
entry is a reminder, not a pass: the job fails only on an offender that is NOT in
the baseline, so the check is green on the day it lands and red on the first new
one. Remove baseline lines as the files are fixed; the run prints the stale ones.

Usage:
    python3 tool/check_rollback_preflight.py            # check, exit 1 on new
    python3 tool/check_rollback_preflight.py --write-baseline
"""

from __future__ import annotations

import argparse
import re
import subprocess
import sys
from pathlib import Path

BASELINE = Path("tool/rollback_preflight_baseline.txt")
ROLLBACK_DIR = "supabase/rollback/"

DO_BLOCK = re.compile(r"DO\s+\$(\w*)\$(.*?)\$\1\$", re.S)
CREATE_FN = re.compile(r"CREATE\s+OR\s+REPLACE\s+FUNCTION", re.I)
QUOTED_SIG = re.compile(r"'([a-z_][a-z0-9_]*\.[a-z_][a-z0-9_]*\([^']*\)[^']*)'")
TYPE_NAMES = (
    r"(uuid|text|integer|int|bigint|numeric|boolean|bool|jsonb|timestamptz|"
    r"timestamp|date|real|double precision)"
)
PARAM_NAME = re.compile(r"\b[A-Za-z_][A-Za-z0-9_]*\s+" + TYPE_NAMES + r"\b")

CHECK_DO = "do-split"
CHECK_SIG = "sig-pin"


def git(*args: str) -> str:
    return subprocess.run(
        ["git", *args], capture_output=True, text=True, check=True
    ).stdout


def rollback_blobs() -> dict[str, set[str]]:
    """blob sha -> every path that blob occupies in the CURRENT tree of some ref.

    Tips only. `git rev-list --all --objects` would also return every superseded
    version of every file, which flags rollbacks that are already fixed at the
    tip and grows a new "offender" for each fix commit.
    """
    blobs: dict[str, set[str]] = {}
    for ref in git("for-each-ref", "--format=%(refname)").splitlines():
        ref = ref.strip()
        if not ref:
            continue
        for line in git("ls-tree", "-r", ref).splitlines():
            meta, _, path = line.partition("\t")
            parts = meta.split()
            if len(parts) < 3:
                continue
            sha = parts[2]
            if path.startswith(ROLLBACK_DIR) and path.endswith(".sql"):
                blobs.setdefault(sha, set()).add(path)
    return blobs


def read_blob(sha: str) -> str:
    return git("cat-file", "blob", sha)


def checks(text: str) -> list[str]:
    found = []
    if any(CREATE_FN.search(m.group(2)) for m in DO_BLOCK.finditer(text)):
        found.append(CHECK_DO)
    if "to_regprocedure" in text:
        for m in QUOTED_SIG.finditer(text):
            if PARAM_NAME.search(m.group(1)):
                found.append(CHECK_SIG)
                break
    return found


def scan() -> list[tuple[str, str, str]]:
    """[(check, blob, path)] sorted, one row per offender."""
    offenders = []
    for sha, paths in rollback_blobs().items():
        for check in checks(read_blob(sha)):
            offenders.append((check, sha, sorted(paths)[0]))
    return sorted(offenders, key=lambda r: (r[0], r[2], r[1]))


def load_baseline() -> set[tuple[str, str]]:
    if not BASELINE.exists():
        return set()
    entries = set()
    for line in BASELINE.read_text().splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split()
        if len(parts) >= 2:
            entries.add((parts[0], parts[1]))
    return entries


def write_baseline(rows: list[tuple[str, str, str]]) -> None:
    lines = [
        "# Known rollback preflight offenders.",
        "#",
        "# Key is <check> <blob>; the path is a comment so a renumbered or moved",
        "# file is still recognised. A line here is a REMINDER, not a pass: CI",
        "# fails only on an offender that is not listed. Delete lines as the",
        "# files are fixed; the check prints the ones that are now stale.",
        "",
    ]
    for check, blob, path in rows:
        lines.append(f"{check} {blob}  # {path}")
    BASELINE.write_text("\n".join(lines) + "\n")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--write-baseline", action="store_true")
    args = ap.parse_args()

    rows = scan()
    if args.write_baseline:
        write_baseline(rows)
        print(f"wrote {BASELINE} with {len(rows)} entries")
        return 0

    known = load_baseline()
    new = [r for r in rows if (r[0], r[1]) not in known]
    stale = sorted(known - {(r[0], r[1]) for r in rows})

    do_count = sum(1 for r in rows if r[0] == CHECK_DO)
    sig_count = sum(1 for r in rows if r[0] == CHECK_SIG)
    paths = len({r[2] for r in rows})
    print(
        f"rollback preflight: {paths} offending file versions "
        f"({do_count} {CHECK_DO}, {sig_count} {CHECK_SIG}); "
        f"baseline {len(known)}; new {len(new)}; stale {len(stale)}"
    )

    if stale:
        print("\nstale baseline entries (file fixed or gone - remove these lines):")
        for check, blob in stale:
            print(f"  {check} {blob}")

    if new:
        print("\nNEW offenders - these fail the check:", file=sys.stderr)
        for check, blob, path in new:
            print(f"  {check:9s} {path}  (blob {blob[:12]})", file=sys.stderr)
        if any(r[0] == CHECK_DO for r in new):
            print(
                "\n  do-split: move the CREATE OR REPLACE FUNCTION out of the DO\n"
                "  block. A pin assertion and a restore are two statements, or two\n"
                "  files - never one inside the other.",
                file=sys.stderr,
            )
        if any(r[0] == CHECK_SIG for r in new):
            print(
                "\n  sig-pin: to_regprocedure takes a type list, not parameter\n"
                "  names. public.fn(uuid,text), never public.fn(p_id uuid, p_t text).",
                file=sys.stderr,
            )
        return 1

    return 0


if __name__ == "__main__":
    sys.exit(main())
