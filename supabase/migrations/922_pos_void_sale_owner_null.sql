-- 922: the void gate stops treating "no owner" as "you are the owner".
--
-- public.pos_void_sale authorizes with
--
--   IF v_sale.cashier_user_id <> v_uid
--      AND v_merchant.owner_user_id <> v_uid
--      AND NOT public._admin_write_scope(...) THEN
--     RAISE EXCEPTION 'NOT_AUTHORIZED';
--   END IF;
--
-- merchants.owner_user_id is nullable on purpose: an unowned merchant is a state
-- the product handles and the tests exercise (supabase/tests/404_helper_lockdown_test.sql:6,
-- supabase/tests/406_explicit_merchant_ownership_test.sql:15-16). For such a
-- merchant `owner_user_id <> v_uid` is NULL, the whole AND is NULL, the IF is not
-- taken, and any authenticated user passes the gate: the sale can be voided, which
-- restores stock and reverses the commission. Zero unowned merchants in
-- production today, which is why this is fixed now rather than after it bites.
--
-- The sweep found the comparison seven times. Six are dead copies of the same
-- statement in superseded definitions, and are deliberately left alone:
--   000_baseline:13622  pharmacy_import_drug - redefined by 424b, which no
--                       longer carries this guard
--   000_baseline:14700  pos_create_sale     - redefined by 234/361/400/424b/596/
--                       690/691/692/693; the installed body (693) authorizes with
--                       public._is_merchant_owner_only, which fails closed for a
--                       NULL owner because EXISTS over `owner_user_id = auth.uid()
--                       OR m.id = auth.uid()` matches no row
--   000_baseline:14819, 361:2583, 365:551, 442:477  pos_void_sale, each replaced
--                       by the next file
-- The live one is the body installed by 690. 417 already writes this comparison
-- as IS DISTINCT FROM, so the shape is not new to the codebase.
--
-- Those six superseded copies are left alone deliberately: only 690's body is
-- installed, no reader of the database ever sees them, and editing a baseline
-- file breaks the sha256 headers the registry depends on.
--
-- The change is the comparison itself, so it is spliced by exact text with a
-- count guard rather than by re-emitting a 300-line body: an anchor that matches
-- twice or zero times stops the migration, and the postcheck reads the installed
-- statement back.

-- The function is pos_void_sale(uuid, text): p_reason carries a DEFAULT, and a
-- DEFAULT does not change a function's identity, so regprocedure(uuid) resolves to
-- nothing and the first execution of this file failed with 42883 on a fresh
-- database. Both lookups below name the two-argument signature.
DO $void922$
DECLARE
  v_def text := pg_get_functiondef('public.pos_void_sale(uuid, text)'::regprocedure);
  v_n int;
  v_old constant text := 'v_merchant.owner_user_id <> v_uid';
  -- The 922 marker has to live in the body, not only in this file's header: the
  -- postcheck below reads it back out of the installed definition, and a comment
  -- in the migration is not part of the function. It goes in front of the
  -- comparison so the statement itself stays one unbroken substring for the
  -- postcheck's own match.
  v_new constant text := '/* 922: a null owner is not "not the owner" */ v_merchant.owner_user_id IS DISTINCT FROM v_uid';
BEGIN
  IF position('922:' in v_def) > 0 THEN
    RAISE NOTICE '922: already applied; the void gate compares the owner with IS DISTINCT FROM';
    RETURN;
  END IF;
  IF position('MERCHANT_SUSPENDED' in v_def) = 0 THEN
    RAISE EXCEPTION '922 drift: pos_void_sale is not the 690 body this file was written against';
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '922: the owner comparison was found % times in pos_void_sale, expected exactly once. Nothing has been changed', v_n;
  END IF;
  EXECUTE replace(v_def, v_old, v_new);
END $void922$;

DO $check922$
DECLARE
  v_def text := pg_get_functiondef('public.pos_void_sale(uuid, text)'::regprocedure);
  v_stmt text;
BEGIN
  IF position('922:' in v_def) = 0 THEN
    RAISE EXCEPTION '922 postcheck: the installed body carries no 922 marker';
  END IF;
  -- the statement itself: everything from the cashier comparison to its THEN
  v_stmt := substr(v_def, position('v_sale.cashier_user_id' in v_def));
  IF v_stmt = '' THEN
    RAISE EXCEPTION '922 postcheck: the authorization statement is not in the body';
  END IF;
  v_stmt := substr(v_stmt, 1, position('THEN' in v_stmt));
  IF position('v_merchant.owner_user_id IS DISTINCT FROM v_uid' in v_stmt) = 0 THEN
    RAISE EXCEPTION '922 postcheck: the void gate still compares the owner with <>: %', v_stmt;
  END IF;
  IF position('v_sale.cashier_user_id <> v_uid' in v_stmt) = 0 THEN
    RAISE EXCEPTION '922 postcheck: the cashier comparison is not in the authorization statement: %', v_stmt;
  END IF;
END $check922$;
