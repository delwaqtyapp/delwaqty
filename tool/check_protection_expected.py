#!/usr/bin/env python3
"""Compare GitHub branch protection and rulesets with what this repository expects.

The point of this file is the tripwire, not the control. With a single admin identity, nothing
inside the repository can stop the settings being changed; the only thing that can notice is a
comparison that runs on a schedule and fails loudly, in both directions:

  * a read that does not come back 200 is a gap in the read, never a clean result, so it exits 2
    with the status and the body rather than reporting "no change";
  * a read that comes back 200 but differs from the expectation exits 1 and names every field
    that moved.

Usage:
  check_protection_expected.py --actual DIR --expected FILE
  check_protection_expected.py --self-test

--actual DIR holds the JSON bodies the audit workflow fetched:
  branches_master_protection.json     GET /repos/{owner}/{repo}/branches/master/protection
  rulesets.json                       GET /repos/{owner}/{repo}/rulesets
  rulesets_<id>.json                  GET /repos/{owner}/{repo}/rulesets/<id>, one per ruleset
"""
import argparse
import json
import os
import sys
import tempfile


class CannotRead(Exception):
    pass


def load(path):
    if not os.path.exists(path):
        raise CannotRead("missing file %s" % path)
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError) as exc:
        raise CannotRead("cannot parse %s: %s" % (path, exc))


def enabled(value):
    """The protection API wraps booleans as {"enabled": bool}; a raw bool is accepted too."""
    if isinstance(value, bool):
        return value
    if isinstance(value, dict):
        return value.get("enabled")
    return None


def flatten_protection(p):
    out = {}
    rsc = p.get("required_status_checks") or {}
    out["required_status_checks.strict"] = rsc.get("strict")
    out["required_status_checks.contexts"] = sorted(rsc.get("contexts") or [])
    checks = rsc.get("checks") or []
    out["required_status_checks.app_ids"] = sorted(
        {c.get("app_id") for c in checks if c.get("app_id") is not None})
    rpr = p.get("required_pull_request_reviews")
    if not rpr:
        out["required_pull_request_reviews.required_approving_review_count"] = 0
        out["required_pull_request_reviews.dismiss_stale_reviews"] = False
        out["required_pull_request_reviews.require_code_owner_reviews"] = False
    else:
        out["required_pull_request_reviews.required_approving_review_count"] = \
            rpr.get("required_approving_review_count", 0)
        out["required_pull_request_reviews.dismiss_stale_reviews"] = \
            rpr.get("dismiss_stale_reviews", False)
        out["required_pull_request_reviews.require_code_owner_reviews"] = \
            rpr.get("require_code_owner_reviews", False)
    out["enforce_admins"] = enabled(p.get("enforce_admins"))
    out["allow_force_pushes"] = enabled(p.get("allow_force_pushes"))
    out["allow_deletions"] = enabled(p.get("allow_deletions"))
    out["restrictions"] = p.get("restrictions")
    return out


def flatten_rulesets(listing, details):
    out = {}
    out["rulesets.count"] = len(listing)
    out["rulesets.names"] = sorted(r.get("name") for r in listing)
    out["rulesets.enforcement"] = sorted({r.get("enforcement") for r in listing})
    out["rulesets.targets"] = sorted({r.get("target") for r in listing})
    bypass = []
    includes = []
    for d in details:
        for actor in d.get("bypass_actors") or []:
            bypass.append("%s:%s:%s" % (actor.get("actor_type"), actor.get("actor_id"),
                                        actor.get("bypass_mode")))
        cond = (d.get("conditions") or {}).get("ref_name") or {}
        for ref in cond.get("include") or []:
            includes.append(ref)
    out["rulesets.bypass_actors"] = sorted(bypass)
    out["rulesets.include_refs"] = sorted(set(includes))
    return out


def compare(expected, actual):
    """Return a list of human-readable differences, one per field that moved."""
    diffs = []
    for key in sorted(expected):
        if key.startswith("_"):
            continue
        want = expected[key]
        got = actual.get(key)
        if isinstance(want, list) and isinstance(got, list):
            if sorted(want) != sorted(got):
                diffs.append("%s: expected %s, actual %s" % (key, sorted(want), sorted(got)))
        elif want != got:
            diffs.append("%s: expected %s, actual %s" % (key, want, got))
    return diffs


def read_actual(directory):
    protection = load(os.path.join(directory, "branches_master_protection.json"))
    listing = load(os.path.join(directory, "rulesets.json"))
    if not isinstance(listing, list):
        raise CannotRead("rulesets.json is not a list")
    details = []
    for entry in listing:
        rid = entry.get("id")
        if rid is None:
            raise CannotRead("a ruleset in rulesets.json has no id")
        details.append(load(os.path.join(directory, "rulesets_%s.json" % rid)))
    flat = {}
    flat.update(flatten_protection(protection))
    flat.update(flatten_rulesets(listing, details))
    return flat


def run(actual_dir, expected_path):
    try:
        expected = load(expected_path)
        actual = read_actual(actual_dir)
    except CannotRead as exc:
        print("CANNOT READ: %s" % exc)
        print("This is a gap in the read, not a clean result. The settings are unverified.")
        return 2
    diffs = compare(expected, actual)
    if diffs:
        print("PROTECTION CHANGED (%d field(s)):" % len(diffs))
        for d in diffs:
            print("  " + d)
        return 1
    print("protection matches the expectation on all %d tracked field(s)" % len(expected))
    return 0


# ---------------------------------------------------------------- self-test

PROTECTION_OK = {
    "required_status_checks": {
        "strict": True,
        "contexts": ["Analyze & Format", "Test", "Secret scan", "pgTAP RLS negative tests",
                     "adr-convention", "verdict-lanes"],
        "checks": [{"context": c, "app_id": 15368} for c in
                   ["Analyze & Format", "Test", "Secret scan", "pgTAP RLS negative tests",
                    "adr-convention", "verdict-lanes"]],
    },
    "required_pull_request_reviews": {
        "required_approving_review_count": 0,
        "dismiss_stale_reviews": False,
        "require_code_owner_reviews": False,
    },
    "enforce_admins": {"enabled": True},
    "allow_force_pushes": {"enabled": False},
    "allow_deletions": {"enabled": False},
    "restrictions": None,
}

EXPECTED = {
    "required_status_checks.strict": True,
    "required_status_checks.contexts": ["Analyze & Format", "Test", "Secret scan",
                                        "pgTAP RLS negative tests", "adr-convention",
                                        "verdict-lanes"],
    "required_status_checks.app_ids": [15368],
    "required_pull_request_reviews.required_approving_review_count": 0,
    "required_pull_request_reviews.dismiss_stale_reviews": False,
    "required_pull_request_reviews.require_code_owner_reviews": False,
    "enforce_admins": True,
    "allow_force_pushes": False,
    "allow_deletions": False,
    "restrictions": None,
    "rulesets.count": 1,
    "rulesets.names": ["master: required checks, no bypass"],
    "rulesets.enforcement": ["active"],
    "rulesets.targets": ["branch"],
    "rulesets.bypass_actors": [],
    "rulesets.include_refs": ["refs/heads/master"],
}

RULESETS_LISTING = [{"id": 41, "name": "master: required checks, no bypass",
                     "target": "branch", "enforcement": "active"}]
RULESET_DETAIL = {"id": 41, "name": "master: required checks, no bypass", "target": "branch",
                  "enforcement": "active", "bypass_actors": [],
                  "conditions": {"ref_name": {"include": ["refs/heads/master"], "exclude": []}}}


def write_fixture(directory, protection=None, listing=None, detail=None, skip=()):
    os.makedirs(directory, exist_ok=True)
    if "protection" not in skip:
        with open(os.path.join(directory, "branches_master_protection.json"), "w",
                  encoding="utf-8") as f:
            json.dump(protection if protection is not None else PROTECTION_OK, f)
    if "rulesets" not in skip:
        with open(os.path.join(directory, "rulesets.json"), "w", encoding="utf-8") as f:
            json.dump(listing if listing is not None else RULESETS_LISTING, f)
    if "detail" not in skip:
        with open(os.path.join(directory, "rulesets_41.json"), "w", encoding="utf-8") as f:
            json.dump(detail if detail is not None else RULESET_DETAIL, f)


def self_test():
    cases = []

    def case(name, want_rc, want_text=None, **kwargs):
        cases.append((name, want_rc, want_text, kwargs))

    case("an unchanged tree is green", 0)
    p = json.loads(json.dumps(PROTECTION_OK))
    p["enforce_admins"] = {"enabled": False}
    case("an admin made exempt is red", 1, "enforce_admins", protection=p)
    p = json.loads(json.dumps(PROTECTION_OK))
    p["required_status_checks"]["contexts"] = ["Test"]
    case("a required context removed is red", 1, "required_status_checks.contexts", protection=p)
    p = json.loads(json.dumps(PROTECTION_OK))
    p["required_pull_request_reviews"]["dismiss_stale_reviews"] = True
    case("stale approvals dismissed is red until expected", 1,
         "dismiss_stale_reviews", protection=p)
    p = json.loads(json.dumps(PROTECTION_OK))
    p["allow_force_pushes"] = {"enabled": True}
    case("force pushes allowed is red", 1, "allow_force_pushes", protection=p)
    d = json.loads(json.dumps(RULESET_DETAIL))
    d["bypass_actors"] = [{"actor_type": "User", "actor_id": 1, "bypass_mode": "always"}]
    case("a bypass actor on the ruleset is red", 1, "rulesets.bypass_actors", detail=d)
    case("a ruleset that vanished is red", 1, "rulesets.count", listing=[])
    case("a read that did not land is CANNOT READ, not a pass", 2, "CANNOT READ",
         skip=("protection",))

    failed = 0
    for name, want_rc, want_text, kwargs in cases:
        with tempfile.TemporaryDirectory() as td:
            actual = os.path.join(td, "actual")
            write_fixture(actual, **kwargs)
            expected_path = os.path.join(td, "expected.json")
            with open(expected_path, "w", encoding="utf-8") as f:
                json.dump(EXPECTED, f)
            import io
            import contextlib
            buf = io.StringIO()
            with contextlib.redirect_stdout(buf):
                rc = run(actual, expected_path)
            out = buf.getvalue()
            ok = rc == want_rc and (want_text is None or want_text in out)
            if not ok:
                failed += 1
            print("%s %s (rc %d, wanted %d)" % ("PASS" if ok else "FAIL", name, rc, want_rc))
            if not ok:
                print(out.rstrip())
    print("self-test: %d passed, %d failed" % (len(cases) - failed, failed))
    return 1 if failed else 0


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--actual", help="directory holding the fetched JSON bodies")
    ap.add_argument("--expected", help="expectation file")
    ap.add_argument("--self-test", action="store_true")
    args = ap.parse_args(argv)
    if args.self_test:
        return self_test()
    if not args.actual or not args.expected:
        ap.error("--actual and --expected are both required unless --self-test is given")
    return run(args.actual, args.expected)


if __name__ == "__main__":
    sys.exit(main())
