# Public images: Cloudflare R2

Product photos, shop logo/cover and category images are stored in the R2 bucket
`delwaqty-assets` and served from its public origin. Everything else that was in
Supabase Storage stays there: identity documents, driver documents, delivery
proofs, chat attachments, campaign media and avatars.

## Why

Supabase Storage bills egress: every customer who scrolls a shop, opens a
product or reloads the home screen pulls those pictures through Supabase, and
pays for it. R2 charges nothing for egress, and serves through Cloudflare's
edge, so a picture view costs nothing and does not touch the database server.

## How an upload works

1. The app asks the `r2-assets` edge function for an upload URL
   (`lib/core/storage/r2_asset_storage.dart`). It sends the folder, the content
   type and the byte size - never the file name, so a caller cannot choose a
   key.
2. The function checks the caller's JWT, the folder and the size, then signs a
   15-minute SigV4 PUT for exactly one object and answers
   `{ key, upload_url, public_url }`.
3. The app PUTs the bytes straight to R2 with `Content-Type` and
   `Cache-Control: public, max-age=31536000, immutable`.
4. Only after R2 answers 2xx does the app get a URL to store. A failed or
   interrupted upload leaves no object and no URL, so nothing broken can be
   saved as a product image.

The R2 secret lives only in the function's secrets (`R2_ACCOUNT_ID`,
`R2_BUCKET`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`). It is never in the
app, never in the repo, and never in a message.

The bucket's public origin is not a secret and not a secret variable: it is the
column `r2_public_base` on the single `platform_settings` row (`id = 'default'`),
the settings row the platform already keeps its operator settings in. The function reads it with
the service key and the database gate reads the same row, so the signer can
never hand out a URL the gate would refuse.

## When R2 is not configured

An empty `r2_public_base` means the bucket has no public origin yet. Then the
function answers `not_configured`, and the app uploads to Supabase Storage
exactly as it did before R2 existed, with the same buckets and path shapes, and
stores that URL. Nothing is broken by an unset row, and no release is needed to
turn R2 on: setting the row moves new uploads to R2 on the next image. Images
already in Supabase keep working, because the Supabase origin stays in the
gate's list.

## Keys

- products: `<uid>/products/<timestamp>_<random>.<ext>`
- shop logo/cover: `<uid>/storefront/<timestamp>_<random>.<ext>`
- categories: `categories/<category_id>/<timestamp>_<random>.<ext>`

Keys are never reused, which is why the cache is immutable for a year. The
extension is derived from the content type server-side.

## Known constraint: the origin is an r2.dev subdomain

The configured `r2_public_base` is a Cloudflare-managed `r2.dev` URL. Cloudflare's own R2
documentation describes that endpoint as intended for non-production traffic,
rate-limited, and without Cloudflare's cache, WAF or access controls - a custom
domain on a zone in the account is what gets those.

So this path has no CDN cache and carries a rate limit. At the platform's
current size (a closed trial in one village) neither is reachable, and it is the
right answer today: a custom domain costs money and there is none for fees until
the platform earns. This is a constraint, not a task someone owes - nothing in
this repository can remove it.

What removes it, when the Cloudflare account holds a domain: attach the domain
to the bucket and set the column (`UPDATE public.platform_settings SET
r2_public_base = '<the domain>' WHERE id = 'default'`). No code change, no migration, no
client change: the gate reads the same row, and the app stores whatever URL the
function returns. Existing URLs are not rewritten, so the old objects keep
working wherever they are.

## Changing the public origin

It is one column on one row:

```sql
UPDATE public.platform_settings
   SET r2_public_base = 'https://cdn.example.com', updated_at = now()
 WHERE id = 'default';
```

Both readers (the function and `_product_image_storage_prefixes()`) take it from
there, so there is nothing to keep in sync by hand. A new origin takes effect on
the next upload; existing URLs are not rewritten, which is why the old objects
keep working wherever they are.

## Deleting

The function deletes by URL, and only a URL under its own public origin, and
only one under the caller's own `<uid>/` prefix (or `categories/` for the owner
account). Objects orphaned by an account deletion, a replaced logo, or a photo
picked and then abandoned are not swept yet; that is a follow-up.

## What the orphans cost

A fraction is not a figure, so here is the arithmetic. Cloudflare's R2 pricing
page, read on 2026-12-09: Standard storage is $0.015 / GB-month on a
subscription that started before 2027-01-01 and $0.0185 / GB-month from
2027-03-15; the first 10 GB-month each month is free; egress is free.

The case that turns a fraction into a line item is a merchant who replaces their
logo twelve times a month for a year. A picked photo is resized to at most
1280 px, so call an object 300 KB:

    144 objects a year x 300 KB       = 43 MB a merchant a year
    0.043 GB x $0.015 / GB-month      = $0.00065 a month for that merchant
    10 GB free tier / 0.043 GB        = about 230 such merchants before the
                                        first storage charge at all

So every orphan in the bucket stays inside the free tier until roughly 230
merchants are each doing that, and the charge after it is $0.00065 a merchant a
month, which is less than a tenth of a US cent. That is why sweeping is a
follow-up and not work on this branch. What would change the answer: a larger
resize, the 2027 rate, or the free tier being spent by the images themselves
rather than by the orphans.

## Not covered here

- Profile avatars still upload to the `profiles` bucket on Supabase. Moving them
  is the same change applied to `uploadAvatar`, held back because that path also
  runs during signup and does not deserve to change in the same release.
