# Installer and auto-update path — Delwaqty POS

> STATUS: implemented. OTA reads versions.json from the rolling GitHub release
> (same contract as the Flutter apps), verifies SHA-256 before installing, and
> refuses to install without a checksum. Installing by hand over the old one
> also works (same installer, the data folder is kept). The design notes below
> are the original scheme; where they differ from OtaUpdate.cs, the code wins.

Constraints from the market: weak shop PCs (Windows 10+), metered
connections, no IT staff. The install and update path must be one file, one
click, and resumable.

## Installer: Inno Setup (recommended)

Why Inno Setup over MSIX/ClickOnce/Squirrel:
- MSIX requires Windows 10 1809+ — excludes Win7.
- ClickOnce works on Win7 but installs per-user into an obfuscated path and
  its update CDN story is poor on flaky connections.
- Squirrel.Windows is unmaintained and shaky on Win7.
- Inno Setup produces a single small `DelwaqtyPosSetup.exe` for the
  net8.0-windows self-contained build (Windows 10+), supports Arabic UI and
  silent install for remote support.

Deliverable script: `pos/installer/delwaqty.iss` (exists; built in CI by the
pos-windows workflow, "Compile installers"):
- AppId GUID fixed once, `DefaultDirName={autopf}\DelwaqtyPos`.
- Files: the `net8.0-windows` self-contained build (Windows 10+). The
  Windows 7 / net48 installer is retired (owner decision, Nov 28 2026).
- `PrivilegesRequired=lowest` is NOT used: install per-machine so every
  Windows user on the shop PC runs the same data. (Per-user install scatters
  the SQLite DB and breaks multi-shift shops.)
- Data directory: `{commonappdata}\DelwaqtyPos` (writable, survives updates);
  first-run code creates it and the SQLite files live there, never next to
  the exe.
- Prerequisite check: Windows 10+ only; the net8.0-windows build is
  self-contained, so there is no .NET Framework 4.8 probe or bootstrapper.

## Auto-update: manifest + swap-on-restart (original design, historical)

Simplest scheme that survives weak connections, no third-party updater:

1. **Manifest**: a small static JSON file at a fixed URL (Cloudflare R2, same
   infra as app media), e.g. `https://cdn.delwaqty.com/pos/stable.json`:
   `{"version": "1.1.0", "url": ".../DelwaqtyPosSetup-1.1.0.exe",
     "sha256": "...", "min_windows": "6.1", "mandatory": false}`
2. **Check**: the app checks the manifest on startup and then every 6 hours
   (one tiny request — cheap on metered links).
3. **Download**: Background Intelligent Transfer-style resume is overkill;
   a plain ranged HttpClient download to
   `{commonappdata}\DelwaqtyPos\updates\setup.exe.part` with resume on
   restart covers shop connections. Verify the SHA-256 before anything else.
4. **Apply**: on the next app start (or when the cashier chooses "حدّث الآن"
   after close), launch the downloaded installer with `/VERYSILENT /NORESTART`
   and exit; the installer replaces files and relaunches the app. The SQLite
   data is untouched (it lives in the data dir).
5. **Mandatory flag**: when a server migration requires a minimum client
   (e.g. a new sync-op version), set `"mandatory": true`; the app then blocks
   selling until updated, with a clear Arabic message. Normal releases stay
   optional so a shop is never forced mid-rush.

**Release order (standing rule): migration first, build second, never the
other way.** A new till can call a server function or argument that an old
server does not have, and the call then fails or sits queued (a shift close, for
example). An old till against a new server is kept safe by writing every server
change so older calls still resolve (for instance a new argument is last and
defaulted). Nothing makes a new till safe against an old server. So before a
build that depends on a migration is published to `stable.json`: apply the
migration to production, confirm the pinned body, and only then publish. 837
(`cashier_daily_close` gains `p_opening_float`) is the first one that needs this.

Rollback: keep the previous installer in `updates\` and a `stable.json`
pointer change on the CDN instantly un-publishes a bad release; affected
shops reinstall the kept installer manually (remote support path: AnyDesk —
already the norm for Egyptian shops).

Signing: buy a code-signing cert before public distribution; unsigned
installers trigger SmartScreen warnings that shop owners will not click past.
Note this as a launch blocker in the rollout plan (cost is the owner's call).

## Version contract
- Client sends its version in the `X-Pos-Version` header on every sync call.
- Server never breaks an old client silently: new sync ops are additive
  (unknown op types return `UNKNOWN_OP` per-op without failing the batch).
