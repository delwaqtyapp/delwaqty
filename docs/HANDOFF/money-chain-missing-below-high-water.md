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

Replayed against `prod7`, a copy of the clean single-pass dump load: 23 of the 35 files above 877
apply, 12 refuse. What that says about the twelve:

**`856`'s returns path is repaired by the chain, by execution and not by reading.**
`984_cashier_returns_gap_restore.sql` applied with no refusal and no `856`; it creates
`_pos_return_commission` at 294 and `cashier_return_sale` at 374 from `856`'s text, and `999`
then applied on top of it. `985:645` and `985:720` re-create both bodies above that, and
`1001:76` re-creates `cashier_return_sale` again. **`984` does not depend on `856`; it carries
it.**

**`851` and `865` are not repaired, because the files that would repair them refuse first.**
Both are modify-migrations: they assert the object exists and then replace it, so on a database
that does not have it they raise before reaching their own `CREATE`.

- `919:81` - `919 A0: account_day_totals is missing`. Its guard block is `DO $a0$` at 34 with
  six `RAISE`s: the view (37-38), `order_direct_payments` (40-41), `my_day_movement(text,uuid,date)`
  (43-44), the exact column list (52-53), a view that already reads direct payments (57-58), and
  a source table missing from the definition (63-64). None can be skipped by a session setting.
- `900:30`, `903:26` and `929:37` - `cashier_sync_pull is missing, so there is nothing to cap`.
  `900`'s `CREATE OR REPLACE FUNCTION` is at line 32, **after** the guard at 25-30 that requires
  the four-argument function to exist.

Those four guards are the reason "run the chain" is not by itself a repair, and they are also a
defect in their own right: a file that can create an object but refuses on exactly the database
that needs it created. `900`, `903` and `929` use `ASSERT`, which `plpgsql.check_asserts = off`
disables silently, against the rule four other files state in words (`1001:52`, `881:51`,
`985:68`, `999:155`: "RAISE, never ASSERT").

**The wallet has no repair anywhere.** `account_wallet_balances` is created only at
`851:334`, `my_wallet_summary(text,uuid)` only at `851:469`, `my_day_movement(text,uuid,date)`
only at `851:502`. `919:136` re-creates `my_day_movement` but refuses without it. So production
has the five ledgers and no view or RPC over them.

## A thirteenth gap the name comparison could not see: 837

`837_shift_float_correction.sql` is below the high-water, and every object it creates is
present on production - which is why it is not in the table above and why this method
classifies it as applied. It is not.

`881_carries_837_shift_float_correction.sql` refused during the replay with

```
881 post: cashier_sync_push is not 837's body (live md5 badfe8fa8e90dfea559463a0ea6e0e07, length 31984)
```

and the md5 of the text between the dollar quotes, computed for every definition of that
function in the tree and for the dump's own body:

```
631_cashier_sync_per_op_flags.sql:92             len=31984  md5=badfe8fa8e90dfea559463a0ea6e0e07
837_shift_float_correction.sql:53                len=32534  md5=9eefe3f5d4983c5801d31aaa22a4a7f1
881_carries_837_shift_float_correction.sql:120   len=32534  md5=9eefe3f5d4983c5801d31aaa22a4a7f1
dump:22410                                       len=31984  md5=badfe8fa8e90dfea559463a0ea6e0e07
```

Production's `cashier_sync_push` is byte for byte **631's** body, and 837's is a different
text, so **837 never applied on production**. This is the "a name present is not a body
present" case with an instance attached, and it is the first gap in this document found by body
rather than by name.

**837 is bounded, enumerated from the file rather than inferred from the one comparison.** It
changes exactly two functions and their grants: `cashier_sync_push` at `837:53`, and
`cashier_daily_close` after a `DROP FUNCTION` at `837:656` and a re-create at `837:658`, with
`REVOKE`/`GRANT` at 760-763. Nothing else. Production's `cashier_daily_close` is a third body
again (`cdf65031`, 4,504 bytes) that matches neither 837's nor 856's, which is what a database
that ran neither file looks like.

One limit on all of it: it rests on the dump carrying production's real function bodies. It is
`pg_get_functiondef` output, so it should, and the one case that could be checked against a live
value - 881's own refusal, which printed production's md5 and length - matched the dump's body
exactly.

## Every body pin above 877, swept

The 837 finding came from one refusal. The same question applies to every file that asserts a
specific body, so all 74 md5 literals in the 35 files above 877 were compared against the body
the dump carries for that function:

| verdict | occurrences | distinct bodies |
| --- | --- | --- |
| the pinned body is the one production has | 15 | 10 |
| the pinned body is a tree body production does not have | 57 | 38 |
| not a function body at all | 2 | 1 |

The 57 splits into two different things, and only one is a gap:

- **15 occurrences (8 distinct) pin a body from a file BELOW 877** - production should already
  carry it and does not. All of them are in `881` (837's two bodies) and `984` (856's five).
- **42 occurrences (22 distinct) pin a body from a file AT OR ABOVE 877** - chain-internal
  preconditions of the "the live body must be X before I replace it" kind, satisfied when the
  chain runs in order.

`984`'s five are its own postchecks of the text it has just written, so they pass after 984
runs; that is why the raw count is 57 and the gap list is two functions.

The one literal that matches nothing is in `910_704_repair_align_prod.sql`; it is not a body
md5 and nothing is claimed about it.

## What this document does not claim

- It does not claim these twelve are the only gaps at or below 877. It claims that these twelve
  files create objects production does not have. A file that only alters objects, or whose
  objects are all named by an earlier file, cannot be classified this way.
- It does not claim the chain above 877 is complete. `984` supplies `856`'s returns path, but
  `919`, `900`, `903` and `929` refuse before they create anything, so `851` and `865` are not
  repaired by running the chain. `885` needs `875`'s level reader and `969` needs the gate
  helpers `876` installs.
- It does not claim the replay behind these numbers is faithful. It is not, for the reasons
  above, and no refusal list from it should be used until it is re-run on a database built from
  the dump against a PG17 target.
