# The money chain: what production is missing below its own high-water

Measured 2026-12-07 against `prod-shape-dump-20261207-v5-5020db01.sql`
(2,737,027 bytes, sha256 `a36ee7213c28269ab88555b70191e8e42c0cdbd99a8c14a9ce57f4c4e085dccf`),
which is production's own catalog as `tool/shape_dump.py` read it.

Production's migration registry high-water is **877**. This document is about the files at or
below 877 whose objects production does not have. It exists because "apply everything above
877 in numeric order" is not a plan that can work while those are missing: the chain above 877
refuses without them, and it refuses by name.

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

## What this document does not claim

- It does not claim these twelve are the only gaps at or below 877. It claims that these ten files
  create objects production does not have. A file that only alters objects, or whose objects
  are all named by an earlier file, cannot be classified this way.
- It does not claim the chain above 877 is complete. It claims the chain above 877 cannot apply
  until these land, and it names which refusals come from which missing object:
  `900` and `903` need `865`'s four-argument pull; `919` needs `851`'s view; `984`, `985`,
  `999`, `1000` and `1001` need `856`'s returns path; `885` needs `875`'s level reader;
  `969` needs the gate helpers `876` installs.
- It is not a rehearsal result. A replay of the 35 files against a database built from this
  dump produced 15 refusals, and that database is not faithful enough to report from: it
  declares 981 functions and has 981, but 353 policies declared and 131 present, 186 triggers
  declared and 0 present, with no error text explaining the triggers. Those numbers are a
  finding about the load, not about production.
