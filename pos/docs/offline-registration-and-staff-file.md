# Offline registration, offline sign-in, and the staff file

Three requests, and they are not the same problem:

1. register a shop with no network,
2. sign in with no network,
3. keep the shop owner's and the employees' passwords in a file on the PC that is
   hard to get at.

The first two are about working without the network. The third is about who can read
the passwords, and it is the one where the answer changes the security model.

## What exists today, so the tradeoff is real

- **The roster is cached, the secrets are not.** `cashier_staff_pull` returns the shop's
  staff with roles and flags and no secrets at all (`StaffRoster` says so in its own
  words). Sign-in goes to the server (`cashier-staff-login`). So today **offline sign-in
  does not work**: with no network there is nothing on the device to check a password
  against. That is the gap, and it is bigger than it looks, because a till that cannot
  sign anyone in after a router reboot is a till that stops a shop.
- **The device already holds a sealed secret.** `DeviceCredential` (device id + secret)
  is sealed with DPAPI in CurrentUser scope through `LocalProtector`, written tmp+rename
  so a crash cannot leave a torn file. The pattern for "a secret on this PC" already
  exists and is used.
- **DPAPI is user-bound, not process-bound.** Any process running as the same Windows
  user can unprotect what that user protected. The data folder's ACL keeps other local
  users out; nothing keeps the owner's own processes out. This is documented in
  `LocalProtector` today and it is the honest boundary.

## The two options for the staff file

### Option A - sealed local credentials (extend what exists)

Each staff member gets a verifier in the sealed local store: a slow hash (PBKDF2 with a
per-person salt, or Argon2 if a library is acceptable) of their password, sealed with
DPAPI for this Windows user on this PC. Sign-in offline checks the verifier; online it
still asks the server.

- **Buys:** no plaintext and no reversible form on disk; a copied folder is useless on
  another PC and under another Windows user; reuses `LocalProtector`, so there is one
  protection story.
- **Costs:** it is not portable. Move the till to a new PC, or run it under a second
  Windows user, and every staff password has to be set again. A forgotten owner password
  is recovered through the server, not through the file.
- **Honest limit, and it is worse than "they can read it":** DPAPI in CurrentUser scope
  lets anything running as that Windows user **protect as well as unprotect**. A process
  that can read the verifier set can also seal a blob of its own and write it in place, and
  a substituted set decrypts perfectly. So the seal gives **no integrity** - only
  confidentiality against other Windows users and other machines. A slow hash makes
  attacking the real set expensive; it does nothing at all against a replacement.
- **What that costs if it is left alone:** replace the owner's verifier and the till opens
  an owner session with the password the attacker chose, locally, with no server involved -
  and the outbox that session fills syncs to the platform as that owner. That is not a
  local nuisance, it is money attributed to the wrong person.
- **What the MAC does, and what it does not.** The verifier set carries an **HMAC keyed from
  `DeviceCredential`** - a secret already sealed on this PC and already known to the server -
  and a set whose MAC does not check is refused rather than used. That raises the bar: a
  process wanting to substitute a set must also find and unprotect a second secret. It is
  **not an integrity boundary**, and an earlier draft of this document was wrong to say a
  replacement "cannot produce the MAC". `DeviceCredential` sits in the same DPAPI user scope
  as the verifiers, so a process running as this Windows user unprotects both and signs a
  substituted set itself. The MAC is defence in depth, not proof. Only a key this process
  cannot obtain is proof, which is what a server-signed verifier set would be; it costs a
  round trip on a path that exists to work without one, so it is named as the upgrade rather
  than the default.
- **The residual risk, accepted rather than papered over.** Against a process running as this
  Windows user, the till cannot tell a genuine verifier set from a substituted one. What that
  costs: whoever can run code as that user opens an owner session with a password of their
  choosing, and the outbox that session fills syncs to the platform as the owner. The device
  licence is what makes reaching that position expensive, and it is the same boundary
  `LocalProtector` already documents - not a new one invented here.
- **The roster cache carries the permissions, and it is not sealed.** The offline path asks
  the cached roster what a person may do: `StaffRoster` is written as plain JSON
  (`StaffRoster.cs:138`) and read back with `StaffRoster.Parse`, with no protector and no MAC,
  and `OfflineStaffSignIn` decides with `member.Can(flag)` from exactly that file. So a process
  running as this Windows user can raise a member's flags, undo a deactivation, or write a
  roster of its own, and offline sign-in honours it - while the verifier decides only **who**
  can sign in, never **what they may do**. That is the same shape as the two limits above: a
  MAC on the verifiers is a lock on a door with no wall beside it. The device credential is the
  thing that should cover both, in one mechanism rather than two that can disagree; until it
  does, this is a residual risk of the same size as the verifier's, and it is written here so
  the two are read together.
- **Offline permissions are advisory, and that is a fact rather than a choice.** The roster is
  plain JSON that any same-user process can rewrite, so **nothing on the device can enforce
  what a staff member may do**. The server enforces it when the outbox syncs, and not before.
  What the offline feature therefore promises is not that the work was authorised at the moment
  it happened, but that it was recorded and will be judged later. That is an acceptable promise
  for a village shop whose till sits behind a counter, and it is not acceptable if anyone
  believes the till is enforcing - the difference between those two readings is the whole
  reason this paragraph exists.
- **An old verifier set can be put back (residual risk).** The MAC says where a set came from,
  not that it is current. A process that saves a valid set before an employee's password reset
  can restore it afterwards and the old password signs in offline again, and a local counter
  or generation rolls back the same way. The only anchor that would narrow this is server-held
  - a generation stamped into the set and checked at the next sync - and even that leaves the
  window between the reset and that sync uncovered. This document records the limit rather
  than claiming a mechanism closes it.

### Option B - one portable file protected by a shop password (what he described)

One file, encrypted with a shop password (AES-GCM, key from a KDF over that password),
holding the staff list and their passwords. Copy it to another PC, type the shop password,
everything works.

- **Buys:** it matches the mental model he already has - a file he can carry, a password
  he knows; survives a Windows reinstall; works on any PC the shop owns.
- **Costs, and they are the reason I would not make it the live store:**
  - the shop password becomes a master key over every employee's password. One person
    knowing it reads all of them;
  - it is a portable file by design, so it can leave on a USB stick, in a backup, in a
    WhatsApp message. A file that is meant to be copied is a file that gets copied;
  - a weak shop password - and it will be weak, because it is typed at a till - is the
    entire security of the staff list;
  - it invites a false sense of safety: "protected by a password" reads as safe, while the
    real risk (a keylogger on the PC, or the file being copied) is untouched by it.
- **Where it is genuinely better:** recovery. If the PC dies, Option B still opens. Under
  Option A the staff passwords are gone with the PC, and the shop re-sets them.

## What I recommend

**A as the live store, with an explicit export for moving.** The daily authentication path
stays sealed to the PC and the Windows user; the shop's staff passwords are never in a
portable file. When the till moves to a new PC, the owner types a shop password once and
the export is re-sealed on the new machine - portability where it is needed, without
making a copyable file the thing that guards every password every day.

If he insists on B, the honest version of it is B *with* A: the portable file exists for
recovery and moving, and the daily sign-in still checks the sealed local verifiers.

## Offline registration - what it costs

Creating a shop with no network means the shop exists only on that PC until it is claimed.

- **The shop gets a local id** (`local-...`, the same shape `ProductCreator` already uses
  for a local-only item) and a flag saying it is unclaimed.
- **Sales queue in the outbox as they do now**, and they sync only after the shop is
  claimed by an account on the platform. While the shop is inside its claim window,
  everything is late rather than lost. Once the window closes, that stops being true: sales
  stop queueing, they stay on the device and only on the device, and the till says so.
  "Nothing is lost" is only honest for as long as the queue is still taking sales.
- **A claim window.** An unclaimed shop that never reaches the platform is a shop whose
  money is invisible to its owner. There is a visible banner and a deadline of 14 days, after
  which the till keeps selling and says, on every receipt and on the close screen, that the
  shop is not linked yet.
- **Post-deadline sales still queue and still sync.** A sale that happened is a sale. What the
  window changes is what the till *promises*, not what it records: the sales are kept and they
  sync when the shop is claimed. This revises the earlier wording of decided item 2, which said
  sales stop queueing at day 14; they do not, and the till stops saying they are on their way
  rather than stopping the queue.
- **A shop created with no network must be able to enrol a device credential before it can
  sign anyone in.** That is a requirement, and today there is no path at all:
  `DeviceRegistrar` issues a credential only from an online owner registration that names a
  merchant (`DeviceRegistrar.cs:92`) and saves it only after the server answers (line 122),
  so a network failure writes nothing. An unclaimed shop therefore has no credential, and
  every rule above that keys the verifier MAC from it leaves that shop either unprotected or
  unable to sign anyone in - which is the exact opposite of what offline sign-in is for. The
  enrolment step has to exist as a documented step with its place in the order: it happens
  **before the claim**, in an authenticated session, and the server checks at claim time that
  the credential it is handed was enrolled for the merchant being claimed.
- **The clock's hard stop does not close the claim window.** `ServerClockGuard` stops offline
  use after `HardStopDays` - five by default, configurable up to 120
  (`ServerClockGuard.cs:16,175`) - and that clock is not the claim window and must not be used
  as one. A shop in good standing that has not been revoked keeps selling however long it has
  been offline. There is no subscription here, so the hard stop protects no revenue; its only
  legitimate jobs are a device that was explicitly revoked server-side, and a clock that moved
  backwards to dodge that revocation. A village till that stops taking money on day five
  because the internet was down is the worst outcome this product can produce - worse than a
  stale price or a duplicate sync. So the claim window never blocks selling, the hard stop
  blocks only on revocation or a backwards clock, and when it does block the till says which
  of the two it is. A till that refuses a sale with no explanation is the same as a broken
  till.
- **Claiming is the moment an unowned outbox becomes real money**, so it is the moment that
  needs binding: the claim carries the **device credential**, the server checks that the
  credential belongs to the merchant being claimed, and it **remaps the local ids to the
  platform's ids server-side** - the shop's local id, and every product, customer and sale
  that references it. A claim that accepted a device credential from somewhere else would
  attach one shop's outbox to another shop's wallet.
- **The type question he asked about** belongs here: a shop created at the till picks its
  type from the platform's own list (`grocery, supermarket, vegetables, meat, butcher,
  home, pharmacy, ...`), and a shop that came from the platform never picks - its type is
  read, not asked.

## Decided

1. **Option A is the live store**, with an explicit export for moving and for recovery.
   Daily authentication stays sealed to the PC and the Windows user through the existing
   DPAPI path; the portable, shop-password-protected export exists only for moving the
   till or recovering from a dead PC. **B is not built at all until A works**, and it is
   never the daily path.
2. **Claim window: 14 days, and it never stops a sale.** A shop registered offline that is
   not claimed in 14 days keeps selling and its sales keep queueing; what changes at day 14 is
   that the till stops promising they are on their way, on the screen and on the receipt. It
   never silently stops syncing - a shop that thinks it is syncing and is not is worse than
   one that knows. The clock's hard stop is a separate clock: it blocks only on a server-side
   revocation or a backwards clock, never on the claim window.
3. **The owner may reset an employee's password offline.** Every offline reset is written
   to a device log with who did it and when, and that log goes up with the next sync.
   Reset, and leave a trail.
4. **An offline reset must reach the server.** The reset changes the local verifier; the
   server still holds the previous password until it is told, so until it is told the
   employee's **new** password fails online. That has to be visible rather than mysterious:
   the reset is queued like any other op, and a sign-in that fails online because a reset is
   still pending says so by name instead of reading as a wrong password.
5. **The server's hash wins, and the session says it was reset.** After an offline reset,
   the next online sign-in takes the server's password as the truth and re-seals the local
   verifier from it. Every op queued from a session that followed an offline reset is
   **marked**, so the server can see which sales came from one. An owner who can reset an
   employee's password offline can sign in as that employee offline, which ends per-person
   attribution for that session - and a visible mark on those ops is better than a clean
   log that is not true.

## What that means for the build

The offline verifier and the offline sign-in path come **first**, before the product model
extension and before the import runner. A cashier that cannot sign in after a router
reboot is worth less than a cashier with no import.

**That ordering is a recommendation, not a decision.** Which of the two the owner wants
first - a till that signs in with no signal, or a till that can take his product list - is
his call, and neither of us has made it. What is decided is that both happen and that the
verifier cannot be described as safe until the MAC above is in it.
