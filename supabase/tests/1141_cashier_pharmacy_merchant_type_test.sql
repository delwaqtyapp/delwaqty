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
--   * a merchant row of type 'pharmacy' can actually be written, which is the assertion
--     that fails if the constraint was rebuilt without it;
--   * is_cashier_type('pharmacy') is true, so a pharmacy is eligible for a till at all;
--   * every type the till offers that the server accepted before this migration is still
--     accepted - a rebuild that quietly drops advertising (483) or juice_shop (445)
--     would be worse than the bug it was fixing.
--
-- Fixtures are synthetic and everything rolls back.

BEGIN;
SELECT plan(6);

-- 1-2. The constraint carries pharmacy, and a pharmacy merchant can be written.
SELECT ok(
  position('pharmacy' in pg_get_constraintdef(c.oid)) > 0,
  '1141: merchants_type_check allows pharmacy'
)
FROM pg_constraint c
JOIN pg_class t ON t.oid = c.conrelid
JOIN pg_namespace n ON n.oid = t.relnamespace
WHERE n.nspname = 'public' AND t.relname = 'merchants' AND c.conname = 'merchants_type_check';

SELECT lives_ok(
  $$ INSERT INTO public.merchants (id, type, name_ar, is_active)
     VALUES ('00000000-0000-0000-0000-0000000c1141'::uuid, 'pharmacy', 'صيدلية اختبار', true) $$,
  '1141: a pharmacy merchant row is accepted by the constraint'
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

SELECT * FROM finish();
ROLLBACK;
