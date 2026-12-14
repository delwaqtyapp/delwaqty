-- 1385 rollback: restore the 340 default verbatim (unqualified
-- gen_random_bytes). Rolling back reintroduces the search_path
-- dependence 1385 removed; use only to undo 1385 itself.

SET LOCAL lock_timeout = '10s';

ALTER TABLE public._cashier_keys
  ALTER COLUMN license_hmac_key
  SET DEFAULT encode(gen_random_bytes(32), 'hex');

DO $post$
DECLARE
  v_expr text;
BEGIN
  SELECT pg_get_expr(d.adbin, d.adrelid) INTO v_expr
    FROM pg_attrdef d
    JOIN pg_attribute a ON a.attrelid = d.adrelid AND a.attnum = d.adnum
   WHERE d.adrelid = 'public._cashier_keys'::regclass
     AND a.attname = 'license_hmac_key';
  IF position('extensions.gen_random_bytes' in v_expr) > 0 THEN
    RAISE EXCEPTION '1385 rollback postcheck: default is still qualified: %', v_expr;
  END IF;
  RAISE NOTICE '1385 rollback: default restored: %', v_expr;
END
$post$;
