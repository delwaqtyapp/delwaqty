#!/usr/bin/env python3
"""LESSON-026 ride-reuse scan — simulate rides liveness across the 749 test
file, in execution order.

Migration 335's partial unique index rides_one_active_delivery_per_order:
  CREATE UNIQUE INDEX ... ON public.rides (order_id)
  WHERE order_id IS NOT NULL AND status IN ('searching','matched','arrived','inTrip')
So a second INSERT INTO public.rides for the same order_id while the first
ride is still in an ACTIVE status violates 23505. The same applies to
UPDATE public.rides SET order_id=<o> (attaching a ride to an order).

Tracks, per variable generation (o / ob2 order vars; r / r2 ride vars,
reassigned with gen_random_uuid()):
  * live rides: (ride_var, ride_gen) -> order_key (order_var, order_gen)
    | None, status, alive
  * on INSERT INTO public.rides: parse the column list + each VALUES row
    (multi-row supported); if order_id is present and that order generation
    already has a live ACTIVE ride -> FAIL.
  * on UPDATE public.rides SET order_id=<o> WHERE id=<r>: attach the ride
    to that order generation; FAIL if another live ACTIVE ride already
    references it.
  * on DELETE FROM public.rides WHERE id=<r> / id IN (...) / order_id=<o>:
    mark the matching rides dead.

Usage: python3 scan_lesson026.py <test-file>
Exit 0 = 0 FAILs; exit 1 = FAILs found.
"""
import re
import sys

ACTIVE = {'searching', 'matched', 'arrived', 'inTrip'}

path = sys.argv[1]
lines = open(path).read().splitlines()

gen = {}          # var -> generation (o, ob2, r, r2, ...)
rides = []        # {id_var, id_gen, order_key|None, status, alive, line}
fails = []
inserts = []

RE_GEN = re.compile(r'\b(o|ob2|ob|r2|r)\s*:=\s*gen_random_uuid\(\)')
RE_RIDE_INS = re.compile(r'INSERT INTO public\.rides\(')
RE_RIDE_UPD = re.compile(r'UPDATE public\.rides SET order_id=(\w+) WHERE id=(\w+);')
RE_RIDE_DEL_ID = re.compile(r'DELETE FROM public\.rides WHERE id=(\w+);')
RE_RIDE_DEL_IN = re.compile(r'DELETE FROM public\.rides WHERE id IN \(([^)]+)\);')
RE_RIDE_DEL_ORD = re.compile(r'DELETE FROM public\.rides WHERE order_id=(\w+);')


def stmt_from(i):
    parts = []
    j = i
    while j < len(lines):
        parts.append(lines[j])
        if ';' in lines[j]:
            break
        j += 1
    return ' '.join(p.strip() for p in parts), j


def split_rows(s):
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
    return [x.strip() for x in s.split(',')]


def order_key(var):
    return (var, gen.get(var, 0)) if var else None


i = 0
while i < len(lines):
    ln = i + 1
    s = lines[i].strip()
    for m in RE_GEN.finditer(s):
        gen[m.group(1)] = gen.get(m.group(1), 0) + 1
    if RE_RIDE_INS.search(s):
        stmt, j = stmt_from(i)
        mcols = re.search(r'INSERT INTO public\.rides\(([^)]*)\)', stmt)
        cols = [c.strip() for c in mcols.group(1).split(',')] if mcols else []
        mvals = re.search(r'VALUES\s+(.*);\s*$', stmt)
        rows = split_rows(mvals.group(1)) if mvals else []
        has_order = 'order_id' in cols
        oi = cols.index('order_id') if has_order else -1
        si = cols.index('status')
        for row in rows:
            vals = split_vals(row)
            rid_var = vals[0]
            ovar = vals[oi] if has_order else None
            status = vals[si].strip("'")
            okey = order_key(ovar) if has_order else None
            inserts.append((ln, rid_var, ovar, status))
            if okey is not None:
                for rd in rides:
                    if rd['alive'] and rd['order_key'] == okey and rd['status'] in ACTIVE:
                        fails.append(
                            f"line {ln}: second ACTIVE ride for order {ovar} "
                            f"(gen {okey[1]}, status '{status}') while ride "
                            f"{rd['id_var']} (line {rd['line']}, status "
                            f"'{rd['status']}') still live")
            rides.append({'id_var': rid_var, 'id_gen': gen.get(rid_var, 0),
                          'order_key': okey, 'status': status,
                          'alive': True, 'line': ln})
        i = j + 1
        continue
    m = RE_RIDE_UPD.search(s)
    if m:
        ovar, rvar = m.group(1), m.group(2)
        okey = order_key(ovar)
        target = None
        for rd in rides:
            if rd['alive'] and rd['id_var'] == rvar and rd['id_gen'] == gen.get(rvar, 0):
                target = rd
        if target is None:
            fails.append(f"line {ln}: UPDATE order_id={ovar} — no live ride {rvar} found")
        else:
            for rd in rides:
                if rd is not target and rd['alive'] and rd['order_key'] == okey \
                        and rd['status'] in ACTIVE:
                    fails.append(
                        f"line {ln}: UPDATE attaches ride {rvar} to order {ovar} "
                        f"(gen {okey[1]}) while ride {rd['id_var']} (line "
                        f"{rd['line']}, status '{rd['status']}') still live ACTIVE")
            target['order_key'] = okey
    m = RE_RIDE_DEL_ID.search(s)
    if m:
        v = m.group(1)
        for rd in rides:
            if rd['alive'] and rd['id_var'] == v and rd['id_gen'] == gen.get(v, 0):
                rd['alive'] = False
    m = RE_RIDE_DEL_IN.search(s)
    if m:
        for v in [x.strip() for x in m.group(1).split(',')]:
            for rd in rides:
                if rd['alive'] and rd['id_var'] == v and rd['id_gen'] == gen.get(v, 0):
                    rd['alive'] = False
    m = RE_RIDE_DEL_ORD.search(s)
    if m:
        okey = order_key(m.group(1))
        for rd in rides:
            if rd['alive'] and rd['order_key'] == okey:
                rd['alive'] = False
    i += 1

print(f"rides INSERT sites: {len(inserts)}")
for ln, rid_var, ovar, status in inserts:
    print(f"  line {ln}: ride {rid_var} order={ovar} status='{status}'")
print(f"live ACTIVE rides at EOF: "
      f"{sum(1 for rd in rides if rd['alive'] and rd['status'] in ACTIVE)} "
      f"(informational only)")
print(f"TOTAL FAIL: {len(fails)}")
for f in fails:
    print("  FAIL:", f)
sys.exit(1 if fails else 0)
