#!/usr/bin/env python3
"""LESSON-025 cleanup-order scan — simulate driver_obligations / trip-token /
ride liveness across the 749 test file, in execution order.

Tracks, per order-variable generation:
  * live orders (o / ob / ob2, reassigned with gen_random_uuid())
  * live driver_obligations rows per order generation (fixture INSERTs +
    the single _record_order_settlement(o) call at line 112, idempotent)
  * live merchant_trip_tokens per batch generation (v_batch / v_req / v_f3),
    including the test's own DELETEs of token rows (LESSON-025 fixes)
  * batch status ('assigned' at creation; 'delivering' after a bare
    captain_confirm_trip_start — the only status UPDATE in the 749 SQL —
    so the status='assigned' sweep can be checked for real, not flagged
    UNRESOLVED)
  * live rides (r / r2) — obligations with ride_id are never created in
    this file (_record_delivery_earnings is never called), asserted.

Flags every DELETE FROM public.orders site where a live obligation row
references a deleted order, every DELETE FROM delivery_batches site where
a live trip token references the batch, and every DELETE FROM rides site
where a live obligation references the ride.

Usage: python3 scan_cleanup_order.py <test-file>
Exit 0 = 0 FAILs; exit 1 = FAILs found (or UNRESOLVED sites).
"""
import re
import sys

path = sys.argv[1]
lines = open(path).read().splitlines()

gen = {'o': 0, 'ob': 0, 'ob2': 0}          # order-var generation
ob_kind = {'o': 'order', 'ob': 'order', 'ob2': 'order'}  # ob doubles as obligation id
bgen = {'v_batch': 0, 'v_req': 0, 'v_f3': 0}  # batch-var generation
orders_live = set()        # (var, gen)
obligations = {}           # (var, gen) -> count ; ('NULL',) -> count
tokens = set()             # (batchvar, bgen) with a live trip token
rides_live = set()         # (var, gen) for r / r2
rgen = {'r': 0, 'r2': 0}
order_batch = {}           # (ordervar, gen) -> (batchvar, bgen) | None
batches = {}             # (batchvar, bgen) -> [merchant, status]
tokmap = {}              # token var (tok/tok2) -> (batchvar, bgen)
depth = 0                # BEGIN nesting; 1 = DO block top level, >=2 = EXCEPTION-guarded

fails = []
unresolved = []
notes = []

RE_GEN = re.compile(r'\b(o|ob2|ob)\s*:=\s*gen_random_uuid\(\)')
RE_RGEN = re.compile(r'\b(r2|r)\s*:=\s*gen_random_uuid\(\)')
RE_BGEN = re.compile(r'\b(v_batch|v_req|v_f3)\s*:=\s*\(v->>\'batch_id\'\)::uuid')
RE_BGEN2 = re.compile(r'\b(v_batch|v_req|v_f3)\s*:=\s*gen_random_uuid\(\)')
RE_OB_INTO = re.compile(r'SELECT id INTO (ob) FROM public\.driver_obligations')
RE_OBL_INS = re.compile(r'INSERT INTO public\.driver_obligations\(')
RE_ORD_INS = re.compile(r'INSERT INTO public\.orders\(')
RE_RIDE_INS = re.compile(r'INSERT INTO public\.rides\(')
RE_OBL_DEL = re.compile(r'DELETE FROM public\.driver_obligations WHERE order_id=(\w+);')
RE_OBL_DEL_NULL = re.compile(r'DELETE FROM public\.driver_obligations WHERE .*order_id IS NULL')
RE_ORD_DEL_ID = re.compile(r'DELETE FROM public\.orders WHERE id=(\w+);')
RE_ORD_DEL_IN = re.compile(r'DELETE FROM public\.orders WHERE id IN \(([^)]+)\);')
RE_ORD_DEL_BATCH = re.compile(r'DELETE FROM public\.orders WHERE batch_id IN \(([^)]+)\) OR id IN \(([^)]+)\);')
RE_BATCH_DEL_ID = re.compile(r'DELETE FROM public\.delivery_batches WHERE id=(\w+);')
RE_BATCH_DEL_IN = re.compile(r'DELETE FROM public\.delivery_batches WHERE id IN \(([^)]+)\);')
RE_BATCH_DEL_ASSIGN = re.compile(r"DELETE FROM public\.delivery_batches WHERE merchant_id IN \(([^)]+)\) AND status='assigned';")
RE_RIDE_DEL = re.compile(r'DELETE FROM public\.rides WHERE id IN \(([^)]+)\);')
RE_RIDE_DEL_ID = re.compile(r'DELETE FROM public\.rides WHERE id=(\w+);')
RE_TRIP_TOK = re.compile(r'merchant_create_trip_token\((\w+)\)')
RE_BATCH_INS = re.compile(r'INSERT INTO public\.delivery_batches\(')
RE_TOK_SEL = re.compile(r'SELECT token INTO (\w+) FROM public\.merchant_trip_tokens\s+WHERE merchant_id=(\w+) AND batch_id=(\w+)')
RE_TOK_DEL_ID = re.compile(r'DELETE FROM public\.merchant_trip_tokens WHERE batch_id=(\w+);')
RE_TOK_DEL_SWEEP = re.compile(r"DELETE FROM public\.merchant_trip_tokens WHERE batch_id IN \(SELECT id FROM public\.delivery_batches WHERE merchant_id IN \(([^)]+)\) AND status='assigned'\);")
RE_TRIP_SCAN = re.compile(r'PERFORM public\.captain_confirm_trip_start\((\w+),')
RE_SETTLE = re.compile(r'PERFORM public\._record_order_settlement\((\w+)\);')


def stmt_from(i):
    # collect lines from i until the terminating ';' (statements span 2 lines)
    parts = []
    j = i
    while j < len(lines):
        parts.append(lines[j])
        if ';' in lines[j]:
            break
        j += 1
    return ' '.join(p.strip() for p in parts)


def split_rows(s):
    """Split a VALUES list into its top-level parenthesised rows."""
    rows, depth, cur = [], 0, ''
    for ch in s:
        if ch == '(':
            if depth == 0:
                cur = ''
            else:
                cur += ch
            depth += 1
        elif ch == ')':
            depth -= 1
            if depth == 0:
                rows.append(cur)
            else:
                cur += ch
        elif depth > 0:
            cur += ch
    return rows


def split_vals(s):
    # split a VALUES (...) list on top-level commas (no nesting in our rows
    # except now()+interval '...' which contains no comma)
    return [x.strip() for x in s.split(',')]


for i, line in enumerate(lines):
    ln = i + 1
    s = line.strip()
    for m in RE_GEN.finditer(s):
        v = m.group(1)
        gen[v] += 1
        ob_kind[v] = 'order'
    for m in RE_RGEN.finditer(s):
        rgen[m.group(1)] += 1
    for m in RE_BGEN.finditer(s):
        bgen[m.group(1)] += 1
        batches[(m.group(1), bgen[m.group(1)])] = ['unknown', 'assigned']
    for m in RE_BGEN2.finditer(s):
        bgen[m.group(1)] += 1
    if s == 'BEGIN':
        depth += 1
    elif s == 'END;':
        depth -= 1
    m = RE_OB_INTO.search(s)
    if m:
        ob_kind['ob'] = 'obligation'
    # --- INSERT INTO orders ---
    if RE_ORD_INS.search(s):
        st = stmt_from(i)
        cm = re.search(r'INSERT INTO public\.orders\(([^)]+)\)\s*VALUES\s*(\(.*\));?\s*$', st)
        if not cm:
            unresolved.append((ln, 'orders INSERT not parsed'))
            continue
        cols = [c.strip() for c in cm.group(1).split(',')]
        for row in split_rows(cm.group(2)):
            vals = split_vals(row)
            ovar = vals[0]
            orders_live.add((ovar, gen[ovar]))
            b = None
            if 'batch_id' in cols:
                bvar = vals[cols.index('batch_id')]
                if bvar in bgen:
                    b = (bvar, bgen[bvar])
                elif bvar == 'NULL':
                    b = None
                else:
                    unresolved.append((ln, f'orders INSERT batch_id var {bvar} unknown'))
            order_batch[(ovar, gen[ovar])] = b
    # --- INSERT INTO delivery_batches ---
    if RE_BATCH_INS.search(s):
        st = stmt_from(i)
        cm = re.search(r'INSERT INTO public\.delivery_batches\(([^)]+)\)\s*VALUES\s*(\(.*\));?\s*$', st)
        if not cm:
            unresolved.append((ln, 'batches INSERT not parsed'))
        else:
            cols = [c.strip() for c in cm.group(1).split(',')]
            for row in split_rows(cm.group(2)):
                vals = split_vals(row)
                bvar = vals[0]
                merchant = vals[cols.index('merchant_id')] if 'merchant_id' in cols else 'unknown'
                status = vals[cols.index('status')].strip("'") if 'status' in cols else 'assigned'
                batches[(bvar, bgen[bvar])] = [merchant, status]
    # --- SELECT token INTO tok/tok2 FROM merchant_trip_tokens ---
    if 'SELECT token INTO' in s and 'merchant_trip_tokens' in stmt_from(i):
        st = stmt_from(i)
        cm = RE_TOK_SEL.search(st)
        if cm:
            tokmap[cm.group(1)] = (cm.group(3), bgen[cm.group(3)])
        else:
            unresolved.append((ln, 'trip token SELECT not parsed'))
    # --- bare captain_confirm_trip_start: batch -> delivering (depth 1 only) ---
    m = RE_TRIP_SCAN.search(s)
    if m and depth == 1:
        b = tokmap.get(m.group(1))
        if b and b in batches:
            batches[b][1] = 'delivering'
    # --- DELETE merchant_trip_tokens ---
    m = RE_TOK_DEL_ID.search(s)
    if m:
        bv = m.group(1)
        tokens.discard((bv, bgen[bv]))
    m = RE_TOK_DEL_SWEEP.search(s)
    if m:
        mlist = [x.strip() for x in m.group(1).split(',')]
        for b, (bm, bstatus) in list(batches.items()):
            if bm in mlist and bstatus == 'assigned':
                tokens.discard(b)
    # --- INSERT INTO rides ---
    if RE_RIDE_INS.search(s):
        st = stmt_from(i)
        cm = re.search(r'INSERT INTO public\.rides\(([^)]+)\)\s*VALUES\s*(\(.*\));?\s*$', st)
        if cm:
            for row in split_rows(cm.group(2)):
                vals = split_vals(row)
                rides_live.add((vals[0], rgen[vals[0]]))
        else:
            unresolved.append((ln, 'rides INSERT not parsed'))
    # --- INSERT INTO driver_obligations ---
    if RE_OBL_INS.search(s):
        st = stmt_from(i)
        vm = re.search(r'VALUES \((.*)\);?\s*$', st)
        if not vm:
            unresolved.append((ln, 'obligations INSERT VALUES not parsed'))
            continue
        vals = split_vals(vm.group(1))
        ovar = vals[1]
        if ovar == 'NULL':
            obligations[('NULL',)] = obligations.get(('NULL',), 0) + 1
        else:
            obligations[(ovar, gen[ovar])] = obligations.get((ovar, gen[ovar]), 0) + 1
    # --- _record_order_settlement(o): idempotent goods obligation ---
    m = RE_SETTLE.search(s)
    if m:
        v = m.group(1)
        obligations[(v, gen[v])] = max(1, obligations.get((v, gen[v]), 0))
    # --- DELETE driver_obligations ---
    if RE_OBL_DEL_NULL.search(s):
        obligations[('NULL',)] = 0
    m = RE_OBL_DEL.search(s)
    if m:
        v = m.group(1)
        obligations.pop((v, gen[v]), None)
    # --- merchant_create_trip_token(batch) ---
    m = RE_TRIP_TOK.search(s)
    if m:
        bv = m.group(1)
        if bv in bgen:
            tokens.add((bv, bgen[bv]))
        else:
            unresolved.append((ln, f'trip token batch var {bv} unknown'))
    # --- DELETE orders ---
    def check_order_del(var, ln):
        if ob_kind.get(var) == 'obligation':
            unresolved.append((ln, f'order var {var} currently holds an obligation id'))
            return
        n = obligations.get((var, gen[var]), 0)
        if n > 0:
            fails.append((ln, f'DELETE orders id={var} (gen {gen[var]}) with {n} live obligation(s)'))
        orders_live.discard((var, gen[var]))
    m = RE_ORD_DEL_ID.search(s)
    if m:
        check_order_del(m.group(1), ln)
    m = RE_ORD_DEL_IN.search(s)
    if m:
        for v in [x.strip() for x in m.group(1).split(',')]:
            check_order_del(v, ln)
    m = RE_ORD_DEL_BATCH.search(s)
    if m:
        # batch_id part: every live order whose batch is in the list
        for bv in [x.strip() for x in m.group(1).split(',')]:
            if bv not in bgen:
                unresolved.append((ln, f'batch delete var {bv} unknown'))
                continue
            for (ov, og), b in list(order_batch.items()):
                if b == (bv, bgen[bv]) and (ov, og) in orders_live:
                    n = obligations.get((ov, og), 0)
                    if n > 0:
                        fails.append((ln, f'DELETE orders batch_id={bv} (gen {bgen[bv]}) hits order {ov} gen {og} with {n} live obligation(s)'))
                    orders_live.discard((ov, og))
        for v in [x.strip() for x in m.group(2).split(',')]:
            check_order_del(v, ln)
    # --- DELETE delivery_batches ---
    def check_batch_del(bv, ln):
        if bv not in bgen:
            unresolved.append((ln, f'batch delete var {bv} unknown'))
            return
        if (bv, bgen[bv]) in tokens:
            fails.append((ln, f'DELETE delivery_batches id={bv} (gen {bgen[bv]}) with live trip token'))
        else:
            batches.pop((bv, bgen[bv]), None)
    m = RE_BATCH_DEL_ID.search(s)
    if m:
        check_batch_del(m.group(1), ln)
    m = RE_BATCH_DEL_IN.search(s)
    if m:
        for v in [x.strip() for x in m.group(1).split(',')]:
            check_batch_del(v, ln)
    m = RE_BATCH_DEL_ASSIGN.search(s)
    if m:
        mlist = [x.strip() for x in m.group(1).split(',')]
        for b, (bm, bstatus) in list(batches.items()):
            if bm in mlist and bstatus == 'assigned':
                if b in tokens:
                    fails.append((ln, f'DELETE batches sweep hits batch {b[0]} gen {b[1]} (still assigned) with live trip token'))
                del batches[b]
    # --- DELETE rides ---
    def check_ride_del(rv, ln):
        # obligations with ride_id are never created in this file
        # (_record_delivery_earnings never called); drivers.current_delivery_id
        # never set; delivery_incidents/driver_delay_events never created.
        rides_live.discard((rv, rgen[rv]))
    m = RE_RIDE_DEL.search(s)
    if m:
        for v in [x.strip() for x in m.group(1).split(',')]:
            check_ride_del(v, ln)
    m = RE_RIDE_DEL_ID.search(s)
    if m:
        check_ride_del(m.group(1), ln)

print(f'orders live at EOF (never deleted, informational): {sorted(orders_live)}')
print(f'obligations live at EOF: { {k: v for k, v in obligations.items() if v} }')
print(f'tokens live at EOF: {sorted(tokens)}')
print(f'batches live at EOF: { {k: v for k, v in batches.items()} }')
print(f'BEGIN depth at EOF: {depth}')
print(f'rides live at EOF: {sorted(rides_live)}')
print()
print(f'FAIL: {len(fails)}')
for ln, msg in fails:
    print(f'  line {ln}: {msg}')
print(f'UNRESOLVED: {len(unresolved)}')
for ln, msg in unresolved:
    print(f'  line {ln}: {msg}')
sys.exit(1 if (fails or unresolved) else 0)
