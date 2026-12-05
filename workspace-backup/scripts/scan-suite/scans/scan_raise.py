#!/usr/bin/env python3
"""Scan SQL files for RAISE statements whose format string has a bare %
placeholder without a matching parameter (LESSON-014).

PL/pgSQL: RAISE message is a format string; a bare % is a placeholder and
needs one argument; a literal percent must be written %%. Both
"too few parameters" and "too many parameters" are parse-time errors.
"""
import os, re, sys

FILES = os.environ.get('SCAN_RAISE_FILES', ':'.join([
    "/home/hatch/workspace/delwaqty-settlement-fix/build/749_settlement_fix.sql",
    "/home/hatch/workspace/delwaqty-settlement-fix/build/749_settlement_fix_test.sql",
    "/home/hatch/workspace/delwaqty-settlement-fix/build/749_settlement_fix_rollback.sql",
    "/home/hatch/workspace/reanchor-611-r8/updated/533_merchant_commission_wallet_test.sql",
    "/home/hatch/workspace/reanchor-611-r8/updated/604_platform_top_vulns_test.sql",
    "/home/hatch/workspace/reanchor-611-r9/updated/708_cash_settlement_after_collection_test.sql",
    "/home/hatch/workspace/reanchor-611-r9/updated/395_platform_credit_test.sql",
    "/home/hatch/workspace/reanchor-611-r9/updated/settlement_system_regression.sql",
])).split(':')

LEVELS = {"EXCEPTION", "WARNING", "NOTICE", "INFO", "LOG", "DEBUG"}

def find_raise_positions(text):
    """Yield (pos, line_no) of RAISE keywords in real code (skip -- and /* */
    comments and single-quoted string literals; dollar-quoted function bodies
    ARE code, so their contents are scanned)."""
    i, n = 0, len(text)
    line = 1
    while i < n:
        c = text[i]
        if c == "\n":
            line += 1
            i += 1
        elif c == "-" and i + 1 < n and text[i + 1] == "-":
            while i < n and text[i] != "\n":
                i += 1
        elif c == "/" and i + 1 < n and text[i + 1] == "*":
            i += 2
            while i + 1 < n and not (text[i] == "*" and text[i + 1] == "/"):
                if text[i] == "\n":
                    line += 1
                i += 1
            i += 2
        elif c == "'":
            i += 1
            while i < n:
                if text[i] == "'":
                    if i + 1 < n and text[i + 1] == "'":
                        i += 2
                        continue
                    i += 1
                    break
                if text[i] == "\n":
                    line += 1
                i += 1
        elif (c.isalpha() or c == "_") and text[i:i + 5].upper() == "RAISE" and (
            i + 5 >= n or not (text[i + 5].isalnum() or text[i + 5] == "_")
        ) and (i == 0 or not (text[i - 1].isalnum() or text[i - 1] == "_")):
            yield i, line
            i += 5
        else:
            i += 1

def stmt_end(text, start):
    """Index just past the ';' ending the statement starting at start.
    Skips single-quoted literals; dollar-quoted regions are code (their
    contents are scanned, ';' inside single-quoted literals still skipped)."""
    i, n = start, len(text)
    while i < n:
        c = text[i]
        if c == "-" and i + 1 < n and text[i + 1] == "-":
            while i < n and text[i] != "\n":
                i += 1
        elif c == "/" and i + 1 < n and text[i + 1] == "*":
            i += 2
            while i + 1 < n and not (text[i] == "*" and text[i + 1] == "/"):
                i += 1
            i += 2
        elif c == "'":
            i += 1
            while i < n:
                if text[i] == "'":
                    if i + 1 < n and text[i + 1] == "'":
                        i += 2
                        continue
                    i += 1
                    break
                i += 1
        elif c == ";":
            return i + 1
        else:
            i += 1
    return n

def parse_string(text, i):
    """Parse a single-quoted literal starting at i (text[i] == "'").
    Returns (content, index_after_closing_quote)."""
    assert text[i] == "'"
    i += 1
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
    raise ValueError("unterminated string literal")

def count_placeholders(fmt):
    """Count unescaped % placeholders: a % not part of %%."""
    cnt, i = 0, 0
    while i < len(fmt):
        if fmt[i] == "%":
            if i + 1 < len(fmt) and fmt[i + 1] == "%":
                i += 2
            else:
                cnt += 1
                i += 1
        else:
            i += 1
    return cnt

def split_top_commas(s):
    """Split s on top-level commas (respect parens/brackets/strings)."""
    parts, depth_p, depth_b, cur = [], 0, 0, []
    i, n = 0, len(s)
    while i < n:
        c = s[i]
        if c == "'":
            cur.append(c)
            i += 1
            while i < n:
                cur.append(text_char := s[i])
                if s[i] == "'":
                    if i + 1 < n and s[i + 1] == "'":
                        cur.append(s[i + 1])
                        i += 2
                        continue
                    i += 1
                    break
                i += 1
        elif c in "([":
            depth_p += 1 if c == "(" else 0
            depth_b += 1 if c == "[" else 0
            cur.append(c)
            i += 1
        elif c in ")]":
            depth_p -= 1 if c == ")" else 0
            depth_b -= 1 if c == "]" else 0
            cur.append(c)
            i += 1
        elif c == "," and depth_p == 0 and depth_b == 0:
            parts.append("".join(cur))
            cur = []
            i += 1
        else:
            cur.append(c)
            i += 1
    if "".join(cur).strip():
        parts.append("".join(cur))
    return parts

def analyse(text, fname):
    rows = []
    for pos, line in find_raise_positions(text):
        end = stmt_end(text, pos)
        stmt = text[pos:end]
        # skip whitespace + RAISE + optional level keyword
        j = 5
        while j < len(stmt) and stmt[j].isspace():
            j += 1
        m = re.match(r"[A-Za-z_]+", stmt[j:])
        if m and m.group(0).upper() in LEVELS:
            j += len(m.group(0))
            while j < len(stmt) and stmt[j].isspace():
                j += 1
        if j < len(stmt) and stmt[j] == "'":
            fmt, after = parse_string(stmt, j)
            placeholders = count_placeholders(fmt)
            rest = stmt[after:].rstrip()
            if rest.endswith(";"):
                rest = rest[:-1]
            # cut at USING (options, not format params)
            mu = re.search(r"\bUSING\b", rest, re.IGNORECASE)
            params_part = rest[: mu.start()] if mu else rest
            params_part = params_part.strip()
            if params_part.startswith(","):
                params = split_top_commas(params_part[1:])
                nparams = len([p for p in params if p.strip()])
            elif params_part == "":
                nparams = 0
            else:
                nparams = -1  # unparseable remainder
            status = "OK" if placeholders == nparams else "FAIL"
            rows.append((line, fmt, placeholders, nparams, status))
        else:
            # RAISE with no format string (USING only) — no placeholders
            rows.append((line, "(no format string)", 0, 0, "OK"))
    return rows

grand_fail = 0
for f in FILES:
    text = open(f, encoding="utf-8").read()
    rows = analyse(text, f)
    fails = [r for r in rows if r[4] == "FAIL"]
    grand_fail += len(fails)
    print(f"== {f}: {len(rows)} RAISE statements, {len(fails)} FAIL")
    for line, fmt, ph, np_, st in rows:
        pct = "has %" if ("%" in fmt) else "no %"
        print(f"  L{line}: placeholders={ph} params={np_} [{pct}] {st} :: {fmt[:90]!r}")
print(f"TOTAL FAIL: {grand_fail}")
