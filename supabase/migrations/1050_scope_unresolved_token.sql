-- 1050: give the two-root refusal a stable token, SCOPE_UNRESOLVED, at the front
-- of its message. ERRCODE stays raise_exception (P0001).
--
-- WHY A TOKEN AND NOT A CUSTOM SQLSTATE
-- A client has to be able to tell this refusal apart from every other P0001 the
-- database raises, and it has to keep working when the resolver is renamed. A
-- token at the front of the message does both: it is matched by the same
-- leading-code pattern the app already uses for checkout P0001s, and it does not
-- depend on the function's name, which is an implementation detail. A custom
-- SQLSTATE would also work and is arguably cleaner, but it changes the code
-- field, needs the same client change, and a non-standard class is one more
-- thing every consumer of PostgREST errors has to learn. The token is the
-- smallest change that is stable.
--
-- WHAT THIS DOES NOT FIX
-- The scope denial itself is silent and stays silent. _admin_scope_guard returns
-- a boolean and false filters the row, so an out-of-scope admin reading through
-- a policy gets fewer rows or an empty list with no error. This file does not
-- change that, and nothing server-side can: a filtered row and an absent row are
-- the same thing in a PostgREST response. The client has to know its own scope.
--
-- STACKING
-- This replaces the body 1007 writes, so it must apply after 1007. The preflight
-- below pins 1007's body md5 and refuses on anything else, including 361's
-- pre-1007 body: applying this before 1007 would put the token on a body that
-- does not have the two-root refusal at all, and 1007 would then either refuse
-- to apply or silently restore the old message.
--
-- Pre-image: md5(prosrc) of _ops_scope_region(uuid) as 1007 leaves it
-- 8cf90cc021370faf0b3b81611d0fcbb6 (1125 chars).
-- New body: a283d18a2f3422ea38a3a788d8dcbe36 (1142 chars).
-- No BEGIN/COMMIT.

DO $gate$
DECLARE
  v_md5 text;
BEGIN
  SELECT md5(p.prosrc) INTO v_md5 FROM pg_proc p
   WHERE p.oid = to_regprocedure('public._ops_scope_region(uuid)');
  IF v_md5 IS NULL THEN
    RAISE EXCEPTION '1050 preflight: public._ops_scope_region(uuid) does not exist; 1007 must be applied first';
  END IF;
  IF v_md5 IS DISTINCT FROM '8cf90cc021370faf0b3b81611d0fcbb6' THEN
    RAISE EXCEPTION '1050 preflight: _ops_scope_region md5 % is not 1007''s body (8cf90cc021370faf0b3b81611d0fcbb6). Refusing to overwrite it.', v_md5;
  END IF;
END
$gate$;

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
      'SCOPE_UNRESOLVED: ops_scope_region found % root regions (%), so a region-less entity has no single root to scope against',
      array_length(v_roots, 1), v_named
      USING ERRCODE = 'raise_exception',
            HINT = 'Give the extra roots a parent, or have the caller pass an explicit region. Do not reorder by created_at to pick one.';
  END IF;

  RETURN v_roots[1];
END
$function$;
