import os, re
SQL = os.environ.get('SCAN_SQL', '/home/hatch/workspace/delwaqty-settlement-fix/build/749_settlement_fix.sql')
sql = open(SQL).read()
lines = sql.splitlines()
# def lines for 749 functions and tables
defline = {}
for i,l in enumerate(lines,1):
    m = re.match(r"CREATE OR REPLACE FUNCTION public\.(\w+)\(", l)
    if m: defline[m.group(1)] = i
    m = re.match(r"CREATE TABLE (?:IF NOT EXISTS )?public\.(\w+)", l)
    if m: defline[m.group(1)] = i
# each LANGUAGE sql function: def line + body (AS $function$ ... $function$;)
fails = []; checked = 0
for m in re.finditer(r"CREATE OR REPLACE FUNCTION public\.(\w+)\(([^)]*)\)\s*\n\s*RETURNS .*?LANGUAGE (sql|plpgsql)", sql, re.S):
    name, lang = m.group(1), m.group(3)
    if lang != 'sql': continue
    checked += 1
    start = sql.index("AS $function$", m.end())
    end = sql.index("$function$;", start)
    body = sql[start:end]
    start_line = sql[:m.start()].count("\n")+1
    refs = set(re.findall(r"public\.(\w+)\s*\(", body)) | set(re.findall(r"(?:FROM|JOIN)\s+public\.(\w+)", body))
    for ref in refs:
        if ref in defline and defline[ref] > start_line:
            fails.append((name, start_line, ref, defline[ref]))
print(f"LANGUAGE sql functions checked: {checked}")
print("LESSON-011 forward-reference FAILs:", fails if fails else "0")
# also list all LANGUAGE sql functions
print("LANGUAGE sql:", sorted(set(re.findall(r"CREATE OR REPLACE FUNCTION public\.(\w+)\([^)]*\)\s*\n\s*RETURNS .*?LANGUAGE sql", sql, re.S))))
