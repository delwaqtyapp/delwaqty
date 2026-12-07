# Restore run book: production's shape into an empty database

Written 2026-12-07, from a restore that has been run seven times into
`delwaqty_restore_v21` through `v29` on the staging project. Every number below was
measured against production `bttnlkmwhorjamzemwda` with the same queries that measured the
restore, on the same day. Nothing here is estimated.

**Class six differs from the other five and deserves its own sentence.** The dump carries
no `GRANT` line that mentions `MAINTAIN`, so a relation whose grant list includes `MAINTAIN`
loses the *whole line* - REFERENCES, TRIGGER and everything else on it - rather than losing
one privilege. **A dump that drops a line because of one privilege in it is worse than one
that drops the privilege, because the absence reads as "this relation had no grants" rather
than "this relation had grants that could not be expressed".** Measured: the money pass's
own load produced 11 relations granting REFERENCES or TRIGGER where production has about 100.

**The principle this run book is built on, because it is the one that failed us:** a check
that counts objects cannot see a category that is not an object. Default privileges, view
reloptions, column grants, function grants, publication membership and sequence values are
all invisible to an object count. Five of them passed every count in the rehearsal while
being absent from the artifact.

---

## 1. What the restore is for

Two purposes, and they are different:

* **Proving the backup.** A dump nobody has restored is a hope. This procedure turns the
  nightly artifact into a database and measures it.
* **A rehearsal target for a migration pass.** The restore reproduces production's shape,
  which is the only target where a migration that depends on production's actual catalog
  can be tested. CI builds from the migration chain and therefore never sees the problem.

## 2. The artifacts

Three files, generated from production's catalog, in this order, no hand preparation:

| order | file | what it is | size | md5 |
|---|---|---|---|---|
| 1 | `prod-auth-shape-20261207-v2.sql` | the `auth` schema: 27 tables, 4 functions, 9 types | 56,680 B | `d561c4fb6bec5eb50574df826792d16a` |
| 2 | `prod-shape-dump-20261207-v10.sql` | the `public` schema: 235 tables, 13 views, 981 functions, grants, default privileges, reloptions, publications, cron jobs | 2,727,388 B | `224b97ae4a9e3b450165c264249b3301` |
| 3 | `prod-auth-triggers-after-public-v2.sql` | the two triggers on `auth.users` that call `public` functions | 859 B | `9b85cc316131a006667d49a7cdbc0993` |

The order is not a preference. The 14 foreign keys to `auth.users` need the auth schema
first, and the two triggers need the public functions, so they are a third artifact rather
than a sentence in this document saying "run the auth script again at the end".

**The third artifact exists because a procedure with a choice in it is a procedure that
fails when the person running it is tired.** If the run stops after the public dump, users
can be created and nothing downstream happens - which looks like success.

## 3. The procedure

    createdb restore_YYYYMMDD                      # empty, nothing done to it
    psql -d restore_YYYYMMDD -f prod-auth-shape-20261207-v2.sql
    psql -d restore_YYYYMMDD -f prod-shape-dump-20261207-v10.sql
    psql -d restore_YYYYMMDD -f prod-auth-triggers-after-public-v2.sql

Restore as the role that owns the target database's `public` schema. On a hosted project
that is `postgres`; the statements that set default privileges for `postgres` require
membership in it and fail by name otherwise (12 in the auth artifact, 28 in the dump -
measured, and the only failures of that kind).

Then run the checks in section 5. **A restore that has not been measured is not a
restore**, and every check below compares the same query on both sides rather than
comparing a count against an expectation.

## 4. What the restore reproduces, and what it does not

Reproduces, measured into `delwaqty_restore_v29`:

    235 tables          15 views            1,756 functions (0 bodies differing)
    353 policies (0 definitions differing)   184 of 186 triggers (0 definitions differing)
    303 foreign keys    27 identity columns 2,367 columns (0 phantom NOT NULL, 0 lost defaults)
    235 tables with RLS 7 with FORCE RLS    9 view reloptions   19 publication members
    38 column grants    1,733 function ACLs 11 cron jobs (guarded, see below)

Does not reproduce:

* **Rows.** The shape dump is structure. A data restore is a different artifact.
* **Auth users, storage objects, vault secrets, cron history.**
* **Sequence values.** `SEQUENCES` emits start, increment, min, max and cycle; it never
  emits `last_value` and no `setval` appears in the artifact. **19 of production's 30
  sequences in `public` have advanced past their start**, so a restore that also loaded
  rows would collide on the first insert into those 19 tables. Today the dump carries no
  rows, so the collision is latent rather than immediate - it becomes real the moment a
  data load is added, which is the next artifact.
* **Relation ownership.** In `public`, `postgres` owns 235 tables, 13 views, 670 indexes,
  30 sequences and 1 composite type; `supabase_admin` owns **1 table, 2 views**, 1 index and
  2 composite types. **So three relations are owned by a role the dump does not reproduce,
  plus two composite types that no revoke acts on.** An earlier read reported "five", which
  was the three relations and the two composite types together - both true, and only the
  three is the number this check needs. The dump emits no `OWNER TO`, so every object belongs to the restoring
  role. `pg_has_role` answers differently as a result, and any security check that uses it
  answers differently too.
* **The platform's own objects**: 7 event triggers, the `supabase_admin` default-ACL rows,
  the `realtime` publication, and grants on postgis objects held by `supabase_admin`.

## 5. The checks

Run all of them on both sides. Each one compares a **set**, not a count, wherever a set is
possible: a count of 38 column grants on both sides is not the same claim as the same 38.

### 5.0 The role the check runs as

    SELECT current_user, session_user, (SELECT rolsuper FROM pg_roles WHERE rolname = current_user);

**Record both names in the output of every check, and fail the run if `rolsuper` is true.**
On production `postgres` is **not** a superuser (`rolsuper = false`) and `supabase_admin`
**is**. `pg_has_role(relowner, 'MEMBER')` returns true for every role under a superuser, so
a rehearsal that connects as `supabase_admin` passes ownership and privilege checks that
production would fail - a green result from the wrong role is worse than a red one. The
rehearsal must connect as the role production connects as, and if that is `postgres` then
the 3 `supabase_admin`-owned relations in `public` are the ones to watch.

### 5.1 Object fingerprint

Tables (extension-owned excluded), views, functions, policies, triggers, foreign keys,
identity columns, RLS flags. Compared as sets keyed by identity, and for functions by
`md5(prosrc)`, for policies by `qual`/`with_check` as text, for triggers by
`(tgname, tgrelid, tgfoid, tgtype, tgenabled)`.

### 5.2 Column grants - production 38, restore must be 38 identical

    SELECT n.nspname, c.relname, a.attname, r.rolname, x.privilege_type, x.is_grantable
      FROM pg_attribute a
      JOIN pg_class c ON c.oid = a.attrelid
      JOIN pg_namespace n ON n.oid = c.relnamespace
      CROSS JOIN LATERAL aclexplode(a.attacl) x
      LEFT JOIN pg_roles r ON r.oid = x.grantee
     WHERE a.attacl IS NOT NULL AND a.attnum > 0 AND NOT a.attisdropped
     ORDER BY 1, 2, 3, 4, 5;

**Provenance:** measured 2026-12-07 15:20. An earlier read that day reported 27 entries,
missing `suggestions` (10 columns) and `merchants.id` (1). The earlier figure came from a
dashboard results grid that renders about eleven rows at a time and whose first eleven rows
were `cashier_devices` alone, so a truncated grid read as a complete list. The two mistakes
to avoid: reading a paged grid as a full result, and counting only the tables that sort
first. The 38 stands, and the
disagreement is recorded here so the next person to re-measure knows it was resolved
rather than that this document is stale.

Production today: **38 entries over 5 tables** - `merchant_staff` 15 columns,
`cashier_devices` 11, `suggestions` 10, `merchants` 1 (`id`), `products` 1 (`id`), all
`authenticated` with SELECT only. `authenticated` holds **no table-level SELECT** on
`cashier_devices` or `merchant_staff`, so these grants are its only read path to either
table: a restore without them leaves the cashier app unable to read them, and the failure
is a permission error in the app rather than anything visible in the database.

### 5.3 Function grants - production 1,733 functions with an explicit ACL, restore must match

    SELECT p.oid::regprocedure::text, r.rolname, x.privilege_type, x.is_grantable
      FROM pg_proc p
      JOIN pg_namespace n ON n.oid = p.pronamespace
      CROSS JOIN LATERAL aclexplode(p.proacl) x
      LEFT JOIN pg_roles r ON r.oid = x.grantee
     WHERE n.nspname = 'public' AND p.proacl IS NOT NULL;

**Provenance:** measured 2026-12-07 15:20.

Production today: **1,733 functions, every one with an explicit ACL, and 0 left at the
default.** That is why this check is per-function and not a count: **there is no function
on production relying on the PUBLIC default, so the restore has one specific ACL to
reproduce for every single one of them.** The default matters: a newly created function is granted `EXECUTE` to `PUBLIC`,
so a restore that does not carry the revokes hands `PUBLIC` execute on every function,
including the `SECURITY DEFINER` ones. **This is the only defect in the list that makes a
restore less safe than production rather than merely less complete.**

### 5.4 Sequence values - after any data load

    SELECT schemaname, sequencename, last_value, increment_by FROM pg_sequences
     WHERE schemaname = 'public' ORDER BY 2;

Compare `last_value` per sequence, then prove it rather than reading it: in a throwaway
database, insert one row into each table whose id comes from a sequence and confirm no
collision. **19 of 30 sequences are advanced on production**, so 19 collisions are waiting
for the first data load.

### 5.5 Default privileges - production 30 rows (9 owned by `postgres`, 21 by `supabase_admin`), restore must produce the 9

    SELECT pg_get_userbyid(defaclrole), coalesce(n.nspname,''), defaclobjtype, defaclacl
      FROM pg_default_acl d LEFT JOIN pg_namespace n ON n.oid = d.defaclnamespace;

**Provenance:** measured 2026-12-07 15:20 - 30 rows, 9 owned by `postgres`, 21 by
`supabase_admin`. `public` alone holds two of them, one owned by each role, so the same 30
split two ways is not a disagreement; an earlier read that day reported 16 across `public`,
`graphql`, `graphql_public` and `supabase_functions`, which is a subset rather than a
different measurement. **The groups named here are the ones the read captured; the listing
was truncated after `supabase_admin`'s `cron` rows, so the named groups do not add up to 30
and no total should be inferred from them.**

The row that matters for the rewrite is one of the 9: owned by `postgres` in `public`,
`{postgres=arwdDxtm, authenticated=rxtm, service_role=arwdDxtm, backup=r, backup_ro=r}` -
no `anon` at all. A restore without it gives a table created afterwards the *target's*
default, which on a fresh Supabase project is `anon` and `authenticated` with full rights:
the hole migration 667 closed, reopened silently.

### 5.6 View reloptions - production 9, restore must be 9

    SELECT c.relname, c.reloptions FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
     WHERE n.nspname='public' AND c.reloptions IS NOT NULL;

`security_invoker` is the one that decides whether a view reads as its caller or as its
owner. Show the behaviour, not the setting: grant a non-party SELECT on the view and
compare the result with the option on and off. With it on, the caller's privileges are
consulted at the inner object and the query stops there; with it off, the view runs with
the owner's rights and the caller's privileges are never consulted.

### 5.7 Publication membership - production 19, restore must be 19

    SELECT pubname, schemaname, tablename FROM pg_publication_tables ORDER BY 1,2,3;

Without it, writes land and no client is told, and nothing errors.

### 5.8 Grants that were dropped whole

    SELECT n.nspname, count(DISTINCT c.relname)
      FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
      CROSS JOIN LATERAL aclexplode(c.relacl) x
     WHERE n.nspname IN ('public', 'supabase_functions')
       AND x.privilege_type IN ('REFERENCES', 'TRIGGER')
     GROUP BY 1;

Production is about 100; a load from the current artifact produced 11. **A gap by a factor
of nine is what this check looks like before it passes, and that is why it is here rather
than in a footnote.**

### 5.9 Money-table row counts and the registry

The three money tables' row counts, plus `supabase_migrations.schema_migrations`' count and
max version. **The registry has three columns - `version`, `name`, `statements` - and no
timestamp and no actor, so it cannot say who applied a migration or when. It never could.**
A pass that runs through the Management API should write its own actor row, because that is
more than production has ever recorded.

## 6. Known limits of the artifact, and how each one was found

| limit | consequence | how it was found |
|---|---|---|
| default privileges not carried (fixed) | new tables get the target's ACL, not production's | asking production, not reading the artifact |
| view reloptions not carried (fixed) | `security_invoker` absent, views read as owner | the parent read an absence as a defect and was right |
| column grants not carried (fixed) | `authenticated` cannot read `cashier_devices`/`merchant_staff` | a count of objects could not see it |
| publication membership not carried (fixed) | realtime silently dead | enumerating what a write needs to reach a client |
| cron jobs not carried (fixed) | sanctions never expire, retention never runs | reading `cron.job` |
| sequence values not carried | collisions on first data load | reading `pg_sequences` |
| relation ownership not carried | `pg_has_role` answers differently | reading `pg_class.relowner` |
| grants dropped whole when they contain `MAINTAIN` | a relation's REFERENCES and TRIGGER grants vanish with the privilege that could not be named | the dump read as text: no `GRANT` line mentions `MAINTAIN`, so any line containing it is absent in full |

**The "979 of 1,756 functions with explicit ACL" line that circulated on 2026-12-07 was a
false positive and is not a defect of the artifact.** The number came from comparing
explicit function ACLs on one side against all functions on the other; function grants were
out of the dump's scope at the time, which the tool's own comments recorded. That scope is
now closed. **The evidence is artifact `prod-shape-dump-20261207-v10.sql`, md5
`224b97ae4a9e3b450165c264249b3301`, regenerated 2026-12-07 14:42** - it carries 2,676
`GRANT EXECUTE` and 983 `REVOKE ... ON FUNCTION` statements against production's 1,733
explicitly-ACL'd functions. The regeneration history, so a citation is traceable: `v7` was
current until 14:34, `v8` added reloptions and column grants, `v9` added publication
membership, `v10` added the cron block.

## 7. What a migration pass through this restore does and does not fix

A pass applying the 36 files above version 877 raises the ceiling: production's registry
would read 877 through 1023 with no gaps above 877.

**It fills nothing below the ceiling.** The applier refuses a version at or below the
recorded high-water, so every hole below 877 can only arrive as a renumbered successor -
which is why 910 is a renumbered 752 and 881 carries 837. After a pass, production is the
repo from 879 upward, not the repo.

**The pass is a single reversible call.** The Management API accepts a multi-statement body
and honours transactions: `begin; create table ...; rollback; select count(*)` returns 0,
so the body runs as one session and a failure commits nothing. No file in the 36 contains
`CREATE INDEX CONCURRENTLY`, `VACUUM`, `CREATE DATABASE` or `ALTER SYSTEM`. One file,
`966`, contains `SET LOCAL lock_timeout = '10s'`, which requires a transaction block - it
works inside the wrapped body and fails outside it.

**Proven on staging, not on production.** Nothing in this section has been executed against
production, and it must not be until the owner has approved a pass.

### 7.1 The rehearsal of 7 December, and what it actually proved

Run against `delwaqty_restore_v29` (built from `v10`), connected as `replay_runner`
(`rolsuper = false`), the 36 files concatenated in **numeric** order inside one
transaction:

    ROLLED BACK: 885 aborted: the permission gate or the level reader is missing   (2.13s)
    peak relation locks 12, waiting 0
    after the rollback: publication members still 19, no partial state

**The pass does not complete, and the reason is a hole below the ceiling, not the ceiling.**
`885` requires `public._admin_level_uid(uuid)`; that function is created by
`875_admin_default_permissions_by_level.sql`, and **875 has no registry row on production.**
The applier refuses a version at or below the high-water, so 875 cannot be applied in place:
it has to arrive as a renumbered successor, the same pattern as 910 being a renumbered 752.
**Until that exists, a pass of the 36 stops at 885.**

**What the rehearsal did prove is the reversibility claim, on a real failure rather than on
a probe:** the body failed four files in, the transaction rolled back, and the database
afterwards is the database before. A failed pass means nothing happened.

**What the lock numbers are not.** 2.13 seconds, peak 12 relation locks, zero waiting, from
a pass that died in its first fifth of a second. **That is not a measurement of a full
pass's lock duration and must not be quoted as one.** A full-pass measurement needs a pass
that can complete.

### 7.2 The separation measurement, written down for the next run

The pass stopped at `885`, and `885` is the only file proven to be blocked by a hole below
the ceiling. The other 35 have not been run in order past that point, so **"which of the 36
need a file that is missing below the ceiling" is measured for one file out of 36.**

The measurement, ready to run: **27 of the 36 declare their own preconditions** through
`to_regprocedure('public.…')` and `to_regclass('public.…')` guards, which means the set
already states what it needs. For each declared object, ask production whether it exists,
and if it does not, ask whether any of the 36 creates it. Two outcomes and no third:

* **created by a file later in the set** → an ordering dependency, resolved by running the
  set in numeric order inside one transaction, which is what the pass does;
* **created by no file in the set** → a hole below the ceiling, and the pass cannot complete
  until a renumbered successor supplies it.

Declared preconditions per file, from the files themselves:

| file | functions | relations |
|---|---|---|
| `881_carries_837_shift_float_correction.sql` | 3 | 0 |
| `885_admin_appointment_hierarchy.sql` | 10 | 0 |
| `887_admin_review_withdrawal_region.sql` | 1 | 0 |
| `892_service_reviews_public_grants.sql` | 0 | 4 |
| `898_products_updated_at_trigger.sql` | 0 | 1 |
| `900_incremental_pull_cursor_cap.sql` | 1 | 0 |
| `903_incremental_pull_one_snapshot.sql` | 1 | 0 |
| `906_references_trigger_client_surface.sql` | 0 | 2 |
| `907_insurance_reassign_ledger_and_release.sql` | 1 | 2 |
| `908_insurance_consume_charges_holder.sql` | 1 | 0 |
| `910_704_repair_align_prod.sql` | 0 | 5 |
| `917_appointment_right_revoke_version.sql` | 4 | 1 |
| `919_direct_payments_day_totals.sql` | 1 | 2 |
| `929_pos_customer_balances.sql` | 2 | 2 |
| `941_invite_code_referral.sql` | 6 | 1 |
| `942_referral_free_delivery_week_unique.sql` | 0 | 2 |
| `945_pos_sale_idempotent_race_lock.sql` | 1 | 0 |
| `966_deliveries_view_update_revoke.sql` | 0 | 1 |
| `969_admin_save_merchant_delivery_policy.sql` | 4 | 0 |
| `971_user_region_write_path.sql` | 1 | 0 |
| `984_cashier_returns_gap_restore.sql` | 10 | 0 |
| `985_pos_credit_sale.sql` | 10 | 3 |
| `999_zero_value_return_records_the_goods.sql` | 2 | 1 |
| `1000_pos_create_sale_stamps_stock_applied.sql` | 2 | 0 |
| `1001_return_stock_rowcount.sql` | 2 | 0 |
| `1014_admin_clear_merchant_delivery_policy_fields.sql` | 2 | 0 |
| `1023_admin_payout_caps.sql` | 1 | 0 |

**Known result, measured:** `885` requires `public._admin_level_uid(uuid)`, no file in the 36
creates it, and `875_admin_default_permissions_by_level.sql` does - and `875` has no registry
row on production. That is the first hole-filling successor the pass needs, and its content
is approved to be 875 verbatim under a free number ≥ 1024.

**Not measured:** the other 26 files' declared objects against production. Until that runs,
the number of successors the pass needs is unknown and must not be quoted as one.

**One harness defect, recorded because it is the third of its kind tonight.** The first run
sorted filenames lexicographically, so `1000` executed before `879`, and the pass stopped on
`1000` for a precondition `985` had not installed yet. **The harness reordered the input and
then reported a defect in the input** - the same shape as a batch runner moving `CREATE
SCHEMA` after the enums. The rule: when a test fails on a precondition, check the order the
test ran things in before believing the precondition is missing.

## 8. What this run book cannot say

* It cannot say when or by whom any of production's 557 migrations were applied: the
  registry records neither.
* It cannot prove the default-privilege statements run as the role a real restore uses:
  the rehearsal restores as a role that is not a member of `postgres`, and the platform
  refuses to grant it. **The statements are proven to do what they say, not proven to run
  as that role.** Those are different claims and only the first one is tested.
* It cannot prove the cron statements land: `pg_cron` needs a database named `postgres`.
  What is proven is that the block is correct, convergent by job name, and that where
  `pg_cron` is absent it raises one notice naming all eleven skipped jobs instead of
  failing or dropping them silently.
