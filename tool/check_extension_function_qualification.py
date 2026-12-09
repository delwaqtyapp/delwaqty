#!/usr/bin/env python3
"""Fail the build when a DDL expression calls an extension function unqualified.

pgcrypto and uuid-ossp are installed into schema `extensions` (000_baseline.sql:21-22), and every
function body in the chain pins its own search_path to public, pg_temp. A call inside a body
resolves when the body runs, under that body's SET search_path. A call in a DEFAULT, a CHECK, a
GENERATED column or an index expression resolves when the statement runs, under the session's
search_path - which is the runner's, and which a bare database does not set. That is the
difference this gate is about: 340_cashier_core.sql:156 could not be created on a database built
from empty, and every environment we had built fine.

Out of scope on purpose: gen_random_uuid (pg_catalog since PG13), encode/decode/md5/random
(pg_catalog), pg_trgm and postgis (installed WITH SCHEMA public, so `public` is enough), and
anything inside a function body or a DO block.

Exit codes: 0 clean, 1 a problem found (unbaselined occurrence or a stale entry), 2 the gate could
not answer (missing population, unreadable file, missing baseline). It never prints a clean line
when it could not look.
"""

import argparse
import os
import re
import sys

POPULATION_DIRS = ("supabase/migrations", "supabase/baseline")
BASELINE = "tool/check_extension_function_qualification_baseline.txt"

EXTENSION_FUNCTIONS = {
    "pgcrypto": (
        "gen_random_bytes", "digest", "hmac", "crypt", "gen_salt", "armor", "dearmor",
        "pgp_sym_encrypt", "pgp_sym_decrypt", "pgp_sym_encrypt_bytea", "pgp_sym_decrypt_bytea",
    ),
    "uuid-ossp": (
        "uuid_generate_v1", "uuid_generate_v1mc", "uuid_generate_v3", "uuid_generate_v4",
        "uuid_generate_v5",
    ),
}
FUNCTION_EXTENSION = {fn: ext for ext, fns in EXTENSION_FUNCTIONS.items() for fn in fns}
CALL_RE = re.compile(r"(?<![\w.$])(%s)\s*\(" % "|".join(sorted(FUNCTION_EXTENSION, key=len, reverse=True)))

# Contexts Postgres resolves at DDL time.
DDL_KEYWORDS = ("DEFAULT", "CHECK", "GENERATED")
CREATE_INDEX_RE = re.compile(r"^\s*CREATE\s+(?:UNIQUE\s+)?INDEX\b", re.I | re.S)


def strip_comments(text):
    """Blank out comments, keeping every character's line position."""
    out = []
    i, n = 0, len(text)
    while i < n:
        c = text[i]
        if c == "-" and text.startswith("--", i):
            while i < n and text[i] != "\n":
                out.append(" ")
                i += 1
        elif c == "/" and text.startswith("/*", i):
            while i < n and not text.startswith("*/", i):
                out.append("\n" if text[i] == "\n" else " ")
                i += 1
            for _ in range(2):
                if i < n:
                    out.append(" ")
                    i += 1
        elif c in "'\"":
            quote = c
            out.append(c)
            i += 1
            while i < n:
                out.append(text[i] if text[i] != "\n" else "\n")
                if text[i] == quote:
                    if i + 1 < n and text[i + 1] == quote:
                        out.append(text[i + 1])
                        i += 2
                        continue
                    i += 1
                    break
                i += 1
        else:
            out.append(c)
            i += 1
    return "".join(out)


def dollar_quote_spans(text):
    """Spans of dollar-quoted bodies, which are out of scope: bodies resolve at run time."""
    spans = []
    i = 0
    for match in re.finditer(r"\$([A-Za-z_]\w*)?\$", text):
        if match.start() < i:
            continue
        tag = match.group(0)
        end = text.find(tag, match.end())
        if end == -1:
            continue
        spans.append((match.start(), end + len(tag)))
        i = end + len(tag)
    return spans


def statements(text):
    """Split into statements on ';' outside strings and parentheses, keeping offsets."""
    bounds, start, depth, i, n = [], 0, 0, 0, len(text)
    while i < n:
        c = text[i]
        if c in "'\"":
            quote = c
            i += 1
            while i < n:
                if text[i] == quote:
                    if i + 1 < n and text[i + 1] == quote:
                        i += 2
                        continue
                    break
                i += 1
        elif c == "(":
            depth += 1
        elif c == ")":
            depth = max(0, depth - 1)
        elif c == ";" and depth == 0:
            bounds.append((start, i))
            start = i + 1
        i += 1
    if start < n:
        bounds.append((start, n))
    return bounds


def normalise(fragment):
    return " ".join(fragment.split())


def enclosing_group(text, start, stop):
    """Text of the innermost parenthesised group containing [start, stop), else the statement."""
    depth, open_at = 0, None
    i = start
    while i >= 0:
        c = text[i]
        if c == ")":
            depth += 1
        elif c == "(":
            if depth == 0:
                open_at = i
                break
            depth -= 1
        i -= 1
    if open_at is None:
        return text[:stop]
    depth = 0
    for j in range(open_at, len(text)):
        if text[j] == "(":
            depth += 1
        elif text[j] == ")":
            depth -= 1
            if depth == 0:
                return text[open_at + 1:j]
    return text[open_at + 1:stop]


def context_for(stmt, call_start, is_index):
    """Which DDL context the call sits in and where it starts, or (None, None)."""
    depth, seen, at = 0, None, None
    i = call_start - 1
    while i >= 0:
        c = stmt[i]
        if c == ")":
            depth += 1
        elif c == "(":
            if depth == 0 and seen is None:
                # The group the call sits in belongs to whatever named it: CHECK, GENERATED,
                # an index expression, or a function such as encode(). Keep walking.
                pass
            depth = max(0, depth - 1)
        elif depth == 0:
            upper = stmt[i:i + 10].upper()
            for keyword in DDL_KEYWORDS:
                if upper.startswith(keyword):
                    seen, at = keyword, i
                    i -= len(keyword)
                    break
            else:
                if c == "," and is_index is False:
                    # A comma at depth 0 ends the column this call would belong to.
                    return (seen, at)
                i -= 1
                continue
            if seen:
                break
            continue
        i -= 1
    if seen:
        return (seen, at)
    return ("INDEX", 0) if is_index else (None, None)


def element_from(stmt, at, call_end):
    """The DDL element the call sits in: from the keyword to the end of its column or clause."""
    depth = 0
    for j in range(at, len(stmt)):
        c = stmt[j]
        if c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
            if depth < 0:
                return stmt[at:j]
        elif c == "," and depth == 0:
            return stmt[at:j]
    return stmt[at:]


def scan_file(path, text):
    clean = strip_comments(text)
    bodies = dollar_quote_spans(clean)
    findings = []
    for start, stop in statements(clean):
        stmt = clean[start:stop]
        is_index = bool(CREATE_INDEX_RE.match(stmt))
        if not is_index and not re.search(r"\b(CREATE|ALTER)\s+TABLE\b", stmt, re.I):
            continue
        for match in CALL_RE.finditer(stmt):
            absolute = start + match.start()
            if any(b0 <= absolute < b1 for b0, b1 in bodies):
                continue
            function = match.group(1)
            context, at = context_for(stmt, match.start(), is_index)
            if not context:
                continue
            element = normalise(element_from(stmt, at, match.end()))
            line = clean.count("\n", 0, absolute) + 1
            findings.append({
                "path": path, "line": line, "function": function,
                "extension": FUNCTION_EXTENSION[function], "context": context, "element": element,
            })
    return findings


def load_baseline(path):
    entries = set()
    if not os.path.exists(path):
        raise SystemExit("extension-function gate: baseline %s is missing" % path)
    with open(path, encoding="utf-8") as handle:
        for raw in handle:
            line = raw.strip()
            if not line or line.startswith("#"):
                continue
            parts = [p.strip() for p in re.split(r"\s{2,}", line)]
            if len(parts) < 3:
                raise SystemExit("extension-function gate: cannot read baseline entry %r" % raw.rstrip())
            file_field = parts[0].split(":")[0]
            entries.add((file_field, parts[1], " ".join(parts[2:])))
    return entries


def key_of(finding):
    return (finding["path"], finding["function"], finding["element"])


def collect(root):
    files, findings = [], []
    for directory in POPULATION_DIRS:
        base = os.path.join(root, directory)
        if not os.path.isdir(base):
            continue
        for name in sorted(os.listdir(base)):
            if not name.endswith(".sql"):
                continue
            path = os.path.join(base, name)
            try:
                with open(path, encoding="utf-8") as handle:
                    text = handle.read()
            except OSError as error:
                print("extension-function gate: cannot read %s: %s" % (path, error))
                raise SystemExit(2)
            files.append(path)
            findings.extend(scan_file(os.path.relpath(path, root).replace(os.sep, "/"), text))
    return files, findings


def run(root, baseline_path):
    files, findings = collect(root)
    if not files:
        print("extension-function gate: examined 0 file(s), 0 occurrence(s), 0 baselined")
        print("REFUSED: the population is empty, so a clean result would mean nothing")
        return 2
    try:
        baselined = load_baseline(baseline_path)
    except SystemExit as error:
        print("extension-function gate: examined %d file(s), %d occurrence(s), 0 baselined"
              % (len(files), len(findings)))
        print("REFUSED: %s" % error)
        return 2

    seen = set()
    problems = []
    for finding in findings:
        key = key_of(finding)
        if key in baselined:
            seen.add(key)
            continue
        problems.append(
            "%s:%d: unqualified %s() from %s in a %s expression (%s). Qualify it as "
            "extensions.%s(), or add a baseline entry if the file is applied and cannot change."
            % (finding["path"], finding["line"], finding["function"], finding["extension"],
               finding["context"], finding["element"][:120], finding["function"]))
    for stale in sorted(baselined - seen):
        problems.append(
            "%s: stale baseline entry for %s(): the occurrence is no longer there. Delete the "
            "entry in the same change rather than leaving a permanent exemption." % (stale[0], stale[1]))

    print("extension-function gate: examined %d file(s), %d occurrence(s), %d baselined"
          % (len(files), len(findings), len(baselined & seen)))
    for problem in problems:
        print("  " + problem)
    return 1 if problems else 0


def self_test():
    import tempfile

    def write(path, body):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(body)

    def case(name, migration, baseline, expected):
        with tempfile.TemporaryDirectory() as tmp:
            write(os.path.join(tmp, "supabase/migrations/340_cashier_core.sql"), migration)
            write(os.path.join(tmp, BASELINE), baseline)
            code = run(tmp, os.path.join(tmp, BASELINE))
            if code != expected:
                print("SELF-TEST FAILED: %s: expected exit %d, got %d" % (name, expected, code))
                return False
            return True

    column = ("CREATE TABLE public._cashier_keys (\n"
              "  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),\n"
              "  license_hmac_key text NOT NULL DEFAULT encode(gen_random_bytes(32), 'hex')\n"
              ");\n")
    entry = ("supabase/migrations/340_cashier_core.sql  gen_random_bytes  "
             "DEFAULT encode(gen_random_bytes(32), 'hex')\n")

    cases = [
        ("unbaselined occurrence fails", column, "", 1),
        ("baselined occurrence passes", column, entry, 0),
        ("qualified call leaves the entry stale", column.replace(
            "encode(gen_random_bytes(32), 'hex')", "encode(extensions.gen_random_bytes(32), 'hex')"), entry, 1),
        ("a call inside a function body is out of scope",
         "CREATE FUNCTION public.f() RETURNS text LANGUAGE sql AS $b$\n"
         "  SELECT encode(gen_random_bytes(32), 'hex');\n$b$;\n", "", 0),
        ("gen_random_uuid is pg_catalog and out of scope",
         "CREATE TABLE public.t (id uuid DEFAULT gen_random_uuid());\n", "", 0),
    ]
    ok = all(case(name, migration, baseline, expected) for name, migration, baseline, expected in cases)

    with tempfile.TemporaryDirectory() as tmp:
        os.makedirs(os.path.join(tmp, "supabase/migrations"), exist_ok=True)
        write(os.path.join(tmp, BASELINE), "")
        code = run(tmp, os.path.join(tmp, BASELINE))
        if code != 2:
            print("SELF-TEST FAILED: empty population: expected exit 2, got %d" % code)
            ok = False

    print("extension-function gate self-test: %s" % ("all cases pass" if ok else "FAILED"))
    return 0 if ok else 1


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", default=".")
    parser.add_argument("--baseline", default=None)
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    root = args.root
    baseline = args.baseline or os.path.join(root, BASELINE)
    return run(root, baseline)


if __name__ == "__main__":
    sys.exit(main())
