-- 1385: qualify the _cashier_keys license key default with its schema.
--
-- 340_cashier_core created public._cashier_keys with
--   license_hmac_key text NOT NULL DEFAULT encode(gen_random_bytes(32), 'hex')
-- gen_random_bytes lives in the extensions schema (pgcrypto). What the
-- unqualified form actually risks is DDL-time binding, not insert-time
-- resolution: a stored default evaluates its already-resolved
-- expression tree, so inserts never re-resolve the name. The exposure
-- is the CREATE/seed moment on a fresh chain - 340's CREATE TABLE and
-- its seed INSERT resolve gen_random_bytes through the applier
-- session's search_path, and a session whose path lacks extensions
-- fails there (or binds a shadow function if a writable schema
-- precedes extensions). PR #1552 proposed editing 340 in place; the
-- acting DB keeper refused that on 2026-12-14 because cashier_core is
-- already applied on production (registry record 'cashier_core'):
-- editing the file would not change production's stored default and
-- would diverge the master file from what production ran. This
-- migration restates the default in qualified form as an ALTER: on
-- every database where 340 already bound pgcrypto's function it is a
-- semantic no-op (same OID), and it makes the binding explicit and
-- path-independent for every later DDL, dump/restore and audit. It
-- cannot repair a chain that dies at 340 itself; that path is the
-- applier's search_path, not this file's.
--
-- Verification is path-independent by construction: pg_get_expr
-- deparses under the ambient search_path and only schema-qualifies a
-- function the session cannot already resolve, so a text assertion
-- read under an extensions-visible path false-fails on a correct
-- default (the #1552 code/security HOLDs, comments 7712052818 and
-- 7712011655). Every pg_get_expr read below pins search_path to ''
-- first, where deparse schema-prefixes everything outside pg_catalog.
--
-- Idempotent: if the default is already qualified, the ALTER restates
-- it and the postcheck passes. The guard refuses if the table or the
-- column is missing, so a wrong target fails loudly instead of
-- no-oping. Rollback restores the 340 default verbatim.

SET LOCAL lock_timeout = '10s';

DO $guard$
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
    RAISE EXCEPTION '1385: public._cashier_keys.license_hmac_key has no default to qualify';
  END IF;
  RAISE NOTICE '1385 pre-image default: %', v_expr;
END
$guard$;

ALTER TABLE public._cashier_keys
  ALTER COLUMN license_hmac_key
  SET DEFAULT encode(extensions.gen_random_bytes(32), 'hex');

DO $post$
DECLARE
  v_expr text;
  v_probe text;
BEGIN
  -- Path-independent read: under an empty search_path the deparse
  -- schema-prefixes extensions.gen_random_bytes on every session.
  PERFORM set_config('search_path', '', true);
  SELECT pg_get_expr(d.adbin, d.adrelid) INTO v_expr
    FROM pg_attrdef d
    JOIN pg_attribute a ON a.attrelid = d.adrelid AND a.attnum = d.adnum
   WHERE d.adrelid = 'public._cashier_keys'::regclass
     AND a.attname = 'license_hmac_key';
  IF position('extensions.gen_random_bytes' in v_expr) = 0 THEN
    RAISE EXCEPTION '1385 postcheck: default is %, not the qualified form', v_expr;
  END IF;
  -- The qualified expression evaluates under a pinned search_path too.
  PERFORM set_config('search_path', 'public, pg_temp', true);
  v_probe := encode(extensions.gen_random_bytes(32), 'hex');
  IF length(v_probe) <> 64 THEN
    RAISE EXCEPTION '1385 postcheck: qualified gen_random_bytes probe returned % chars', length(v_probe);
  END IF;
  RAISE NOTICE '1385: _cashier_keys default qualified: %', v_expr;
END
$post$;
