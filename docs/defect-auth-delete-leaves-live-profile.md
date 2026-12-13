# Defect: a direct `auth.users` delete leaves a live-looking `public.users` profile

Status: open. Found 2026-12-09 while cleaning up throwaway accounts created for
the 797 smoke test on production. Not fixed.

## What happens

The app's own account deletion is correct: it anonymises the profile and
deactivates it, leaving the row as a tombstone so orders, wallets and ledgers
keep their foreign keys.

    email            deleted-<uuid>@anonymized.invalid
    account_status   deactivated

Production carries two such tombstones today and they are **not** defects:

    c8082658-fe4c-4252-8143-efdba9ba07b3   created 2026-11-20
    e40a095b-a42f-42a0-9970-b323f5e6983c   created 2026-11-23

The defect is the other path. Deleting the `auth.users` row directly - through
the Supabase admin API, or with SQL - bypasses that anonymisation completely.
`public.users` keeps a row that still looks live: a real email address,
`account_status = 'active'`, and whatever `role` the account held. There is an
AFTER INSERT trigger on `auth.users` (`handle_new_user`) and no DELETE path, so
nothing fires on the way out.

Observed directly: three throwaway accounts created and deleted through the
admin API during the 797 smoke test left three `active` customer profiles
behind. They were removed by hand; `auth.users` went 38 → 35 and
`public.users` 40 → 37.

## Why it matters

A profile row that looks active with no auth account behind it is the same
shape as the fail-open states this repository has been chasing all week: it
passes every object count, and it reads as a real user to anything that queries
`public.users` rather than `auth.users`. Member lists, admin screens and
role-based checks read the profile, not the auth table.

## The query that detects it

    SELECT u.id, u.email, u.role::text, u.account_status::text, u.created_at
    FROM public.users u
    LEFT JOIN auth.users a ON a.id = u.id
    WHERE a.id IS NULL
    ORDER BY u.created_at;

Rows returned with `account_status = 'deactivated'` and a
`deleted-...@anonymized.invalid` email are the intended tombstones. Any row
returned with `account_status = 'active'` and a real email is this defect.

## Fix shapes

Either is acceptable; the implementer picks.

1. A `BEFORE DELETE` trigger on `auth.users` that performs the same
   anonymise-and-deactivate the app RPC does, so the profile cannot outlive the
   auth row whichever path deletes it.
2. Route the admin-API deletion path through the app's own deletion RPC, so
   there is only one way to delete a user and it is the one that tombstones.

Whichever is chosen, the detecting query above should run as a postcheck, and
the result should be zero `active` rows rather than "no error".
