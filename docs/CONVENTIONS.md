# Migration conventions

Three rules for files in `supabase/migrations/`. Each one comes from a failure that cost a debugging session.

## 1. No regprocedure / regclass / regproc casts on objects the file may drop

Never cast a name to `regprocedure`, `regclass` or `regproc` for an object the same file may have already dropped: `regprocedure` raises `function public.fn(args) does not exist` (42883), `regclass` raises `relation ... does not exist` (42P01), and either one aborts the file. Test existence with `to_regprocedure('public.fn(args)')` (or `to_regclass('public.tbl')`) first, and only cast once the object is known to exist.

## 2. Fixtures must set the users row explicitly, and assert what they rely on

Fixtures create users through `auth.users`, and `handle_new_user` pre-creates the `public.users` row, setting role and user_type from `raw_user_meta_data->>'user_type'` and defaulting to `customer`. When the id was created through `auth.users`, so that row already exists, the `public.users` insert must use `ON CONFLICT (id) DO UPDATE` to set the role. When an assertion depends on the fixture's role, status or region, assert that value at the top of the test before any call, so a broken fixture fails loudly instead of quietly changing the result.

## 3. Body pins

A pin is `md5(prosrc)` of the `pg_proc` row plus its length, taken from the body the file patches and reproducible from the repo's migrations rather than only from prod; only the first migration to touch a function body may pin the baseline, and every later one pins its predecessor's output. If the predecessor is another unmerged PR, the pin is recomputed at merge time against master's applied body, and the PR says so. A file that rewrites a body and pins nothing is allowed but must say so in its header, since it moves the burden to the next file that pins, and a file that pins a pre-image should also pin its own output so drift after apply fails loudly.
