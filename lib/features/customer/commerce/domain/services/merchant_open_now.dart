/// Single schedule-aware open/closed decision shared by the merchant list
/// overlay (SupabaseMerchantDataSource) and the checkout pre-check
/// (CheckoutPage), so the badge, the open-only filter, the add-to-cart
/// guard and checkout all agree on what "open" means (V3-001).
///
/// [isOpenFlag] is the manual merchants.is_open flag; [scheduleOpen] is
/// the weekly-schedule answer for right now (public.working_hours_open_at,
/// migration 398): true/false, or null when the merchant has no schedule
/// rows at all. A schedule-less merchant is unconstrained by any schedule,
/// so the manual flag decides -- the server treats it the same way
/// (398: "NULL -> unconstrained"). A merchant with a schedule is open only
/// inside its windows, whatever the flag says.
bool merchantOpenNow({
  required bool isOpenFlag,
  required bool? scheduleOpen,
}) {
  if (!isOpenFlag) return false;
  if (scheduleOpen == null) return true;
  return scheduleOpen;
}
