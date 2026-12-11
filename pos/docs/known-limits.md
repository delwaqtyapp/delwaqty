# Delwaqty cashier: known limits of this release (trial build)

Honest list, so nobody finds them in front of a customer.

- Returns need the internet. A return is recorded on the server before any cash
  leaves the drawer, so a return is refused at the till with an Arabic message
  when there is no connection; nothing is queued and nothing is written. There
  is no offline return.
- A return is recorded against the open shift, and only the owner account can
  record one today: staff sign-in is wired into the till ("Switch staff" via
  AttachStaff), but whether a staff identity is authorized for returns depends
  on server-side staff enablement, which this doc does not assert. The undo
  of a return works only while the shift it was recorded in is still open.
- A whole sale can still be voided (client `sale_void` op, local `MarkVoided`),
  and a sale that has any return on it can no longer be voided.
- A return on a sale whose platform commission was already settled goes through
  and is flagged for the owner; the flag is a note in the returns list, not a
  clawback.
- The cash drawer is off by default and opens through the receipt printer's
  cable (one ESC/POS pulse). No real shop has run it yet: the byte sequence and
  the raw print path are the standard ones, but the first shop that switches it
  on is the test. A failure only shows a yellow line and never stops a sale.
  There is no USB drawer path.
- In-app update (OTA) is wired: a non-blocking banner at launch and
  Settings > "Check for app update"; installing a newer installer by hand over
  the old one also works and keeps the data folder. The update itself has not
  yet been proven on a real shop PC (see windows-proof-checklist).
- Offline grace uses the local PC clock. Setting the clock back can extend the
  offline grace period until the next successful online license check.
- Cash over the amount due is accepted in the payment dialog; the cashier is
  shown the change and only the amount due is recorded. Other methods still
  reject overpayment.
- The data folder is `C:\ProgramData\DelwaqtyPos`. It is locked to SYSTEM,
  Administrators and the Windows user who runs the app. One dedicated Windows
  account per shop PC is the supported model. If the lock-down fails the app
  warns on start.
- Windows runtime behavior has not yet been proven on a real PC. Run
  `windows-proof-checklist.md` once with test data before any real shop day.
- The app polls for changes every 15 s (857): products and customers by their
  updated_at, the debt ledger by its row id. A till that was off for more than
  30 days comes back with a full pull instead of an empty one, and that first
  poll is still the whole catalogue.
- A product deleted on the platform leaves the PC within one poll, as a
  tombstone (857); a product hidden on the platform leaves with the next pull
  (858). Local stock is NOT decremented by a sale today: the shown stock only
  changes when the server pull lands (up to 15 s, or on reconnect), so selling
  past the shown stock is possible and silent. Known defect, not a decided
  shop policy.
- Numbers sent as text by the server are parsed with the PC's culture; the
  server sends JSON numbers, so this is expected to be harmless, not tested on
  an Arabic-locale Windows PC.
- Rejected sync ops are shown in the status area (first 3) and written to
  `sync-failures.log` in the data folder; there is no screen to fix or discard
  one yet.
- If the saved sign-in is lost, a "تسجيل الدخول من جديد" button appears. It
  renews the session only; it does not change the license or the merchant.
- Short license keys (454): the failed-lookup throttle is per signed-in user
  (10 per hour) and signups are open, so it slows guessing but is not a hard
  cap. A wrong key and a key that belongs to another merchant return different
  answers (UNKNOWN_KEY vs NOT_AUTHORIZED), which tells a signed-in user that a
  code exists. Accepted for the trial period; the code is useless without the
  merchant's own login.

## Staff sign-in (643 + client, wired into the selling screen)

- `cashier_staff_pull` returns an empty roster while the `staff_accounts` flag is off.
- Device credential: `DeviceRegistrar` registers the PC once (owner session) and `SyncClient` sends the device id and secret on push and close; the till ensures its device credential (`AccountContext.EnsureDeviceAsync`) before showing the staff roster.
  Until the owner registers the till, a staff session cannot push sales (631 answers DEVICE_REQUIRED).
- The sign-in method (`cashier-staff-login` edge function) is an owner/server decision; its deployment state is not asserted in this doc.
  `StaffSignInDialog` shows "service unavailable" until it is available for the shop.
- First password (662): a staff member created with a one-time password signs in, gets `must_change_password`,
  and `StaffSignInDialog` opens `StaffNewPasswordDialog`. It sets the password (GoTrue `PUT /auth/v1/user`),
  calls `staff_password_changed`, then signs in again. The one-time session is held aside and is never used
  for sales. Needs migration 662 and the updated `cashier-staff-login` function deployed server-side. "Switch staff" is wired in MainWindow
  via `AttachStaff` (see App.Accounts.cs), which includes the password client.
  If the app closes between the password write and the final sign-in, the person signs in with the new password
  but the server barrier may still be set: they repeat the first-password screen with the same password.
- "Switch staff" is wired in MainWindow via `AttachStaff`; server-side staff enablement (flag/function) is not asserted here.
- Roster visibility (643, security review, accepted): any active staff member who holds the till's device
  secret can read the whole shop roster (usernames, names, roles, effective flags). This is internal to the
  shop and needed for sign-in and sale attribution. A branch-bound device or actor sees only its branch
  plus all-branch managers. No user id, phone or email is ever returned.
