-- Rollback of 1269: put the single-prefix gate back, then drop the list.
-- Restore first, drop last (CONTRIBUTING): a rollback that drops the function
-- first and then fails to restore the bodies leaves the gate calling something
-- that is not there.
--
-- What happens to rows written under the widened gate: this rollback REFUSES
-- while any exist, and says how many. Narrowing the gate while an image sits
-- under the CDN origin would leave the gate and the data disagreeing - the
-- gallery RPC would then reject a URL the product already carries on its next
-- save, and the trigger would refuse the row's own image_url. So the rollback
-- stops first and names the work: re-point those rows at the Supabase origin
-- (or re-upload the images there) before rolling this back. Same shape as 984's
-- rollback refusing while pos_returns holds rows.
--
-- A staging pass does not prove this safe: staging has no image uploaded
-- through the new path, so the refusal branch only runs on a database that
-- does. The branch is exercised by the guard itself, not by the passing case.

-- 0. Refuse while any image row lives under an origin this rollback removes.
DO $r1011_guard$
DECLARE
  v_hits integer;
BEGIN
  SELECT count(*) INTO v_hits
    FROM (
      SELECT p.image_url AS url FROM public.products p WHERE p.image_url IS NOT NULL
      UNION ALL SELECT i.url FROM public.product_images i WHERE i.url IS NOT NULL
      UNION ALL SELECT m.logo_url FROM public.merchants m WHERE m.logo_url IS NOT NULL
      UNION ALL SELECT m.cover_url FROM public.merchants m WHERE m.cover_url IS NOT NULL
      UNION ALL SELECT c.image_url FROM public.categories c WHERE c.image_url IS NOT NULL
    ) u
   WHERE EXISTS (
           SELECT 1
             FROM unnest(public._product_image_storage_prefixes()) AS pfx(prefix)
            WHERE starts_with(u.url, pfx.prefix)
         )
     AND NOT starts_with(
           u.url,
           'https://bttnlkmwhorjamzemwda.supabase.co/storage/v1/object/public/profile-photos/'
         );
  IF v_hits > 0 THEN
    RAISE EXCEPTION
      '1269 rollback refused: % image row(s) are stored under an origin this rollback removes. Re-point them at the Supabase storage origin first, then roll back.',
      v_hits;
  END IF;
END
$r1011_guard$;
DO $r1011$
DECLARE
  v_def    text;
  v_hits   integer;
  v_anchor text;
  v_repl   text;
BEGIN
  -- set_product_images back to the single Supabase prefix.
  v_def := pg_get_functiondef('public.set_product_images(uuid,text[])'::regprocedure);
  v_anchor := '     WHERE NOT EXISTS (' || chr(10) ||
              '             SELECT 1' || chr(10) ||
              '               FROM unnest(public._product_image_storage_prefixes()) AS pfx(prefix)' || chr(10) ||
              '              WHERE starts_with(u.url, pfx.prefix)' || chr(10) ||
              '           )';
  v_hits := (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1269 rollback: set_product_images anchor found % times, expected 1', v_hits;
  END IF;
  v_repl := '     WHERE NOT starts_with(u.url, public._product_image_storage_prefix())';
  EXECUTE replace(v_def, v_anchor, v_repl);

  -- trigger back to the single Supabase prefix.
  v_def := pg_get_functiondef('public._sync_product_image_url()'::regprocedure);
  v_anchor := '     AND NOT EXISTS (' || chr(10) ||
              '           SELECT 1' || chr(10) ||
              '             FROM unnest(public._product_image_storage_prefixes()) AS pfx(prefix)' || chr(10) ||
              '            WHERE starts_with(btrim(NEW.image_url), pfx.prefix)' || chr(10) ||
              '         ) THEN';
  v_hits := (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1269 rollback: _sync_product_image_url anchor found % times, expected 1', v_hits;
  END IF;
  v_repl := '     AND NOT starts_with(btrim(NEW.image_url),' || chr(10) ||
            '                         public._product_image_storage_prefix()) THEN';
  EXECUTE replace(v_def, v_anchor, v_repl);
END
$r1011$;

-- Postcheck: the pre-state is back. Then, and only then, the drop.
DO $r1011_check$
DECLARE
  v_rpc text := pg_get_functiondef('public.set_product_images(uuid,text[])'::regprocedure);
  v_trg text := pg_get_functiondef('public._sync_product_image_url()'::regprocedure);
BEGIN
  IF position('_product_image_storage_prefixes()' in v_rpc) > 0
     OR position('_product_image_storage_prefixes()' in v_trg) > 0 THEN
    RAISE EXCEPTION '1269 rollback: a body still reads the origin list; the drop below would break it';
  END IF;
END
$r1011_check$;

DROP FUNCTION IF EXISTS public._product_image_storage_prefixes();

-- The column this migration added goes with it. The guard above has already
-- refused while any image row sits under the origin it holds, so nothing in the
-- data depends on the value. A database rolled back to the single-prefix gate
-- has no use for it, and leaving the column behind would let a later reader
-- believe a second origin is configured. Re-applying the migration means
-- entering the origin again; that is the honest cost of narrowing the gate.
ALTER TABLE public.platform_settings
  DROP COLUMN IF EXISTS r2_public_base;
