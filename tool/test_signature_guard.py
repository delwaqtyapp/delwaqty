#!/usr/bin/env python3
"""Prove check_signature_strings.py fails on the two shapes it exists for.

A guard that only passes is not a guard. These fixtures are the two defects that
reached this repo on the same day, reduced to their shape:

  1. a string naming fewer arguments than the definition, where a DEFAULT makes
     the call legal but the regprocedure string resolves to nothing (969);
  2. a string naming an argument count a later migration retired, where an
     earlier definition would otherwise make it look present (849).

Each fixture is a throwaway tree; the guard is run over it and the exit code and
message are asserted. No database, no network.
"""

import os
import subprocess
import sys
import tempfile

GUARD = os.path.join(os.path.dirname(os.path.abspath(__file__)), "check_signature_strings.py")

MIGRATION_DEFAULT = """\
CREATE OR REPLACE FUNCTION public.admin_has_permission(
  p_permission text,
  p_region_id uuid DEFAULT NULL)
RETURNS boolean LANGUAGE sql AS $$ SELECT true $$;
"""

TWO_ARG_THEN_THREE_ARG = {
    "supabase/migrations/001_captain.sql": """\
CREATE OR REPLACE FUNCTION public.captain_report_customer_refused(
  p_order_id uuid,
  p_note text)
RETURNS jsonb LANGUAGE sql AS $$ SELECT '{}'::jsonb $$;
""",
    "supabase/migrations/002_reversal.sql": """\
DROP FUNCTION IF EXISTS public.captain_report_customer_refused(uuid, text);
CREATE OR REPLACE FUNCTION public.captain_report_customer_refused(
  p_order_id uuid,
  p_note text DEFAULT NULL,
  p_reason_code text DEFAULT NULL)
RETURNS jsonb LANGUAGE sql AS $$ SELECT '{}'::jsonb $$;
""",
}


def build(files):
    root = tempfile.mkdtemp(prefix="sigguard-")
    for rel, body in files.items():
        path = os.path.join(root, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(body)
    return root


def run(root):
    proc = subprocess.run([sys.executable, GUARD, "--root", root],
                          capture_output=True, text=True)
    return proc.returncode, proc.stdout + proc.stderr


failures = []


def check(label, files, expect_code, expect_text):
    root = build(files)
    code, out = run(root)
    if code != expect_code:
        failures.append(f"{label}: exit {code}, expected {expect_code}\n{out}")
        return
    if expect_text and expect_text not in out:
        failures.append(f"{label}: output did not mention {expect_text!r}\n{out}")


# 1. the 969 shape: a one-argument string against a two-argument definition
check("defaulted-argument shape", {
    "supabase/migrations/001_admin.sql": MIGRATION_DEFAULT,
    "supabase/migrations/002_policy.sql": """\
DO $$ BEGIN
  IF to_regprocedure('public.admin_has_permission(text)') IS NULL THEN
    RAISE EXCEPTION 'missing';
  END IF;
END $$;
""",
}, 1, "admin_has_permission(text)")

# 2. the 849 shape: a two-argument string after a later migration retired it
check("retired-argument-count shape", dict(TWO_ARG_THEN_THREE_ARG, **{
    "supabase/tests/849_test.sql": """\
SELECT ok(has_function_privilege('anon',
  'public.captain_report_customer_refused(uuid,text)', 'EXECUTE'));
""",
}), 1, "captain_report_customer_refused(uuid,text)")

# 3. the same tree with the string corrected: the guard must go quiet, or it is
#    a wall rather than a check
check("corrected string passes", dict(TWO_ARG_THEN_THREE_ARG, **{
    "supabase/tests/849_test.sql": """\
SELECT ok(has_function_privilege('anon',
  'public.captain_report_customer_refused(uuid,text,text)', 'EXECUTE'));
""",
}), 0, "0 of 1 signature string(s)")

# 4. a precondition inside the migration that creates the shorter form is true
#    when that migration runs, even though a later one replaces it
check("point-in-time precondition passes", dict(TWO_ARG_THEN_THREE_ARG, **{
    "supabase/migrations/001_captain.sql": TWO_ARG_THEN_THREE_ARG["supabase/migrations/001_captain.sql"] + """\
DO $$ BEGIN
  IF to_regprocedure('public.captain_report_customer_refused(uuid,text)') IS NULL THEN
    RAISE EXCEPTION 'missing';
  END IF;
END $$;
""",
}), 0, "0 of 1 signature string(s)")

# 5. a string naming MORE arguments than the definition has is a defect too, and
#    the message has to say both counts: the first version of this check only
#    explained the defaulted-argument direction and let the other one through as
#    a generic mismatch
check("extra-argument string", {
    "supabase/migrations/001_orders.sql": """\
CREATE OR REPLACE FUNCTION public.create_order(p_user uuid, p_items jsonb)
RETURNS uuid LANGUAGE sql AS $$ SELECT gen_random_uuid() $$;
""",
    "supabase/tests/100_test.sql": """\
DO $$ BEGIN
  IF to_regprocedure('public.create_order(uuid,jsonb,text)') IS NULL THEN
    RAISE EXCEPTION 'missing';
  END IF;
END $$;
""",
}, 1, "3 argument(s)")

# 6. whitespace between the catalogue function and its parenthesis is the same
#    call; a check that only reads the tight spelling misses it
check("whitespace before the parenthesis", {
    "supabase/migrations/001_orders.sql": """\
CREATE OR REPLACE FUNCTION public.create_order(p_user uuid, p_items jsonb)
RETURNS uuid LANGUAGE sql AS $$ SELECT gen_random_uuid() $$;
""",
    "supabase/tests/100_test.sql": """\
DO $$ BEGIN
  IF to_regprocedure
       ('public.create_order(uuid,jsonb)') IS NULL THEN
    RAISE EXCEPTION 'missing';
  END IF;
END $$;
""",
}, 0, "0 of 1 signature string(s)")

# 7. a comma inside a quoted default does not separate arguments: reading it as
#    a separator makes the definition look like three arguments and the correct
#    string look wrong
check("comma inside a quoted default", {
    "supabase/migrations/001_label.sql": """\
CREATE OR REPLACE FUNCTION public.set_label(p_id uuid, p_label text DEFAULT 'a,b')
RETURNS void LANGUAGE sql AS $$ SELECT $$;
""",
    "supabase/tests/100_test.sql": """\
DO $$ BEGIN
  IF to_regprocedure('public.set_label(uuid,text)') IS NULL THEN
    RAISE EXCEPTION 'missing';
  END IF;
END $$;
""",
}, 0, "0 of 1 signature string(s)")

# 8. a function declared with OUT parameters has no RETURNS clause. The first
#    version's regex ran past the end of its argument list into the body and ate
#    the next definition with it, which is how a function defined eight lines
#    above the string that named it was reported as existing nowhere
check("OUT-parameter function does not swallow the next definition", {
    "supabase/migrations/001_wallet.sql": """\
CREATE OR REPLACE FUNCTION public.resolve_account(
  p_type text, p_id uuid, OUT o_type text, OUT o_id uuid)
 LANGUAGE plpgsql AS $$
BEGIN
  o_type := p_type; o_id := p_id;
END;
$$;
CREATE OR REPLACE FUNCTION public.my_wallet_summary(p_owner text, p_id uuid)
RETURNS jsonb LANGUAGE sql AS $$ SELECT '{}'::jsonb $$;
""",
    "supabase/tests/100_test.sql": """\
DO $$ BEGIN
  IF to_regprocedure('public.my_wallet_summary(text,uuid)') IS NULL THEN
    RAISE EXCEPTION 'missing';
  END IF;
END $$;
""",
}, 0, "0 of 1 signature string(s)")

# 9. an unreadable tree must not read as a clean one
empty = tempfile.mkdtemp(prefix="sigguard-empty-")
code, out = run(empty)
if code != 2:
    failures.append(f"empty tree: exit {code}, expected 2\n{out}")

if failures:
    for f in failures:
        print("FAIL " + f, file=sys.stderr)
    sys.exit(1)
print("signature guard self-test: 9 fixtures, all as expected")
