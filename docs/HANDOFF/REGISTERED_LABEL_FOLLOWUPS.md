# Registered-value label follow-ups

As of 2026-12-19, checked against repository master `7e6a9e0eeb6c20d5bc629a090fb5168116b2aa07`. These six registered database values pass through label switches without the intended label. They were not changed in the merchant-type fix branch; a later sweep needs its own scope and tests.

1. **Escalation entity type `support_chat`**
   - UI: `lib/features/admin/escalation/presentation/pages/admin_escalations_page.dart:87` maps `complaint` and otherwise returns the code.
   - Schema: `supabase/migrations/000_baseline.sql:267` allows `complaint` and `support_chat`.
   - Existing localization: `supportChat` in `lib/l10n/app_en.arb` and `lib/l10n/app_ar.arb`.

2. **Sanction target roles `admin` and `delivery`**
   - UI: `lib/features/admin/sanctions/presentation/pages/admin_sanctions_page.dart:38` maps driver, merchant, customer, and provider, then returns the code.
   - Schema: `supabase/migrations/000_baseline.sql:414` also allows `admin` and `delivery`.
   - Existing localization: `admin` and `delivery` in both English and Arabic ARB files.

3. **Merchant status `rejected`**
   - UI: `lib/features/admin/presentation/pages/admin_merchants_page.dart:605` maps active, verified, suspended, and pending, then returns the code.
   - Schema: `supabase/migrations/000_baseline.sql:317` allows pending, active, suspended, and rejected.
   - Existing localization: `rejected` in both English and Arabic ARB files.

4. **Verification user type `delivery`**
   - UI: `lib/features/admin/presentation/pages/admin_verifications_page.dart:864` maps driver, merchant, customer, and provider, then returns the code.
   - Data source: `supabase/migrations/549_verification_count_matches_list.sql:46,153` includes `delivery` in the verification list query.
   - Existing localization: `delivery` in both English and Arabic ARB files.

5. **Complaint statuses `open` and `dismissed`**
   - UI: `lib/features/_shared/complaints/presentation/pages/admin_complaints_page.dart:203` has no cases for these values and returns the status.
   - Schema: `supabase/migrations/547_complaint_kpi_status.sql:21-23` allows pending, investigating, resolved, rejected, escalated, open, and dismissed.
   - Existing localization: `open` exists in both ARB files; no exact `dismissed` key was found in either file.

6. **User account status `deactivated`**
   - UI: `lib/features/admin/member_management/presentation/pages/member_operations_center.dart:873` maps active, suspended, restricted, and banned, then returns the code. The duplicate label helper at `lib/features/admin/member_management/presentation/pages/member_detail_page.dart:358` has the same cases.
   - Schema: `supabase/migrations/000_baseline.sql:440` also allows `deactivated`.
   - Existing localization: no exact `deactivated` key was found in either ARB file.

This is a handoff list, not authorization to expand the current patch or add values beyond the checked schema/localization sources.

## Unregistered shop-type label arms retained for decision

Checked against current master `256382f060b219148f23be9cf5c3a2574c192b3c` on 2026-12-23. The 46 static seed rows in `supabase/migrations/1387_shop_types_registry.sql` do not include `market` or `appliances`, although both labels remain in `registeredShopTypeLabel`. They cannot render for a current registry value. They were left in the map in #1999; whether an unreachable label should stay is a decision outside this branch.

## Known shop-type label width limit

The 2×/224dp one-line fit guard is intentionally scoped to Arabic (`ar`), the product locale for its Egypt customer base; Arabic currently passes, with the widest label at 217.4dp. The guard is not widened to other shipped locales because their current labels exceed the one-line limit and the approved scope does not change their copy or layout.

Measured at 2× in a 224dp one-line box, the current overruns are:

- **de (7):** `advertising` 289.0dp; `appliance_repair` 267.8dp; `food` 296.6dp; `home_services` 314.3dp; `meat` 236.0dp; `pest_control` 274.7dp; `vegetables` 243.9dp.
- **en (3):** `accessories` 255.1dp; `advertising` 289.7dp; `vegetables` 229.6dp.
- **it (6):** `accessories` 226.6dp; `advertising` 282.4dp; `appliance_repair` 304.7dp; `home_services` 251.3dp; `pest_control` 255.1dp; `petShop` 344.8dp.
- **pl (9):** `ac_maintenance` 398.9dp; `accessories` 234.1dp; `carwash` 256.9dp; `dairy` 253.2dp; `food` 257.4dp; `grocery` 235.8dp; `petShop` 348.5dp; `plumbing` 258.1dp; `vegetables` 228.9dp.
- **ar, ru, uk:** no overruns. Widest measured: `accessories` 217.4dp in ar, `ac_maintenance` 196.6dp in ru, and `appliance_repair` 157.1dp in uk.

A rendered English accessories row at 320dp screen width and 2× device scale gives its type label 192dp, so `Women's Accessories` wraps to two lines without clipping. Compared with the one-line control, the row grows from 136dp to 158dp and the pending-status badge moves down 22dp. This is a wrap and row-height change, not the clipped-row failure seen in complaints tiles. Copy and layout were left unchanged; any change to either needs separate design sign-off.

This is a known limit, not a reason to widen the guard or change the other locales without that decision.
