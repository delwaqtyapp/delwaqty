-- 794: resolve_receiver_for_account applies the 610 role gate to every
-- branch - wallet-holding app roles see full receiving numbers, every other
-- authenticated caller sees them masked to the last 4.
BEGIN;
SELECT plan(10);

-- Fixtures: no regional wallets and one platform row, so the resolver takes
-- the platform branch first. The auth.users inserts fire
-- on_auth_user_created (475), which creates the public.users rows; the
-- UPDATEs set the roles on those trigger-created rows.
DELETE FROM public.admin_receiving_wallets;
DELETE FROM public.platform_receiving_accounts;

INSERT INTO auth.users (id, email, encrypted_password, email_confirmed_at)
VALUES
  ('79400000-0000-4000-8000-000000000001', 'r4-794-customer@example.com', 'x', now()),
  ('79400000-0000-4000-8000-000000000002', 'r4-794-merchant@example.com', 'x', now()),
  ('79400000-0000-4000-8000-000000000003', 'r4-794-driver@example.com', 'x', now()),
  ('79400000-0000-4000-8000-000000000004', 'r4-794-provider@example.com', 'x', now()),
  ('79400000-0000-4000-8000-000000000005', 'r4-794-delivery@example.com', 'x', now()),
  ('79400000-0000-4000-8000-000000000006', 'r4-794-admin@example.com', 'x', now());

UPDATE public.users SET role = 'customer', updated_at = now() WHERE id = '79400000-0000-4000-8000-000000000001';
UPDATE public.users SET role = 'merchant', updated_at = now() WHERE id = '79400000-0000-4000-8000-000000000002';
UPDATE public.users SET role = 'driver', updated_at = now() WHERE id = '79400000-0000-4000-8000-000000000003';
UPDATE public.users SET role = 'provider', updated_at = now() WHERE id = '79400000-0000-4000-8000-000000000004';
UPDATE public.users SET role = 'delivery', updated_at = now() WHERE id = '79400000-0000-4000-8000-000000000005';
UPDATE public.users SET role = 'admin', updated_at = now() WHERE id = '79400000-0000-4000-8000-000000000006';

INSERT INTO public.platform_receiving_accounts
  (method_type, display_name, account_name, account_number, wallet_number,
   instructions, is_active)
VALUES ('instapay', 'Platform InstaPay', 'Delwaqty', '01000000794p',
        '01000000794p', 'platform row', true);

-- 1: customer (wallet role) sees the full number.
SELECT set_config('role', 'authenticated', true);
SELECT set_config('request.jwt.claim.sub', '79400000-0000-4000-8000-000000000001', true);
SELECT set_config('request.jwt.claims',
  '{"sub":"79400000-0000-4000-8000-000000000001","role":"authenticated"}', true);

SELECT is(
  (public.resolve_receiver_for_account() -> 'receivers') -> 0 ->> 'account_number',
  '01000000794p',
  '794: customer sees the full platform account_number');

-- 2: merchant (wallet role) sees the full number.
SELECT set_config('role', 'authenticated', true);
SELECT set_config('request.jwt.claim.sub', '79400000-0000-4000-8000-000000000002', true);
SELECT set_config('request.jwt.claims',
  '{"sub":"79400000-0000-4000-8000-000000000002","role":"authenticated"}', true);

SELECT is(
  (public.resolve_receiver_for_account() -> 'receivers') -> 0 ->> 'account_number',
  '01000000794p',
  '794: merchant sees the full platform account_number');

-- 3: driver (wallet role) sees the full number.
SELECT set_config('role', 'authenticated', true);
SELECT set_config('request.jwt.claim.sub', '79400000-0000-4000-8000-000000000003', true);
SELECT set_config('request.jwt.claims',
  '{"sub":"79400000-0000-4000-8000-000000000003","role":"authenticated"}', true);

SELECT is(
  (public.resolve_receiver_for_account() -> 'receivers') -> 0 ->> 'account_number',
  '01000000794p',
  '794: driver sees the full platform account_number');

-- 4: provider (wallet role) sees the full number.
SELECT set_config('role', 'authenticated', true);
SELECT set_config('request.jwt.claim.sub', '79400000-0000-4000-8000-000000000004', true);
SELECT set_config('request.jwt.claims',
  '{"sub":"79400000-0000-4000-8000-000000000004","role":"authenticated"}', true);

SELECT is(
  (public.resolve_receiver_for_account() -> 'receivers') -> 0 ->> 'account_number',
  '01000000794p',
  '794: provider sees the full platform account_number');

-- 5: delivery (wallet role) sees the full number.
SELECT set_config('role', 'authenticated', true);
SELECT set_config('request.jwt.claim.sub', '79400000-0000-4000-8000-000000000005', true);
SELECT set_config('request.jwt.claims',
  '{"sub":"79400000-0000-4000-8000-000000000005","role":"authenticated"}', true);

SELECT is(
  (public.resolve_receiver_for_account() -> 'receivers') -> 0 ->> 'account_number',
  '01000000794p',
  '794: delivery sees the full platform account_number');

-- 6: an admin caller gets the number masked.
SELECT set_config('role', 'authenticated', true);
SELECT set_config('request.jwt.claim.sub', '79400000-0000-4000-8000-000000000006', true);
SELECT set_config('request.jwt.claims',
  '{"sub":"79400000-0000-4000-8000-000000000006","role":"authenticated"}', true);

SELECT is(
  (public.resolve_receiver_for_account() -> 'receivers') -> 0 ->> 'account_number',
  '****794p',
  '794: an admin caller sees the platform account_number masked');

-- 7: a caller with no public.users row gets the number masked.
SELECT set_config('role', 'authenticated', true);
SELECT set_config('request.jwt.claim.sub', '79400000-0000-4000-8000-0000000000ff', true);
SELECT set_config('request.jwt.claims',
  '{"sub":"79400000-0000-4000-8000-0000000000ff","role":"authenticated"}', true);

SELECT is(
  (public.resolve_receiver_for_account() -> 'receivers') -> 0 ->> 'account_number',
  '****794p',
  '794: a caller with no users row sees the platform account_number masked');

SELECT set_config('role', 'postgres', true);
-- region_id is NOT NULL on admin_receiving_wallets (baseline), so this fixture
-- carries a real region. The driver is put in that same region, so test 8
-- proves the resolver matched the wallet by the caller's region and not by
-- matching any active row.
INSERT INTO public.regions (id, code, type, name_ar, name_en)
VALUES ('79400000-0000-4000-8000-0000000000aa', 'R794', 'governorate', 'منطقة 794', 'Region 794');
INSERT INTO public.user_region_preferences (user_id, region_id, source)
VALUES ('79400000-0000-4000-8000-000000000003', '79400000-0000-4000-8000-0000000000aa', 'fixture');
INSERT INTO public.admin_receiving_wallets
  (admin_id, region_id, method_type, wallet_number, account_name, provider,
   is_active)
VALUES ('79400000-0000-4000-8000-000000000006', '79400000-0000-4000-8000-0000000000aa',
        'vodafone_cash', '01000000794w', 'Admin Wallet', 'Vodafone', true);

-- 8: the regional-admin branch gives a wallet role the full wallet number.
SELECT set_config('role', 'authenticated', true);
SELECT set_config('request.jwt.claim.sub', '79400000-0000-4000-8000-000000000003', true);
SELECT set_config('request.jwt.claims',
  '{"sub":"79400000-0000-4000-8000-000000000003","role":"authenticated"}', true);

SELECT is(
  public.resolve_receiver_for_account() -> 'receiver' ->> 'wallet_number',
  '01000000794w',
  '794: driver sees the regional admin wallet number in full');

-- 9: the regional-admin branch masks it for an admin caller.
SELECT set_config('role', 'authenticated', true);
SELECT set_config('request.jwt.claim.sub', '79400000-0000-4000-8000-000000000006', true);
SELECT set_config('request.jwt.claims',
  '{"sub":"79400000-0000-4000-8000-000000000006","role":"authenticated"}', true);

SELECT is(
  public.resolve_receiver_for_account() -> 'receiver' ->> 'wallet_number',
  '****794w',
  '794: an admin caller sees the regional admin wallet number masked');

-- 10: signed-out callers still get NULL.
SELECT set_config('request.jwt.claim.sub', '', true);
SELECT set_config('request.jwt.claims', '{}', true);
SELECT ok(public.resolve_receiver_for_account() IS NULL,
  '794: a signed-out call returns NULL');

SELECT * FROM finish();
ROLLBACK;
