-- Run after 1082. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 796 gave cashier_create_shop its own hand-written list of fourteen types and rewrote
-- anything else to 'general'. merchants_type_check (435, widened by 483) accepts forty-five values, so
-- 'meat' and 'home' were legal in the database and silently became 'general' at the till -
-- and merchants.type is the key get_commission_rate('merchant', type) looks up.
--
-- 1082 reads the list from the constraint. These checks are about that, and only that:
--   a value the constraint allows is stored as itself, not rewritten;
--   a value the constraint does not allow is refused, and the answer does not carry the list;
--   a NULL or empty type still becomes 'general', because that is a default, not a guess.
--
-- The premise checks (1-2) read the constraint first. If a later migration changes what
-- merchants_type_check allows, the premise fails here before the behaviour checks can pass
-- for the wrong reason.
--
-- The call is made as `authenticated`, because that is who makes it in the app. The rows it
-- leaves behind are read as postgres: authenticated holds no SELECT on public.merchants by
-- design (556, 757). Ids cross from the call to the check through transaction-local settings.
BEGIN;

CREATE TEMP TABLE t1082 (meat uuid, home uuid, empty_type uuid, bogus uuid) ON COMMIT DROP;
INSERT INTO t1082 VALUES (gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid());

INSERT INTO auth.users(id, email)
  SELECT meat, 'z1082.meat@example.invalid' FROM t1082
  UNION ALL SELECT home, 'z1082.home@example.invalid' FROM t1082
  UNION ALL SELECT empty_type, 'z1082.empty@example.invalid' FROM t1082
  UNION ALL SELECT bogus, 'z1082.bogus@example.invalid' FROM t1082;

UPDATE public.users SET account_status = 'active'
 WHERE id IN (SELECT meat FROM t1082 UNION SELECT home FROM t1082
              UNION SELECT empty_type FROM t1082 UNION SELECT bogus FROM t1082);

SELECT set_config('z1082.meat', meat::text, true),
       set_config('z1082.home', home::text, true),
       set_config('z1082.empty', empty_type::text, true),
       set_config('z1082.bogus', bogus::text, true)
  FROM t1082;

-- 1-2: the premise - the two values this fix is about are legal in the database, and the
-- constraint is still wide (the floor 1082 refuses below is fourteen).
DO $$
DECLARE
  v_def text;
  v_count integer;
BEGIN
  SELECT pg_get_constraintdef(c.oid) INTO v_def
    FROM pg_constraint c
   WHERE c.conrelid = 'public.merchants'::regclass
     AND c.conname = 'merchants_type_check';
  ASSERT v_def IS NOT NULL, '1082 premise a: merchants_type_check is not on public.merchants';

  SELECT count(DISTINCT m.match[1]) INTO v_count
    FROM regexp_matches(v_def, '''([A-Za-z_]+)''', 'g') AS m(match);
  ASSERT v_count >= 14, '1082 premise b: the constraint lists only ' || v_count || ' types';

  ASSERT v_def LIKE '%''meat''%', '1082 premise c: the constraint no longer allows meat';
  ASSERT v_def LIKE '%''home''%', '1082 premise d: the constraint no longer allows home';
END $$;

-- 3-5: a legal type is stored as itself. Under 796 both of these became 'general'.
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  v_meat uuid := current_setting('z1082.meat')::uuid;
  v_home uuid := current_setting('z1082.home')::uuid;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', v_meat::text, true);
  r := public.cashier_create_shop('ملحمة النور', 'meat');
  ASSERT (r->>'ok')::boolean, '1082 a: a type the constraint allows was refused: ' || r::text;
  ASSERT (r->>'created')::boolean, '1082 b: the first call must create';
  PERFORM set_config('z1082.meat_shop', (r->>'shop_id'), true);

  PERFORM set_config('request.jwt.claim.sub', v_home::text, true);
  r := public.cashier_create_shop('سوبر ماركت البيت', 'home');
  ASSERT (r->>'ok')::boolean, '1082 c: a type the constraint allows was refused: ' || r::text;
  PERFORM set_config('z1082.home_shop', (r->>'shop_id'), true);
END $$;
RESET ROLE;

DO $$
DECLARE
  v_meat_type text;
  v_home_type text;
BEGIN
  SELECT type INTO v_meat_type FROM public.merchants WHERE id = current_setting('z1082.meat_shop')::uuid;
  SELECT type INTO v_home_type FROM public.merchants WHERE id = current_setting('z1082.home_shop')::uuid;
  ASSERT v_meat_type = 'meat', '1082 d: meat was rewritten on the way to the table (stored ' || v_meat_type || ')';
  ASSERT v_home_type = 'home', '1082 e: home was rewritten on the way to the table (stored ' || v_home_type || ')';
END $$;

-- 6-8: a type the constraint does not allow is refused, and the answer names only what the
-- caller sent. The refusal is shown to whoever calls it, so the allowed set stays out.
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  v_keys integer;
  v_bogus uuid := current_setting('z1082.bogus')::uuid;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', v_bogus::text, true);
  r := public.cashier_create_shop('محل تجريبي', 'bogus');
  v_keys := (SELECT count(*) FROM jsonb_object_keys(r));
  ASSERT (r->>'ok')::boolean = false, '1082 f: an unknown type was accepted: ' || r::text;
  ASSERT r->>'reason' = 'TYPE_NOT_ALLOWED', '1082 g: wrong reason: ' || r::text;
  ASSERT r->>'type' = 'bogus', '1082 h: the answer did not name the value sent: ' || r::text;
  ASSERT v_keys = 3,
    '1082 i: the refusal carries more than ok/reason/type: ' || r::text;
  ASSERT r::text NOT LIKE '%grocery%' AND r::text NOT LIKE '%meat%' AND r::text NOT LIKE '%clinic%',
    '1082 j: the refusal leaked the allowed list: ' || r::text;
END $$;
RESET ROLE;

DO $$
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchants WHERE owner_user_id = current_setting('z1082.bogus')::uuid),
    '1082 k: a refused type still left a shop behind';
  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_accounts WHERE user_id = current_setting('z1082.bogus')::uuid),
    '1082 l: a refused type still linked the account';
END $$;

-- 9-10: null and empty are a default, not an unknown value.
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  v_empty uuid := current_setting('z1082.empty')::uuid;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', v_empty::text, true);
  r := public.cashier_create_shop('محل بلا نوع', '');
  ASSERT (r->>'ok')::boolean, '1082 m: an empty type was refused: ' || r::text;
  PERFORM set_config('z1082.empty_shop', (r->>'shop_id'), true);
END $$;
RESET ROLE;

DO $$
DECLARE
  v_type text;
BEGIN
  SELECT type INTO v_type FROM public.merchants WHERE id = current_setting('z1082.empty_shop')::uuid;
  ASSERT v_type = 'general', '1082 n: an empty type did not become general (stored ' || v_type || ')';
END $$;

-- 11: the recovery path is reachable for the caller who needs it
--
-- A retry that still carries a type this build no longer sends must get its shop back, not a
-- refusal. Validation runs only on the create path, so a shop that already exists answers
-- before the type is looked at. With validation first, the recovery path is unreachable for
-- exactly the callers it exists for: a till holding a stale type is refused forever with a
-- shop sitting right there, and nobody at the till can clear it.
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
  v_meat uuid := current_setting('z1082.meat')::uuid;
  v_shop uuid := current_setting('z1082.meat_shop')::uuid;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', v_meat::text, true);
  r := public.cashier_create_shop('ملحمة النور', 'bogus_stale_type');
  ASSERT (r->>'ok')::boolean, '1082 o: a retry carrying a stale type was refused while the shop already existed: ' || r::text;
  ASSERT (r->>'created')::boolean = false, '1082 p: the retry created a second shop';
  ASSERT (r->>'shop_id')::uuid = v_shop, '1082 q: the retry returned a different shop';
END $$;
RESET ROLE;

-- 12: the extraction's shape premise, stated rather than assumed
--
-- The function reads the list with '''([A-Za-z_]+)''', so a value carrying a digit or a
-- hyphen would be dropped. Every value the constraint lists today is letters and underscores,
-- so nothing is dropped today, and the function now counts every quoted literal and refuses
-- by name if the two counts disagree. This asserts the same fact from the test side, so a
-- future migration adding such a value fails here with a sentence instead of shipping a list
-- that is quietly missing a value.
DO $$
DECLARE
  v_def text;
  v_off text;
BEGIN
  SELECT pg_get_constraintdef(c.oid) INTO v_def
    FROM pg_constraint c
   WHERE c.conrelid = 'public.merchants'::regclass
     AND c.conname = 'merchants_type_check';

  SELECT string_agg(m.match[1], ', ') INTO v_off
    FROM regexp_matches(v_def, '''([^'']*)''', 'g') AS m(match)
   WHERE m.match[1] !~ '^[A-Za-z_]+$';
  ASSERT v_off IS NULL, '1082 r: merchants_type_check lists values the extraction cannot read: ' || coalesce(v_off, '');
END $$;

ROLLBACK;
