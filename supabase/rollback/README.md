# Rollback files

What a file in this directory has to do. Four rules, all of them learned the hard
way on 2026-12-07. Read this before adding one.

## 1. A rollback that restores a body must re-assert the function's config

`CREATE OR REPLACE FUNCTION` writes `proconfig` from the SET clause of the
statement it is given. A restored body therefore carries the settings baked into
that body and nothing else, so restoring an old body silently resets any
`ALTER FUNCTION ... SET` that ran after that body was written.

So a rollback that restores a body ends the restore with:

    ALTER FUNCTION public.<name>(<exact signature>) SET search_path TO 'public', 'pg_temp';

Keep the body exactly as it is. The body is the reversal of the migration this
file is for; the ALTER is the restoration of a hardening this file was never
meant to reverse. Folding the two into one statement is how the next reader loses
the distinction.

Do not template the ALTER from a neighbouring function. 550 hardened fifty-one
functions and 840 hardened four; a comment that copies "550 and 840" onto a
function only 550 touched is a lie nobody checks. Derive the signature from the
`CREATE` in the file you are editing, and the migration number from the migration
that actually ran the ALTER.

And end the file with a postcheck that refuses rather than reports success:

```sql
DO $post$
DECLARE
  v_bad text;
BEGIN
  SELECT string_agg(p.oid::regprocedure::text, ', ') INTO v_bad
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname IN ('<the names this file restores>')
     AND NOT EXISTS (
       SELECT 1 FROM unnest(p.proconfig) c
        WHERE c LIKE 'search_path=%public%pg_temp%');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '<number> rollback: search_path hardening missing on %', v_bad;
  END IF;
END $post$;
```

Prove it fires before calling the file done: stub the functions without
`pg_temp`, run the file, watch it abort, then put the config back and watch it
pass. A guard nobody has seen refuse is a comment.

## 2. The test is the config, not the numbers

The question is not "is the ALTER later than this rollback's migration". It is:

> does the restored body's own SET clause disagree with the proconfig the
> function has now?

`601_admin_money_fixes_rollback.sql` is numbered above 550 and still undid it,
because the body it restores was written before the hardening. Any sweep that
compares numbers misses that file.

The other half matters as much. Eleven restores looked wrong to a name-and-number
sweep and were fine, because their bodies already carry
`SET search_path TO 'public', 'pg_temp'` in their own text. A rule applied by
name and number alone flags correct files and finds wrong ones by luck.

## 3. The sweep snapshot, 2026-12-07

Seven functions in six files restored a body whose own SET clause read
`search_path TO 'public'`, which resets proconfig and undoes 550 or 840:
`520 admin_delete_chat`, `523` and `526 create_order`,
`529 _settlement_escalation_sweep`, `547 platform_complaint_summary`, and in
`601` the three functions `_finalize_order_cancel`, `_wallet_credit` and
`wallet_refund`. All seven were fixed on 2026-12-07 by adding the config back and
a postcheck; those six files are the worked example.

Eleven restores looked wrong and were fine: `613` (two functions), `617` (four),
`621`, `632`, `830`, `958` and `985`.

Two classes are unswept, and this snapshot does not cover them: `617`'s
`get_merchant_deliveries` against 659's dynamic `ALTER FUNCTION ... OWNER TO`,
which is ownership rather than config and was never verified; and the fifteen
`RENAME` statements in 467 and 534, which are a name-collision class.

This is a snapshot with a date on it, not a standing count. If you add a rollback,
re-run the sweep instead of reading the number above as current.

## 4. A generated artifact is checked against the live source

If a file here, or the migration ledger, is generated, check it against the live
system on at least one property that a count would not catch. On 2026-12-07 a dump
matched production on four counts - tables, functions, constraints, policies - and
still marked all 2,367 of its columns NOT NULL, against production's 1,304 NOT NULL
and 1,068 nullable out of 2,372. The cause was in the transport: `tool/apply_migration.py:701`
builds each row with `str(row.get(k))`, so a JSON `false` becomes the string
`"False"`, and `shape_dump.py:276` tests `if not_null:`, where any non-empty string
is true. `attnotnull` is not a constraint row either, so no count of constraints
could have caught it.

The counts were true and the artifact was wrong. Compare a property whose value
carries its own type - a boolean, a nullability flag, an owner, a default - not
just how many of a thing there are.
