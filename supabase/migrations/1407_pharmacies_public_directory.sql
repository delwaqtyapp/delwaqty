-- 1407: pharmacies_public - the one customer read path for a pharmacy.
--
-- Founder decision 2026-12-19: in Services the customer
-- sees a pharmacy as an address, a map pin and a phone number that places a
-- call. Prices and ordering stay outside our code, so this view carries no
-- catalogue, no products and no order entry point.
--
-- Why a new view and not a loosened merchants_public: 1355 rebuilt
-- merchants_public and products_public with `type <> 'pharmacy'` and
-- `NOT is_medicine` precisely so the customer app can never list a pharmacy
-- or a medicine. Widening merchants_public would put pharmacies back into
-- every commerce surface at once (home grid, search, store page, cart guard).
-- This view is separate, narrow, and reads nothing but the seven columns the
-- Services card needs.
--
-- What qualifies: active, type='pharmacy', not a hidden demo, and 1355's own
-- gate _pharmacy_license_approved - which requires status='approved', an
-- unexpired expires_at, an active merchant, and the proof document to still
-- match the fingerprint recorded at decision time. A revoked or expired
-- licence drops the shop out even though merchants.type stays 'pharmacy':
-- the type is a fact about the shop, the gate is a fact about the proof.
--
-- is_open is the EFFECTIVE answer (526): merchants.is_open AND busy_until has
-- passed. The card's question is "can I call this pharmacy now", and raw
-- is_open still reads open while the shop has marked itself busy.
--
-- Partition, in one sentence, because the partition is what a future edit
-- breaks: 1383's merchants_public filters `type <> 'pharmacy'` and this view
-- filters `type = 'pharmacy'` plus the licence gate, so an active merchant
-- appears in exactly one of the two - none in both, and none in neither except
-- a pharmacy that fails the licence gate, which is the intent.
--
-- Number: 1407. The tree's highest is 1405 (DEPENDENCIES.txt ends there;
-- tool/check_migration_numbers.py reads origin/master). This work was first
-- allocated the next number, and the DB keeper took it on 2026-12-19 for the
-- WhatsApp OTP grant revoke (#2007,
-- 1406_revoke_anon_execute_on_request_whatsapp_otp.sql), so this is the next
-- free number - provisional until the merge allocator settles it, as
-- CONTRIBUTING "Migration numbers" states. No body here reads its own number.
--
-- No top-level BEGIN/COMMIT: the applier wraps the batch.
-- Rollback: supabase/rollback/1407_pharmacies_public_directory_rollback.sql.

CREATE OR REPLACE VIEW public.pharmacies_public
-- This view deliberately runs as its owner. `anon` holds no EXECUTE on
-- public._pharmacy_license_approved (1355:307) and no SELECT on
-- public.merchants (556), so the owner's rights are the only reason the read
-- works at all. Switching this view to security_invoker would not tighten it:
-- it would break the directory with a permission denied at the first anonymous
-- select. The J case pins that security_invoker is absent, so this is enforced
-- rather than trusted.
WITH (security_barrier = true) AS
SELECT m.id,
       m.name,
       m.address,
       m.latitude,
       m.longitude,
       m.phone,
       (m.is_open IS TRUE
        AND (m.busy_until IS NULL OR m.busy_until <= now())) AS is_open
  FROM public.merchants m
 WHERE m.status = 'active'
   AND m.type = 'pharmacy'
   AND NOT (COALESCE(m.is_demo, false) AND COALESCE(m.is_demo_hidden, false))
   AND public._pharmacy_license_approved(m.id);

COMMENT ON VIEW public.pharmacies_public IS
  '1407: the customer Services directory shape for a pharmacy - address, map '
  'point and a phone to call, nothing else. Active, licensed (approved and '
  'unexpired, proof still matching) pharmacies only; is_open is the effective '
  'open state (526 busy_until applied). No products, prices or order fields, '
  'by founder decision 2026-12-19.';

REVOKE ALL ON public.pharmacies_public FROM PUBLIC;
REVOKE ALL ON public.pharmacies_public FROM anon, authenticated;
GRANT SELECT ON public.pharmacies_public TO anon, authenticated;
-- service_role reads this view from the backend, and today it holds nothing on
-- it except what the postgres|public default ACL hands out. 1295 exists because
-- that default is being narrowed, so the day it reaches service_role this view
-- would lose backend access silently. 1383 re-grants to service_role right
-- after its own CREATE OR REPLACE for the same reason; a view needs SELECT and
-- nothing more.
GRANT SELECT ON public.pharmacies_public TO service_role;
