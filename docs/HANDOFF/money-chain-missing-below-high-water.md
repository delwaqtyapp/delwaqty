# The money chain: what production is missing below its own high-water

Measured 2026-12-07 against `prod-shape-dump-20261207-v5-5020db01.sql`
(2,737,027 bytes, sha256 `a36ee7213c28269ab88555b70191e8e42c0cdbd99a8c14a9ce57f4c4e085dccf`),
which is production's own catalog as `tool/shape_dump.py` read it.

Production's migration registry high-water is **877**. This document is about the files at or
below 877 whose objects production does not have.

## Why these files are missing, and why the list keeps growing

**`910` was renumbered from `752` because `752` sits below the high-water, and a plain push of
it would have been skipped silently.** That is the mechanism, and it is worth stating plainly
before the list, because the list is a symptom and this is the disease.

A migration file that lands on master with a number below the current high-water is never
applied. No error is raised, no record is written, and nothing in the chain notices: the
applier takes the next number above the mark and moves on. The gap is invisible from the
registry, which stays internally consistent the whole time.

So the twelve files below are not one accident. They are what that mechanism produces, one file
at a time, whenever someone writes a migration whose number is already taken or already passed.
**It is not historical.** Any file numbered below 877 that lands today is also never applied,
and the gap grows while this document is being worked on. A note that lists twelve files
without naming why they are missing invites the reader to treat it as a one-off.

## The rule that makes the measurement valid

**A name absent from this dump is decisive only for objects in the schemas the dump covers.**

The dump declares 235 tables, 981 functions, 353 policies and 186 triggers in `public`. For
those, absence means the object does not exist on production. It carries **no extension-owned
objects at all**: `geography_columns`, `geometry_columns`, `raster_columns`,
`raster_overviews` and `spatial_ref_sys` appear zero times, there is no `net` schema, and no
`supabase_vault`. So an absence inside postgis, net, vault, cron or auth proves nothing, and a
file whose subject is one of those cannot be classified by this method at all.

Two further limits, both learned the hard way on the same day:

- **A name present is not a body present.** `CREATE OR REPLACE FUNCTION` on a name production
  already has leaves the name present whether or not the file ever ran. Seven files above 877
  look "applied" for exactly this reason; five of them can only be settled by comparing bodies,
  and two (`900`, `903`) by comparing signatures - production has the two-argument
  `cashier_sync_pull`, not the four-argument one they add.
- **`production_functions_2026_12_06.sql` is a match report, not an inventory.** It lists the
  100 functions whose bodies match no file. A function production does not have leaves no row
  in it, so its silence is not evidence of absence and its count is not evidence of presence.

Only a live `to_regprocedure` and `pg_get_functiondef` on production settle existence and body
together. Where the live catalog disagrees with the dump, the dump is what loses.

## What the dump is, and what replaying it can prove

**The dump is a declaration list sorted by object type, not an application order.** Tables come
first, then policies, then extensions, then triggers, then functions. Replaying it in file order
therefore cannot reproduce production's catalog, and no result from that replay is evidence
about the catalog.

The ordering shows up as three distinct classes of failure, all with the same cause:

- **Triggers.** All 186 `CREATE TRIGGER` statements sit at lines 5291-5476; the first function
  body in the file starts at 5785. Every one of them runs before the function it names exists,
  and each fails with an error that names the *function*, never the word "trigger":
  `ERROR: function _trg_admin_tables_owner_write() does not exist`. A grep of the load's error
  log for "trigger" returns nothing, which is why this looked like silent loss for an hour.
- **Policies.** 131 of 353 land. The ones that do not fail on the same missing functions
  (`_is_country_admin_uid`, `_admin_member_scope`, `is_merchant_owner`); the 131 that survive
  are those whose `USING` or `WITH CHECK` needs no function at all.
- **Tables.** 229 tables and 8 views are present against 235 tables declared. `public.chat_rooms`
  is declared at line 640 and its `CREATE TABLE` fails at 667 on
  `function next_chat_reference() does not exist`, a default calling a function defined later
  in the same file. `public.geo_places` and `public.regions` fail the same way. They are
  declared and absent, not missing from the dump.

Measured on a single-pass load: **981 of 981 functions, 131 of 353 policies, 0 of 186 triggers.**
An earlier load that reported 181 triggers was a two-pass load, and the second pass found the
functions the first had created. The number of passes was the variable; nothing about the load
flags was.

**The replay this document used is not a faithful load, and one more thing is wrong with it.**
The database the 35-file replay ran against does not have `public._merchant_region_id(uuid)`,
which the dump declares at line 11092 and a clean load of the same dump creates. So refusals
that name an object the dump declares are harness gaps until they are re-run on a database
built from the dump, and the 15 refusals already reported need re-attributing before any of them
is used to say which gap is unrepaired.

**A faithful rehearsal needs a PostgreSQL 17 target, and that is a requirement rather than a
caveat.** 570 of the dump's statements are `GRANT ... MAINTAIN` on the PostGIS catalog
relations, and a 16.2 harness rejects every one with `unrecognized privilege type "maintain"`.
Until there is a PG17 target, **the rehearsal cannot be the thing that decides whether the chain
is safe.**

What the replay *is* good for is what it has already been used for: function and table presence.
That is the edge of it.

## The files

Twelve in total: the **ten** whose every created object is absent from the dump (721, 788, 796,
851, 854, 855, 861, 864, 875, 876), plus **two** that read as partials and survived a second
pass - 856 (three of twelve absent, and the three are its tables) and 865 (two of three absent,
one of them the four-argument `cashier_sync_pull`).

Each row names the object that decides it: a table or view for the seven that create one,
because the dump declares every `public` table and view, and a function name for the five that
create none, because the dump declares 981 of those.

| file | creates | decisive object(s), occurrences in the dump |
| --- | --- | --- |
| `721_products_category_from_merchant_type.sql` | 1 function | `products_fill_category_from_merchant` - 0 |
| `788_delivery_recipient_contact.sql` | 1 table, 2 functions | `order_recipient_phones` - 0 |
| `796_cashier_create_shop.sql` | 1 function | `cashier_create_shop` - 0 |
| `851_wallet_accounting.sql` | 2 views, 4 functions | `account_day_totals` - 0, `account_wallet_balances` - 0 |
| `854_captain_open_obligations.sql` | 3 functions | `captain_open_obligations` - 0 |
| `855_insurance_owner_adjust.sql` | 1 table, 6 functions | `insurance_adjustments` - 0 |
| `856_cashier_returns.sql` | 3 tables, 9 functions | `pos_returns` - 0, `pos_return_lines` - 0, `pos_return_flags` - 0 |
| `861_driver_block_reason.sql` | 2 functions | `driver_block_reason` - 0 |
| `864_postgis_view_grants.sql` | 1 table, 0 functions | `_864_grants_audit` - 0 (see the note below) |
| `865_incremental_pull.sql` | 1 table, 2 functions | `pos_product_tombstones` - 0; and `cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)` - absent, while the two-argument form is present |
| `875_admin_default_permissions_by_level.sql` | 2 functions | `_admin_level_uid` - 0 |
| `876_admin_multi_role_and_denials.sql` | 2 tables, 10 functions | `admin_permission_denials` - 0, `admin_role_assignments` - 0 |

`856` was checked twice over because it read as a partial: three of its twelve objects absent
and nine present, which is the shape a name comparison gets wrong. It survives. The three
absent objects are its tables, and the one function of its twelve that the dump does declare -
`cashier_daily_close` - is present there with five arguments while `856`'s has six, adding
`p_opening_float`. Production has a pre-`856` `cashier_daily_close` and none of `856`'s returns
path.

## Why `864` is on the list but cannot be judged by this method

`864` is a grants sweep. Its own audit table, `public._864_grants_audit`, is a public table and
is absent, so the file never ran. But its subject - write-class grants on the PostGIS catalog
relations - is outside what the dump carries, so **this method cannot say whether the grants it
would have removed are still in place**. That is a live `pg_class.relacl` read on
`geography_columns`, `geometry_columns`, `raster_columns`, `raster_overviews` and
`spatial_ref_sys`, and until it is run, the grant state of those five relations is unknown
rather than unchanged.

## Order facts that the manifest does not declare

Two of the ten overlap a later file, and in both cases numeric order resolves it:

- **`851` must land before `919`.** `919` re-creates `account_day_totals` and `my_day_movement`
  with its sixth branch. Apply `919` first and `851` afterwards and the day totals silently
  lose the direct-payments branch. The reason is a re-creation, not a declared dependency, so
  nothing in `DEPENDENCIES.txt` will tell the next person.
- **`875` must land before `876`.** Both define `_default_admin_permissions_for`; `876` is
  above `875`, so `876`'s body wins.

No other file among the twelve is re-created or altered by any file above it.

## What the chain above 877 does about them, measured

**The replay protocol decides the answer, and the first one was wrong.** Replaying each file
with `psql -f` and no transaction gave 23 applied and 12 refused. Replaying the same 35 files
against the same database with `--single-transaction`, which is how `tool/apply_migration.py`
runs them, gives **21 applied and 14 refused**.

The three that moved - `999`, `1000` and `1001` - had applied in the first run only because
`985` refused partway and left its work committed, so their preconditions found a body written
by a migration that had just failed. Under a transaction the rollback is clean and all three
refuse, each naming the body it expected. A file that applies on another file's wreckage is not
evidence that the chain works, and every number in this document is from the transactional run.

**The honest list of refusals with nothing restored is 14:** 885, 900, 903, 906, 919, 929, 941,
942, 971, 985, 999, 1000, 1001, 1022.

## The restore set: five files

With the five applied in order under the same discipline, on a load repaired as described
below, the chain goes to **30 applied and 5 refused on a load whose tables and constraints
were both repaired**, and every one of the five is an
instrument limit rather than a gap:

```
906       the dump carries no extension-owned objects for its residue to measure
985       the dump carries zero INSERT statements, so the re-pinned row is NULL
999, 1000, 1001   cascades of 985
```

Repairing the tables without their constraints gives 28 applied and 7 refused instead: the
extra two are `971`'s missing primary key on `regions` and `1022`'s cascade of it. Both of the
two that moved were the instrument's fault, not the chain's. A repaired load that produces a
new false refusal is worse than an unrepaired one, because it looks faithful, and the number
to quote is 30 only with the repair it was earned by attached to it.

| file | resolves |
| --- | --- |
| `788_delivery_recipient_contact.sql` | `941:85` - the twelve-parameter `create_order` (788:275), and 942 with it |
| `851_wallet_accounting.sql` | `919:81` `account_day_totals`, and `my_day_movement(text,uuid,date)` (919:43-44) |
| `858_cashier_pull_available_only.sql` | `865:64` - see "body gaps" below |
| `865_incremental_pull.sql` | `900:30`, `903:26`, `929:37` - the four-argument `cashier_sync_pull` |
| `875_admin_default_permissions_by_level.sql` | `885:88` - the level reader |

**`875` is demonstrated, once the load is repaired.** Its guard (`875:65-75`) needs six objects;
five are present in the dump load and the sixth is `regions`, the table whose `CREATE TABLE`
fails there because its defaults call functions the dump defines later. The refusal it prints -
`875 aborted: 651 objects missing` - names a file rather than the object, which is worth fixing.
With `regions` present, 875 applies and `885` applies straight after it.

**The repair, and its limits.** `tool/repair_shape_dump_load.py` reads the dump, asks the
database which declared tables are absent, and re-emits exactly the statements the dump carries
for them - `CREATE TABLE`, then `ALTER TABLE ... ADD CONSTRAINT`, `CREATE INDEX`,
`CREATE POLICY`, `CREATE TRIGGER`. The dump declares 235 tables and the load creates 229; of the
six missing, three are repairable (`chat_rooms`, `drug_catalog`, `regions`) and three are not on
this harness: `_cashier_keys` needs `pgcrypto` (`extensions.gen_random_bytes` in a column
default), and `geo_admin_boundaries` and `geo_places` need PostGIS (`geometry` columns). That is
a named limitation of the instrument, not a finding about production, and the same is true of
the missing policies and triggers.

**The seven remaining absent files do not block the chain.** `721`, `796`, `854`, `855`, `861`,
`864` and `876` appear in none of the 35 refusals, and `969`, which might be expected to need
876's gate helpers, applied without it. They are absent from production without blocking the
deploy: a features-and-grants problem, not a deploy blocker. `864` stays in its own category -
its subject is the PostGIS grants, which this method cannot judge at all.

**What remains after the five is not a file problem:**

- `906:679` and `971:626` are the dump's own gaps (no extension objects to measure; `regions`
  declared at 2499 and not created).
- `985:1145` is a data limit: the dump carries zero `INSERT` statements, so the
  `cashier_policy_pins` row it re-pins has a NULL stored value and its `UPDATE` matches nothing.
  `999`, `1000` and `1001` are its cascades, and `1022` is 971's.
- `885:88` waits on 875.

**`856`'s returns path is repaired by the chain, by execution and not by reading.**
`984_cashier_returns_gap_restore.sql` applied with no refusal and no `856`; it creates
`_pos_return_commission` at 294 and `cashier_return_sale` at 374 from `856`'s text.

**`851` and `865` are not repaired by the chain, because the files that would repair them refuse
first.** Both are modify-migrations: they assert the object exists and then replace it, so on a
database that does not have it they raise before reaching their own `CREATE`.

- `919:81` - `919 A0: account_day_totals is missing`. Its guard block is `DO $a0$` at 34 with
  six `RAISE`s: the view (37-38), `order_direct_payments` (40-41), `my_day_movement(text,uuid,date)`
  (43-44), the exact column list (52-53), a view that already reads direct payments (57-58), and
  a source table missing from the definition (63-64). None can be skipped by a session setting.
- `900:30`, `903:26` and `929:37` - `cashier_sync_pull is missing, so there is nothing to cap`.
  `900`'s `CREATE OR REPLACE FUNCTION` is at line 32, **after** the guard at 25-30 that requires
  the four-argument function to exist.

Those guards are why "run the chain" is not by itself a repair, and they are a defect in their
own right. `900`, `903` and `929` used `ASSERT`, which `plpgsql.check_asserts = off` disables
silently, against the rule four other files state in words (`1001:52`, `881:51`, `985:68`,
`999:155`). That is fixed in its own change, with a harness that runs the files with the setting
off and proves they still refuse - on master's versions, `900` and `903` applied under that
setting and 900 installed the four-argument function on a database without 865's tables.

**The wallet has no repair anywhere.** `account_wallet_balances` is created only at
`851:334`, `my_wallet_summary(text,uuid)` only at `851:469`, `my_day_movement(text,uuid,date)`
only at `851:502`. `919:136` re-creates `my_day_movement` but refuses without it. So production
has the five ledgers and no view or RPC over them - which is why 851 is in the restore set.

## Body gaps: 837, carried by 881; and 858, required by 865

Two files below the high-water are applied in name only: every object they create is present on
production and the body is not theirs.

**837.** `881_carries_837_shift_float_correction.sql` refused during the first replay with

```
881 post: cashier_sync_push is not 837's body (live md5 badfe8fa8e90dfea559463a0ea6e0e07, length 31984)
```

and the md5 of the text between the dollar quotes, for every definition in the tree and for the
dump's own body:

```
631_cashier_sync_per_op_flags.sql:92             len=31984  md5=badfe8fa8e90dfea559463a0ea6e0e07
837_shift_float_correction.sql:53                len=32534  md5=9eefe3f5d4983c5801d31aaa22a4a7f1
881_carries_837_shift_float_correction.sql:120   len=32534  md5=9eefe3f5d4983c5801d31aaa22a4a7f1
dump:22410                                       len=31984  md5=badfe8fa8e90dfea559463a0ea6e0e07
```

Production's `cashier_sync_push` is byte for byte **631's** body, so **837 never applied there** -
the first gap in this document found by body rather than by name.

**But 837 is already carried, and the carrier works.** `881` installs 837's body when the live
one is `badfe8fa`, leaves when it is already `9eefe3f5`, and refuses otherwise. Its refusal above
was **the replay's fault, not the file's**: `881:108` hands its decision to the next statement
with `set_config('x881.push', ..., true)`, which is transaction-local, and the first replay ran
each file without a transaction, so the setting died and the install was skipped. The postcheck
then reported the body unchanged, which is what it should do.

Replayed the way the applier runs it, `881` applies and leaves:

```
cashier_sync_push    md5 9eefe3f5  len 32534   837's body, installed by 881
cashier_daily_close  five-argument form        gone, dropped by 881
cashier_daily_close  md5 103f581a  len 6462    984 replaced 881's six-argument close later
```

`881` is bounded, enumerated from the file: `cashier_sync_push` (`837:53`), `cashier_daily_close`
(dropped at `837:656`, re-created at `837:658`), and four ACL statements at `837:760-763`.

**858.** `865:64` asserts the live two-argument `cashier_sync_pull` is `7a4d017e` / 1361 - 858's
body - or `d1d3fa35` / 7144, the one it installs. **Production has neither: it has `9eaddd7d` /
1318.** Proved by execution: on a copy with 788 and 851 applied and 858 skipped, `865` refuses
with

```
865 A0: cashier_sync_pull is neither the 858 body this migration replaces (7a4d017e / 1361)
nor the body it installs (d1d3fa35 / 7144)
```

So 858 is a fourteenth gap of the same body kind, and it is why 858 is in the restore set even
though no object of its is missing.

**The lesson for every carrier written from here:** a carrier that hands its decision to a later
statement through a transaction-local setting is invisible to a replay that does not wrap the
file in a transaction, and the failure it produces looks exactly like the gap it was written to
close.

## Every body pin above 877, swept

All 74 md5 literals in the 35 files above 877 were compared against the body the dump carries
for that function:

| verdict | occurrences | distinct bodies |
| --- | --- | --- |
| the pinned body is the one production has | 15 | 10 |
| the pinned body is a tree body production does not have | 57 | 38 |
| not a function body at all | 2 | 1 |

The 57 splits into two different things:

- **15 occurrences (8 distinct) pin a body from a file BELOW 877** - production should already
  carry it and does not. They are in `881` (837's two bodies) and `984` (856's five).
- **42 occurrences (22 distinct) pin a body from a file AT OR ABOVE 877** - chain-internal
  preconditions of the "the live body must be X before I replace it" kind, satisfied when the
  chain runs in order.

`984`'s five are its own postchecks of the text it has just written, and `881`'s are what the
carrier closes. The one literal that matches nothing is in `910_704_repair_align_prod.sql`; it
is not a body md5 and nothing is claimed about it.

**The sweep's scope is the boundary worth remembering**: it scanned files above 877, because
that is where the chain is. `865` is below 877, so its pin on 858's body was outside the sweep
and the sweep did not find it - 858 came from a refusal. A sweep meant to find restore-set
members has to scan the files being restored, not only the chain that consumes them.

## Two lessons worth more than the file list

**A sweep for restore-set members must scan the files being restored, not only the chain that
consumes them.** The body-pin sweep above scanned the 35 files above 877, because that is what
the chain runs. `865` is below 877, so its pin on 858's body was outside the sweep, and the
refusal found it instead. The pins inside a file you are about to install are exactly as
load-bearing as the pins in the chain, and they are the ones nobody looks at, because the file
is presumed already fine.

**Body gaps are not rare, and the name method sees none of them.** 837 and 858 are the same
shape: every name the file creates is present on production, the body is not, and a file above
the high-water refuses until the older body is installed. That is what a database looks like
when files below its high-water never ran - the mechanism described at the top of this document,
seen from the one angle a name comparison cannot reach.

## What this document does not claim

- It does not claim the twelve are the only gaps at or below 877. It claims that these twelve
  files create objects production does not have. Two more files - **837** and **858** - are
  gaps of a different kind: every name they create is present and the body is not. A name
  comparison cannot see them, which is why the sweep in this document exists.
- It does not claim the chain above 877 is complete. It claims the chain applies on a database
  that has the five files in the restore set, and that with them, on a load whose tables and
  constraints are both repaired, it applies 30 of 35 - the five that remain being the
  instrument's limits, not the chain's. `969` applied without 876, so 876's gate helpers are
  not a prerequisite the chain actually enforces.
- **It does not claim that production's catalog is what the dump says it is.** The dump is the
  only witness for that, and no rehearsal on a database built from it can outrank it. Every
  statement in this document about what production has is a statement about what the dump
  says production has; a live `to_regprocedure` and `pg_get_functiondef` on production remain
  the only way to settle it, and that is the boundary on everything concluded today.
- It does not claim the replay behind these numbers is faithful. The load carries no data
  (`985`), no extension-owned objects (`906`), no PG17 `MAINTAIN` privileges (570 statements),
  and the three tables that need `pgcrypto` and PostGIS are absent. What the replay does decide
  is the restore set, because every refusal it produced is either resolved by one of the five
  or explained by one of those limits.
- **It does not claim that a migration the registry does not mention never ran.** A registry
  that records nothing is not evidence that nothing happened, and the body is the only witness
  from that side. Production carries `cashier_sync_push` at `badfe8fa` / 31984 and
  `cashier_daily_close(uuid,uuid,numeric,uuid,text)` at `cdf65031` / 4504, which are 837's
  **pre**-image rather than its post-image, and `cashier_daily_close` has no five-argument
  form at all. That is what says 837 never ran there; the registry says nothing either way.
  `pg_get_functiondef` on the live database is the only thing that settles it, which is the
  same boundary as the dump claim above, said from the other side.
