# Chain refusal run book

For the operator applying the post-877 chain to production, and for anyone reading a refused
file at three in the morning. Companion to
[HANDOFF/money-chain-missing-below-high-water.md](HANDOFF/money-chain-missing-below-high-water.md),
which says what is missing and why; this file says what to do when a file stops.

## The two rules

**1. A refusal naming a missing object is never resolved by re-running the file.**

The file did not create the object it needs, and running it again cannot. A second run does one
of two things, and both are worse than stopping: it refuses identically, so the run cost time
and taught nothing, or it succeeds because something else changed the target in between, so the
run no longer knows which state it applied to. If a file refuses because an object is missing,
find the file that creates that object, apply that, and then come back. `875` says this in its
own refusal now, naming each missing prerequisite with the file that owes it.

**2. Run each file under `--single-transaction`, the way the applier does.**

Without it a failed file leaves its committed wreckage behind, the next file sees a state
neither the author nor the operator intended, and later files pass on top of it. That is not
theory: replaying the same 35 files with and without a transaction gives 21 and 23 applied
respectively, and only the transactional number means anything. A file's refusal is only
informative if the file's own writes are gone when it refuses.

## What a refusal means

Every refusal on this chain is one of three things. Decide which before touching anything.

| Kind | How you recognise it | What it means | What to do |
|---|---|---|---|
| **Instrument** | The refusal names something the load or harness cannot have: a row, an extension-owned object, a table needing `pgcrypto` or PostGIS | The rehearsal is limited, the chain is fine | Nothing. Record it as an instrument limit and keep going |
| **Prerequisite** | The refusal names a missing object and, since `875`, the file that creates it | A restore-set file or a lower file has not been applied | Apply the named file, then the one that refused |
| **Real** | The refusal names an object that should exist on this target, or a body that is not the body the file expects | The target is not in the state the chain assumes | Stop. Establish what is actually installed before applying anything else |

The distinction that matters most is between the last two, because both name a missing or
unexpected object. The question that separates them: **does the file that owes the object
exist, and has it been applied to this target?** If the owing file exists and is applied, the
target is in the wrong state and you stop. If it exists and is not applied, you have a
prerequisite. If it does not exist, you have an instrument limit or a real gap, and you are
past what a refusal can tell you.

## The five refusals this chain produces on a repaired load

On a load whose tables and constraints are both repaired, with the restore set applied, the
chain applies 30 of 35. These are the five, with what each one means.

**`906` at line 679**

```
906: the measured residue changed: expected {net._http_response, net.http_request_queue, ...}
```

The file measures what is left over after its own work by comparing a catalog snapshot against
a list it carries. The shape dump has no extension-owned objects at all, so on a load built from
it the residue is not what the file expects. **Instrument.** On production this measures the
real residue, and a refusal there is a finding: some extension object appeared or disappeared.
Do not add the new name to the expected list to make it pass; that is how a guard stops
guarding.

**`985` at line 1145**

```
985: the re-pin of pos_debt_ledger touched 0 row(s) of cashier_policy_pins, expected exactly 1
(stored pin <NULL>, computed cf8...)
```

`985` re-pins a row that records which body of a function is installed. The dump carries zero
`INSERT` statements, so on a load built from it there is no row to touch. **Instrument.** On
production the row exists, and `stored pin <NULL>` there would mean the pin row was never
written or was deleted, which is a finding about production and not about the file.

**`999` at line 170, `1000` at line 67, `1001` at line 74**

```
999:  precondition failed: cashier_return_sale is not 985's body (md5 ..., length ...)
1000: pos_create_sale stamps stock_applied: the ten-argument pos_create_sale is missing
1001: 1001 precondition failed: cashier_return_sale is not 999's body (md5 ..., length ...)
```

These are cascades of `985` and not separate refusals. `985` creates the ten-argument
`pos_create_sale` and installs the bodies `999` and `1001` expect to find, so when `985` refuses
none of them can pass. **Instrument**, and the count to quote is one instrument limit and four
refusals, not five separate problems. Read them in that order or the three will look like a
chain defect.

## The three tables that can never exist here

`_cashier_keys` needs `pgcrypto` (`extensions.gen_random_bytes` in a column default), and
`geo_admin_boundaries` and `geo_places` need PostGIS (`geometry` columns). On a harness without
those extensions the tables cannot be created, so a refusal naming one of them is an instrument
failure and not a gap. Every reference to the three in the tree sits at or below `617`, in files
already applied in production, and no file above the high-water mark of 877 names any of them,
so this boundary cannot hide inside the restore set or the chain.

## What a green run does not prove

A green run on a load built from the shape dump proves the chain applies to a database that has
what the dump says production has. It does not prove production has it. The dump is the only
witness for production's catalog, and `to_regprocedure` and `pg_get_functiondef` against the live
database remain the only way to settle it. Read the green run as evidence about the chain, never
as evidence about production.
