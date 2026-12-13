# What a target must already be before the migration chain can run

Read at `661cb98739f0ff925b62b106c65b662f9572a098`, where `supabase/migrations` holds **473 files**. Every figure below was measured on that tree; the one item this sandbox could not test is marked as untested rather than asserted.

The chain is not self-hosting. It creates **one** schema (`extensions`, `000_baseline.sql:18`) and nothing else it depends on. Everything else it uses either comes from the platform or fails. This page is the list, in the order a tired person should work through it.

## The target shape, stated first

The shape the chain is built for, and the only shape a "build from scratch" claim can honestly be about:

- a PostgreSQL with the eight extension **binaries** available (stock ones included in the distribution; `pg_net`, `supabase_vault` and `pg_cron` are Supabase's own and are not in a stock install);
- the Supabase platform schemas already present: `auth`, `storage`, `vault`;
- the platform roles already present: `postgres`, `anon`, `authenticated`, `service_role`;
- an applying role that may `CREATE EXTENSION` (superuser, or the extensions preinstalled by the platform);
- a session `search_path` of **`"$user", public`** - that is, *without* `extensions`. This last one is not a requirement of the chain; it is the honest way to run the test, because Supabase's roles carry `extensions` on their path and that hides the chain's one real defect.

A plain `initdb` database cannot host this chain, and the failure is not subtle: it stops at the first statement.

## Ordered steps

1. **Provision the platform, or use one.** Either a hosted Supabase project, or the Supabase CLI's local stack, which creates `auth`, `storage`, `vault`, the roles and the extension binaries. A bare PostgreSQL cannot be made into this target without also building GoTrue's and storage-api's schemas, which is not a migration task.
2. **Confirm the extension binaries exist** on the server: `select name from pg_available_extensions where name in ('postgis','pg_trgm','uuid-ossp','pgcrypto','pg_net','pg_stat_statements','supabase_vault','pg_cron');` must return **all eight**. On the sandbox this was run on it returned **none**, and the chain stops at `000_baseline.sql:19`.
3. **Confirm the roles exist:** `postgres`, `anon`, `authenticated`, `service_role`. The baseline's first three statements are `ALTER DEFAULT PRIVILEGES FOR ROLE postgres ...`, which fails outright if `postgres` is absent, and every policy and grant names `authenticated`.
4. **Confirm the schemas exist:** `auth`, `storage`, `vault`. The chain references `auth.uid` **2,778** times, `auth.users` 38, `storage.objects` 181, `storage.buckets` 15, `storage.foldername` 13, and `CREATE EXTENSION supabase_vault WITH SCHEMA vault` at `000_baseline.sql:25` resolves `vault` at creation time. *(That last requirement is PostgreSQL's documented behaviour for `WITH SCHEMA` and is **untested here**, because this sandbox has no extension binaries to try it with. It should be the first thing the target check measures.)*
5. **Apply the chain in numeric order** with `search_path = "$user", public`. Do not add `extensions` to make it pass: that is the platform's accident, and a target that needs it is not a target the chain describes.
6. **Expect exactly one failure, and it is known:** `340_cashier_core.sql:156`, `license_hmac_key text NOT NULL DEFAULT encode(gen_random_bytes(32), 'hex')`. `pgcrypto` is created in `extensions` (`000_baseline.sql:22`), so an unqualified call resolves only where the role's path includes that schema. The fix is to qualify it at the definition site in a forward migration; 340 is landed and is not edited.

## What the chain creates for itself, so nobody provisions it twice

| object | created at | schema |
| --- | --- | --- |
| schema `extensions` | `000_baseline.sql:18` | - |
| `postgis` | `000_baseline.sql:19` | `public` |
| `pg_trgm` | `000_baseline.sql:20` | `public` |
| `uuid-ossp` | `000_baseline.sql:21` | `extensions` |
| `pgcrypto` | `000_baseline.sql:22` | `extensions` |
| `pg_net` | `000_baseline.sql:23` | `extensions` |
| `pg_stat_statements` | `000_baseline.sql:24` | `extensions` |
| `supabase_vault` | `000_baseline.sql:25` | `vault` |
| `pg_cron` | `000_baseline.sql:26` | `pg_catalog` |

`postgis` and `pg_trgm` land in **`public`**, which is on every default path, so `geometry(MultiPolygon,4326)` at `000_baseline.sql:97` and `gin_trgm_ops` at `:737` resolve without help. **They were never part of the from-scratch problem**, and an earlier note in this thread wrongly said they were.

## What is NOT needed

- **`citext`** - not installed on production and never referenced by the chain.
- **uuid-ossp's functions** - the extension is created, and no migration calls `uuid_generate_*`. `gen_random_uuid()` is used and is in `pg_catalog` from PostgreSQL 13, so it needs no extension at all.
- **The Flutter apps** - `lib/` holds 1,123 `.dart` files and five entrypoints, and none of them is applied to a database. The chain touches the database only.

## How to tell whether this page is right

The test is one database and one question: **does the chain apply, in numeric order, to a target of the shape above with `search_path` set to `"$user", public`?** If it does, the chain builds a database from scratch on a named target. If it stops, the stop is the next finding and it is reported by file and line, not as a count. A test that does not name its target is a test that will later be cited for a claim it never made.
