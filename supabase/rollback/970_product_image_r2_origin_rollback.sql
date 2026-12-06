-- Rollback of 970: put the single-prefix gate back, then drop the list.
-- Restore first, drop last (CONTRIBUTING): a rollback that drops the function
-- first and then fails to restore the bodies leaves the gate calling something
-- that is not there.
DO $r970$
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
    RAISE EXCEPTION '970 rollback: set_product_images anchor found % times, expected 1', v_hits;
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
    RAISE EXCEPTION '970 rollback: _sync_product_image_url anchor found % times, expected 1', v_hits;
  END IF;
  v_repl := '     AND NOT starts_with(btrim(NEW.image_url),' || chr(10) ||
            '                         public._product_image_storage_prefix()) THEN';
  EXECUTE replace(v_def, v_anchor, v_repl);
END
$r970$;

-- Postcheck: the pre-state is back. Then, and only then, the drop.
DO $r970_check$
DECLARE
  v_rpc text := pg_get_functiondef('public.set_product_images(uuid,text[])'::regprocedure);
  v_trg text := pg_get_functiondef('public._sync_product_image_url()'::regprocedure);
BEGIN
  IF position('_product_image_storage_prefixes()' in v_rpc) > 0
     OR position('_product_image_storage_prefixes()' in v_trg) > 0 THEN
    RAISE EXCEPTION '970 rollback: a body still reads the origin list; the drop below would break it';
  END IF;
END
$r970_check$;

DROP FUNCTION IF EXISTS public._product_image_storage_prefixes();
