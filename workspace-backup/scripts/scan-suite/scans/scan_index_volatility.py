import os, re
p = os.environ.get('SCAN_SQL', '/home/hatch/workspace/delwaqty-settlement-fix/build/749_settlement_fix.sql')
sql = open(p).read()
# find all CREATE [UNIQUE] INDEX statements (ending with ;)
stmts = re.findall(r'CREATE\s+(?:UNIQUE\s+)?INDEX\s+IF NOT EXISTS\s+(\w+)\s*\n?\s*ON\s+([\w\.]+)\s*\((.*?)\)\s*(?:WHERE\s+(.*?))?;', sql, re.S|re.I)
print(f"index statements found: {len(stmts)}")
bad = []
for name, table, cols, where in stmts:
    # function calls: word(  (exclude plain column names, no paren)
    calls = re.findall(r'([A-Za-z_][A-Za-z0-9_]*)\s*\(', cols)
    w_calls = re.findall(r'([A-Za-z_][A-Za-z0-9_]*)\s*\(', where or '')
    # known IMMUTABLE functions on text/uuid/numeric
    IMMUTABLE_OK = {'coalesce','lower','upper','length','abs','round','btrim','trim','substr','substring','replace','concat','md5'}
    for c in calls + w_calls:
        if c.lower() not in IMMUTABLE_OK:
            bad.append((name, table, cols.strip().replace('\n',' '), c))
            print(f"NON-IMMUTABLE? index={name} table={table} cols=[{cols.strip()}] func={c}")
    if not calls and not w_calls:
        pass
print("total suspicious:", len(bad))
# also check for partial-index WHERE with functions and any other DATE( in index context
for m in re.finditer(r'DATE\s*\(', sql):
    line = sql[:m.start()].count('\n')+1
    print("DATE( at line", line, ":", sql[max(0,m.start()-80):m.start()+40].replace('\n',' '))
