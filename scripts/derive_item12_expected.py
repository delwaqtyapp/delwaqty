#!/usr/bin/env python3
"""Re-derive the DO $do12$ v_expected list for migration 617 (item 12).

Method (ADR-143): replay the repo migrations in apply order and model the
live function set, the way Postgres would see it at 617 apply time:

* last CREATE (OR REPLACE) FUNCTION per (name, identity-args) wins;
  CREATE matching is case-insensitive (lowercase `create or replace
  function` counts — e.g. 390's order_has_linked_delivery);
* DROP FUNCTION removes that overload (378 drops the 3-arg
  cashier_license_issue; 435 drops the 9 pharmacy functions);
* identity arguments are pg_get_function_identity_arguments-style: bare
  types, no parameter names, no DEFAULTs, no OUT params
  (e.g. `cashier_license_issue(uuid, text, integer, boolean)`);
* DO-block rewrites that change live bodies without a CREATE are simulated
  in file order: 589 rewrites its 8 named functions from
  `public.is_merchant_owner(` to `public._is_merchant_owner_only(`;
  607 does the same single-call swap for merchant_complete_order;
* sibling migrations land in apply order 604 -> 606 -> 607 -> 609 .. 616 -> 617, so pass
  them as --extra in that order (they live in sibling workspaces, not in
  this repo's migrations/ dir);
* the 617 file itself is NOT an input: at DO $do12$ time the live set is
  every migration through 616.

The caller set is every live function whose stored body contains
`is_merchant_owner(` (the same substring pg_proc.prosrc LIKE matches),
excluding is_merchant_owner itself and _merchant_owner_or_scoped_admin
(the loop excludes both by name).

Also re-checks the DO $do9$ / DO $do11$ count assertions: the v_pat
strings extracted from 617 must occur exactly 2x in the live
create_order body and exactly 1x in the live resolve_my_merchant body
(pg_get_functiondef reproduces prosrc verbatim, so a source-body count
is the live count — provided no later migration redefines the function,
which the script reports).

Usage:
  python3 scripts/derive_item12_expected.py \
    --extra ../delwaqty-fix-platform/supabase/migrations/604_platform_top_vulns.sql \
    --extra ../delwaqty-fix-commissions/supabase/migrations/600_commission_silent_rates.sql \
    --extra ../delwaqty-night-commissions/supabase/migrations/607_commission_residuals.sql

Exit code 0 only if the derived set equals 617's v_expected AND both
count assertions hold. Prints the full audit trail either way.
"""

import argparse
import re
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
MIGRATIONS_DIR = REPO / "supabase" / "migrations"
MIGRATION_617 = MIGRATIONS_DIR / "617_platform_discovery_8_25.sql"

CREATE_RE = re.compile(
    r"CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+"
    r"(?:([A-Za-z_][\w$]*)\.)?([A-Za-z_][\w$]*)\s*\(",
    re.IGNORECASE,
)
DO_RE = re.compile(r"\bDO\s+(\$[A-Za-z_0-9]*\$)", re.IGNORECASE)
DROP_RE = re.compile(
    r"DROP\s+FUNCTION\s+(?:IF\s+EXISTS\s+)?"
    r"(?:([A-Za-z_][\w$]*)\.)?([A-Za-z_][\w$]*)\s*\(",
    re.IGNORECASE,
)
DOLLAR_TAG_RE = re.compile(r"\$[A-Za-z_0-9]*\$")
AS_BODY_RE = re.compile(r"\bAS\s+(\$[A-Za-z_0-9]*\$|')", re.IGNORECASE)

# Multi-word type names: a bare param of one of these must not lose its
# first word to "parameter name" stripping (e.g. `double precision` alone
# is a type, not `name double` + `precision`).
MULTIWORD_TYPES = (
    "timestamp with time zone",
    "timestamp without time zone",
    "time with time zone",
    "time without time zone",
    "double precision",
    "character varying",
    "bit varying",
)

# 589's DO block rewrites exactly these names (see 589:12-14).
NAMES_589 = [
    "pos_create_sale", "cashier_sync_push", "cashier_sync_pull",
    "cashier_daily_close", "cashier_shortage_list",
    "cashier_set_reorder_level", "cashier_apply_moh_prices",
    "pos_insurance_statement",
]


def strip_comments(text: str) -> str:
    """Remove -- line comments and /* */ block comments outside strings.

    Dollar-quoted ($tag$...$tag$) and single-quoted ('...' with '' escape)
    regions are left intact; comment markers inside them are SQL text.
    """
    out = []
    i, n = 0, len(text)
    while i < n:
        m = DOLLAR_TAG_RE.match(text, i)
        if m:
            tag = m.group(0)
            j = text.find(tag, m.end())
            end = n if j < 0 else j + len(tag)
            out.append(text[i:end])
            i = end
            continue
        c = text[i]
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
            out.append(text[i:j])
            i = j
            continue
        if text.startswith("--", i):
            j = text.find("\n", i)
            i = n if j < 0 else j  # keep the newline
            continue
        if text.startswith("/*", i):
            j = text.find("*/", i + 2)
            i = n if j < 0 else j + 2
            continue
        out.append(c)
        i += 1
    return "".join(out)


def find_matching_paren(text: str, open_idx: int) -> int:
    """Index of the ')' matching the '(' at open_idx (quote-aware)."""
    depth = 0
    i, n = open_idx, len(text)
    while i < n:
        m = DOLLAR_TAG_RE.match(text, i)
        if m:
            tag = m.group(0)
            j = text.find(tag, m.end())
            i = n if j < 0 else j + len(tag)
            continue
        c = text[i]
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
        if c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
            if depth == 0:
                return i
        i += 1
    raise ValueError("unbalanced parens")


def split_top_commas(s: str) -> list[str]:
    parts, depth, cur = [], 0, []
    i, n = 0, len(s)
    while i < n:
        m = DOLLAR_TAG_RE.match(s, i)
        if m:
            tag = m.group(0)
            j = s.find(tag, m.end())
            end = n if j < 0 else j + len(tag)
            cur.append(s[i:end])
            i = end
            continue
        c = s[i]
        if c == "'":
            j = i + 1
            while j < n:
                if s[j] == "'":
                    if j + 1 < n and s[j + 1] == "'":
                        j += 2
                        continue
                    j += 1
                    break
                j += 1
            cur.append(s[i:j])
            i = j
            continue
        if c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
        elif c == "," and depth == 0:
            parts.append("".join(cur))
            cur = []
            i += 1
            continue
        cur.append(c)
        i += 1
    parts.append("".join(cur))
    return parts


def _cut_default(param: str) -> str:
    """Cut a top-level DEFAULT ... clause from one parameter."""
    depth = 0
    i, n = 0, len(param)
    while i < n:
        m = DOLLAR_TAG_RE.match(param, i)
        if m:
            tag = m.group(0)
            j = param.find(tag, m.end())
            i = n if j < 0 else j + len(tag)
            continue
        c = param[i]
        if c == "'":
            j = i + 1
            while j < n:
                if param[j] == "'":
                    if j + 1 < n and param[j + 1] == "'":
                        j += 2
                        continue
                    j += 1
                    break
                j += 1
            i = j
            continue
        if c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
        elif depth == 0 and param[i : i + 7].upper() == "DEFAULT" and (
            i == 0 or not (param[i - 1].isalnum() or param[i - 1] == "_")
        ) and (
            i + 7 >= n or not (param[i + 7].isalnum() or param[i + 7] == "_")
        ):
            return param[:i]
        i += 1
    return param


def normalize_type(param: str) -> str | None:
    """One CREATE/DROP parameter -> its identity-arg type, or None for OUT."""
    p = param.strip()
    if not p:
        return None
    mode = re.match(r"(INOUT|IN|OUT|VARIADIC)\b\s*", p, re.IGNORECASE)
    if mode:
        if mode.group(1).upper() == "OUT":
            return None
        p = p[mode.end() :]
    p = _cut_default(p).strip()
    if not p:
        return None
    tokens = p.split()
    lowered = " ".join(tokens).lower()
    # Bare multi-word type (possibly with (n) / [] on the last token).
    for mw in MULTIWORD_TYPES:
        words = mw.split()
        if len(tokens) >= len(words) and [t.lower().split("(")[0] for t in tokens[: len(words)]] == words:
            # Rebuild: prefix words, keeping any (n)/[] suffix on the last
            # prefix token, then any trailing tokens (e.g. array brackets).
            last = tokens[len(words) - 1]
            suffix = last[len(words[-1]) :]
            typ = mw + suffix
            rest = tokens[len(words) :]
            if rest:
                typ += " " + " ".join(rest)
            return _clean_type(typ)
    if len(tokens) >= 2:
        return _clean_type(" ".join(tokens[1:]))
    return _clean_type(tokens[0])


def _clean_type(t: str) -> str:
    t = re.sub(r"\s+", " ", t.strip().lower())
    t = re.sub(r"\s*\(\s*", "(", t)
    t = re.sub(r"\s*\)", ")", t)
    t = re.sub(r"\s*\[\s*\]", "[]", t)
    # Canonical aliases, as pg_get_function_identity_arguments prints them:
    # timestamptz/timetz/int/varchar/bool are the same type as their long
    # form, so two CREATEs spelling one overload differently must collapse
    # to one live entry (cashier_sync_pull, pos_insurance_statement).
    array = t.endswith("[]")
    base = t[:-2] if array else t
    base = {
        "timestamptz": "timestamp with time zone",
        "timetz": "time with time zone",
        "int": "integer",
        "int2": "smallint",
        "int4": "integer",
        "int8": "bigint",
        "float4": "real",
        "float8": "double precision",
        "varchar": "character varying",
        "bool": "boolean",
    }.get(base, base)
    return base + ("[]" if array else "")


def identity_args(arglist: str) -> str:
    types = []
    for part in split_top_commas(arglist):
        t = normalize_type(part)
        if t is not None:
            types.append(t)
    return ", ".join(types)


def extract_body(text: str, start: int) -> tuple[str, int]:
    """Body after a CREATE's arg list: returns (body, end_index)."""
    m = AS_BODY_RE.search(text, start)
    if not m:
        raise ValueError("no AS $tag$ body found")
    if m.group(1) == "'":
        i = m.end()
        out = []
        n = len(text)
        while i < n:
            if text[i] == "'":
                if i + 1 < n and text[i + 1] == "'":
                    out.append("'")
                    i += 2
                    continue
                return "".join(out), i + 1
            out.append(text[i])
            i += 1
        raise ValueError("unterminated single-quoted body")
    tag = m.group(1)
    j = text.find(tag, m.end())
    if j < 0:
        raise ValueError(f"unterminated dollar-quoted body {tag}")
    return text[m.end() : j], j + len(tag)


class LiveSet:
    """Last-CREATE-per-function model, with an audit log of transitions."""

    def __init__(self) -> None:
        self.fns: dict[tuple[str, str], dict] = {}
        self.log: list[str] = []
        self.warnings: list[str] = []
        self.errors: list[str] = []

    def is_caller(self, body: str) -> bool:
        return "is_merchant_owner(" in body.lower()

    def upsert(self, name: str, sig: str, body: str, source: str) -> None:
        key = (name, sig)
        old = self.fns.get(key)
        if old is not None:
            was, now = self.is_caller(old["body"]), self.is_caller(body)
            if was and not now:
                self.log.append(
                    f"{source}: {name}({sig}) STOPPED calling "
                    f"is_merchant_owner (was: {old['source']})"
                )
            elif now and not was:
                self.log.append(
                    f"{source}: {name}({sig}) STARTED calling "
                    f"is_merchant_owner (was: {old['source']})"
                )
        self.fns[key] = {"body": body, "source": source}

    def drop(self, name: str, sig: str, source: str) -> None:
        key = (name, sig)
        if key in self.fns:
            if self.is_caller(self.fns[key]["body"]):
                self.log.append(f"{source}: DROP removed caller {name}({sig})")
            del self.fns[key]
        else:
            self.warnings.append(
                f"{source}: DROP FUNCTION {name}({sig}) matched no live "
                "function (defined via DO-block or already dropped?)"
            )

    def callers(self) -> dict[str, dict]:
        out = {}
        for (name, sig), info in self.fns.items():
            if name in ("is_merchant_owner", "_merchant_owner_or_scoped_admin"):
                continue
            if self.is_caller(info["body"]):
                out[f"{name}({sig})"] = info
        return out

    def simulate_owner_only_swap(self, names: list[str], source: str) -> None:
        """589/607 pattern: exactly one public.is_merchant_owner( call in
        the live body becomes public._is_merchant_owner_only(; 0 calls +
        the owner-only marker already present means already patched."""
        for (name, sig), info in sorted(self.fns.items()):
            if name not in names:
                continue
            body = info["body"]
            cnt = body.count("public.is_merchant_owner(")
            if cnt == 0 and "_is_merchant_owner_only(" in body:
                self.log.append(
                    f"{source}: {name}({sig}) already owner-only, skipped"
                )
            elif cnt == 1:
                info["body"] = body.replace(
                    "public.is_merchant_owner(",
                    "public._is_merchant_owner_only(",
                )
                self.log.append(
                    f"{source}: {name}({sig}) rewrote 1 call to "
                    "_is_merchant_owner_only"
                )
            else:
                self.errors.append(
                    f"{source}: {name}({sig}) has {cnt} "
                    "public.is_merchant_owner( calls, expected 0+patched "
                    "or 1 — the migration would abort here"
                )


def parse_file(path: Path, live: LiveSet) -> None:
    text = strip_comments(path.read_text(errors="replace"))
    source = path.name
    i, n = 0, len(text)
    while i < n:
        cm = CREATE_RE.search(text, i)
        dm = DO_RE.search(text, i)
        pm = DROP_RE.search(text, i)
        candidates = [
            (m.start(), kind, m)
            for kind, m in (("create", cm), ("do", dm), ("drop", pm))
            if m is not None
        ]
        if not candidates:
            break
        candidates.sort(key=lambda c: c[0])
        _, kind, m = candidates[0]
        if kind == "do":
            tag = m.group(1)
            j = text.find(tag, m.end())
            i = n if j < 0 else j + len(tag)
            continue
        if kind == "drop":
            open_idx = m.end() - 1
            close_idx = find_matching_paren(text, open_idx)
            sig = identity_args(text[open_idx + 1 : close_idx])
            live.drop(m.group(2).lower(), sig, source)
            i = close_idx + 1
            continue
        # create
        name = m.group(2).lower()
        open_idx = m.end() - 1
        close_idx = find_matching_paren(text, open_idx)
        sig = identity_args(text[open_idx + 1 : close_idx])
        body, end = extract_body(text, close_idx + 1)
        live.upsert(name, sig, body, source)
        i = end


def migration_files() -> list[Path]:
    files = sorted(
        (p for p in MIGRATIONS_DIR.glob("*.sql")),
        key=lambda p: (int(re.match(r"(\d+)", p.name).group(1)) if re.match(r"\d+", p.name) else 10**9, p.name),
    )
    return [p for p in files if p.name != MIGRATION_617.name]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--extra", action="append", default=[],
                    help="sibling migration file, in merge order (repeatable)")
    args = ap.parse_args()

    live = LiveSet()
    files = migration_files()
    for path in files:
        parse_file(path, live)
        if path.name.startswith("589_"):
            pre589 = sorted(live.callers())
            print(f"pre-589 raw caller set (last-CREATE text scan): "
                  f"{len(pre589)} functions")
            live.simulate_owner_only_swap(NAMES_589, "589-simulation")
            post589 = sorted(live.callers())
            print(f"post-589 caller set: {len(post589)} functions "
                  f"(589 rewrote {len(pre589) - len(post589)})")
    pre_extra = sorted(live.callers())
    print(f"master-only caller set (post-589, pre-604/600/607): "
          f"{len(pre_extra)} functions")
    extras = [Path(e) for e in args.extra]
    for path in extras:
        if not path.exists():
            print(f"MISSING extra file: {path}")
            return 2
        parse_file(path, live)
        if path.name.startswith("607_"):
            live.simulate_owner_only_swap(
                ["merchant_complete_order"], "607-simulation")

    print(f"live functions modelled: {len(live.fns)}")
    for line in live.log:
        print(f"  [transition] {line}")
    for line in live.warnings:
        print(f"  [warning] {line}")
    for line in live.errors:
        print(f"  [ERROR] {line}")

    callers = live.callers()
    derived = sorted(callers)
    print(f"\nderived caller set: {len(derived)} functions")
    for sig in derived:
        print(f"  {sig}  [{callers[sig]['source']}]")

    # Compare against 617's v_expected.
    m617 = MIGRATION_617.read_text(errors="replace")
    m = re.search(
        r"v_expected text\[\] := ARRAY\[(.*?)\];", m617, re.DOTALL)
    if not m:
        print("could not parse v_expected from 617")
        return 2
    expected = sorted(re.findall(r"'([^']+)'", m.group(1)))
    print(f"\n617 v_expected: {len(expected)} functions")
    missing = [s for s in expected if s not in derived]
    extra = [s for s in derived if s not in expected]
    if missing:
        print(f"  in v_expected but NOT derived ({len(missing)}):")
        for s in missing:
            print(f"    - {s}")
    if extra:
        print(f"  derived but NOT in v_expected ({len(extra)}):")
        for s in extra:
            print(f"    + {s}")
    match = not missing and not extra and len(expected) == len(derived)
    print(f"  v_expected MATCH: {match}")

    # DO $do9$ / DO $do11$ count assertions.
    ok_counts = True
    for tag, fname, want in (("do9", "create_order", 2),
                             ("do11", "resolve_my_merchant", 1)):
        pm = re.search(
            rf"DO \${tag}\$.*?v_pat text := \$\$(.*?)\$\$;",
            m617, re.DOTALL)
        if not pm:
            print(f"  ${tag}: could not extract v_pat")
            ok_counts = False
            continue
        pat = pm.group(1)
        key = next((k for k in live.fns if k[0] == fname), None)
        if key is None:
            print(f"  ${tag}: {fname} not found in live set")
            ok_counts = False
            continue
        body = live.fns[key]["body"]
        got = body.count(pat)
        status = "OK" if got == want else "MISMATCH"
        if got != want:
            ok_counts = False
        print(f"  ${tag}: {fname} (live body: {live.fns[key]['source']}): "
              f"pattern occurs {got}x, asserted {want}x — {status}")

    # 604 must redefine none of the expected set and contain no call.
    for path in extras:
        if path.name.startswith("604_"):
            text = strip_comments(path.read_text(errors="replace"))
            print(f"  604: is_merchant_owner( occurrences: "
                  f"{text.lower().count('is_merchant_owner(')}")

    ok = match and ok_counts and not live.errors
    print(f"\nOVERALL: {'PASS' if ok else 'FAIL'}")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
