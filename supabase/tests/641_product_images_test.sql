-- 641: product gallery. Synthetic fixtures (own owner, other user, one active
-- and one suspended merchant, products); everything rolls back. The fixture is
-- built here, never borrowed, so a database with no merchants still runs every
-- assertion. A broken assertion raises and fails the test: nothing is skipped.
BEGIN;
SELECT plan(14);

CREATE TEMP TABLE _t641 (
  owner_id uuid, other_id uuid,
  m_active uuid, m_susp uuid,
  p_active uuid, p_susp uuid, p_backfill uuid
);
GRANT SELECT ON _t641 TO anon, authenticated;

SELECT lives_ok($t$
DO $f$
DECLARE
  o uuid := gen_random_uuid(); x uuid := gen_random_uuid();
  o2 uuid := gen_random_uuid();
  ma uuid := gen_random_uuid(); ms uuid := gen_random_uuid();
  pa uuid := gen_random_uuid(); ps uuid := gen_random_uuid(); pb uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id,email) SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[o,x,o2]) z;
  INSERT INTO public.users(id,email,full_name,role)
    SELECT z, z::text||'@example.invalid', 'Fixture User', 'customer' FROM unnest(ARRAY[o,x,o2]) z
    ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open,latitude,longitude)
    VALUES (ma, o, 'Fixture Active Shop', 15, 20, 'active', true,30.0444,31.2357),
           (ms, o2, 'Fixture Suspended Shop', 15, 20, 'suspended', true,30.0444,31.2357);
  INSERT INTO public.products(id, merchant_id, name, price)
    VALUES (pa, ma, 'Active product', 10), (ps, ms, 'Suspended product', 10);
  INSERT INTO public.products(id, merchant_id, name, price, image_url)
    VALUES (pb, ma, 'Legacy product', 10, 'https://x.test/legacy.jpg');
  INSERT INTO _t641 VALUES (o, x, ma, ms, pa, ps, pb);
END
$f$;
$t$, 'fixture built');

-- 2: owner sets a gallery; blanks and duplicates dropped
SELECT is((
  SELECT public.set_product_images(p_active, ARRAY['https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profile-photos/o/products/a.jpg','https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profile-photos/o/products/b.jpg','https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profile-photos/o/products/a.jpg',''])
    FROM _t641 WHERE (SELECT set_config('request.jwt.claim.sub', owner_id::text, true)) IS NOT NULL
), 2, 'owner set_product_images keeps 2 unique urls');

-- 3: reorder sticks and products.image_url mirrors image 1
SELECT lives_ok($t$
DO $f$
DECLARE t _t641%ROWTYPE;
BEGIN
  SELECT * INTO t FROM _t641;
  PERFORM set_config('request.jwt.claim.sub', t.owner_id::text, true);
  PERFORM set_config('role', 'authenticated', true);
  PERFORM public.set_product_images(t.p_active, ARRAY['https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profile-photos/o/products/b.jpg','https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profile-photos/o/products/a.jpg']);
  IF (SELECT url FROM public.get_my_product_images(t.p_active) ORDER BY sort_order LIMIT 1) <> 'https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profile-photos/o/products/b.jpg' THEN
    RAISE EXCEPTION 'reorder did not stick';
  END IF;
  EXECUTE 'reset role';
  IF (SELECT image_url FROM public.products WHERE id = t.p_active) <> 'https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profile-photos/o/products/b.jpg' THEN
    RAISE EXCEPTION 'products.image_url does not mirror image 1';
  END IF;
END
$f$;
$t$, 'reorder sticks and image_url mirrors image 1');

-- 4: RPC refuses 9 images
SELECT throws_ok($t$
  SELECT public.set_product_images((SELECT p_active FROM _t641),
    ARRAY(SELECT 'https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profile-photos/o/products/' || g || '.jpg' FROM generate_series(1,9) g))
$t$, '23514', 'product_images_limit_8', 'RPC refuses a ninth image');

-- 5: a direct multi-row INSERT of 9 rows (superuser, no grants in the way) is
-- caught by the statement-level cap
SELECT throws_ok($t$
  INSERT INTO public.product_images(product_id, url, sort_order)
  SELECT (SELECT p_susp FROM _t641), 'https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profile-photos/o/products/' || g || '.jpg', g
    FROM generate_series(0,8) g
$t$, '23514', 'product_images_limit_8', 'direct 9-row insert hits the cap');

-- 6: a signed-in owner cannot write the table directly at all
SELECT lives_ok($t$
DO $f$
DECLARE t _t641%ROWTYPE;
BEGIN
  SELECT * INTO t FROM _t641;
  PERFORM set_config('request.jwt.claim.sub', t.owner_id::text, true);
  PERFORM set_config('role', 'authenticated', true);
  BEGIN
    INSERT INTO public.product_images(product_id, url, sort_order)
      VALUES (t.p_active, 'https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profile-photos/o/products/direct.jpg', 5);
    RAISE EXCEPTION 'owner direct INSERT was accepted';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN
    DELETE FROM public.product_images WHERE product_id = t.p_active;
    RAISE EXCEPTION 'owner direct DELETE was accepted';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN
    UPDATE public.product_images SET url = 'https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profile-photos/o/products/z.jpg' WHERE product_id = t.p_active;
    RAISE EXCEPTION 'owner direct UPDATE was accepted';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  EXECUTE 'reset role';
END
$f$;
$t$, 'owner cannot write product_images directly');

-- 7: another signed-in user cannot use the RPC or read the owner RPC
SELECT lives_ok($t$
DO $f$
DECLARE t _t641%ROWTYPE;
BEGIN
  SELECT * INTO t FROM _t641;
  PERFORM set_config('request.jwt.claim.sub', t.other_id::text, true);
  PERFORM set_config('role', 'authenticated', true);
  BEGIN
    PERFORM public.set_product_images(t.p_active, ARRAY['https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profile-photos/o/products/z.jpg']);
    RAISE EXCEPTION 'other user wrote a gallery';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN
    PERFORM * FROM public.get_my_product_images(t.p_active);
    RAISE EXCEPTION 'other user read the owner gallery';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  IF (SELECT count(*) FROM public.product_images WHERE product_id = t.p_active) <> 0 THEN
    RAISE EXCEPTION 'other user sees rows through RLS';
  END IF;
  EXECUTE 'reset role';
END
$f$;
$t$, 'other user refused by RPCs and RLS');

-- 8: anon has no base-table access
SELECT lives_ok($t$
DO $f$
BEGIN
  PERFORM set_config('role', 'anon', true);
  BEGIN
    PERFORM 1 FROM public.product_images LIMIT 1;
    RAISE EXCEPTION 'anon read the base table';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  EXECUTE 'reset role';
END
$f$;
$t$, 'anon cannot read product_images');

-- 9: public view shows an active merchant's gallery and hides a suspended
-- merchant's gallery (checked as anon, with real rows on both sides)
SELECT lives_ok($t$
DO $f$
DECLARE t _t641%ROWTYPE; n_active int; n_susp int;
BEGIN
  SELECT * INTO t FROM _t641;
  PERFORM set_config('request.jwt.claim.sub', t.owner_id::text, true);
  PERFORM public.set_product_images(t.p_active, ARRAY['https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profile-photos/o/products/b.jpg','https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profile-photos/o/products/a.jpg']);
  INSERT INTO public.product_images(product_id, url, sort_order)
    VALUES (t.p_susp, 'https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profile-photos/o/products/s.jpg', 0);
  PERFORM set_config('role', 'anon', true);
  SELECT count(*) INTO n_active FROM public.product_images_public WHERE product_id = t.p_active;
  SELECT count(*) INTO n_susp   FROM public.product_images_public WHERE product_id = t.p_susp;
  EXECUTE 'reset role';
  IF n_active <> 2 THEN RAISE EXCEPTION 'anon sees % of 2 active images', n_active; END IF;
  IF n_susp <> 0 THEN RAISE EXCEPTION 'anon sees % images of a suspended merchant', n_susp; END IF;
END
$f$;
$t$, 'view shows active merchant images and hides suspended ones');

-- 10: backfill statement (same text as the migration) turns image_url into image 1
RESET ROLE;
INSERT INTO public.product_images (product_id, url, sort_order)
SELECT p.id, p.image_url, 0
  FROM public.products p
 WHERE p.id = (SELECT p_backfill FROM _t641)
   AND p.image_url ~ '^https://'
   AND length(p.image_url) <= 600
   AND NOT EXISTS (SELECT 1 FROM public.product_images i WHERE i.product_id = p.id);
SELECT is((SELECT count(*)::int FROM public.product_images WHERE product_id = (SELECT p_backfill FROM _t641)),
  1, 'backfill makes the legacy image_url image 1');

-- 11: the RPC refuses a gallery that points at a third-party host, so a
-- customer can never be sent to someone else's server
SELECT throws_ok($t$
  SELECT public.set_product_images((SELECT p_active FROM _t641),
    ARRAY['https://evil.test/not-ours.jpg'])
$t$, '22023', 'product_images_url_not_storage',
  'RPC refuses a non-storage image url');

-- 12: another writer updating products.image_url (the admin RPC's p_image_url,
-- cashier 632, an older app build) keeps gallery slot 0 in step, so the
-- customer page shows the new main image instead of a stale gallery
SELECT lives_ok($t$
DO $f$
DECLARE t _t641%ROWTYPE; first_url text;
BEGIN
  SELECT * INTO t FROM _t641;
  PERFORM set_config('request.jwt.claim.sub', t.owner_id::text, true);
  PERFORM public.set_product_images(t.p_active, ARRAY['https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profile-photos/o/products/a.jpg','https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profile-photos/o/products/b.jpg']);
  EXECUTE 'reset role';
  UPDATE public.products SET image_url = 'https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profile-photos/o/products/new-main.jpg' WHERE id = t.p_active;
  SELECT url INTO first_url
    FROM public.product_images
   WHERE product_id = t.p_active AND sort_order = 0;
  IF first_url <> 'https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profile-photos/o/products/new-main.jpg' THEN
    RAISE EXCEPTION 'slot 0 is % after image_url changed', first_url;
  END IF;
  IF (SELECT count(*) FROM public.product_images WHERE product_id = t.p_active) <> 2 THEN
    RAISE EXCEPTION 'image_url sync changed the gallery size';
  END IF;
END
$f$;
$t$, 'image_url update syncs gallery slot 0');

-- 13: the image_url trigger applies the same origin gate, so a writer that
-- bypasses the RPC (admin p_image_url, cashier 632, an older build) cannot
-- point a product at a third-party host either
SELECT throws_ok($t$
  UPDATE public.products SET image_url = 'https://evil.test/not-ours.jpg'
   WHERE id = (SELECT p_active FROM _t641)
$t$, '22023', 'product_images_url_not_storage',
  'image_url update refuses a non-storage url');

-- 14: grandfathering follows products.image_url too: a product whose only
-- image is a legacy external url can still save a gallery that keeps it first,
-- so the origin gate cannot lock a merchant out of their own form
SELECT lives_ok($t$
DO $f$
DECLARE t _t641%ROWTYPE; newp uuid := gen_random_uuid(); first_url text;
BEGIN
  SELECT * INTO t FROM _t641;
  INSERT INTO public.products(id, merchant_id, name, price, image_url)
    VALUES (newp, t.m_active, 'Legacy external', 10, 'https://legacy.test/old.jpg');
  PERFORM set_config('request.jwt.claim.sub', t.owner_id::text, true);
  PERFORM set_config('role', 'authenticated', true);
  PERFORM public.set_product_images(newp,
    ARRAY['https://legacy.test/old.jpg', 'https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profile-photos/o/products/a.jpg']);
  EXECUTE 'reset role';
  SELECT url INTO first_url
    FROM public.product_images
   WHERE product_id = newp AND sort_order = 0;
  IF first_url <> 'https://legacy.test/old.jpg' THEN
    RAISE EXCEPTION 'grandfathered legacy image was not kept first';
  END IF;
END
$f$;
$t$, 'a legacy external image_url can still be kept as image 1');

ROLLBACK;
