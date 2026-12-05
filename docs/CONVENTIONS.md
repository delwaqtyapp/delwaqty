# Migration conventions

Three rules for files in `supabase/migrations/`. Each one comes from a failure that cost a debugging session.

## 1. No regprocedure / regclass / regproc casts on objects the file may drop

Never cast a name to `regprocedure`, `regclass` or `regproc` for an object the same file may have already dropped: the cast itself raises `relation ... does not exist` (or resolves to nothing) and aborts the file. Test existence with `to_regprocedure('public.fn(args)')` (or `to_regclass('public.tbl')`) first, and only cast once the object is known to exist.

## 2. Fixtures must set the users row explicitly, and assert what they rely on

Fixtures create users through `auth.users`, and `handle_new_user` pre-creates the `public.users` row as `'customer'`, so a `public.users` insert must set the role with `ON CONFLICT (id) DO UPDATE`. When an assertion depends on the fixture's role, status or region, assert that value at the top of the test before any call, so a broken fixture fails loudly instead of quietly changing the result.

## 3. Body pins

Only the first migration to touch a function body may pin the baseline; every later one pins its predecessor's output. A file that pins a pre-image should also pin its own output, so drift after apply fails loudly.
