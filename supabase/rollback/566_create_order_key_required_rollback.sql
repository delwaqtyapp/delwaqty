-- Rollback for 566: remove the guard block.
DO $do$
DECLARE
  v_oid oid := 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text)'::regprocedure;
  v_def text := pg_get_functiondef(v_oid);
  v_guard text := $g$  -- 566: a key is mandatory (retry safety)
  if p_idempotency_key is null or btrim(p_idempotency_key) = '' then
    raise exception 'INVALID_IDEMPOTENCY_KEY';
  end if;

$g$;
BEGIN
  IF position(v_guard in v_def) = 0 THEN
    RAISE NOTICE '566 rollback: guard not present';
    RETURN;
  END IF;
  EXECUTE replace(v_def, v_guard, '');
  IF position('566: a key is mandatory' in pg_get_functiondef(v_oid)) > 0 THEN
    RAISE EXCEPTION '566 rollback: guard still present';
  END IF;
END $do$;
