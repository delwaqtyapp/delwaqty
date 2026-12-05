import os, re
SQL = os.environ.get('SCAN_SQL', '/home/hatch/workspace/delwaqty-settlement-fix/build/749_settlement_fix.sql')
sql = open(SQL).read()
lines = sql.splitlines()
defline = {}
for i,l in enumerate(lines,1):
    m = re.match(r"CREATE OR REPLACE FUNCTION public\.(\w+)\(", l)
    if m: defline[m.group(1)] = i
    m = re.match(r"CREATE TABLE (?:IF NOT EXISTS )?public\.(\w+)", l)
    if m: defline[m.group(1)] = i
sql_funcs = ['_749_clean_text','_749_trip_token_ok','_driver_region','_insurance_enabled',
 '_merchant_insurance_withdrawal_suspended','_merchant_region','_order_goods_value','driver_accepting_orders',
 'owner_set_governorate_rate','owner_set_individual_grace','owner_set_individual_rate','owner_set_platform_grace',
 'owner_set_platform_rate','owner_set_region_grace']
fails = []
for name in sql_funcs:
    start = defline[name]
    # body: from the AS $function$ after defline to the closing $function$;
    idx = sql.index("AS $function$", sql.index(f"CREATE OR REPLACE FUNCTION public.{name}("))
    end = sql.index("$function$;", idx)
    body = sql[idx:end]
    refs = set(re.findall(r"public\.(\w+)\s*\(", body)) | set(re.findall(r"(?:FROM|JOIN)\s+public\.(\w+)", body))
    for ref in refs:
        if ref in defline and defline[ref] > start:
            fails.append((name, start, ref, defline[ref]))
print("checked:", len(sql_funcs), "| LESSON-011 FAILs:", fails if fails else "0")
