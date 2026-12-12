#!/usr/bin/env python3
"""LESSON-030 fixture-completeness scan (v2, generation-aware) — every
lives_ok block that calls a commission-posting RPC must carry the fixture
rows its gate requires, for THE ORDER GENERATION the call actually uses.

`_749_post_remittance_commissions` posts the merchant 3% ONLY when an
`order_direct_payments` row exists for the order. The $s20$ block called
`merchant_stop_remittance` directly but omitted the `direct_handoffs` +
`order_direct_payments` fixture rows — so the 3% silently never posted
(12 EGP missing on the full 400; no error, no exception, only the
ledger-row assertion exposed it). Same omission in $s21$ (test 22).

v1 checked this per BLOCK — and the pilot caught its false negative
(test 23, $s22$ path (b)): the block's only INSERT belonged to path (a)'s
order, but path (b) reassigns `o` to a NEW order, so the block-level
check passed while the new order had no fixture row. LESSON-036.

v2 (this file): tracks order-var generations (`o`/`ob`/`ob2` reassigned
with `gen_random_uuid()`, as scan 026 does) and requires, for every
`merchant_stop_remittance(` call, an `INSERT INTO
public.order_direct_payments` naming the SAME (var, generation) as the
call's obligation subquery (`WHERE order_id=<var>`), earlier in the same
block. `captain_confirm_remittance_qr(` calls keep the block-level check
— the token does not name the order statically. The rule is intentionally
UNIFORM (every call site's order carries the fixture, including no-op
calls where the RPC returns before settling — the fixture is inert
there; uniformity is what makes the check auditable). The
`to_regprocedure` existence guard and comment lines are not calls. A
missing `direct_handoffs` INSERT in the same block is reported
separately as a warning (same 533-shape fixture, not the commission
gate itself).

Usage: python3 scan_lesson030.py <test-file>
Exit 0 = 0 FAILs; exit 1 = FAILs found.
"""
import re
import sys

path = sys.argv[1]
lines = open(path).read().splitlines()

RE_OPEN = re.compile(r"SELECT\s+lives_ok\(\$(\w+)\$")
RE_GEN = re.compile(r'\b(o|ob|ob2)\s*:=\s*gen_random_uuid\(\)')
RE_STOP = re.compile(r"public\.merchant_stop_remittance\(")
RE_QR = re.compile(r"public\.captain_confirm_remittance_qr\(")
RE_ODP = re.compile(r"INSERT INTO public\.order_direct_payments\b")
RE_DH = re.compile(r"INSERT INTO public\.direct_handoffs\b")
RE_ORDER_VAR = re.compile(r"WHERE order_id=(\w+)")
RE_ODP_VAR = re.compile(r"VALUES\s*\(\s*(\w+)\s*,")

fails = []
warnings = []
stop_calls = 0
qr_calls = 0
unresolved = 0


def stmt_from(i):
    """Join the statement starting at line i (until the first ';')."""
    parts = []
    j = i
    while j < len(lines):
        parts.append(lines[j])
        if ';' in lines[j]:
            break
        j += 1
    return ' '.join(p.strip() for p in parts), j


# Pass 1: generation snapshot per line (after that line's assignments).
gen_at_line = []
gen = {}
for i, line in enumerate(lines):
    for m in RE_GEN.finditer(line):
        gen[m.group(1)] = gen.get(m.group(1), 0) + 1
    gen_at_line.append(dict(gen))


def key(var, line_idx):
    return (var, gen_at_line[line_idx].get(var, 0))


# Split into blocks: (tag, start_line_index, end_line_index).
blocks = []
cur = None
for i, line in enumerate(lines):
    m = RE_OPEN.search(line)
    if m:
        if cur is not None:
            blocks.append((cur[0], cur[1], i - 1))
        cur = (m.group(1), i)
if cur is not None:
    blocks.append((cur[0], cur[1], len(lines) - 1))

for tag, start, end in blocks:
    # order_direct_payments INSERTs in this block: (line, order_key).
    odp = []
    dh_lines = []
    i = start
    while i <= end:
        s = lines[i].strip()
        if RE_ODP.search(s):
            stmt, _j = stmt_from(i)
            mv = RE_ODP_VAR.search(stmt)
            if mv:
                odp.append((i, key(mv.group(1), i)))
            else:
                unresolved += 1
                fails.append(f"line {i + 1} (${tag}$): order_direct_payments "
                             f"INSERT whose VALUES order var could not be "
                             f"parsed — extend the scan (LESSON-036)")
        if RE_DH.search(s):
            dh_lines.append(i)
        i += 1
    odp_lines = [ln for ln, _k in odp]

    for i in range(start, end + 1):
        s = lines[i].strip()
        if s.startswith('--') or 'to_regprocedure' in s:
            continue
        if RE_STOP.search(s):
            stop_calls += 1
            stmt, _j = stmt_from(i)
            mv = RE_ORDER_VAR.search(stmt)
            if not mv:
                unresolved += 1
                fails.append(f"line {i + 1} (${tag}$): merchant_stop_remittance "
                             f"call whose obligation order var could not be "
                             f"resolved — extend the scan (LESSON-036)")
                continue
            okey = key(mv.group(1), i)
            before = [(ln, k) for ln, k in odp if ln < i and k == okey]
            if not before:
                fails.append(f"line {i + 1} (${tag}$): merchant_stop_remittance "
                             f"called for order {mv.group(1)} (gen {okey[1]}) "
                             f"with NO preceding INSERT INTO "
                             f"public.order_direct_payments for THAT "
                             f"generation in this block — the merchant 3% "
                             f"gate silently skips (LESSON-030/036)")
            if not [j for j in dh_lines if j < i]:
                warnings.append(f"line {i + 1} (${tag}$): merchant_stop_remittance "
                                f"called with NO preceding INSERT INTO "
                                f"public.direct_handoffs in this block "
                                f"(533-shape companion row)")
        elif RE_QR.search(s):
            qr_calls += 1
            # Block-level only: the token does not name the order statically.
            if not [j for j in odp_lines if j < i]:
                fails.append(f"line {i + 1} (${tag}$): captain_confirm_remittance_qr "
                             f"called with NO preceding INSERT INTO "
                             f"public.order_direct_payments in this block — "
                             f"the merchant 3% gate silently skips (LESSON-030)")
            if not [j for j in dh_lines if j < i]:
                warnings.append(f"line {i + 1} (${tag}$): captain_confirm_remittance_qr "
                                f"called with NO preceding INSERT INTO "
                                f"public.direct_handoffs in this block "
                                f"(533-shape companion row)")

print(f"lives_ok blocks: {len(blocks)}; merchant_stop_remittance calls: "
      f"{stop_calls} (generation-aware); captain_confirm_remittance_qr "
      f"calls: {qr_calls} (block-level)")
print(f"direct_handoffs warnings: {len(warnings)}")
for w in warnings:
    print("  WARN:", w)
print(f"TOTAL FAIL: {len(fails)}")
for f in fails:
    print("  FAIL:", f)
sys.exit(1 if fails else 0)
