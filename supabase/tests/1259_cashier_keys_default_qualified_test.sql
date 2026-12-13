-- 1259: the column default must name the extensions schema, and it must still produce a key.
-- The first assertion is the one that fails before the fix: 340 wrote the default unqualified, so
-- pg_get_expr returns encode(gen_random_bytes(32), 'hex') and the LIKE below does not match.
BEGIN;

DO $$
DECLARE
  v_expr text;
  v_key  text;
BEGIN
  SELECT pg_get_expr(d.adbin, d.adrelid) INTO v_expr
    FROM pg_attrdef d
    JOIN pg_attribute a ON a.attrelid = d.adrelid AND a.attnum = d.adnum
   WHERE d.adrelid = 'public._cashier_keys'::regclass
     AND a.attname = 'license_hmac_key';

  IF v_expr IS NULL THEN
    RAISE EXCEPTION '1259: no default on _cashier_keys.license_hmac_key';
  END IF;
  IF v_expr NOT LIKE '%extensions.gen_random_bytes%' THEN
    RAISE EXCEPTION '1259: the default is unqualified, so it depends on the platform search_path: %', v_expr;
  END IF;

  INSERT INTO public._cashier_keys DEFAULT VALUES ON CONFLICT DO NOTHING;
  SELECT license_hmac_key INTO v_key FROM public._cashier_keys LIMIT 1;
  IF v_key IS NULL OR length(v_key) <> 64 OR v_key !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION '1259: the default did not produce a 64-character hex key (length %)', coalesce(length(v_key)::text,'null');
  END IF;

  RAISE NOTICE '1259: default qualified and producing a 64-hex key';
END $$;

ROLLBACK;
