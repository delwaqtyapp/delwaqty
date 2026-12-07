-- 1141: the pharmacy merchant type exists on the server, so the till can offer it.
--
-- The owner asked for pharmacies inside the cashier on 6 December, with medicine sales
-- on the platform stopped until the company is registered. The till could not offer the
-- type until the server accepted it: cashier_create_shop rewrites a value outside its
-- gate to 'general', so a label in front of a server that discards it is a merchant
-- silently getting a general shop.
--
-- What this file pins:
--   * merchants_type_check allows 'pharmacy' - the constraint is the gate 1082 made
--     cashier_create_shop read, so dropping pharmacy from it again turns this red;
--   * a merchant row of type 'pharmacy' can actually be written through
--     cashier_create_shop - the assertion that fails if the constraint was rebuilt without
--     it, and also if the create path still gates on a type list of its own (796). That
--     second failure is the ordering check: 1082 rewrites the function to read the
--     constraint and lands as 1140, before this migration, so with 796's body still
--     installed a pharmacy chosen at the till is rewritten to 'general' and this goes red
--     while every other assertion here is green;
--   * is_cashier_type('pharmacy') is true, so a pharmacy is eligible for a till at all;
--   * every type the till offers that the server accepted before this migration is still
--     accepted - a rebuild that quietly drops advertising (483) or juice_shop (445)
--     would be worse than the bug it was fixing.
--
-- Fixtures are synthetic and everything rolls back.

BEGIN;
SELECT plan(7);

-- 1-2. The constraint carries pharmacy, and the function does too.
SELECT ok(
  position('pharmacy' in pg_get_constraintdef(c.oid)) > 0,
  '1141: merchants_type_check allows pharmacy'
)
FROM pg_constraint c
JOIN pg_class t ON t.oid = c.conrelid
JOIN pg_namespace n ON n.oid = t.relnamespace
WHERE n.nspname = 'public' AND t.relname = 'merchants' AND c.conname = 'merchants_type_check';

SELECT ok(
  (SELECT prosrc FROM pg_proc WHERE proname = 'is_cashier_type') LIKE '%''pharmacy''%',
  '1141: is_cashier_type admits pharmacy'
);

-- 3. The eligibility gate.
SELECT ok(public.is_cashier_type('pharmacy'), '1141: a pharmacy is a cashier type');

-- 4-6. The rebuild did not take anything away.
SELECT ok(public.is_cashier_type('juice_shop'), '1141: juice_shop is still a cashier type (445)');
SELECT ok(public.is_cashier_type('grocery'), '1141: grocery is still a cashier type');
SELECT ok(
  position('advertising' in pg_get_constraintdef(c.oid)) > 0,
  '1141: the constraint still allows advertising (483)'
)
FROM pg_constraint c
JOIN pg_class t ON t.oid = c.conrelid
JOIN pg_namespace n ON n.oid = t.relnamespace
WHERE n.nspname = 'public' AND t.relname = 'merchants' AND c.conname = 'merchants_type_check';

-- 7. The create path honours the type the till offered.
-- 796's cashier_create_shop carried its own c_types literal, so a value outside that list
-- became 'general' without telling the merchant. This is the assertion that makes the
-- 1140-before-1141 order a check rather than a note: against 796's body the row below
-- comes back as 'general'.
INSERT INTO auth.users(id, email)
VALUES ('00000000-0000-4000-8000-0000000f1141'::uuid, 'z1141.pharmacy@example.invalid');
UPDATE public.users SET account_status = 'active'
 WHERE id = '00000000-0000-4000-8000-0000000f1141'::uuid;

SET LOCAL ROLE authenticated;
DO $$
DECLARE
  r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-0000000f1141', true);
  r := public.cashier_create_shop('صيدلية النور', 'pharmacy');
  ASSERT (r->>'ok')::boolean, '1141 sentinel: create refused: ' || r::text;
  PERFORM set_config('z1141.pharmacy_shop', r->>'shop_id', true);
END $$;
RESET ROLE;

-- is() rather than ok(): the failure prints what the row came back as, so a red on this
-- assertion says 'general' in the log instead of only 'not ok'.
SELECT is(
  (SELECT m.type FROM public.merchants m
    WHERE m.id = current_setting('z1141.pharmacy_shop')::uuid),
  'pharmacy',
  '1141: cashier_create_shop keeps the pharmacy the till offered (lands after 1140)'
);

SELECT * FROM finish();
ROLLBACK;
