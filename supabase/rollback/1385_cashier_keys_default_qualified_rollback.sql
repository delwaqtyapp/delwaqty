-- 1385 rollback: restate the 340 default expression. The stored
-- expression tree binds a function OID, and 340 intended pgcrypto's
-- extensions.gen_random_bytes, so the rollback binds that same OID
-- deterministically: it restates the unqualified 340 text under a
-- search_path that resolves gen_random_bytes to extensions first,
-- never to a shadow function earlier in some ambient path. The
-- postcheck reads pg_get_expr under an empty search_path (where
-- deparse schema-prefixes everything outside pg_catalog) and asserts
-- the bound function is extensions.gen_random_bytes - the only
-- property a stored default actually carries; no text assertion can
-- distinguish the 340 and 1385 stored trees, because they are the
-- same tree. Rolling back reintroduces the DDL-time search_path
-- dependence for any future restatement; use only to undo 1385.

SET LOCAL lock_timeout = '10s';
SET LOCAL search_path = extensions, public, pg_temp;

ALTER TABLE public._cashier_keys
  ALTER COLUMN license_hmac_key
  SET DEFAULT encode(gen_random_bytes(32), 'hex');

DO $post$
DECLARE
  v_expr text;
BEGIN
  PERFORM set_config('search_path', '', true);
  SELECT pg_get_expr(d.adbin, d.adrelid) INTO v_expr
    FROM pg_attrdef d
    JOIN pg_attribute a ON a.attrelid = d.adrelid AND a.attnum = d.adnum
   WHERE d.adrelid = 'public._cashier_keys'::regclass
     AND a.attname = 'license_hmac_key';
  IF v_expr IS NULL OR position('extensions.gen_random_bytes' in v_expr) = 0 THEN
    RAISE EXCEPTION '1385 rollback postcheck: default is %, not bound to extensions.gen_random_bytes', coalesce(v_expr, '<missing>');
  END IF;
  RAISE NOTICE '1385 rollback: 340 expression restated, bound to extensions.gen_random_bytes: %', v_expr;
END
$post$;
