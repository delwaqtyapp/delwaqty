# tool/

`pgharness.py` applies a chain of SQL files to a real PostgreSQL 17 in order, one
`psql` run per file so a failure names the file, then runs assertion files and
tears the cluster down. Run it with `python3 tool/pgharness.py --data-dir
/tmp/pgdata-x --apply a.sql --apply b.sql --run assert.sql`; `--mutation "<sql>"`
undoes one thing after the chain and exits 3 if the assertions still pass.

It needs `pgserver` and `psql` on PATH, and it runs as superuser, so RLS and role
gates are not exercised: stub them and name the stubs in the test header. The
docstring in the file is the full contract, including exit codes 1, 2 and 3.
