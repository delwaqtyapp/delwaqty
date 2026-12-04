/// Whether a merchant is presentable as open right now (V3-003).
///
/// [isOpenFlag] is the manual merchants.is_open flag; [scheduleOpen] is
/// the weekly-schedule answer for right now (public.working_hours_open_at,
/// migration 398): true/false, or null when the merchant has no schedule
/// rows at all. A schedule-less merchant is unconstrained by any schedule,
/// so the manual flag decides -- the server treats it the same way
/// (398: "NULL -> unconstrained"). A merchant with a schedule is open only
/// inside its windows, whatever the flag says.
///
/// A store is presentable as open only once it is complete (V3-003): it
/// must have an address. The SIM TEST SHOP shipped as "open, 5 stars" with
/// no hours and no address, which is exactly the hole this closes. The
/// merchant app already has the address field (merchant storefront page),
/// so a new merchant unblocks itself by completing its profile.
///
/// NOTE: the schedule half of V3-003 (a schedule-less shop is NOT open)
/// is deliberately NOT applied here: the weekly-schedule overlay (V3-001)
/// is not on master yet, so there is no schedule source to consult and
/// null-means-closed would close every schedule-less merchant. When the
/// V3-001 overlay lands, its call sites pass a real scheduleOpen and this
/// function's null branch flips to false.
bool merchantOpenNow({
  required bool isOpenFlag,
  required String? address,
  required bool? scheduleOpen,
}) {
  if (!isOpenFlag) return false;
  if ((address ?? '').trim().isEmpty) return false;
  if (scheduleOpen == null) return true;
  return scheduleOpen;
}
