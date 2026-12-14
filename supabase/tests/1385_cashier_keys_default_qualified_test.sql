-- Test for 1385 (qualified _cashier_keys default). Run after the
-- migration. Everything is rolled back.
--
--   A  the stored default names extensions.gen_random_bytes - on a
--      pre-1385 database this assertion fails, which is the red proof:
--      340's default is the unqualified form.
--   B  the default evaluates under the house pinned search_path
--      (public, pg_temp): a fresh key row materializes 64 hex chars
--      without the session reaching the extensions schema by path.

BEGIN;

DO $a$
DECLARE
  v_expr text;
BEGIN
  SELECT pg_get_expr(d.adbin, d.adrelid) INTO v_expr
    FROM pg_attrdef d
    JOIN pg_attribute a ON a.attrelid = d.adrelid AND a.attnum = d.adnum
   WHERE d.adrelid = 'public._cashier_keys'::regclass
     AND a.attname = 'license_hmac_key';
  IF v_expr IS NULL THEN
    RAISE EXCEPTION 'A: _cashier_keys.license_hmac_key has no default';
  END IF;
  IF position('extensions.gen_random_bytes' in v_expr) = 0 THEN
    RAISE EXCEPTION 'A: default is %, not the qualified form', v_expr;
  END IF;
  RAISE NOTICE 'A: the stored default is qualified: %', v_expr;
END
$a$;

DO $b$
DECLARE
  v_key text;
BEGIN
  PERFORM set_config('search_path', 'public, pg_temp', true);
  CREATE TEMP TABLE pg_temp.key_probe (k text NOT NULL DEFAULT encode(extensions.gen_random_bytes(32), 'hex'));
  INSERT INTO pg_temp.key_probe DEFAULT VALUES RETURNING k INTO v_key;
  IF v_key IS NULL OR length(v_key) <> 64 OR v_key !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'B: qualified default materialized % under a pinned search_path', v_key;
  END IF;
  RAISE NOTICE 'B: the qualified default evaluates under search_path=public,pg_temp';
END
$b$;

ROLLBACK;
