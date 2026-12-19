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
