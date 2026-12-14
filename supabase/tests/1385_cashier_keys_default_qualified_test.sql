-- Test for 1385 (qualified _cashier_keys default). Run after the
-- migration. Everything is rolled back.
--
--   A  the stored default, read path-independently (search_path pinned
--      to '' so deparse schema-prefixes everything outside pg_catalog),
--      names extensions.gen_random_bytes. This proves the stored
--      default is bound to pgcrypto's function; it is deliberately not
--      claimed as a red-before/green-after proof, because 340 already
--      bound that same OID wherever it applied - no deparse assertion
--      can separate the two stored states, and an unpinned read
--      false-fails under an extensions-visible path (the #1552 HOLDs).
--   B  the red/green proof of the failure mode 1385 removes, at the
--      moment it actually bites - DDL binding: under the house pinned
--      search_path (public, pg_temp) a temp-table default written
--      unqualified cannot even be created (undefined_function), while
--      the qualified form 1385 installs creates and materializes 64
--      hex chars without the session reaching extensions by path.

BEGIN;

DO $a$
DECLARE
  v_expr text;
BEGIN
  PERFORM set_config('search_path', '', true);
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
  RAISE NOTICE 'A: the stored default is bound to extensions.gen_random_bytes (empty-path deparse): %', v_expr;
END
$a$;

DO $b$
DECLARE
  v_key text;
  v_red boolean := false;
BEGIN
  PERFORM set_config('search_path', 'public, pg_temp', true);
  -- Red arm: the unqualified form cannot bind under the pinned path.
  BEGIN
    CREATE TEMP TABLE pg_temp.key_probe_unqualified (k text NOT NULL DEFAULT encode(gen_random_bytes(32), 'hex'));
  EXCEPTION WHEN undefined_function THEN
    v_red := true;
  END;
  IF NOT v_red THEN
    RAISE EXCEPTION 'B: the unqualified default bound under search_path=public,pg_temp - the red arm proves nothing';
  END IF;
  -- Green arm: the qualified form 1385 installs binds and evaluates.
  CREATE TEMP TABLE pg_temp.key_probe (k text NOT NULL DEFAULT encode(extensions.gen_random_bytes(32), 'hex'));
  INSERT INTO pg_temp.key_probe DEFAULT VALUES RETURNING k INTO v_key;
  IF v_key IS NULL OR length(v_key) <> 64 OR v_key !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'B: qualified default materialized % chars under a pinned search_path', length(coalesce(v_key, ''));
  END IF;
  RAISE NOTICE 'B: unqualified DDL binding fails under search_path=public,pg_temp; the qualified form binds and materializes 64 hex chars';
END
$b$;

ROLLBACK;
