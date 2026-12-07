-- 1123 rollback rehearsal (this file was 979 before the renumber): the rollback file is
-- run against this database, and each of its
-- checks is shown to fail once on purpose. A rollback whose postcheck cannot raise reports
-- success while leaving the old text in place, so "it passed" proves nothing until it has
-- also been seen red.
--
-- How the file under test is reached: psql reads it with a backtick `cat` into a variable,
-- from the repository root where the CI runner starts every file. The file is never edited
-- or mutated. The wrong states are DATA, seeded in this test, and each rehearsal runs in
-- its own sub-transaction (a plpgsql block with an EXCEPTION clause), so nothing leaks.
--
--   A. green control: the migration is applied, no order carries a waiver, the switch is off.
--      The rollback must run to the end and the 979 text must be gone from every body.
--   B. the guard: one order carries a waived fee. The rollback must refuse, naming the count.
--   D. the same check from the other side: nothing restored, count zero, must raise too.
--   C. the comma check: delivery_price_accept is seeded with a second copy of the line the
--      rollback restores (inside a comment, so it is harmless to run). The restore then
--      leaves that line twice, and the postcheck must raise 'exactly once (2 times)'. That
--      message can only come from the comma-form check, so a literal that stopped matching
--      (the semicolon form it used to carry counts zero) fails this test either way.
-- Fixtures roll back.
\set rb1123 `cat supabase/rollback/1123_referral_waiver_captain_pay_rollback.sql`
BEGIN;
CREATE TEMP TABLE rb1123_file AS SELECT :'rb1123'::text AS body;

DO $rehearsal$
DECLARE
  v_body text := (SELECT body FROM rb1123_file);
  v_msg text;
  v_ap text;
  v_user uuid := gen_random_uuid();
  v_owner uuid := gen_random_uuid();
  v_merchant uuid := gen_random_uuid();
BEGIN
  ASSERT length(v_body) > 1000, '979 rehearsal: the rollback file was not read (empty or truncated)';
  ASSERT position('979 rollback' in v_body) > 0, '979 rehearsal: the file read is not the 979 rollback';
  ASSERT position('979' in pg_get_functiondef('public.delivery_price_accept(uuid)'::regprocedure)) > 0,
    '979 rehearsal: the migration is not applied, so there is nothing to roll back';

  -- B. the guard refuses while any order carries a waiver.
  INSERT INTO auth.users(id, email) VALUES (v_user, 'zz979rb-user@example.invalid'), (v_owner, 'zz979rb-owner@example.invalid');
  INSERT INTO public.users(id, email, role, full_name, phone)
    VALUES (v_user, 'zz979rb-user@example.invalid', 'customer', 'zz979rb user', '+2010009'||lpad((random()*99999)::int::text,5,'0')),
           (v_owner, 'zz979rb-owner@example.invalid', 'merchant', 'zz979rb owner', '+2010009'||lpad((random()*99999)::int::text,5,'0'))
    ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (v_merchant, v_owner, 'zz979rb shop', 20, 0, 'active', true);
  INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status, payment_method,
    subtotal, delivery_fee, delivery_fee_waived, total_amount)
    VALUES (gen_random_uuid(), v_user, v_merchant, 'pending', 'pending', 'cash', 100, 0, 20, 100);
  v_msg := NULL;
  BEGIN
    EXECUTE v_body;
  EXCEPTION WHEN OTHERS THEN
    v_msg := SQLERRM;
  END;
  ASSERT v_msg IS NOT NULL, '979 rehearsal B: the rollback ran with a waived order present, so its guard cannot fire';
  ASSERT v_msg LIKE '979 rollback refused: 1 order(s) carry a waived fee%',
    '979 rehearsal B: the guard raised, but not the named refusal: ' || v_msg;
  ASSERT position('979' in pg_get_functiondef('public.delivery_price_accept(uuid)'::regprocedure)) > 0,
    '979 rehearsal B: the refused rollback still changed a body';

  -- Remove the waived order for the next two rehearsals.
  UPDATE public.orders SET delivery_fee_waived = 0 WHERE user_id = v_user;

  -- C. the comma check. Seed a second copy of the restored line, inside a comment.
  v_ap := pg_get_functiondef('public.delivery_price_accept(uuid)'::regprocedure);
  ASSERT position('  RETURN jsonb_build_object(''ok'', true, ''price''' in v_ap) > 0,
    '979 rehearsal C: the anchor for the seeded line is gone, so this rehearsal would test nothing';
  EXECUTE replace(v_ap, '  RETURN jsonb_build_object(''ok'', true, ''price''',
    E'  --         delivery_fee = v_fee,\n  RETURN jsonb_build_object(''ok'', true, ''price''');
  ASSERT position('--         delivery_fee = v_fee,' in pg_get_functiondef('public.delivery_price_accept(uuid)'::regprocedure)) > 0,
    '979 rehearsal C: the seeded line did not land';
  v_msg := NULL;
  BEGIN
    EXECUTE v_body;
  EXCEPTION WHEN OTHERS THEN
    v_msg := SQLERRM;
  END;
  ASSERT v_msg IS NOT NULL, '979 rehearsal C: a doubled restored line passed the postcheck, so the comma check cannot fail';
  ASSERT v_msg LIKE '%exactly once (2 times)%',
    '979 rehearsal C: raised, but not by the comma check: ' || v_msg;

  -- D. the other direction: a restore that left NOTHING. Put the real 979 body back, then
  -- hand the rollback a delivery_price_accept whose 979 markers read 978, so its restore step
  -- skips the body (no marker) and the restored line is absent: count zero. The check must
  -- raise 'exactly once (0 times)'. C alone would certify a check written as count > 1.
  EXECUTE v_ap;
  EXECUTE replace(v_ap, '979', '978');
  ASSERT position('979' in pg_get_functiondef('public.delivery_price_accept(uuid)'::regprocedure)) = 0
     AND position('delivery_fee = v_fee,' in pg_get_functiondef('public.delivery_price_accept(uuid)'::regprocedure)) = 0,
    '979 rehearsal D: the seeded body is not the zero-line state, so this rehearsal would test nothing';
  v_msg := NULL;
  BEGIN
    EXECUTE v_body;
  EXCEPTION WHEN OTHERS THEN
    v_msg := SQLERRM;
  END;
  ASSERT v_msg IS NOT NULL, '979 rehearsal D: a restore that left no agreed-price line passed the postcheck, so the check only catches too many';
  ASSERT v_msg LIKE '%exactly once (0 times)%',
    '979 rehearsal D: raised, but not by the comma check: ' || v_msg;
END
$rehearsal$;
ROLLBACK;

-- A. the green control, in its own transaction on the untouched migrated state: the rollback
-- file runs as itself, with the runner's ON_ERROR_STOP, and any error here is the verdict.
BEGIN;
\i supabase/rollback/1123_referral_waiver_captain_pay_rollback.sql
DO $green$
BEGIN
  ASSERT position('979' in pg_get_functiondef('public.delivery_price_accept(uuid)'::regprocedure)) = 0,
    '979 rehearsal A: the 979 text survived the rollback in delivery_price_accept';
  ASSERT position('979' in pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure)) = 0,
    '979 rehearsal A: the 979 text survived the rollback in _record_order_settlement';
  ASSERT to_regclass('public.platform_promotion_costs') IS NULL,
    '979 rehearsal A: the cost table survived the rollback';
END
$green$;
ROLLBACK;
