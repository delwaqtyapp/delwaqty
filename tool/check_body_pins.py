#!/usr/bin/env python3
"""Every no-op pin must name a body that actually exists in the tree.

A migration that installs a function body often opens with a guard like

    SELECT md5(p.prosrc) INTO v_md5 FROM pg_proc p WHERE p.oid = '...'::regprocedure;
    IF v_md5 = '<hex>' THEN RETURN; END IF;

so that a second apply sees its own body and does nothing. That branch is dead
the moment the body changes and the literal does not: the guard falls through to
the pre-image check, which then reports that *another migration* re-emitted the
function - a false statement about the world, shown to whoever is retrying a
deploy.

It has already happened twice on one function. 1115's pin was left on the
pre-hoist draft (a09e81d3 / 38315) while the file installed 96bd192d / 39744, so
the no-op branch never fired; the body changed again under the same stale pin
before anyone noticed. Nothing in this repository checked it, and the rule "the
pin and the body must be changed together" was enforced by attention alone.

What this checks: for every self-pin guard, the literal must equal the md5 of
some body for that function that exists in the tree. A pin that matches nothing
is stale, and the file it sits in is wrong about its own body or about the body
it restores.

What this does NOT check: that the pin names the *right* body. A rollback may
legitimately pin the body a forward file installs, and this cannot tell that
apart from pinning some other migration's version of the same function. It
answers "does this literal exist in the tree", not "is this the body the author
meant". The comments are where the second question lives, and a reviewer still
has to read them.

Usage:
    tool/check_body_pins.py              check the tree, exit 1 on any stale pin
    tool/check_body_pins.py --list       print every pin with the body it matches
    tool/check_body_pins.py --self-test  prove the check fails on a stale pin
"""

import argparse
import hashlib
import re
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCAN = [ROOT / "supabase" / "migrations", ROOT / "supabase" / "rollback"]

PIN_GUARD = re.compile(
    r"IF\s+v_(\w+)\s*=\s*'([0-9a-f]{32})'\s*THEN\s*\n\s*RETURN\s*;", re.I
)
OID_FORM = re.compile(r"'(public\.[A-Za-z0-9_]+)\([^']*\)'::regprocedure")
PRONAME_FORM = re.compile(r"p\.proname\s*=\s*'([A-Za-z0-9_]+)'")
FUNC = re.compile(
    r"CREATE\s+OR\s+REPLACE\s+FUNCTION\s+public\.([A-Za-z0-9_]+)\s*\([^)]*\)[^;]*?AS\s+(\$[A-Za-z_]*\$)",
    re.I | re.S,
)


def bodies(text):
    """Every function body this file installs, as {name: [body, ...]}."""
    out = {}
    for m in FUNC.finditer(text):
        name, tag = m.group(1), m.group(2)
        start = m.end()
        end = text.find(tag, start)
        if end == -1:
            continue
        out.setdefault(name, []).append(text[start:end])
    return out


def pinned_function(text, var):
    """The function whose prosrc is compared into `var`, or None."""
    # the SELECT that fills the variable
    sel = re.search(
        r"SELECT\s+[^;]*?INTO\s+v_" + re.escape(var) + r"\b[^;]*?;", text, re.I | re.S
    )
    if not sel:
        return None
    chunk = sel.group(0)
    if "prosrc" not in chunk:
        return None
    m = OID_FORM.search(chunk) or PRONAME_FORM.search(chunk)
    if not m:
        return None
    return m.group(1).split(".")[-1]


def scan(directory):
    """Every self-pin in `directory`: (path, var, literal, function)."""
    pins = []
    for path in sorted(directory.glob("*.sql")):
        text = path.read_text(encoding="utf-8", errors="replace")
        for m in PIN_GUARD.finditer(text):
            var, literal = m.group(1), m.group(2)
            fn = pinned_function(text, var)
            if fn:
                pins.append((path, var, literal, fn))
    return pins


def tree_bodies(function_name):
    """Every body for `function_name` in the tree, as {md5: [file, ...]}."""
    found = {}
    for directory in SCAN:
        for path in sorted(directory.glob("*.sql")):
            text = path.read_text(encoding="utf-8", errors="replace")
            for body in bodies(text).get(function_name, []):
                digest = hashlib.md5(body.encode()).hexdigest()
                found.setdefault(digest, []).append(path.name)
    return found


def check(verbose):
    pins = scan(SCAN[0]) + scan(SCAN[1])
    stale = []
    for path, var, literal, fn in pins:
        found = tree_bodies(fn)
        where = found.get(literal)
        if where:
            if verbose:
                print("ok    %-58s %s -> %s" % (path.name, fn, ", ".join(where)))
        else:
            stale.append((path, literal, fn, sorted(found)))
            print(
                "STALE %-58s %s pins %s, which is no body in the tree (%d known)"
                % (path.name, fn, literal, len(found))
            )
    print("%d self-pin(s) checked, %d stale" % (len(pins), len(stale)))
    return 1 if stale else 0


def self_test():
    """The check must fail on a stale pin and pass on a live one. Both proven."""
    good = "DECLARE x int; BEGIN RETURN 1; END;"
    digest = hashlib.md5(good.encode()).hexdigest()
    stale = "0" * 32
    cases = [
        ("a pin matching the body it installs", digest, good, 0),
        ("a pin matching nothing in the tree", stale, good, 1),
    ]
    ok = True
    for label, literal, body, expected in cases:
        with tempfile.TemporaryDirectory() as tmp:
            d = Path(tmp) / "migrations"
            d.mkdir()
            (d / "1_pin.sql").write_text(
                "SELECT md5(p.prosrc) INTO v_md5 FROM pg_proc p "
                "WHERE p.oid = 'public.f()'::regprocedure;\n"
                "IF v_md5 = '%s' THEN\n  RETURN;\nEND IF;\n"
                "CREATE OR REPLACE FUNCTION public.f() RETURNS int AS $function$%s$function$;"
                % (literal, body),
                encoding="utf-8",
            )
            pins = scan(d)
            if not pins:
                print("self-test FAIL: the pin was not detected at all (%s)" % label)
                ok = False
                continue
            found = {}
            for _, _, lit, fn in pins:
                for b in bodies((d / "1_pin.sql").read_text(encoding="utf-8")).get(fn, []):
                    found.setdefault(hashlib.md5(b.encode()).hexdigest(), []).append("1_pin.sql")
            got = 0 if literal in found else 1
            print(
                "self-test %s: %s (expected %d, got %d)"
                % ("ok  " if got == expected else "FAIL", label, expected, got)
            )
            ok = ok and got == expected
    return 0 if ok else 1


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--list", action="store_true", help="show every pin and what it matches")
    ap.add_argument("--self-test", action="store_true", help="prove the check refuses a stale pin")
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    return check(args.list)


if __name__ == "__main__":
    sys.exit(main())
