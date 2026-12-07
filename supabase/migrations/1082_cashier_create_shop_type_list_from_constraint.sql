-- 1082: cashier_create_shop reads its type list from merchants_type_check, and refuses a
-- type it does not know instead of rewriting it to 'general'.
--
-- The divergence this closes: merchants_type_check accepts every value 435/445 left it
-- ('meat' and 'home' among them), while 796's hand-written c_types array accepted fourteen
-- values and silently rewrote anything else to 'general'. Two lists disagreeing about what
-- a legal type is, with the narrower one winning silently, is a bug waiting for the first
-- person who trusts the wider one - and merchants.type is the key
-- get_commission_rate('merchant', type) looks up, so the silent rewrite is money.
--
-- THE LIST IS GENERATED, AND THE CONSTRAINT GOVERNS. Nothing in this file is a second
-- gate: a future migration that widens merchants_type_check widens what the till accepts
-- without anyone editing the cashier, and that is the intended direction. Read this file as
-- "the till accepts exactly what the database accepts", never as a whitelist of its own.
--
-- 'general' remains the answer for a NULL or EMPTY type, where it is a real default. Any
-- other unknown value returns ok=false, reason TYPE_NOT_ALLOWED, naming only the value the
-- caller sent - never the allowed set, because the reason is shown to whoever calls it.
--
-- THE GUARD IS ON THE WRITE, NOT ON THE DATA. Nothing in the schema records which shops came
-- through the till: merchants has no source or channel column, and cashier_accounts carries no
-- merchant_id, so no row in the table can be traced back to this function. The question "are
-- the till's shops right" therefore has one honest answer - "the front door cannot write a wrong
-- one" - and never "we checked the shops". That is why the proof here is a test of the rewrite
-- rather than an audit of the rows: the rows cannot tell you.
--
-- Requires 796: this replaces the body 796 installs, and the guard pins that body.
-- No top-level BEGIN/COMMIT. Rollback: rollback/1082_..._rollback.sql

DO $guard$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_create_shop(text,text)');
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1082: cashier_create_shop(text,text) is missing - this file replaces the body 796 installs';
  END IF;
  IF md5(v_src) <> '4d431d7a1ef120029ee7a5127b4af2ef' OR length(v_src) <> 2570 THEN
    RAISE EXCEPTION '1082: this is not the body 796 installed (md5 %, length %) - refusing', md5(v_src), length(v_src);
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint c
     WHERE c.conrelid = 'public.merchants'::regclass
       AND c.conname = 'merchants_type_check'
       AND c.contype = 'c') THEN
    RAISE EXCEPTION '1082: merchants_type_check is not on public.merchants - the type list has nowhere to come from';
  END IF;
END
$guard$;

CREATE OR REPLACE FUNCTION public.cashier_create_shop(p_name text, p_type text DEFAULT 'general'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_name text;
  v_type text;
  v_shop uuid;
  v_email text;
  v_phone text;
  v_allowed text[];
  v_literals integer;
  -- The number of types 796 accepted. The extraction below must never come back smaller
  -- than this: a pg_get_constraintdef formatting change that matched three literals instead
  -- of forty-five would turn this fix into a shop-creation outage, and it would look like a
  -- working function that refuses almost every shop. Refusing loudly at the call is worse
  -- than refusing loudly at apply, but both beat the silent one.
  c_min_types constant integer := 14;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.users u WHERE u.id = v_uid AND u.account_status = 'active') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'ACCOUNT_NOT_ACTIVE');
  END IF;

  -- The recovery path runs FIRST, before any validation. A caller retrying shop creation -
  -- because the first answer was lost, or because it is still holding a type this build no
  -- longer sends - must get its shop back. Validating first makes the recovery path
  -- unreachable for exactly the callers who need it: a retry carrying a stale type would be
  -- refused forever with a shop sitting right there, and nobody at the till could clear it.
  -- So: identity and idempotency first, validation only on the create path.
  PERFORM pg_catalog.pg_advisory_xact_lock(hashtext('cashier_shop:' || v_uid::text)::bigint);
  PERFORM pg_catalog.pg_advisory_xact_lock(hashtext('cashier_user_lic:' || v_uid::text)::bigint);
  SELECT m.id INTO v_shop
    FROM public.merchants m
   WHERE m.owner_user_id = v_uid
   ORDER BY m.created_at
   LIMIT 1;
  IF FOUND THEN
    RETURN jsonb_build_object('ok', true, 'shop_id', v_shop, 'created', false);
  END IF;

  v_name := btrim(COALESCE(p_name, ''));
  IF length(v_name) < 2 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NAME_REQUIRED');
  END IF;
  v_name := left(v_name, 80);

  -- The legal types, read from the constraint itself, in definition order, de-duplicated.
  -- pg_get_constraintdef renders the CHECK as "CHECK ((type = ANY (ARRAY['grocery'::text,
  -- ...])))", so the quoted literals are the list; ordinality keeps them in the order the
  -- constraint states, and DISTINCT ON keeps the first occurrence of each.
  SELECT array_agg(f.val ORDER BY f.ord) INTO v_allowed
    FROM (
      SELECT DISTINCT ON (x.val) x.val, x.ord
        FROM (
          SELECT m.match[1] AS val, m.ord
            FROM pg_constraint c
            CROSS JOIN LATERAL regexp_matches(pg_get_constraintdef(c.oid), '''([A-Za-z_]+)''', 'g')
                      WITH ORDINALITY AS m(match, ord)
           WHERE c.conrelid = 'public.merchants'::regclass
             AND c.conname = 'merchants_type_check'
        ) x
       ORDER BY x.val, x.ord
    ) f;
  IF v_allowed IS NULL OR cardinality(v_allowed) < c_min_types THEN
    RAISE EXCEPTION 'TYPE_LIST_UNREADABLE: % types extracted from merchants_type_check, at least % expected',
      COALESCE(cardinality(v_allowed), 0), c_min_types;
  END IF;

  -- The extraction above matches letters and underscores only. Every value the constraint
  -- lists today is of that shape, so nothing is dropped today - but a future value carrying a
  -- digit or a hyphen would be silently truncated by the pattern, and the truncated value
  -- would be a type nobody can create. So count every quoted literal in the definition and
  -- compare: they must be the same set. If they are not, refuse by name rather than ship a
  -- list that is quietly missing a value.
  SELECT count(*) INTO v_literals
    FROM pg_constraint c
    CROSS JOIN LATERAL regexp_matches(pg_get_constraintdef(c.oid), '''([^'']*)''', 'g') AS m(match)
   WHERE c.conrelid = 'public.merchants'::regclass
     AND c.conname = 'merchants_type_check';
  IF v_literals <> cardinality(v_allowed) THEN
    RAISE EXCEPTION 'TYPE_LIST_UNREADABLE: merchants_type_check lists % values but only % were readable (a value outside [A-Za-z_] would be dropped)',
      v_literals, cardinality(v_allowed);
  END IF;

  v_type := btrim(COALESCE(p_type, ''));
  IF v_type = '' THEN
    v_type := 'general';
  ELSIF NOT (v_type = ANY (v_allowed)) THEN
    -- Only the value the caller sent; the allowed set stays out of the answer.
    RETURN jsonb_build_object('ok', false, 'reason', 'TYPE_NOT_ALLOWED', 'type', v_type);
  END IF;

  SELECT u.email, u.phone INTO v_email, v_phone FROM public.users u WHERE u.id = v_uid;

  INSERT INTO public.merchants (owner_user_id, name, type, status, is_open, email, phone)
  VALUES (v_uid, v_name, v_type, 'pending', false, v_email, v_phone)
  RETURNING id INTO v_shop;

  INSERT INTO public.cashier_accounts (user_id) VALUES (v_uid) ON CONFLICT DO NOTHING;

  RETURN jsonb_build_object('ok', true, 'shop_id', v_shop, 'created', true);
END;
$function$;

REVOKE ALL ON FUNCTION public.cashier_create_shop(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_create_shop(text, text) TO authenticated;
