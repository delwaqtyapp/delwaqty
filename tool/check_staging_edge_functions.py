#!/usr/bin/env python3
"""Refuse a staging project whose edge functions do not match this repository.

Why this exists: on 2026-12-11 staging login was broken while every database
piece was present. The repository carried eight functions under
supabase/functions/ and master carried auth-login-identifier, but the staging
project held only delete-user, whatsapp-password-reset and whatsapp-webhook.
Nothing deployed or even listed the functions on staging, so five functions
were absent and no job anywhere was red. Deployment was a manual checklist
step, and a checklist step that nobody runs is indistinguishable from one
that passed.

What this proves, and what it does not: given the Management API inventory
of the staging project, it proves every repository function is deployed
there, ACTIVE, with the verify_jwt value supabase/config.toml declares (a
function absent from config.toml defaults to verify_jwt = true, which is
the platform default), and that staging carries no function the repository
does not know. It does not prove a function answers correctly; only a call
against it proves that. Presence with the right gateway setting is the part
that was missing, and it is the part a list can prove.

Staging only, by construction: the one project ref this script accepts is
hard-coded below. Any other ref - production's included - is refused before
anything is read or compared, so a workflow variable edited to point at
production fails here instead of deploying there.

Usage:
    python3 tool/check_staging_edge_functions.py --self-test
    python3 tool/check_staging_edge_functions.py --list [--root DIR]
    python3 tool/check_staging_edge_functions.py --assert-staging-ref REF
    python3 tool/check_staging_edge_functions.py --inventory FILE [--root DIR]

--list prints one "<slug> <true|false>" line per repository function, the
verify_jwt the deploy must end with. The staging workflow deploys from that
list, so the deploy set and the verified set are the same list read once.

--disabled SLUGS (comma-separated, may be empty) names functions an operator
has deliberately disabled on staging through the STAGING_EDGE_FUNCTIONS_DISABLED
Actions variable - the incident switch. A disabled slug is printed by --list
as "<slug> disabled" so the deploy loop skips it instead of recreating the
artifact an operator deleted to contain an outage, and --inventory treats
"disabled and absent" as a pass and "disabled but deployed" as a failure, so
a silent re-enable cannot hide. A disabled slug the repository does not know
is refused: a typo in the switch must not read as a disable that worked.

--inventory FILE reads the JSON body of
GET https://api.supabase.com/v1/projects/<staging-ref>/functions
(a bare list, or an object holding it under "functions").

Exit codes:
    0  inventory matches the repository, or the ref is staging
    1  a function is missing, not ACTIVE, verify_jwt differs, staging
       carries an unknown function, or the ref is not staging
    2  the inputs could not be read at all (no functions in the tree, an
       unparseable config.toml value, inventory that is not the API shape)
"""
import argparse
import json
import os
import re
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gha  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# The only project this script will ever bless. Production's ref is named
# only so the refusal can say what was refused; it is never a target.
STAGING_REF = "adcgqoccrgauqdoplsgg"
PROD_REF = "bttnlkmwhorjamzemwda"

FUNCTION_SECTION = re.compile(r"^\s*\[functions\.([A-Za-z0-9_-]+)\]\s*(?:#.*)?$")
ANY_SECTION = re.compile(r"^\s*\[")
VERIFY_JWT = re.compile(r"^\s*verify_jwt\s*=\s*(true|false)\s*(?:#.*)?$")


class Unreadable(Exception):
    pass


def assert_staging_ref(ref):
    """Return a problem string, or None when ref is exactly staging."""
    if ref == STAGING_REF:
        return None
    if ref == PROD_REF:
        return ("refused: %s is the production project. This check and the "
                "workflow that runs it are staging-only and will not target "
                "production under any setting." % ref)
    return ("refused: %r is not the staging project ref %s. The staging "
            "edge-function workflow accepts no other target." % (ref, STAGING_REF))


def config_verify_jwt(root):
    """{slug: bool} for every [functions.<slug>] verify_jwt in config.toml.

    Parsed by hand rather than with a TOML library so the check runs on any
    python3 the runner has, and so a value this parser cannot read is a loud
    refusal instead of a silent default: a verify_jwt line that does not
    parse is exactly the line whose meaning decides a gateway setting.
    """
    path = os.path.join(root, "supabase", "config.toml")
    declared = {}
    if not os.path.exists(path):
        return declared
    current = None
    with open(path, encoding="utf-8") as fh:
        for lineno, raw in enumerate(fh, 1):
            line = raw.strip()
            if not line or line.startswith("#"):
                continue
            match = FUNCTION_SECTION.match(raw)
            if match:
                current = match.group(1)
                continue
            if ANY_SECTION.match(raw):
                current = None
                continue
            if current is None:
                continue
            if line.startswith("verify_jwt"):
                match = VERIFY_JWT.match(raw)
                if not match:
                    raise Unreadable(
                        "%s:%d: cannot read verify_jwt for %s from %r; refusing "
                        "to guess a gateway setting" % (path, lineno, current, line))
                declared[current] = match.group(1) == "true"
    return declared


def repo_functions(root):
    """{slug: verify_jwt} for every deployable function in the tree.

    A deployable function is a directory under supabase/functions/ holding an
    index.ts. _shared and friends hold no index.ts of their own and are not
    deployed as functions, so they are not in the inventory either.
    """
    base = os.path.join(root, "supabase", "functions")
    if not os.path.isdir(base):
        raise Unreadable("no supabase/functions/ under %s: nothing was "
                         "checked, so nothing was proved" % root)
    declared = config_verify_jwt(root)
    functions = {}
    for slug in sorted(os.listdir(base)):
        if os.path.isfile(os.path.join(base, slug, "index.ts")):
            # Absent from config.toml means the platform default: true.
            functions[slug] = declared.get(slug, True)
    if not functions:
        raise Unreadable("no function with an index.ts under %s: an empty "
                         "deploy set would pass every inventory" % base)
    unknown = sorted(set(declared) - set(functions))
    if unknown:
        raise Unreadable(
            "supabase/config.toml declares verify_jwt for %s, which has no "
            "supabase/functions/<slug>/index.ts; config for a function that "
            "does not exist hides the one that was renamed" % ", ".join(unknown))
    return functions


def parse_inventory(text):
    """{slug: (status, verify_jwt)} from a Management API list-functions body."""
    try:
        body = json.loads(text)
    except ValueError as exc:
        raise Unreadable("inventory is not JSON (%s); the Management API "
                         "answer was not the function list" % exc)
    if isinstance(body, dict):
        body = body.get("functions")
    if not isinstance(body, list):
        raise Unreadable("inventory is neither a list nor an object holding "
                         "one under 'functions'; refusing to read a shape "
                         "this check does not know")
    inventory = {}
    for entry in body:
        if not isinstance(entry, dict) or not entry.get("slug"):
            raise Unreadable("inventory entry without a slug: %r" % (entry,))
        slug = entry["slug"]
        if slug in inventory:
            raise Unreadable("inventory lists %s twice; which copy is live "
                             "is not a question this check can answer" % slug)
        verify = entry.get("verify_jwt")
        if not isinstance(verify, bool):
            raise Unreadable("inventory entry for %s carries verify_jwt=%r, "
                             "not a boolean; refusing to guess the gateway "
                             "setting" % (slug, verify))
        inventory[slug] = (entry.get("status"), verify)
    return inventory


def parse_disabled(text, expected):
    """The operator-disabled slug set, refused if it names an unknown slug."""
    disabled = {slug.strip() for slug in (text or "").split(",") if slug.strip()}
    unknown = sorted(disabled - set(expected))
    if unknown:
        raise Unreadable(
            "operator disable names %s, which is not a repository function; "
            "a typo in STAGING_EDGE_FUNCTIONS_DISABLED must not read as a "
            "disable that worked" % ", ".join(unknown))
    return disabled


def compare(expected, inventory, disabled=frozenset()):
    """Problem lines for every way staging differs from the repository."""
    problems = []
    for slug in sorted(expected):
        if slug in disabled:
            if slug in inventory:
                problems.append(
                    "%s is declared operator-disabled "
                    "(STAGING_EDGE_FUNCTIONS_DISABLED) but is deployed on "
                    "staging %s; the disable is not complete until the "
                    "function is deleted, and a re-enable nobody declared "
                    "must not pass silently" % (slug, STAGING_REF))
            continue
        if slug not in inventory:
            problems.append(
                "%s is in the repository (verify_jwt=%s) but is NOT deployed "
                "on staging %s" % (slug, str(expected[slug]).lower(), STAGING_REF))
            continue
        status, verify = inventory[slug]
        if status != "ACTIVE":
            problems.append("%s is deployed on staging but its status is %r, "
                            "not ACTIVE" % (slug, status))
        if verify != expected[slug]:
            problems.append(
                "%s verify_jwt mismatch: supabase/config.toml says %s, "
                "staging has %s" % (slug, str(expected[slug]).lower(),
                                    str(verify).lower()))
    for slug in sorted(set(inventory) - set(expected)):
        problems.append(
            "%s is deployed on staging but is not in the repository; a "
            "function nobody can read the source of is drift, whichever "
            "direction it arrived from" % slug)
    return problems


def run_inventory(root, inventory_path, disabled_text=""):
    expected = repo_functions(root)
    disabled = parse_disabled(disabled_text, expected)
    try:
        with open(inventory_path, encoding="utf-8") as fh:
            inventory = parse_inventory(fh.read())
    except OSError as exc:
        raise Unreadable("inventory file %s cannot be read (%s); nothing "
                         "was compared, so nothing was proved"
                         % (inventory_path, exc.strerror or exc))
    problems = compare(expected, inventory, disabled)
    for slug in sorted(expected):
        state = inventory.get(slug)
        if slug in disabled:
            print("%-28s repo verify_jwt=%-5s staging=%s" % (
                slug, str(expected[slug]).lower(),
                "DISABLED (absent, as declared)" if state is None else
                "DISABLED BUT DEPLOYED %s verify_jwt=%s"
                % (state[0], str(state[1]).lower())))
            continue
        print("%-28s repo verify_jwt=%-5s staging=%s" % (
            slug, str(expected[slug]).lower(),
            "MISSING" if state is None else
            "%s verify_jwt=%s" % (state[0], str(state[1]).lower())))
    if problems:
        gha.report(problems, heading="staging edge functions")
        print("staging edge functions do NOT match the repository: "
              "%d problem(s)" % len(problems))
        return 1
    print("staging edge functions match the repository: %d function(s), "
          "%d operator-disabled and absent, the rest ACTIVE with verify_jwt "
          "as declared" % (len(expected), len(disabled)))
    return 0


def self_test():
    failures = []

    def check(name, condition):
        print("%s %s" % ("ok  " if condition else "FAIL", name))
        if not condition:
            failures.append(name)

    def fixture(config, slugs):
        root = tempfile.mkdtemp(prefix="staging-edge-")
        os.makedirs(os.path.join(root, "supabase", "functions"))
        with open(os.path.join(root, "supabase", "config.toml"), "w") as fh:
            fh.write(config)
        for slug in slugs:
            os.makedirs(os.path.join(root, "supabase", "functions", slug))
            with open(os.path.join(root, "supabase", "functions", slug,
                                   "index.ts"), "w") as fh:
                fh.write("Deno.serve(() => new Response('ok'))\n")
        return root

    config = ("[functions.send-push]\nverify_jwt = false\n\n"
              "[functions.auth-login-identifier]\nverify_jwt = true\n")
    root = fixture(config, ["auth-login-identifier", "delete-user", "send-push"])
    expected = repo_functions(root)
    check("config false is honoured", expected["send-push"] is False)
    check("config true is honoured", expected["auth-login-identifier"] is True)
    check("absent from config defaults true", expected["delete-user"] is True)

    def inventory(entries):
        return parse_inventory(json.dumps(entries))

    full = inventory([
        {"slug": "auth-login-identifier", "status": "ACTIVE", "verify_jwt": True},
        {"slug": "delete-user", "status": "ACTIVE", "verify_jwt": True},
        {"slug": "send-push", "status": "ACTIVE", "verify_jwt": False},
    ])
    check("all present and matching passes", compare(expected, full) == [])

    # The 2026-12-11 shape: the login function simply was not there.
    missing = inventory([
        {"slug": "delete-user", "status": "ACTIVE", "verify_jwt": True},
        {"slug": "send-push", "status": "ACTIVE", "verify_jwt": False},
    ])
    problems = compare(expected, missing)
    check("a missing function fails",
          len(problems) == 1 and "auth-login-identifier" in problems[0]
          and "NOT deployed" in problems[0])

    flipped = inventory([
        {"slug": "auth-login-identifier", "status": "ACTIVE", "verify_jwt": False},
        {"slug": "delete-user", "status": "ACTIVE", "verify_jwt": True},
        {"slug": "send-push", "status": "ACTIVE", "verify_jwt": True},
    ])
    problems = compare(expected, flipped)
    check("verify_jwt mismatch fails in both directions",
          len(problems) == 2
          and all("verify_jwt mismatch" in p for p in problems))

    not_active = inventory([
        {"slug": "auth-login-identifier", "status": "REMOVED", "verify_jwt": True},
        {"slug": "delete-user", "status": "ACTIVE", "verify_jwt": True},
        {"slug": "send-push", "status": "ACTIVE", "verify_jwt": False},
    ])
    check("a non-ACTIVE function fails",
          any("not ACTIVE" in p for p in compare(expected, not_active)))

    extra = dict(full)
    extra["dashboard-only"] = ("ACTIVE", True)
    check("an unknown deployed function fails",
          any("dashboard-only" in p for p in compare(expected, extra)))

    # The operator-disable switch: declared disabled and absent passes,
    # declared disabled but deployed fails, an unknown slug is refused.
    disabled = parse_disabled("auth-login-identifier", expected)
    check("disabled and absent passes",
          compare(expected, missing, disabled) == [])
    check("disabled but deployed fails",
          any("operator-disabled" in p
              for p in compare(expected, full, disabled)))
    check("an empty disable list disables nothing",
          parse_disabled("", expected) == set()
          and parse_disabled(None, expected) == set())
    try:
        parse_disabled("auth-login-identifer", expected)
        check("a misspelled disabled slug is refused", False)
    except Unreadable:
        check("a misspelled disabled slug is refused", True)

    check("staging ref is accepted", assert_staging_ref(STAGING_REF) is None)
    check("production ref is refused by name",
          "production" in (assert_staging_ref(PROD_REF) or ""))
    check("any other ref is refused", assert_staging_ref("someotherref") is not None)
    check("an empty ref is refused", assert_staging_ref("") is not None)

    for name, thunk in [
        ("inventory that is not JSON is refused",
         lambda: parse_inventory("<html>paused</html>")),
        ("inventory entry without boolean verify_jwt is refused",
         lambda: parse_inventory('[{"slug": "x", "status": "ACTIVE"}]')),
        ("config for a nonexistent function is refused",
         lambda: repo_functions(fixture(
             "[functions.ghost]\nverify_jwt = false\n", ["delete-user"]))),
        ("an unreadable verify_jwt value is refused, not defaulted",
         lambda: repo_functions(fixture(
             "[functions.delete-user]\nverify_jwt = maybe\n", ["delete-user"]))),
        ("an empty functions tree is refused, not passed",
         lambda: repo_functions(fixture("", []))),
    ]:
        try:
            thunk()
            check(name, False)
        except Unreadable:
            check(name, True)

    if failures:
        print("self-test FAILED: %d case(s)" % len(failures))
        return 1
    print("self-test passed")
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--list", action="store_true",
                        help="print '<slug> <verify_jwt>' per repository function")
    parser.add_argument("--assert-staging-ref", metavar="REF")
    parser.add_argument("--inventory", metavar="FILE",
                        help="Management API list-functions JSON to compare")
    parser.add_argument("--disabled", metavar="SLUGS", default="",
                        help="comma-separated operator-disabled slugs "
                             "(STAGING_EDGE_FUNCTIONS_DISABLED)")
    parser.add_argument("--root", default=ROOT)
    args = parser.parse_args(argv)

    try:
        if args.self_test:
            return self_test()
        if args.assert_staging_ref is not None:
            problem = assert_staging_ref(args.assert_staging_ref)
            if problem:
                print("::error::%s" % problem)
                return 1
            print("target ref is staging %s" % STAGING_REF)
            return 0
        if args.list:
            expected = repo_functions(args.root)
            disabled = parse_disabled(args.disabled, expected)
            for slug, verify in sorted(expected.items()):
                if slug in disabled:
                    print("%s disabled" % slug)
                else:
                    print("%s %s" % (slug, str(verify).lower()))
            return 0
        if args.inventory:
            return run_inventory(args.root, args.inventory, args.disabled)
    except Unreadable as exc:
        print("::error::%s" % exc)
        return 2
    parser.print_usage(sys.stderr)
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
