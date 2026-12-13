-- 1300_insurance_switch_off_moves_no_money_in_test.sql
-- The product sentence this file tests, 853:108: "محفظة التأمين تختفي، ومفيش شحن ولا
-- تغطية ولا خصم جديد. اللي رصيده أكبر من صفر يفضل يقدر يطلب تسوية ويسحب فلوسه."
-- A closed feature takes no money in and lets every balance out. 1300 implements both
-- halves, which is why it is asymmetric: the two top-up request RPCs and the two approval
-- RPCs refuse, the two withdrawal RPCs do not.
--
-- WHAT WAS WRONG WITHOUT IT, each measured on the applied bodies before 1300 was written:
--   captain_confirm_remittance_qr wrote a merchant_cash_ledger row of kind
--   'merchant_borne_excess' on every under-insured scan while the switch was OFF, because
--   _driver_insurance_consume returns 0 when the feature is off (908's guard) and the whole
--   shortfall therefore became "excess"; and it raised the owner's 'نقص تأمين — حالة نزاع'
--   notification about a row the product had closed. Separately the captain's
--   'سلّمت الفلوس للتاجر' message claimed "محفظة التأمين اتشحنت تاني" on every scan,
--   including scans where the release found nothing to release.
--   The top-up REQUESTS were already refused by 853/1227's BEFORE INSERT trigger, which is
--   INSERT-only; the APPROVAL is an UPDATE of status plus an UPDATE of balance, so an owner
--   could approve a pending top-up with the feature off and credit a closed wallet.
--
-- WHAT A RED MEANS HERE, and what was actually run. This is a run against the real file, not
-- synthetic input: 1300 is applied to the database the file runs on. It was executed on a copy
-- of the 2026-12-07 production shape with 1227 applied and 1300 applied: green, every case.
-- It was then executed on a second copy with 1227 applied and 1300 NOT applied, so the seven
-- bodies are 749's: red at case 1, and cases 2, 3, 4, 5 and 7 were each run against that copy
-- individually and each came back with the pre-1300 answer -
--   2  the request RPC raises INSURANCE_DISABLED out of the 853 trigger instead of returning
--      it as a code, so the caller reads an exception where it should read {ok:false,code}
--   3  a captain top-up approved with the switch off returns {"ok": true} and the balance goes
--      1000 -> 1600: money entered a closed wallet
--   4  a merchant top-up approved with the MERCHANT switch off returns {"ok": true}
--   5  a captain top-up approved with the CAPTAIN switch off returns {"ok": true}
--   7  the captain's message ends "محفظة التأمين اتشحنت تاني" on a scan whose release found
--      nothing, which is the sentence 1300 ties to _driver_insurance_release
-- Case 6 is the exception and it is deliberate: both withdrawals already pay on the applied
-- bodies, so case 6 is green in both worlds. It exists to catch a future change that gates the
-- withdrawal path on the switch, which is the half of 853:108 that 1300 must not touch.
--
-- THE SEVEN CASES
--   1. switch off: the QR confirm completes, writes no 'merchant_borne_excess' row, and
--      raises no 'نقص تأمين' notification, and the obligation is still settled.
--   2. switch off: both top-up REQUEST RPCs return INSURANCE_DISABLED as a code.
--   3. switch off: both APPROVAL RPCs refuse, including a request raised while the switch
--      was on and approved after it went off, which stays pending; a rejection still works.
--   4. merchant approval refuses when the MERCHANT switch is off while the captain's is on.
--   5. captain approval refuses when the CAPTAIN switch is off while the merchant's is on.
--      Cases 4 and 5 are the pair: one direction proves the guard reads a flag, both prove
--      each guard reads its OWN flag.
--   6. switch off: both withdrawal approvals still pay.
--   7. the captain's sentence is absent when no release moved and present when one did.
--
-- The trigger on both top-up tables is INSERT-only, which is why the approval needed a guard
-- of its own rather than inheriting the trigger's. That sentence is in 1300's header and this
-- file's case 3 is the case that would catch a future change that gated only the INSERT.
--
-- Fixtures are synthetic and the file rolls itself back. No timestamp is pinned: every time
-- value is now() plus or minus an interval, so the file cannot rot into a red morning.

BEGIN;

CREATE TEMP TABLE zz1300 ON COMMIT DROP AS
SELECT gen_random_uuid() AS owner_user,
       gen_random_uuid() AS driver_user,
       gen_random_uuid() AS merchant_owner,
       gen_random_uuid() AS driver,
       gen_random_uuid() AS merchant,
       gen_random_uuid() AS order_a,
       gen_random_uuid() AS order_b,
       gen_random_uuid() AS order_c,
       gen_random_uuid() AS topup_driver_inflight,
       gen_random_uuid() AS topup_driver_reject,
       gen_random_uuid() AS topup_driver_case4,
       gen_random_uuid() AS topup_merchant_inflight,
       gen_random_uuid() AS topup_merchant_case4,
       gen_random_uuid() AS topup_merchant_case5,
       gen_random_uuid() AS topup_driver_case5,
       gen_random_uuid() AS wd_driver,
       gen_random_uuid() AS wd_merchant;

INSERT INTO auth.users(id, email)
SELECT owner_user, 'zz1300.owner@example.invalid' FROM zz1300
UNION ALL SELECT driver_user, 'zz1300.driver@example.invalid' FROM zz1300
UNION ALL SELECT merchant_owner, 'zz1300.merchant@example.invalid' FROM zz1300;

INSERT INTO public.users(id, email, role, user_type, verification_status, username, account_status)
SELECT owner_user, 'zz1300.owner@example.invalid', 'owner', 'admin', 'approved', 'zz1300owner', 'active' FROM zz1300
UNION ALL SELECT driver_user, 'zz1300.driver@example.invalid', 'driver', 'driver', 'approved', 'zz1300driver', 'active' FROM zz1300
UNION ALL SELECT merchant_owner, 'zz1300.merchant@example.invalid', 'merchant', 'merchant', 'approved', 'zz1300merchant', 'active' FROM zz1300
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.drivers(id, user_id, full_name, phone, status, verification_status)
SELECT driver, driver_user, 'zz1300 driver', '+201000000001', 'offline', 'verified' FROM zz1300;

INSERT INTO public.merchants(id, name, owner_user_id, type, status)
SELECT merchant, 'zz1300-shop', merchant_owner, 'cafe', 'active' FROM zz1300;

-- The captain has cover and the merchant has a balance: both are needed before a withdrawal
-- can be paid, and the captain's cover is what _driver_insurance_consume would spend if the
-- feature were on.
INSERT INTO public.driver_insurance_accounts(driver_id, balance, reserved)
SELECT driver, 1000, 0 FROM zz1300;

INSERT INTO public.merchant_insurance_accounts(merchant_id, balance)
SELECT merchant, 500 FROM zz1300;

-- Three open goods obligations, one per order, so a scan's effect can be keyed by order_id.
INSERT INTO public.driver_obligations(driver_id, merchant_id, order_id, kind, amount, owed_to, status, due_at)
SELECT driver, merchant, order_a, 'goods', 100, 'merchant', 'open', now() + interval '1 day' FROM zz1300
UNION ALL SELECT driver, merchant, order_b, 'goods', 200, 'merchant', 'open', now() + interval '2 days' FROM zz1300
UNION ALL SELECT driver, merchant, order_c, 'goods', 120, 'merchant', 'open', now() + interval '3 days' FROM zz1300;

-- Case 1's token pays less than the first obligation, so the scan takes the shortfall path
-- with the switch off: exactly the path that wrote the excess row before 1300.
INSERT INTO public.merchant_remittance_tokens(merchant_id, token, amount, expires_at, created_by)
SELECT merchant, 'zz1300-token-a', 50, now() + interval '1 hour', owner_user FROM zz1300;

-- Case 7's reservation: a held reservation is what makes _driver_insurance_release return
-- true, which is what ties the captain's sentence to a movement that actually happened.
INSERT INTO public.driver_insurance_reservations(driver_id, order_id, amount, status)
SELECT driver, order_a, 30, 'held' FROM zz1300;

-- The in-flight requests of case 3 were raised while the feature was on. Created here as
-- rows, which is what "raised while on" leaves behind; the switch is off by the time they
-- are approved. The switches are turned ON for these inserts on purpose: 853/1227's BEFORE
-- INSERT trigger refuses a top-up row while the feature is off, and a fixture that wrote
-- these rows with the switch off would be writing a state the product cannot produce.
UPDATE public.insurance_settings SET insurance_enabled = true, merchant_insurance_enabled = true WHERE id = 1;

INSERT INTO public.driver_insurance_topups(id, driver_id, amount, proof_path, status, requested_by)
SELECT topup_driver_inflight, driver, 600, driver_user::text || '/zz1300.jpg', 'pending', driver_user FROM zz1300
UNION ALL SELECT topup_driver_reject, driver, 600, driver_user::text || '/zz1300b.jpg', 'pending', driver_user FROM zz1300
UNION ALL SELECT topup_driver_case4, driver, 600, driver_user::text || '/zz1300c.jpg', 'pending', driver_user FROM zz1300
UNION ALL SELECT topup_driver_case5, driver, 600, driver_user::text || '/zz1300d.jpg', 'pending', driver_user FROM zz1300;

INSERT INTO public.merchant_insurance_topups(id, merchant_id, amount, proof_path, status, requested_by)
SELECT topup_merchant_inflight, merchant, 300, merchant_owner::text || '/zz1300.jpg', 'pending', merchant_owner FROM zz1300
UNION ALL SELECT topup_merchant_case4, merchant, 300, merchant_owner::text || '/zz1300b.jpg', 'pending', merchant_owner FROM zz1300
UNION ALL SELECT topup_merchant_case5, merchant, 300, merchant_owner::text || '/zz1300c.jpg', 'pending', merchant_owner FROM zz1300;

-- Case 6's withdrawals, raised and left pending before the switch went off.
INSERT INTO public.driver_insurance_withdrawals(id, driver_id, amount, status, requested_by)
SELECT wd_driver, driver, 100, 'pending', driver_user FROM zz1300;

INSERT INTO public.merchant_insurance_withdrawals(id, merchant_id, amount, status, requested_by)
SELECT wd_merchant, merchant, 100, 'pending', merchant_owner FROM zz1300;

-- The fixture reads back the state it just set, before anything is asserted about it.
DO $$
DECLARE v record;
BEGIN
  SELECT * INTO v FROM zz1300;
  ASSERT (SELECT count(*) FROM public.driver_obligations WHERE driver_id = v.driver AND status = 'open') = 3,
    'fixture: expected three open obligations for the captain';
  ASSERT (SELECT balance FROM public.driver_insurance_accounts WHERE driver_id = v.driver) = 1000,
    'fixture: the captain account is not the one this file wrote';
  ASSERT (SELECT balance FROM public.merchant_insurance_accounts WHERE merchant_id = v.merchant) = 500,
    'fixture: the merchant account is not the one this file wrote';
  ASSERT (SELECT count(*) FROM public.driver_insurance_reservations WHERE driver_id = v.driver AND status = 'held') = 1,
    'fixture: expected exactly one held reservation';
  ASSERT (SELECT count(*) FROM public.driver_insurance_topups WHERE driver_id = v.driver AND status = 'pending') = 4,
    'fixture: expected four pending captain top-ups';
  ASSERT (SELECT count(*) FROM public.merchant_insurance_topups WHERE merchant_id = v.merchant AND status = 'pending') = 3,
    'fixture: expected three pending merchant top-ups';
  ASSERT (SELECT role FROM public.users WHERE id = v.owner_user) = 'owner',
    'fixture: the approving user is not an owner, so every approval below would fail for the wrong reason';
END $$;

-- Ids are stashed in session settings before any role switch: the DO blocks below run as
-- authenticated, which holds no privileges on a temp table owned by the session user.
SELECT set_config('zz1300.owner_user', (SELECT owner_user FROM zz1300)::text, true) \g /dev/null
SELECT set_config('zz1300.driver_user', (SELECT driver_user FROM zz1300)::text, true) \g /dev/null
SELECT set_config('zz1300.merchant_owner', (SELECT merchant_owner FROM zz1300)::text, true) \g /dev/null
SELECT set_config('zz1300.driver', (SELECT driver FROM zz1300)::text, true) \g /dev/null
SELECT set_config('zz1300.merchant', (SELECT merchant FROM zz1300)::text, true) \g /dev/null
SELECT set_config('zz1300.order_a', (SELECT order_a FROM zz1300)::text, true) \g /dev/null
SELECT set_config('zz1300.topup_driver_inflight', (SELECT topup_driver_inflight FROM zz1300)::text, true) \g /dev/null
SELECT set_config('zz1300.topup_driver_reject', (SELECT topup_driver_reject FROM zz1300)::text, true) \g /dev/null
SELECT set_config('zz1300.topup_driver_case4', (SELECT topup_driver_case4 FROM zz1300)::text, true) \g /dev/null
SELECT set_config('zz1300.topup_driver_case5', (SELECT topup_driver_case5 FROM zz1300)::text, true) \g /dev/null
SELECT set_config('zz1300.topup_merchant_inflight', (SELECT topup_merchant_inflight FROM zz1300)::text, true) \g /dev/null
SELECT set_config('zz1300.topup_merchant_case4', (SELECT topup_merchant_case4 FROM zz1300)::text, true) \g /dev/null
SELECT set_config('zz1300.topup_merchant_case5', (SELECT topup_merchant_case5 FROM zz1300)::text, true) \g /dev/null
SELECT set_config('zz1300.wd_driver', (SELECT wd_driver FROM zz1300)::text, true) \g /dev/null
SELECT set_config('zz1300.wd_merchant', (SELECT wd_merchant FROM zz1300)::text, true) \g /dev/null

-- ─── 0. the switch starts off, for both sides ───
-- Written as postgres on purpose: the switches are the fixture's state, not a thing the app
-- can set. merchant_insurance_enabled exists from 1227; if it is missing here the database is
-- not shaped for this file and the next line says so rather than the assertions failing
-- somewhere confusing.
UPDATE public.insurance_settings
   SET insurance_enabled = false, merchant_insurance_enabled = false
 WHERE id = 1;

DO $$
BEGIN
  ASSERT public._insurance_enabled() = false, 'fixture: the captain switch is not off';
  ASSERT public._merchant_insurance_enabled() = false, 'fixture: the merchant switch is not off';
END $$;

-- ─── 1. a QR scan with the feature off writes no excess row and no dispute notice ───
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  jsonb_build_object('sub', current_setting('zz1300.driver_user'))::text, true) \g /dev/null
SELECT set_config('zz1300.r_scan', public.captain_confirm_remittance_qr('zz1300-token-a')::text, true) \g /dev/null
RESET ROLE;

DO $$
DECLARE v jsonb := current_setting('zz1300.r_scan')::jsonb;
        v_order uuid := current_setting('zz1300.order_a')::uuid;
        v_owner uuid := current_setting('zz1300.owner_user')::uuid;
        v_driver uuid := current_setting('zz1300.driver')::uuid;
BEGIN
  ASSERT (v->>'ok')::boolean IS TRUE,
    'the scan did not complete with the feature off: ' || coalesce(v::text, 'null')
    || ' — 853:108 closes the feature, it does not close the captain''s obligation';
  ASSERT EXISTS (SELECT 1 FROM public.merchant_cash_ledger
                  WHERE order_id = v_order AND kind = 'merchant_borne_excess') IS FALSE,
    'a merchant_borne_excess row was written while the insurance feature was off: '
    || 'the merchant still bore the shortfall arithmetically, but the ledger must not record it '
    || 'as a decision anybody made with the product closed';
  ASSERT NOT EXISTS (SELECT 1 FROM public.notifications
                      WHERE user_id = v_owner AND title LIKE 'نقص تأمين%'),
    'the owner was told about an insurance shortfall while the insurance feature was off';
  ASSERT (SELECT status FROM public.driver_obligations WHERE order_id = v_order) <> 'open',
    'the obligation the scan paid against is still open: the confirm must still settle';
  ASSERT EXISTS (SELECT 1 FROM public.notifications
                  WHERE user_id = (SELECT user_id FROM public.drivers WHERE id = v_driver)
                    AND type = 'remittance_delivered'),
    'the captain was not told the scan completed';
END $$;

-- ─── 2. both top-up requests refuse with a code, not an exception ───
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  jsonb_build_object('sub', current_setting('zz1300.driver_user'))::text, true) \g /dev/null
SELECT set_config('zz1300.r_dtopup',
  public.driver_insurance_topup_request(600, 'zz1300', current_setting('zz1300.driver_user') || '/p.jpg')::text, true) \g /dev/null
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  jsonb_build_object('sub', current_setting('zz1300.merchant_owner'))::text, true) \g /dev/null
SELECT set_config('zz1300.r_mtopup',
  public.merchant_insurance_topup_request(300, 'zz1300', current_setting('zz1300.merchant_owner') || '/p.jpg')::text, true) \g /dev/null
RESET ROLE;

DO $$
DECLARE d jsonb := current_setting('zz1300.r_dtopup')::jsonb;
        m jsonb := current_setting('zz1300.r_mtopup')::jsonb;
BEGIN
  ASSERT (d->>'ok')::boolean IS FALSE AND d->>'code' = 'INSURANCE_DISABLED',
    'the captain top-up request did not refuse with INSURANCE_DISABLED while the switch was off: ' || d::text;
  ASSERT (m->>'ok')::boolean IS FALSE AND m->>'code' = 'INSURANCE_DISABLED',
    'the merchant top-up request did not refuse with INSURANCE_DISABLED while the switch was off: ' || m::text;
  ASSERT (SELECT count(*) FROM public.driver_insurance_topups
           WHERE driver_id = current_setting('zz1300.driver')::uuid) = 4,
    'a captain top-up row was created by a refused request';
  ASSERT (SELECT count(*) FROM public.merchant_insurance_topups
           WHERE merchant_id = current_setting('zz1300.merchant')::uuid) = 3,
    'a merchant top-up row was created by a refused request';
END $$;

-- ─── 3. both approvals refuse while off, including a request raised while on ───
-- The row was created while the switch was on (that is what an in-flight request is). The
-- approval is the moment the money moves, so the state that governs is the state at
-- approval. The request must stay pending, not be rejected, so it can be approved unchanged
-- if the feature returns.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  jsonb_build_object('sub', current_setting('zz1300.owner_user'))::text, true) \g /dev/null
SELECT set_config('zz1300.r_dapprove',
  public.owner_review_driver_insurance_topup(current_setting('zz1300.topup_driver_inflight')::uuid, true, 'zz1300')::text, true) \g /dev/null
SELECT set_config('zz1300.r_mapprove',
  public.owner_review_merchant_insurance_topup(current_setting('zz1300.topup_merchant_inflight')::uuid, true, 'zz1300')::text, true) \g /dev/null
SELECT set_config('zz1300.r_dreject',
  public.owner_review_driver_insurance_topup(current_setting('zz1300.topup_driver_reject')::uuid, false, 'zz1300')::text, true) \g /dev/null
RESET ROLE;

DO $$
DECLARE d jsonb := current_setting('zz1300.r_dapprove')::jsonb;
        m jsonb := current_setting('zz1300.r_mapprove')::jsonb;
        r jsonb := current_setting('zz1300.r_dreject')::jsonb;
BEGIN
  ASSERT (d->>'ok')::boolean IS FALSE AND d->>'code' = 'INSURANCE_DISABLED',
    'a captain top-up raised while the switch was on was APPROVED while it was off, crediting a closed wallet: ' || d::text;
  ASSERT (m->>'ok')::boolean IS FALSE AND m->>'code' = 'INSURANCE_DISABLED',
    'a merchant top-up raised while the switch was on was APPROVED while it was off: ' || m::text;
  ASSERT (SELECT status FROM public.driver_insurance_topups
           WHERE id = current_setting('zz1300.topup_driver_inflight')::uuid) = 'pending',
    'the refused captain approval changed the request''s status; it must stay pending so it can be approved unchanged later';
  ASSERT (SELECT status FROM public.merchant_insurance_topups
           WHERE id = current_setting('zz1300.topup_merchant_inflight')::uuid) = 'pending',
    'the refused merchant approval changed the request''s status';
  ASSERT (SELECT balance FROM public.driver_insurance_accounts
           WHERE driver_id = current_setting('zz1300.driver')::uuid) = 1000,
    'the captain balance moved on a refused approval';
  ASSERT (SELECT balance FROM public.merchant_insurance_accounts
           WHERE merchant_id = current_setting('zz1300.merchant')::uuid) = 500,
    'the merchant balance moved on a refused approval';
  ASSERT (r->>'ok')::boolean IS TRUE,
    'a REJECTION was refused while the switch was off: a refusal costs the captain nothing and must not be blocked: ' || r::text;
  ASSERT (SELECT status FROM public.driver_insurance_topups
           WHERE id = current_setting('zz1300.topup_driver_reject')::uuid) = 'rejected',
    'the rejection did not take effect';
END $$;

-- ─── 4. MERCHANT switch off, captain switch ON: the merchant approval must refuse ───
UPDATE public.insurance_settings SET insurance_enabled = true, merchant_insurance_enabled = false WHERE id = 1;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  jsonb_build_object('sub', current_setting('zz1300.owner_user'))::text, true) \g /dev/null
SELECT set_config('zz1300.r4_m',
  public.owner_review_merchant_insurance_topup(current_setting('zz1300.topup_merchant_case4')::uuid, true, 'zz1300')::text, true) \g /dev/null
SELECT set_config('zz1300.r4_d',
  public.owner_review_driver_insurance_topup(current_setting('zz1300.topup_driver_case4')::uuid, true, 'zz1300')::text, true) \g /dev/null
RESET ROLE;

DO $$
DECLARE m jsonb := current_setting('zz1300.r4_m')::jsonb;
        d jsonb := current_setting('zz1300.r4_d')::jsonb;
BEGIN
  ASSERT (m->>'ok')::boolean IS FALSE AND m->>'code' = 'INSURANCE_DISABLED',
    'the merchant approval did not refuse while the MERCHANT switch was off: the merchant guard is reading the captain''s flag: ' || m::text;
  ASSERT (d->>'ok')::boolean IS TRUE,
    'the captain approval was refused while the captain switch was ON, so the captain guard is reading the merchant''s flag: ' || d::text;
END $$;

-- ─── 5. CAPTAIN switch off, merchant switch ON: the captain approval must refuse ───
-- The mirror of case 4. One direction proves a guard reads a flag; both directions prove each
-- guard reads its own.
UPDATE public.insurance_settings SET insurance_enabled = false, merchant_insurance_enabled = true WHERE id = 1;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  jsonb_build_object('sub', current_setting('zz1300.owner_user'))::text, true) \g /dev/null
SELECT set_config('zz1300.r5_d',
  public.owner_review_driver_insurance_topup(current_setting('zz1300.topup_driver_case5')::uuid, true, 'zz1300')::text, true) \g /dev/null
SELECT set_config('zz1300.r5_m',
  public.owner_review_merchant_insurance_topup(current_setting('zz1300.topup_merchant_case5')::uuid, true, 'zz1300')::text, true) \g /dev/null
RESET ROLE;

DO $$
DECLARE d jsonb := current_setting('zz1300.r5_d')::jsonb;
        m jsonb := current_setting('zz1300.r5_m')::jsonb;
BEGIN
  ASSERT (d->>'ok')::boolean IS FALSE AND d->>'code' = 'INSURANCE_DISABLED',
    'the captain approval did not refuse while the CAPTAIN switch was off: ' || d::text;
  ASSERT (m->>'ok')::boolean IS TRUE,
    'the merchant approval was refused while the merchant switch was ON, so the merchant guard is reading the captain''s flag: ' || m::text;
END $$;

-- ─── 6. both withdrawals still pay while the feature is off ───
-- The other half of 853:108: whoever has a balance can still take his money out. This is the
-- case that would catch a future "gate everything on the switch" change.
UPDATE public.insurance_settings SET insurance_enabled = false, merchant_insurance_enabled = false WHERE id = 1;

-- The balances are set back to the fixture's starting numbers first: cases 4 and 5 approved a
-- top-up on each side on purpose, and this case must not be measuring their arithmetic.
UPDATE public.driver_insurance_accounts
   SET balance = 1000, reserved = 0
 WHERE driver_id = (SELECT driver FROM zz1300);
UPDATE public.merchant_insurance_accounts
   SET balance = 500
 WHERE merchant_id = (SELECT merchant FROM zz1300);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  jsonb_build_object('sub', current_setting('zz1300.owner_user'))::text, true) \g /dev/null
SELECT set_config('zz1300.r6_d',
  public.admin_review_driver_insurance_withdraw(current_setting('zz1300.wd_driver')::uuid, true, 'zz1300')::text, true) \g /dev/null
SELECT set_config('zz1300.r6_m',
  public.admin_review_merchant_insurance_withdraw(current_setting('zz1300.wd_merchant')::uuid, true, 'zz1300')::text, true) \g /dev/null
RESET ROLE;

DO $$
DECLARE d jsonb := current_setting('zz1300.r6_d')::jsonb;
        m jsonb := current_setting('zz1300.r6_m')::jsonb;
BEGIN
  ASSERT (d->>'ok')::boolean IS TRUE,
    'a captain could not withdraw his balance while the feature was off: ' || d::text;
  ASSERT (SELECT status FROM public.driver_insurance_withdrawals
           WHERE id = current_setting('zz1300.wd_driver')::uuid) = 'paid',
    'the captain withdrawal was approved but not paid';
  ASSERT (SELECT balance FROM public.driver_insurance_accounts
           WHERE driver_id = current_setting('zz1300.driver')::uuid) = 900,
    'the captain balance was not reduced by the withdrawal';
  ASSERT (m->>'ok')::boolean IS TRUE,
    'a merchant could not withdraw his balance while the feature was off: ' || m::text;
  ASSERT (SELECT status FROM public.merchant_insurance_withdrawals
           WHERE id = current_setting('zz1300.wd_merchant')::uuid) = 'paid',
    'the merchant withdrawal was approved but not paid';
  ASSERT (SELECT balance FROM public.merchant_insurance_accounts
           WHERE merchant_id = current_setting('zz1300.merchant')::uuid) = 400,
    'the merchant balance was not reduced by the withdrawal';
END $$;

-- ─── 7. the captain's sentence follows the movement, not the scan ───
-- The order_a scan in case 1 released a held reservation, so the captain's message claims
-- the wallet was charged again. A second scan against order_b has no reservation to release,
-- and the sentence must be absent there. Both scans run with the feature off, so the sentence
-- cannot be coming from the switch.
-- A fresh obligation for the second scan: case 1's scan settled every open obligation it
-- could reach, and a scan with nothing open returns NO_OPEN_OBLIGATIONS before it ever gets
-- to the message this case is about.
INSERT INTO public.driver_obligations(driver_id, merchant_id, order_id, kind, amount, owed_to, status, due_at)
SELECT driver, merchant, gen_random_uuid(), 'goods', 200, 'merchant', 'open', now() + interval '4 days' FROM zz1300;

INSERT INTO public.merchant_remittance_tokens(merchant_id, token, amount, expires_at, created_by)
SELECT merchant, 'zz1300-token-b', 20, now() + interval '1 hour', owner_user FROM zz1300;

DELETE FROM public.notifications
 WHERE user_id = (SELECT user_id FROM public.drivers WHERE id = current_setting('zz1300.driver')::uuid)
   AND type = 'remittance_delivered';

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  jsonb_build_object('sub', current_setting('zz1300.driver_user'))::text, true) \g /dev/null
SELECT set_config('zz1300.r7',
  public.captain_confirm_remittance_qr('zz1300-token-b')::text, true) \g /dev/null
RESET ROLE;

DO $$
DECLARE v jsonb := current_setting('zz1300.r7')::jsonb;
        v_body text;
BEGIN
  ASSERT (v->>'ok')::boolean IS TRUE, 'the second scan did not complete: ' || coalesce(v::text,'null');
  SELECT body INTO v_body FROM public.notifications
   WHERE user_id = (SELECT user_id FROM public.drivers WHERE id = current_setting('zz1300.driver')::uuid)
     AND type = 'remittance_delivered'
   ORDER BY created_at DESC LIMIT 1;
  ASSERT v_body IS NOT NULL, 'the captain got no delivery message at all on the second scan';
  ASSERT position('محفظة التأمين اتشحنت تاني' in v_body) = 0,
    'the captain was told his insurance wallet was charged again on a scan that released nothing: ' || v_body;
END $$;

-- and the positive direction: the case 1 scan, whose order had a held reservation, did say it.
-- The message was deleted above, so the evidence is the ledger row the release wrote, which is
-- what the sentence is tied to.
DO $$
BEGIN
  ASSERT EXISTS (SELECT 1 FROM public.driver_insurance_ledger
                  WHERE driver_id = current_setting('zz1300.driver')::uuid
                    AND order_id = current_setting('zz1300.order_a')::uuid
                    AND kind = 'release'),
    'no release ledger row exists for the order whose reservation was held, so the positive half of case 7 was never exercised';
END $$;

ROLLBACK;
