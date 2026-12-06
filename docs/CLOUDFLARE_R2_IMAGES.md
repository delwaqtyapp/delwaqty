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
`R2_BUCKET`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`, `R2_PUBLIC_BASE`).
It is never in the app, never in the repo, and never in a message.

## Keys

- products: `<uid>/products/<timestamp>_<random>.<ext>`
- shop logo/cover: `<uid>/storefront/<timestamp>_<random>.<ext>`
- categories: `categories/<category_id>/<timestamp>_<random>.<ext>`

Keys are never reused, which is why the cache is immutable for a year. The
extension is derived from the content type server-side.

## Changing the public origin

The bucket's public origin appears in exactly two places:

1. `R2_PUBLIC_BASE` - the edge function secret (what new uploads are given).
2. `_product_image_storage_prefixes()` - the database gate that decides which
   origins a product image may come from (migration 1011).

Both must be updated together, and the old origin stays in the list while
objects still live under it. The client needs no change: it stores whatever URL
the function returns.

## Deleting

The function deletes by URL, and only a URL under its own public origin, and
only one under the caller's own `<uid>/` prefix (or `categories/` for the owner
account). Objects orphaned by an account deletion or a replaced logo are not
swept yet; that is a follow-up, and R2 storage is a fraction of a piastre per
object.

## Not covered here

- Profile avatars still upload to the `profiles` bucket on Supabase. Moving them
  is the same change applied to `uploadAvatar`, held back because that path also
  runs during signup and does not deserve to change in the same release.
