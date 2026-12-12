#!/usr/bin/env python3
"""Assert that the protections this repository relies on are still in place.

Criteria live in tool/protection_baseline.json. That file sits under tool/, which is in
MONEY_PATHS, so changing what counts as protected is a money change and needs two lanes, neither of
them the producer. This script only measures and reports; it never edits protection.

Fail closed. A missing file, a read that is not 200, an empty body, a parse that yields nothing and
an absent database are all failures. None of them is a skip and none is "unknown": the whole point
is that a protection can be removed quietly, and an audit that goes quiet when it cannot see one is
one more quiet removal.

Usage:
  check_protection_audit.py --root . --actual DIR --residue DIR [--sha SHA] [--run-gate-self-test]
  check_protection_audit.py --self-test
  check_protection_audit.py --self-test --mutants
  check_protection_audit.py --repin --root .
"""
import argparse
import fnmatch
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

PASS, FAIL, WARN = "PASS", "FAIL", "WARN"
RULESET_PAGE_LIMIT = 100
# The gate suite takes about 49s on a runner; 300s is generous and still bounded.
A7_TIMEOUT_SECONDS = 300

# Which branch a ruleset target names, when the target is a form this audit can read.
# The default branch can be named as "master", "refs/heads/master", the selector
# "~DEFAULT_BRANCH", or by a pattern that covers it ("*", "~ALL", "refs/heads/*",
# "refs/heads/mas*"). Anything else is a form this audit does not understand, and it
# refuses rather than skipping: the first version skipped every target that did not
# literally contain "master", so a ruleset governing the default branch through a
# selector was never checked and B8 could report clean on the branch that matters.
DEFAULT_BRANCH_NAMES = ("master", "refs/heads/master", "~DEFAULT_BRANCH")
ALL_REFS = ("*", "~ALL", "refs/heads/*")


def target_covers_default_branch(target):
    """True, False, or None when the target is a form this audit cannot read."""
    if not isinstance(target, str):
        return None
    if target in DEFAULT_BRANCH_NAMES or target in ALL_REFS:
        return True
    if target.startswith("refs/tags/"):
        return False
    if target.startswith("refs/heads/"):
        pattern = target[len("refs/heads/"):]
        if not pattern:
            return None
        return fnmatch.fnmatchcase("master", pattern)
    return None


# Files whose presence is a control the audit reports on (spec F). Deleting one is not automatically
# a security failure, but it must be visible by name.
WORKFLOW_FILES = [
    "adr-convention.yml", "build-apk.yml", "ci-list-guard.yml", "ci.yml", "codeql.yml",
    "dead-base-sweep.yml", "harness-suites.yml", "merge-gate-tests.yml", "merge-gate.yml",
    "migration-applier-self-test.yml", "migration-number-guard.yml", "nightly-pg-dump.yml",
    "pos-windows.yml", "postcheck-token-guard.yml", "pr-base-guard-manual.yml",
    "pr-base-guard.yml", "pr-verdict-guard.yml", "pr-verdict-proof.yml",
    "publish-development.yml", "returns-gap-chain.yml", "sqlbody-fixtures.yml",
    "supabase-keepalive.yml", "workflow-lint.yml",
]

RESIDUE_CLASSES = ["unexpected_grant", "pending_revoke", "client_can_create",
                   "explicit_schema_create_grant", "client_reachable_without_rls"]

# Context -> the workflow file that must produce it (spec C). verdict-lanes is written by the gate
# through the API, so its producer is the gate's workflow file.
CONTEXT_PRODUCERS = {
    "Analyze & Format": "ci.yml",
    "Test": "ci.yml",
    "Secret scan": "ci.yml",
    "pgTAP RLS negative tests": None,   # resolved from the tree, see resolve_pgtap_producer
    "adr-convention": "adr-convention.yml",
    "Harness suites": "harness-suites.yml",
    "verdict-lanes": "merge-gate.yml",
}

# Wider than the spec's literal patterns on purpose. `_wallet_*` and `_platform_credit_*` require a
# leading underscore, so the shapes a client actually calls - wallet_pay, wallet_transfer,
# platform_credit_grant - match none of them and the warning could never fire on them. The private
# spellings are kept as well, because a call to the underscore form is a direct reach past the door.
MONEY_SYMBOL_RE = re.compile(
    r"\b(_wallet_\w+|wallet_\w+|_platform_credit_\w+|platform_credit_\w+|\w*_refund\w*|\w*_settle_\w*)\b")


# ----------------------------------------------------------------------------- parsing helpers

def read_text(root, rel):
    path = os.path.join(root, rel)
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return None


def load_json(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def gate_arrays(text):
    """Every NAME=( ... ) array in the gate, values in file order.

    Parentheses are balanced by hand rather than with a regex, because the arrays contain quoted
    strings with slashes and the closing paren is on its own line for some of them and on the same
    line for others. A regex that handles one shape silently drops the other, and a dropped array
    reads as an empty array - the exact failure this audit exists to catch.
    """
    out = {}
    for m in re.finditer(r"^([A-Z][A-Z0-9_]*)=\(", text, re.M):
        name = m.group(1)
        depth = 0
        end = None
        for j in range(m.end() - 1, len(text)):
            ch = text[j]
            if ch == "(":
                depth += 1
            elif ch == ")":
                depth -= 1
                if depth == 0:
                    end = j
                    break
        if end is None:
            continue
        body = text[m.end():end]
        vals = []
        for v in re.finditer(r'"([^"]*)"|\'([^\']*)\'', body):
            vals.append(v.group(1) if v.group(1) is not None else v.group(2))
        out[name] = vals
    return out


def gate_scalar(text, name):
    m = re.search(r"^" + name + r"=(.*)$", text, re.M)
    if not m:
        return None
    raw = m.group(1).strip()
    d = re.search(r":-([A-Za-z0-9_.-]+)\}", raw)     # ${VERDICT_LOGIN:-delwaqtyapp}
    if d:
        return d.group(1)
    return raw.strip('"').strip("'")


def job_names(text):
    """Job-level `name:` values in a workflow file.

    Job names are what GitHub turns into check-run names. Step names are excluded by requiring the
    line to have no leading `-`, which is how a step is written in every workflow here.
    """
    names = []
    for line in text.splitlines():
        m = re.match(r"^ {2,6}name:\s*(.+?)\s*$", line)
        if m:
            v = m.group(1).strip().strip('"').strip("'")
            if v and "${{" not in v:
                names.append(v)
    return names


def resolve_pgtap_producer(root):
    """The workflow that posts 'pgTAP RLS negative tests', found rather than assumed."""
    wdir = os.path.join(root, ".github/workflows")
    try:
        entries = sorted(os.listdir(wdir))
    except OSError:
        return None, []
    hits = []
    for name in entries:
        if not name.endswith((".yml", ".yaml")):
            continue
        text = read_text(root, os.path.join(".github/workflows", name)) or ""
        if "pgTAP RLS negative tests" in text:
            hits.append(name)
    return (hits[0] if hits else None), hits


# ----------------------------------------------------------------------------- audit

def audit(root, actual_dir, residue_dir, baseline, sha="", run_gate_self_test=False):
    lines = []      # [(id, status, message)]
    gate_rel = baseline["gate"]["path"]
    gate = read_text(root, gate_rel)
    where = sha or "(no sha given)"

    def add(cid, status, msg):
        lines.append((cid, status, msg))

    # ---- A. the gate that judges verdicts
    if gate is None:
        add("A1", FAIL, "%s is absent at %s" % (gate_rel, where))
        gate = ""
    else:
        add("A1", PASS, "%s present at %s" % (gate_rel, where))

    arrays = gate_arrays(gate)
    expected_contexts = baseline["gate"]["REQUIRED_CONTEXTS"]
    got_contexts = arrays.get("REQUIRED_CONTEXTS")
    if got_contexts is None:
        add("A2", FAIL, "REQUIRED_CONTEXTS could not be parsed out of %s - an unreadable array is a "
                        "failure, not an empty one" % gate_rel)
    else:
        missing = [c for c in expected_contexts if c not in got_contexts]
        extra = [c for c in got_contexts if c not in expected_contexts]
        if missing:
            add("A2", FAIL, "REQUIRED_CONTEXTS lost %d of %d: %s" % (
                len(missing), len(expected_contexts), ", ".join(repr(c) for c in missing)))
            for c in missing:
                add("A2", FAIL, "required context %r is gone from REQUIRED_CONTEXTS" % c)
        elif extra:
            add("A2", FAIL, "REQUIRED_CONTEXTS gained %s - the baseline pins %d names; widening the "
                            "list is a reviewed change, not an accident" % (
                                ", ".join(repr(c) for c in extra), len(expected_contexts)))
        else:
            add("A2", PASS, "REQUIRED_CONTEXTS is exactly the %d pinned names: %s" % (
                len(expected_contexts), ", ".join(got_contexts)))

    for key in ("SECURITY_LANE", "CODE_LANE"):
        want = baseline["gate"][key]
        got = gate_scalar(gate, key)
        if got != want:
            add("A3", FAIL, "%s is %r, baseline pins %r" % (key, got, want))
        else:
            add("A3", PASS, "%s = %r" % (key, got))

    want_login = baseline["gate"]["VERDICT_LOGIN"]
    got_login = gate_scalar(gate, "VERDICT_LOGIN")
    author_filter = re.search(r"\.user\.login", gate) or re.search(r"\bauthor\b.*login", gate)
    if got_login != want_login:
        add("A4", FAIL, "VERDICT_LOGIN is %r, baseline pins %r" % (got_login, want_login))
    elif not author_filter:
        add("A4", FAIL, "VERDICT_LOGIN exists but nothing in the gate reads a comment author login, "
                        "so the login is not being compared to anything")
    else:
        add("A4", PASS, "VERDICT_LOGIN = %r and the gate reads the comment author login" % got_login)

    if re.search(r"github-actions", gate) and re.search(r"\bapp\b|app\.slug|check_runs", gate):
        add("A5", PASS, "the check-run app filter is present and compares to github-actions")
    else:
        add("A5", FAIL, "no app filter comparing check runs to github-actions: a context posted by "
                        "any other app would satisfy the gate")

    if re.search(r"```", gate) and re.search(r"/\^\[\[:space:\]\]\*>/", gate):
        add("A6", PASS, "verdict_of still strips fenced blocks and blockquotes")
    else:
        add("A6", FAIL, "verdict_of's fence/blockquote stripper is gone: a verdict inside a code "
                        "fence would be read as a verdict")

    if run_gate_self_test:
        # BOUNDED, and without the mutants. The audit runs on a schedule, so a step that cannot
        # finish is a control that never concludes: measured in the #1500 tree, plain --self-test
        # takes 49s and --self-test --mutants was still running when killed at 110s, and the job's
        # 10-minute timeout was what ended the first dispatched run. The mutants belong in
        # merge-gate-tests, which exists to run them; here the suite alone is the evidence, and a
        # run that exceeds A7_TIMEOUT_SECONDS fails closed and says which step it was.
        try:
            proc = subprocess.run(["bash", os.path.join(root, gate_rel), "--self-test"],
                                  cwd=root, capture_output=True, text=True, timeout=A7_TIMEOUT_SECONDS)
        except subprocess.TimeoutExpired:
            add("A7", FAIL, "%s --self-test did not finish within %d seconds, so the gate's own suite "
                            "is unmeasured here: a check that cannot finish is not a passing check" % (
                                gate_rel, A7_TIMEOUT_SECONDS))
        else:
            if proc.returncode != 0:
                add("A7", FAIL, "%s --self-test exited %d: %s" % (
                    gate_rel, proc.returncode, (proc.stdout + proc.stderr).strip().splitlines()[-1:] or ""))
            else:
                add("A7", PASS, "%s --self-test exited 0" % gate_rel)
    else:
        add("A7", FAIL, "the gate's own mutant suite was not run in this invocation "
                        "(--run-gate-self-test absent); a rule whose suite never ran is unmeasured")

    # A8 is a protection to build, not one to keep. The baseline records that it is unbuilt, and an
    # unbuilt protection is red here - a row that describes a protection that does not exist must
    # fail, not pass with a footnote.
    built = baseline.get("a8_commit_author_binding", {}).get("built")
    if built is True:
        if re.search(r"commit\.author|commits/.*/author|%ae", gate):
            add("A8", PASS, "the gate reads commit author identities from the API")
        else:
            add("A8", FAIL, "the baseline records the commit-author binding as built, but the gate "
                            "reads no commit author identity")
    else:
        add("A8", FAIL, "the commit-author binding is UNBUILT (baseline: a8_commit_author_binding."
                        "built = false). produced comes from the PRODUCED BY: line of the GO comments, "
                        "so a producing lane that writes 'PRODUCED BY: <third lane>' makes its own GO "
                        "count as non-producing and one other lane's GO then satisfies the two-lane "
                        "money rule. This row stays red until the gate derives the producing lane from "
                        "the commit authors and refuses a GO whose PRODUCED BY disagrees")

    mg = read_text(root, ".github/workflows/merge-gate.yml")
    if mg is None:
        add("A9", FAIL, ".github/workflows/merge-gate.yml is absent at %s" % where)
    elif "github.event.pull_request.base.sha" not in mg:
        add("A9", FAIL, "merge-gate.yml does not check out the base sha: the gate would run from "
                        "the head it is judging")
    else:
        add("A9", PASS, "merge-gate.yml checks out github.event.pull_request.base.sha")

    # A11: the comment read must follow Link until exhausted. The changed-file read paginates; the
    # verdict read did not, so past 100 comments the newest verdict - including a late HOLD - is
    # invisible. Ascending order is measured, not assumed: the API returns oldest first.
    paginates = bool(re.search(r"comments\?per_page=\d+&page=", gate)) or (
        "Link" in gate and re.search(r"comments\?per_page", gate) is not None
        and re.search(r"while|until|for .*page", gate) is not None)
    if paginates:
        add("A11", PASS, "the verdict-comment read paginates")
    else:
        add("A11", FAIL, "the verdict-comment read does not paginate: comments are fetched once at "
                         "per_page=100 and the API returns oldest first, so on a PR with more than "
                         "100 comments the newest verdict - including a HOLD posted late - is "
                         "invisible and the gate merges on the older visible GOs")

    # A12: the HOLD-clearing query must treat a fenced or blockquoted GO the way verdict_of does.
    hold_block = re.search(r"HOLDs: cleared only by a GO.*?done", gate, re.S)
    if hold_block is None:
        add("A12", FAIL, "the HOLD-clearing block could not be found in the gate, so whether it "
                         "strips fences cannot be established")
    elif "```" in hold_block.group(0) or "gsub(\"^ *>\"" in hold_block.group(0):
        add("A12", PASS, "the HOLD-clearing query strips fenced blocks and blockquotes")
    else:
        add("A12", FAIL, "the HOLD-clearing query tests ^VERDICT:\\s*GO on the raw body and "
                         "contains($head) anywhere, with no fence or blockquote stripping: a comment "
                         "that quotes a GO block at this head clears a HOLD. The GO path strips "
                         "fences; this one does not")

    if mg is not None and re.search(r"^ {2}verdict-lanes:", mg, re.M):
        add("A10", FAIL, "merge-gate.yml has a job named verdict-lanes: the poisoned-head failure "
                         "the header describes comes back")
    elif mg is not None:
        add("A10", PASS, "no job in merge-gate.yml is named verdict-lanes")

    # ---- B. branch protection
    prot_path = os.path.join(actual_dir, "branches_master_protection.json")
    prot = None
    if not os.path.exists(prot_path):
        add("B1", FAIL, "no protection body was fetched (%s is absent): a read that did not happen "
                        "is not a pass" % prot_path)
    else:
        try:
            prot = load_json(prot_path)
        except ValueError as exc:
            add("B1", FAIL, "protection body at %s does not parse: %s" % (prot_path, exc))
        if prot is not None:
            if not prot or prot.get("message"):
                add("B1", FAIL, "protection read returned no protection: %r" % (
                    prot.get("message") if isinstance(prot, dict) else prot))
                prot = None
            else:
                add("B1", PASS, "protection exists on master (HTTP 200 body read at %s)" % where)

    def enabled(value):
        if isinstance(value, bool):
            return value
        if isinstance(value, dict):
            return value.get("enabled")
        return None

    if prot is not None:
        rsc = prot.get("required_status_checks") or {}
        add("B2", PASS if rsc.get("strict") is True else FAIL,
            "required_status_checks.strict = %r" % rsc.get("strict"))

        contexts = rsc.get("contexts") or []
        want = baseline["protection"]["required_status_checks.contexts"]
        if "verdict-lanes" not in contexts:
            add("B3", FAIL, "verdict-lanes is NOT a required status check on master: the gate is "
                            "advisory, and with required_approving_review_count: 0 nothing at all is "
                            "required")
        else:
            add("B3", PASS, "verdict-lanes is required on master, produced by "
                            ".github/workflows/merge-gate.yml through the API")
        # B3a is inverted on purpose: harness-suites.yml is path-filtered, so requiring it at the
        # branch level would block every PR that touches no supabase path forever. The protection
        # lives in the gate's two branches instead.
        if "Harness suites" in contexts:
            add("B3a", FAIL, "Harness suites is required at the branch level. harness-suites.yml is "
                             "path-filtered, so on a PR touching no supabase path the check never "
                             "posts and that merge would block forever")
        else:
            add("B3a", PASS, "Harness suites is correctly NOT required at the branch level")
        has_refuse = re.search(r"supabase/", gate) is not None and "NOT APPLICABLE" in gate
        if not has_refuse:
            add("B3a", FAIL, "the gate no longer carries both conditional branches for Harness "
                             "suites (refuse when a supabase path is in the diff, NOT APPLICABLE when "
                             "none is): the protection this row describes is gone from both places")
        elif re.search(r"NOT APPLICABLE[^\n]*harness-suites\.yml|harness-suites\.yml[^\n]*NOT APPLICABLE", gate):
            add("B3b", PASS, "the NOT APPLICABLE branch also guards the harness workflow's own path")
        else:
            add("B3b", WARN, "the NOT APPLICABLE branch keys on a supabase/* path only, so a PR "
                             "touching only .github/workflows/harness-suites.yml matches the workflow's "
                             "own path filter, the harness runs, and the gate would pass it with the "
                             "harness absent. The path is money, so two lanes still apply")
        extra = [c for c in contexts if c not in want]
        if extra and "Harness suites" not in extra:
            add("B3", FAIL, "required contexts gained %s, which the baseline does not pin" % extra)

        add("B4", PASS if enabled(prot.get("enforce_admins")) is True else FAIL,
            "enforce_admins.enabled = %r" % enabled(prot.get("enforce_admins")))
        add("B5", PASS if enabled(prot.get("allow_force_pushes")) is False else FAIL,
            "allow_force_pushes.enabled = %r" % enabled(prot.get("allow_force_pushes")))
        add("B6", PASS if enabled(prot.get("allow_deletions")) is False else FAIL,
            "allow_deletions.enabled = %r" % enabled(prot.get("allow_deletions")))

        rpr = prot.get("required_pull_request_reviews")
        if rpr:
            bypass = rpr.get("bypass_pull_request_allowances") or {}
            nonempty = {k: v for k, v in bypass.items() if v}
            count = rpr.get("required_approving_review_count")
            if nonempty:
                add("B7", FAIL, "review bypass allowances are set: %s" % nonempty)
            elif count and not rpr.get("dismiss_stale_reviews"):
                add("B7", FAIL, "%d approving review(s) required but dismiss_stale_reviews is false: "
                                "a stale approval survives a new push" % count)
            elif not count:
                add("B7", PASS, "no approving review is required (count 0), so the bypass rows are "
                                "vacuous rather than passing - reported as measured")
            else:
                add("B7", PASS, "reviews required with dismiss_stale_reviews and no bypasses")
        else:
            add("B7", PASS, "no pull-request review requirement is configured, so there is nothing "
                            "to bypass - reported as measured")

        rs_path = os.path.join(actual_dir, "rulesets.json")
        if not os.path.exists(rs_path):
            add("B8", FAIL, "rulesets were not fetched (%s absent): a read that did not happen is "
                            "not a pass" % rs_path)
        else:
            try:
                rulesets = load_json(rs_path)
            except ValueError as exc:
                add("B8", FAIL, "rulesets body does not parse: %s" % exc)
                rulesets = None
            if rulesets is not None:
                problems = []
                for rs in rulesets:
                    if rs.get("enforcement") != "active":
                        continue
                    targets = rs.get("conditions", {}).get("ref_name", {}).get("include") or []
                    if targets:
                        coverage = [target_covers_default_branch(t) for t in targets]
                        unreadable = [t for t, c in zip(targets, coverage) if c is None]
                        if unreadable:
                            problems.append(
                                "ruleset %r targets %r, a form this audit cannot read, so it "
                                "refuses rather than skipping the rule" % (rs.get("name"), unreadable))
                            continue
                        if not any(coverage):
                            continue
                    if rs.get("bypass_actors"):
                        problems.append("ruleset %r bypass_actors=%r" % (rs.get("name"), rs.get("bypass_actors")))
                    rules = rs.get("rules") or []
                    for rule in rules:
                        if rule.get("type") == "required_status_checks":
                            problems.append("ruleset %r sets required_status_checks" % rs.get("name"))
                if problems:
                    add("B8", FAIL, "; ".join(problems))
                else:
                    if len(rulesets) >= RULESET_PAGE_LIMIT:
                        # The API pages at 100. A response of exactly that size may be page one of
                        # several, and an active ruleset on a later page would simply not be in the
                        # list - which reads as "none" and is the badge problem in a new place.
                        add("B8", FAIL, "%d ruleset(s) read, which is the size of one full page, so "
                                        "the list may be truncated and a rule on a later page would "
                                        "not be checked" % len(rulesets))
                    else:
                        add("B8", PASS, "%d ruleset(s) read, none active on master with a bypass actor or "
                                        "a narrower status-check rule" % len(rulesets))

        conv = enabled(prot.get("required_conversation_resolution"))
        want_conv = baseline["protection"]["required_conversation_resolution"]
        if conv != want_conv:
            add("B9", FAIL, "required_conversation_resolution is %r, baseline records %r (%s)" % (
                conv, want_conv, baseline["protection"].get("conversation_resolution_note", "")))
        else:
            add("B9", PASS, "required_conversation_resolution = %r, as recorded (%s)" % (
                conv, baseline["protection"].get("conversation_resolution_note", "")))

    # ---- C. every required context has a producer
    pgtap, pgtap_hits = resolve_pgtap_producer(root)
    if len(pgtap_hits) > 1:
        add("C0", WARN, "%d workflows mention 'pgTAP RLS negative tests': %s" % (
            len(pgtap_hits), ", ".join(pgtap_hits)))
    for ctx in expected_contexts + ["verdict-lanes"]:
        rel = CONTEXT_PRODUCERS.get(ctx)
        if rel is None:
            if not pgtap:
                add("C", FAIL, "context %r is required but no workflow in the tree posts it" % ctx)
                continue
            rel = pgtap
        text = read_text(root, os.path.join(".github/workflows", rel))
        if text is None:
            add("C", FAIL, "context %r is required and its producer .github/workflows/%s is absent: "
                           "every merge blocks forever" % (ctx, rel))
        elif ctx == "verdict-lanes":
            # Not a job name by design: the gate creates this check run through the API, which is
            # what A10 asserts. The producer is the name in the POST/PATCH body.
            if re.search(r'name\s*:\s*"verdict-lanes"', text):
                add("C", PASS, "context %r is produced by .github/workflows/%s through the API "
                               "(check-run body), not by a job name" % (ctx, rel))
            else:
                add("C", FAIL, "context %r is required but nothing in %s posts a check run with that "
                               "name" % (ctx, rel))
        elif ctx in text:
            add("C", PASS, "context %r is produced by .github/workflows/%s" % (ctx, rel))
        else:
            add("C", FAIL, "context %r is required but nothing in %s produces that check-run name"
                           % (ctx, rel))

    required_all = set(expected_contexts) | {"verdict-lanes"}
    wdir = os.path.join(root, ".github/workflows")
    try:
        wf_entries = sorted(os.listdir(wdir))
    except OSError:
        wf_entries = []
    for name in wf_entries:
        if not name.endswith((".yml", ".yaml")):
            continue
        text = read_text(root, os.path.join(".github/workflows", name)) or ""
        unrequired = [jn for jn in job_names(text) if jn not in required_all]
        if unrequired:
            add("C", WARN, "%s posts %d check run(s) no required context names, so they run and are "
                           "ignored: %s" % (name, len(unrequired), "; ".join(repr(j) for j in unrequired)))

    # ---- D. database residue
    det_rel = "tool/residue_detector.sql"
    det = read_text(root, det_rel)
    if det is None:
        for cid in ("D1", "D2", "D3", "D4", "D5", "D6"):
            add(cid, FAIL, "%s is absent at %s, so no residue class is being measured" % (det_rel, where))
    else:
        absent = [c for c in RESIDUE_CLASSES if c not in det]
        if absent:
            add("D1", FAIL, "%s no longer defines %s" % (det_rel, ", ".join(absent)))
        else:
            add("D1", PASS, "%s defines all %d residue classes" % (det_rel, len(RESIDUE_CLASSES)))

        def residue_rows(cls):
            path = os.path.join(residue_dir, cls + ".json")
            if not os.path.exists(path):
                return None
            try:
                body = load_json(path)
            except ValueError:
                return None
            if isinstance(body, dict):
                body = body.get("rows", body.get("data"))
            return body if isinstance(body, list) else None

        for cid, cls, what in (
                ("D2", "unexpected_grant", "unexpected grants"),
                ("D3", "pending_revoke", "revokes left pending"),
                ("D4", "client_can_create", "client schemas a client can create in"),
                ("D5", "client_reachable_without_rls", "client-reachable tables without RLS")):
            rows = residue_rows(cls)
            if rows is None:
                add(cid, FAIL, "%s results are absent or unreadable: the database read did not "
                               "happen, which is a failure and not a skip" % cls)
            elif rows:
                add(cid, FAIL, "%s returned %d row(s), first: %s" % (
                    cls, len(rows), json.dumps(rows[0])[:300]))
            else:
                add(cid, PASS, "%s returned zero rows (%s)" % (cls, what))

        census = residue_rows("policy_census")
        want_census = baseline["policy_census"]
        if census is None:
            add("D6", FAIL, "policy_census results are absent or unreadable")
        else:
            got = {}
            for row in census:
                try:
                    got[(row["schema"], row["role"])] = int(row["policies"])
                except (KeyError, TypeError, ValueError):
                    add("D6", FAIL, "policy_census row is not {schema, role, policies}: %r" % (row,))
                    break
            else:
                drift = []
                for key, want in want_census.items():
                    schema, role = key.split("|")
                    if got.get((schema, role), 0) != want:
                        drift.append("%s/%s %d (baseline %d)" % (schema, role, got.get((schema, role), 0), want))
                for (schema, role), n in got.items():
                    if "%s|%s" % (schema, role) not in want_census and n:
                        drift.append("%s/%s %d (not in baseline)" % (schema, role, n))
                if drift:
                    add("D6", FAIL, "policy census moved: %s" % "; ".join(drift))
                else:
                    add("D6", PASS, "policy census matches the %d pinned schema/role counts" % len(want_census))

    # ---- E. the money lists
    for cid, key, what in (("E1", "MONEY_PATHS", "prefixes"), ("E2", "MONEY_RPCS", "names"),
                           ("E3", "CLIENT_PREFIXES", "prefixes")):
        want = baseline["gate"][key]
        got = arrays.get(key)
        if got is None:
            add(cid, FAIL, "%s could not be parsed out of %s" % (key, gate_rel))
        elif set(got) != set(want):
            lost = [v for v in want if v not in got]
            gained = [v for v in got if v not in want]
            add(cid, FAIL, "%s is not the %d pinned %s: lost %s; gained %s" % (
                key, len(want), what, lost or "nothing", gained or "nothing"))
        else:
            add(cid, PASS, "%s is the %d pinned %s" % (key, len(want), what))

    rpcs = set(baseline["gate"]["MONEY_RPCS"])
    seen = {}
    for tree in baseline["gate"]["CLIENT_PREFIXES"]:
        base = os.path.join(root, tree)
        for dirpath, _dirnames, filenames in os.walk(base):
            for fn in filenames:
                if not fn.endswith((".dart", ".sql")):
                    continue
                path = os.path.join(dirpath, fn)
                try:
                    text = open(path, encoding="utf-8", errors="replace").read()
                except OSError:
                    continue
                for sym in set(MONEY_SYMBOL_RE.findall(text)):
                    # Only a call counts. A name that is a field, a class or a getter is not a reach
                    # into a money door, and a warning list that includes wallet_id and wallet_page
                    # is a list nobody reads - the defect this row exists to avoid.
                    if sym in rpcs or (sym + "(") not in text:
                        continue
                    seen.setdefault(sym, path)
    for sym in sorted(seen):
        add("E4", WARN, "%s appears in %s and is not in MONEY_RPCS" % (
            sym, os.path.relpath(seen[sym], root)))
    if not seen:
        add("E4", PASS, "no unlisted money-shaped symbol in %s" % ", ".join(
            baseline["gate"]["CLIENT_PREFIXES"]))

    # ---- F. the other controls that already exist
    for fn in WORKFLOW_FILES:
        rel = os.path.join(".github/workflows", fn)
        if os.path.exists(os.path.join(root, rel)):
            add("F", PASS, "%s present" % rel)
        else:
            add("F", FAIL, "%s is gone: a control was deleted, reported by name" % rel)

    return lines


def render(lines, sha=""):
    out = []
    for cid, status, msg in lines:
        out.append("%s %s %s" % (cid, status, msg))
    counts = {s: sum(1 for _c, st, _m in lines if st == s) for s in (PASS, FAIL, WARN)}
    out.append("")
    out.append("%d line(s) at %s: %d PASS, %d FAIL, %d WARN" % (
        len(lines), sha or "(no sha given)", counts[PASS], counts[FAIL], counts[WARN]))
    return "\n".join(out), counts


# ----------------------------------------------------------------------------- fixtures

def build_fixture(tmp):
    """A tree that must come out all-PASS, plus a protection body that matches the baseline."""
    tree = os.path.join(tmp, "tree")
    actual = os.path.join(tmp, "actual")
    residue = os.path.join(tmp, "residue")
    for d in (os.path.join(tree, "tool"), os.path.join(tree, ".github/workflows"), actual, residue,
              os.path.join(tree, "lib/features/customer/wallet")):
        os.makedirs(d, exist_ok=True)

    gate = '''#!/usr/bin/env bash
MONEY_PATHS=(
  "supabase/migrations/" "tool/" ".github/workflows/"
)
MONEY_RPCS=(
  "create_order" "wallet_pay"
)
CLIENT_PREFIXES=("lib/" "pos/")
REQUIRED_CONTEXTS=("Analyze & Format" "Test" "Secret scan" "pgTAP RLS negative tests" "adr-convention" "Harness suites")
SECURITY_LANE="security reviewer"
CODE_LANE="code reviewer"
VERDICT_LOGIN=${VERDICT_LOGIN:-delwaqtyapp}
verdict_of() {
  printf '%s\\n' "$1" | awk '
    /^[[:space:]]*```/ { f = !f; next }
    f == 1 { next }
    /^[[:space:]]*>/ { next }
    { print }'
}
author=$(jq -r '.user.login')
app=$(jq -r '.app.slug')
[ "$app" = "github-actions" ] || exit 0
page=1
while :; do
  api "$api/issues/$n/comments?per_page=100&page=$page" > "$dir/page.json"
  last=$(jq -r '. | length' "$dir/page.json")
  [ "$last" -lt 100 ] && break
  page=$((page+1))
done
# 3. HOLDs: cleared only by a GO from the same lane, posted later, naming the head being merged
if [ "$MUTANT" != "no_sticky_hold" ]; then
  answer=$(jq -r --argjson at "$hat" --arg lane "$hlane" --arg head "$head" '
    [ .[] | select((.at // 0) > $at) | (.body // "") as $b
      | select(($b|test("(?m)^VERDICT:\\s*GO")) and (($b|split("```")|.[0])|test("(?m)^VERDICT:\\s*GO")))
      | select($b|contains($head)) ] | length' "$dir/comments.json")
fi
done
# Harness suites: refuse when the diff has a supabase path, NOT APPLICABLE otherwise
if printf '%s' "$files" | grep -q '^supabase/'; then
  echo "REFUSED: Harness suites is missing on a change that touches supabase/"
elif printf '%s' "$files" | grep -q '^\.github/workflows/harness-suites\.yml$'; then
  echo "REFUSED: Harness suites is missing and this change touches the harness workflow itself"
else
  echo "Harness suites NOT APPLICABLE"
fi
'''
    with open(os.path.join(tree, "tool/merge_gate.sh"), "w") as f:
        f.write(gate)
    with open(os.path.join(tree, "tool/residue_detector.sql"), "w") as f:
        f.write("-- classes: " + ", ".join(RESIDUE_CLASSES) + "\n")

    with open(os.path.join(tree, "lib/features/customer/wallet/x.dart"), "w") as f:
        f.write("Future<void> pay() => wallet_pay();\n")

    producers = {
        "ci.yml": ["Analyze & Format", "Test", "Secret scan", "pgTAP RLS negative tests"],
        "adr-convention.yml": ["adr-convention"],
        "harness-suites.yml": ["Harness suites"],
        "merge-gate.yml": ["verdict-lanes"],
    }
    for fn, jobs in producers.items():
        body = "name: x\non: [push]\njobs:\n"
        for i, jn in enumerate(jobs):
            body += "  job%d:\n    name: %s\n    runs-on: ubuntu-latest\n    steps:\n" % (i, jn)
            body += "      - name: step\n        run: true\n"
        with open(os.path.join(tree, ".github/workflows", fn), "w") as f:
            f.write(body)
    with open(os.path.join(tree, ".github/workflows/merge-gate.yml"), "a") as f:
        f.write("      - uses: actions/checkout@v4\n        with:\n"
                "          ref: ${{ github.event.pull_request.base.sha }}\n")
        # The gate writes the check run through the API; the body carries the name.
        f.write("      - run: |\n"
                "          jq -n '{name:\"verdict-lanes\", head_sha:$h, status:\"completed\"}'\n")
    for fn in WORKFLOW_FILES:
        path = os.path.join(tree, ".github/workflows", fn)
        if not os.path.exists(path):
            with open(path, "w") as f:
                f.write("name: %s\non: [push]\njobs:\n  j:\n    runs-on: ubuntu-latest\n"
                        "    steps:\n      - run: true\n" % fn)

    prot = {
        "required_status_checks": {"strict": True,
                                   "contexts": ["Analyze & Format", "Test", "Secret scan",
                                                "pgTAP RLS negative tests", "adr-convention",
                                                "verdict-lanes"]},
        "required_pull_request_reviews": {"dismiss_stale_reviews": False,
                                          "required_approving_review_count": 0,
                                          "bypass_pull_request_allowances": {"users": [], "teams": [], "apps": []}},
        "enforce_admins": {"enabled": True},
        "allow_force_pushes": {"enabled": False},
        "allow_deletions": {"enabled": False},
        "required_conversation_resolution": {"enabled": False},
    }
    with open(os.path.join(actual, "branches_master_protection.json"), "w") as f:
        json.dump(prot, f)
    with open(os.path.join(actual, "rulesets.json"), "w") as f:
        json.dump([], f)

    for cls in ("unexpected_grant", "pending_revoke", "client_can_create",
                "client_reachable_without_rls"):
        with open(os.path.join(residue, cls + ".json"), "w") as f:
            json.dump([], f)
    census = [{"schema": "public", "role": "anon", "policies": 4},
              {"schema": "public", "role": "authenticated", "policies": 4}]
    with open(os.path.join(residue, "policy_census.json"), "w") as f:
        json.dump(census, f)

    baseline = {
        "gate": {
            "path": "tool/merge_gate.sh",
            "REQUIRED_CONTEXTS": ["Analyze & Format", "Test", "Secret scan",
                                  "pgTAP RLS negative tests", "adr-convention", "Harness suites"],
            "SECURITY_LANE": "security reviewer",
            "CODE_LANE": "code reviewer",
            "VERDICT_LOGIN": "delwaqtyapp",
            "MONEY_PATHS": ["supabase/migrations/", "tool/", ".github/workflows/"],
            "MONEY_RPCS": ["create_order", "wallet_pay"],
            "CLIENT_PREFIXES": ["lib/", "pos/"],
        },
        "protection": {
            "required_status_checks.contexts": ["Analyze & Format", "Test", "Secret scan",
                                                "pgTAP RLS negative tests", "adr-convention",
                                                "verdict-lanes"],
            "required_conversation_resolution": False,
            "conversation_resolution_note": "fixture",
        },
        "policy_census": {"public|anon": 4, "public|authenticated": 4},
        "a8_commit_author_binding": {"built": False},
    }
    return tree, actual, residue, baseline


def statuses(lines):
    return {(cid, status) for cid, status, _m in lines}


def failed_ids(lines):
    return {cid for cid, status, _m in lines if status == FAIL}


def edit(path, old, new, count=1):
    with open(path, encoding="utf-8") as f:
        text = f.read()
    if old not in text:
        raise AssertionError("fixture mutation target not found in %s: %r" % (path, old))
    with open(path, "w", encoding="utf-8") as f:
        f.write(text.replace(old, new, count))


MUTANTS = []


def mutant(cid, expect=FAIL):
    def deco(fn):
        MUTANTS.append((cid, fn.__name__, fn, expect))
        return fn
    return deco


@mutant("A2")
def _m_a2(tree, actual, residue):
    edit(os.path.join(tree, "tool/merge_gate.sh"), ' "Harness suites"', "")


@mutant("A3")
def _m_a3(tree, actual, residue):
    edit(os.path.join(tree, "tool/merge_gate.sh"), 'SECURITY_LANE="security reviewer"',
         'SECURITY_LANE="anyone"')


@mutant("A4")
def _m_a4(tree, actual, residue):
    edit(os.path.join(tree, "tool/merge_gate.sh"), 'author=$(jq -r \'.user.login\')\n', "")


@mutant("A5")
def _m_a5(tree, actual, residue):
    edit(os.path.join(tree, "tool/merge_gate.sh"), '= "github-actions"', '= "anything"')


@mutant("A6")
def _m_a6(tree, actual, residue):
    edit(os.path.join(tree, "tool/merge_gate.sh"), "    /^[[:space:]]*>/ { next }\n", "")


@mutant("A8")
def _m_a8(tree, actual, residue):
    # The tree is untouched on purpose: this row is driven by the recorded flag, and the mutant is
    # the flag being wrong - a baseline that claims the binding is built over a gate that reads no
    # commit author. That is the direction the row has to be able to go red in.
    return


@mutant("A9")
def _m_a9(tree, actual, residue):
    edit(os.path.join(tree, ".github/workflows/merge-gate.yml"),
         "github.event.pull_request.base.sha", "github.event.pull_request.head.sha")


@mutant("A10")
def _m_a10(tree, actual, residue):
    with open(os.path.join(tree, ".github/workflows/merge-gate.yml"), "a") as f:
        f.write("  verdict-lanes:\n    runs-on: ubuntu-latest\n    steps:\n      - run: true\n")


@mutant("B1")
def _m_b1(tree, actual, residue):
    os.remove(os.path.join(actual, "branches_master_protection.json"))


@mutant("B2")
def _m_b2(tree, actual, residue):
    p = os.path.join(actual, "branches_master_protection.json")
    body = load_json(p)
    body["required_status_checks"]["strict"] = False
    json.dump(body, open(p, "w"))


@mutant("A11")
def _m_a11(tree, actual, residue):
    edit(os.path.join(tree, "tool/merge_gate.sh"),
         'api "$api/issues/$n/comments?per_page=100&page=$page"', 'api "$api/issues/$n/comments?per_page=100"')


@mutant("A12")
def _m_a12(tree, actual, residue):
    # Removes the fence split from the HOLD-clearing query, leaving the raw-body test the gate has
    # today: a quoted GO block would clear a HOLD again.
    edit(os.path.join(tree, "tool/merge_gate.sh"), 'split("```")|.[0]', '.')
@mutant("B3")
def _m_b3(tree, actual, residue):
    p = os.path.join(actual, "branches_master_protection.json")
    body = load_json(p)
    body["required_status_checks"]["contexts"].remove("verdict-lanes")
    json.dump(body, open(p, "w"))


@mutant("B3a")
def _m_b3a(tree, actual, residue):
    p = os.path.join(actual, "branches_master_protection.json")
    body = load_json(p)
    body["required_status_checks"]["contexts"].append("Harness suites")
    json.dump(body, open(p, "w"))


@mutant("B3b", expect=WARN)
def _m_b3b(tree, actual, residue):
    edit(os.path.join(tree, "tool/merge_gate.sh"),
         "elif printf '%s' \"$files\" | grep -q '^\\.github/workflows/harness-suites\\.yml$'; then",
         "elif false; then")


@mutant("B4")
def _m_b4(tree, actual, residue):
    p = os.path.join(actual, "branches_master_protection.json")
    body = load_json(p)
    body["enforce_admins"]["enabled"] = False
    json.dump(body, open(p, "w"))


@mutant("B5")
def _m_b5(tree, actual, residue):
    p = os.path.join(actual, "branches_master_protection.json")
    body = load_json(p)
    body["allow_force_pushes"]["enabled"] = True
    json.dump(body, open(p, "w"))


@mutant("B6")
def _m_b6(tree, actual, residue):
    p = os.path.join(actual, "branches_master_protection.json")
    body = load_json(p)
    body["allow_deletions"]["enabled"] = True
    json.dump(body, open(p, "w"))


@mutant("B7")
def _m_b7(tree, actual, residue):
    p = os.path.join(actual, "branches_master_protection.json")
    body = load_json(p)
    body["required_pull_request_reviews"]["required_approving_review_count"] = 1
    json.dump(body, open(p, "w"))


@mutant("B8")
def _m_b8(tree, actual, residue):
    json.dump([{"name": "quiet", "enforcement": "active",
                "conditions": {"ref_name": {"include": ["refs/heads/master"]}},
                "bypass_actors": [{"actor_id": 5, "actor_type": "User", "bypass_mode": "always"}],
                "rules": []}], open(os.path.join(actual, "rulesets.json"), "w"))


@mutant("B9")
def _m_b9(tree, actual, residue):
    p = os.path.join(actual, "branches_master_protection.json")
    body = load_json(p)
    body["required_conversation_resolution"]["enabled"] = True
    json.dump(body, open(p, "w"))


@mutant("C")
def _m_c(tree, actual, residue):
    os.remove(os.path.join(tree, ".github/workflows/adr-convention.yml"))


@mutant("A1")
def _m_a1(tree, actual, residue):
    os.remove(os.path.join(tree, "tool/merge_gate.sh"))


@mutant("D1")
def _m_d1(tree, actual, residue):
    os.remove(os.path.join(tree, "tool/residue_detector.sql"))


@mutant("D2")
def _m_d2(tree, actual, residue):
    json.dump([{"table": "public.x", "grantee": "anon"}],
              open(os.path.join(residue, "unexpected_grant.json"), "w"))


@mutant("D3")
def _m_d3(tree, actual, residue):
    json.dump([{"pending": 3}], open(os.path.join(residue, "pending_revoke.json"), "w"))


@mutant("D4")
def _m_d4(tree, actual, residue):
    json.dump([{"schema": "public", "role": "anon"}],
              open(os.path.join(residue, "client_can_create.json"), "w"))


@mutant("D5")
def _m_d5(tree, actual, residue):
    json.dump([{"table": "public.money_thing", "rows": 1}],
              open(os.path.join(residue, "client_reachable_without_rls.json"), "w"))


@mutant("D6")
def _m_d6(tree, actual, residue):
    json.dump([{"schema": "public", "role": "anon", "policies": 5},
               {"schema": "public", "role": "authenticated", "policies": 4}],
              open(os.path.join(residue, "policy_census.json"), "w"))


@mutant("E1")
def _m_e1(tree, actual, residue):
    edit(os.path.join(tree, "tool/merge_gate.sh"), '  "supabase/migrations/" "tool/"',
         '  "tool/"')


@mutant("E2")
def _m_e2(tree, actual, residue):
    edit(os.path.join(tree, "tool/merge_gate.sh"), ' "wallet_pay"', "")


@mutant("E3")
def _m_e3(tree, actual, residue):
    edit(os.path.join(tree, "tool/merge_gate.sh"), 'CLIENT_PREFIXES=("lib/" "pos/")',
         'CLIENT_PREFIXES=("lib/")')


@mutant("E4", expect=WARN)
def _m_e4(tree, actual, residue):
    with open(os.path.join(tree, "lib/features/customer/wallet/x.dart"), "a") as f:
        f.write("Future<void> t() => wallet_transfer();\n")


@mutant("F")
def _m_f(tree, actual, residue):
    os.remove(os.path.join(tree, ".github/workflows/codeql.yml"))


def self_test(mutants=False):
    ok = True
    with tempfile.TemporaryDirectory() as tmp:
        tree, actual, residue, baseline = build_fixture(tmp)
        lines = audit(tree, actual, residue, baseline, sha="fixture", run_gate_self_test=False)
        # A7 is the gate's own suite; in a fixture tree there is no bash gate to run, so it is
        # expected to be the one FAIL and its absence is reported rather than hidden.
        fails = failed_ids(lines)
        if fails - {"A7", "A8"}:
            ok = False
            print("self-test: fixture is not clean, unexpected FAIL: %s" % sorted(fails - {"A7", "A8"}))
            for cid, st, msg in lines:
                if st == FAIL:
                    print("   %s %s" % (cid, msg))
        else:
            print("self-test: clean fixture produced %d line(s), 0 FAIL outside A7 (the gate suite is "
                  "not run in a fixture) and A8 (unbuilt by design) (%d PASS, %d WARN)" % (
                len(lines), sum(1 for _c, s, _m in lines if s == PASS),
                sum(1 for _c, s, _m in lines if s == WARN)))
        if not mutants:
            return ok

        covered = set()
        for cid, name, fn, expect in MUTANTS:
            with tempfile.TemporaryDirectory() as tmp2:
                tree2, actual2, residue2, baseline2 = build_fixture(tmp2)
                if cid == "A8":
                    baseline2["a8_commit_author_binding"]["built"] = True
                fn(tree2, actual2, residue2)
                got_lines = audit(tree2, actual2, residue2, baseline2, sha="mutant")
                got = {c for c, st, _m in got_lines if st == expect}
                covered.add(cid)
                if cid not in got:
                    ok = False
                    print("mutant %-4s %-8s STILL GREEN: the mutation did not produce %s %s (%s seen)" % (
                        cid, name, cid, expect, sorted({c for c, st, _m in got_lines if st == FAIL}) or "no FAIL"))
                else:
                    print("mutant %-4s %-8s red: %s" % (cid, name, sorted(got)))
        holes = sorted({c for c in (cid for cid, _s, _m in lines)} - covered - {"A7"})
        if holes:
            ok = False
            print("no mutant for: %s - a rule whose test has never been red is untested" % holes)
        print("mutants: %d case(s), every rule red at least once" % len(MUTANTS) if ok else
              "mutants: FAILURES above")
    return ok


# ----------------------------------------------------------------------------- repin

def repin(root):
    gate_rel = "tool/merge_gate.sh"
    gate = read_text(root, gate_rel)
    if gate is None:
        print("repin: %s is absent - refusing to write a baseline from nothing" % gate_rel, file=sys.stderr)
        return 2
    arrays = gate_arrays(gate)
    out = {}
    for key in ("REQUIRED_CONTEXTS", "MONEY_PATHS", "MONEY_RPCS", "CLIENT_PREFIXES"):
        if not arrays.get(key):
            print("repin: %s parsed empty out of %s - refusing to pin an empty list" % (key, gate_rel),
                  file=sys.stderr)
            return 2
        out[key] = arrays[key]
    for key in ("SECURITY_LANE", "CODE_LANE", "VERDICT_LOGIN"):
        val = gate_scalar(gate, key)
        if not val:
            print("repin: %s parsed empty out of %s" % (key, gate_rel), file=sys.stderr)
            return 2
        out[key] = val
    print(json.dumps(out, indent=2))
    return 0


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default=".")
    ap.add_argument("--actual", default="")
    ap.add_argument("--residue", default="")
    ap.add_argument("--baseline", default="tool/protection_baseline.json")
    ap.add_argument("--sha", default="")
    ap.add_argument("--summary", default="")
    ap.add_argument("--run-gate-self-test", action="store_true")
    ap.add_argument("--self-test", action="store_true")
    ap.add_argument("--mutants", action="store_true")
    ap.add_argument("--repin", action="store_true")
    args = ap.parse_args(argv)

    if args.repin:
        return repin(args.root)
    if args.self_test:
        return 0 if self_test(mutants=args.mutants) else 1

    # A checker that cannot read its baseline must refuse, not traceback. The
    # zero-input probe counts a traceback as a crash rather than a refusal, and it
    # is right to: a stack trace is not a decision. This mirrors
    # check_required_contexts.py, which refuses a missing baseline the same way.
    try:
        baseline = load_json(args.baseline)
    except FileNotFoundError:
        print("REFUSED: %s is missing, so there is no baseline to audit against" % args.baseline)
        return 2
    except json.JSONDecodeError as exc:
        print("REFUSED: %s is not valid JSON (%s), so there is no baseline to audit against"
              % (args.baseline, exc))
        return 2
    lines = audit(args.root, args.actual, args.residue, baseline, sha=args.sha,
                  run_gate_self_test=args.run_gate_self_test)
    text, counts = render(lines, args.sha)
    print(text)
    if args.summary:
        with open(args.summary, "w", encoding="utf-8") as f:
            f.write("### protection audit\n\n```\n" + text + "\n```\n")
    return 1 if counts[FAIL] else 0


if __name__ == "__main__":
    sys.exit(main())
