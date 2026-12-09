-- 1259: qualify the one DDL-time call in the chain that reaches into the extensions schema.
--
-- 340_cashier_core.sql:156 creates the column default this fixes:
--
--     license_hmac_key text NOT NULL DEFAULT encode(gen_random_bytes(32), 'hex')
--
-- pgcrypto is created in the `extensions` schema (000_baseline.sql:22), and an unqualified call to it
-- resolves only where the creating role's search_path happens to include that schema. On Supabase it
-- does - production and staging both carry `search_path="$user", public, extensions` on `postgres` -
-- so the chain has always worked there. On a database whose role has the default `"$user", public`,
-- the statement fails: `function gen_random_bytes(integer) does not exist`. The chain therefore
-- depends on the platform's provisioning for one line, which is the same shape as the default ACL:
-- it works by accident of the environment, not because the tree says so.
--
-- This is a forward fix and not an edit: 340 is applied, its identity is its number and its blob, and
-- editing an applied file changes what that blob means. The default is replaced with the identical
-- expression qualified at the definition site, which removes the dependency rather than documenting
-- it. Nothing else about the column changes: same function, same 32 bytes, same encoding, so every
-- row inserted after this migration gets the same kind of key as every row before it.
--
-- The other DDL-time references of this kind were checked and do not exist: `postgis` and `pg_trgm`
-- are created in `public` (000_baseline.sql:19-20), so `geometry(...)` at :97 and `gin_trgm_ops` at
-- :737 resolve without help, and no other default, generated column or index expression calls an
-- extensions-schema function.
--
-- REVERSIBLE: supabase/rollback/1259_cashier_keys_default_qualified_rollback.sql restores the
-- unqualified default. No data changes, no object is created or dropped.

ALTER TABLE public._cashier_keys
  ALTER COLUMN license_hmac_key
  SET DEFAULT encode(extensions.gen_random_bytes(32), 'hex');

DO $check$
DECLARE
  v_expr text;
BEGIN
  SELECT pg_get_expr(d.adbin, d.adrelid) INTO v_expr
    FROM pg_attrdef d
    JOIN pg_attribute a ON a.attrelid = d.adrelid AND a.attnum = d.adnum
   WHERE d.adrelid = 'public._cashier_keys'::regclass
     AND a.attname = 'license_hmac_key';

  IF v_expr IS NULL THEN
    RAISE EXCEPTION '1259: _cashier_keys.license_hmac_key has no default after the ALTER';
  END IF;
  IF v_expr NOT LIKE '%extensions.gen_random_bytes%' THEN
    RAISE EXCEPTION '1259: the default is still unqualified: %', v_expr;
  END IF;
  RAISE NOTICE '1259: default is now %', v_expr;
END
$check$;
