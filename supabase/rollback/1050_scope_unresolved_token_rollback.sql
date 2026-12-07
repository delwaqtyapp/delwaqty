-- Rollback for 1050. Restores the body 1007 leaves, verbatim, and nothing else.
--
-- The restored body carries the untokened message
-- 'ops_scope_region: % root regions exist ...'. md5(prosrc) after this rollback
-- is 8cf90cc021370faf0b3b81611d0fcbb6, the same pin 1050's preflight checks.

CREATE OR REPLACE FUNCTION public._ops_scope_region(p_region uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_roots uuid[];
  v_named text;
BEGIN
  -- An explicit region is the caller's answer already. Return it untouched and do
  -- not read the regions table: this is the path every scoped policy takes when the
  -- entity does have a region.
  IF p_region IS NOT NULL THEN
    RETURN p_region;
  END IF;

  SELECT array_agg(r.id ORDER BY r.created_at, r.id),
         string_agg(format('%s [%s]', coalesce(r.name_en, r.name_ar), r.id), ', ' ORDER BY r.created_at, r.id)
    INTO v_roots, v_named
    FROM public.regions r
   WHERE r.parent_region_id IS NULL;

  -- No root region at all: the COALESCE returned NULL here and still does.
  IF v_roots IS NULL THEN
    RETURN NULL;
  END IF;

  IF array_length(v_roots, 1) > 1 THEN
    RAISE EXCEPTION
      'ops_scope_region: % root regions exist (%), so a region-less entity has no single root to scope against',
      array_length(v_roots, 1), v_named
      USING ERRCODE = 'raise_exception',
            HINT = 'Give the extra roots a parent, or have the caller pass an explicit region. Do not reorder by created_at to pick one.';
  END IF;

  RETURN v_roots[1];
END
$function$;
