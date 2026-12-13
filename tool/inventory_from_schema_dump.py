#!/usr/bin/env python3
"""Turn a catalog schema dump into the inventory JSON db_parity.py reads.

Why this exists
---------------
db_parity.py compares inventories produced by the queries in its own docstring,
but a hosted Supabase project gives no direct pg_dump connection, so the dumps
arrive as the SQL that dump_schema.mjs writes from the catalogs over the
Management API. This converts one into the other, so the comparison runs against
the same database the dump describes and the conversion itself is reviewable
instead of being a shell one-liner nobody kept.

What is compared
----------------
The value is md5 of the function body exactly as the dump writes it, between its
dollar-quote tags - not md5(prosrc). The dump carries pg_get_functiondef output,
and both sides are hashed the same way, which is all a comparison needs; what it
must not do is hash one side's prosrc against the other side's functiondef and
call the difference drift.

The signature is name(arguments) exactly as the CREATE line writes it, without
the schema, because the dump is filtered to one schema per run. Public is the
default: that is the scope db_parity.py's provenance check is built for, and the
schema-qualified Supabase-managed functions (auth, storage, realtime) are not in
any migration chain by design.

Usage
    python3 tool/inventory_from_schema_dump.py --in prod.sql --out prod.json
    python3 tool/inventory_from_schema_dump.py --in prod.sql --out prod.json \
        --schema public --schema extensions
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys

IDENT = r'(?:[A-Za-z_][\w$]*|"[^"]+")'
HEAD = re.compile(rf"^CREATE OR REPLACE FUNCTION ({IDENT})\.({IDENT})\((.*)\)\s*$")
TAG = re.compile(r"^AS \$([A-Za-z_][\w]*)\$", re.M)


def split_args(args: str) -> list[str]:
    """Top-level comma split: type defaults can contain commas and quotes."""
    parts, depth, quote, start = [], 0, None, 0
    for i, ch in enumerate(args):
        if quote:
            if ch == quote:
                quote = None
        elif ch in "'\"":
            quote = ch
        elif ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
        elif ch == "," and depth == 0:
            parts.append(args[start:i])
            start = i + 1
    parts.append(args[start:])
    return [part.strip() for part in parts if part.strip()]


def identity_args(args: str) -> str:
    """Drop DEFAULT clauses, so the signature is the identity the tool matches.

    pg_get_functiondef writes arguments as pg_get_function_arguments does, with
    defaults; the inventories in db_parity.py's docstring use
    pg_get_function_identity_arguments, which has none. A default is part of how
    a function is called, not of which function it is, and leaving it in makes
    the signature change when a default does - a body-diff entry that silently
    stops matching is exactly the failure the baseline is there to prevent.
    """
    out = []
    for part in split_args(args):
        depth, quote, cut = 0, None, len(part)
        for i, ch in enumerate(part):
            if quote:
                if ch == quote:
                    quote = None
            elif ch in "'\"":
                quote = ch
            elif ch == "(":
                depth += 1
            elif ch == ")":
                depth -= 1
            elif depth == 0 and part[i:i + 9].upper() == " DEFAULT ":
                cut = i
                break
        out.append(part[:cut].strip())
    return ", ".join(out)


def parse(text: str, schemas: set[str]) -> dict[str, str]:
    out: dict[str, str] = {}
    for match in re.finditer(r"^CREATE OR REPLACE FUNCTION .*$", text, re.M):
        head = HEAD.match(match.group(0))
        if not head:
            raise SystemExit(f"unparsed function header: {match.group(0)[:120]}")
        schema = head.group(1).strip('"')
        name = head.group(2).strip('"')
        args = identity_args(head.group(3))
        if schemas and schema not in schemas:
            continue
        # Bound the search to this function's own statement. Without the bound a
        # header whose body is missing (a truncated dump) silently adopts the NEXT
        # function's body, which compares two databases by the wrong bodies.
        following = text.find("\nCREATE OR REPLACE FUNCTION ", match.end())
        limit = following if following >= 0 else len(text)
        tag = TAG.search(text, match.end(), limit)
        if not tag:
            # Every function in this dump is written with a dollar-quoted body. A
            # header without one means the dump is truncated or the format
            # changed, and skipping it would silently compare a smaller database.
            raise SystemExit(
                f"no dollar-quoted body after {schema}.{name}({args}); "
                f"the dump is truncated or its format changed")
        closing = text.find(f"${tag.group(1)}$", tag.end(), limit)
        if closing < 0:
            raise SystemExit(f"unterminated body for {schema}.{name}({args})")
        body = text[tag.end():closing]
        sig = f"{name}({args})"
        if sig in out:
            raise SystemExit(f"duplicate signature in the dump: {sig}")
        out[sig] = hashlib.md5(body.encode("utf-8")).hexdigest()
    return out


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--in", dest="source", required=True)
    ap.add_argument("--out", dest="target", required=True)
    ap.add_argument("--schema", action="append",
                    help="schema to include (repeatable); default public")
    args = ap.parse_args()
    schemas = set(args.schema or ["public"])
    rows = parse(open(args.source, encoding="utf-8").read(), schemas)
    if not rows:
        raise SystemExit(f"{args.source}: no functions found for {sorted(schemas)}")
    blob = "\n".join(f"{sig}\t{rows[sig]}" for sig in sorted(rows))
    with open(args.target, "w", encoding="utf-8") as handle:
        json.dump([{"blob": blob, "n": len(rows)}], handle)
    print(f"{args.target}: {len(rows)} functions from {sorted(schemas)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
