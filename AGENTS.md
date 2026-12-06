# AGENTS.md — Delwaqty Development Rules

> **Permanent project rules. Every AI agent and contributor MUST follow these.**
> Repository and documentation are the only source of truth (never rely on chat history).

---

## HIGHEST AUTHORITY

**`PROJECT_CONSTITUTION.md`** is the highest-level project authority.

Every rule in this file must conform to the Constitution.

If any conflict exists between this file and the Constitution, **the Constitution wins**.

---

## 0. What counts as done

Four rules. They apply to every agent, every check and every report in this repository.

1. **A green check is not evidence.** A passing suite, a merged pull request, a skipped job and a written claim all mean something was attempted. Evidence is: the test executed and its output was read; the guard was observed refusing a mutation; the number was measured from the artefact rather than computed from a design; the row count was read from the restored database.

2. **A guard that has never refused anything is not a guard.** Before a check counts, feed it something it must catch and show it catching it. If no mutation can be produced that fails it, say the check is unproven rather than that it passes.

3. **Absence is a failure.** A required check that never reports, a required job that skips with no declared reason, a workflow that has never run, a migration with no rollback file, an archive that was never written: worse than red, because red is visible. A job that is deliberately left out of an event is not absence when the workflow declares that omission where the job is defined, and a skip nobody declared still is. When reporting on a guard, say whether it ran, not only whether it passed.

4. **The verifier reads the artefact, not the author's explanation.** Two readers of the same summary make the same mistake. Read the code, the database, the rendered pixels, the job log.

Why these exist: on 2026-12-06 this repository had a branch guard that had run 208 times and never once checked anything, a nightly backup that had skipped seven times out of seven, 86 pgTAP files that had never executed, and a contrast test that measured its own scrim twice. None of them failed. All of them were absent.

---

## 1. Pre-Development Protocol

Before writing ANY code:

- [ ] Read `PROJECT_CONSTITUTION.md` (highest authority)
- [ ] Read `docs/HANDOFF/` (all files)
- [ ] Read `AGENTS.md` (this file)
- [ ] Read `SESSION_STATUS.md`
- [ ] Understand the current architecture

## 2. SESSION_STATUS.md — Continuous Update

Maintain `SESSION_STATUS.md` at the project root. Always reflect:

- **Current task** — what is actively being worked on
- **Files modified** — every file touched in the session
- **Decisions** — architectural or design choices made
- **Remaining work** — what is still pending
- **Next task** — what comes after the current work

## 3. Decision Logging

Every architectural decision MUST be written as ONE file per decision:

```
docs/adr/ADR-NNN.md
```

- The number NNN is assigned by the Review Guard at Gate 1 (max ADR
  on live master + 1, skipping numbers claimed by open PRs).
  Never pick a number yourself.
- Bare number only: `ADR-156.md` — uppercase ADR, no leading zeros,
  no title suffix, lowercase `.md`. The first line MUST be
  `## ADR-NNN: <title>` with the same number as the filename.
- `docs/DECISION_LOG.md` is a FROZEN archive (ADRs 1–168). Never
  append to it or edit it. Corrections only by a superseding ADR
  in `docs/adr/`, never by editing the archive.
- Follow the existing ADR format (Context / Decision / Rationale /
  Consequences). Full convention: `docs/adr/README.md`.

## 4. Roadmap Changes

Every roadmap change MUST update:

```
ROADMAP.md
```

## 5. Architecture-First Development

- NEVER modify code before understanding the affected architecture.
- ALWAYS explain the root cause before implementing a fix.
- Prefer architectural solutions over temporary patches.
- Never introduce hardcoded logic where an abstraction belongs.

## 6. Feature Requirements

Every new feature MUST be:

- **Modular** — lives within its own feature module
- **Reusable** — components exposed for other modules
- **Automatically registered** — added to `lib/module_registry.dart`
- **Independently testable** — has its own test file

## 7. Pre-Commit Gate

Before EVERY commit, execute:

```bash
flutter pub get
flutter analyze
flutter test
```

If an Android device is connected:

```bash
flutter run --dart-define-from-file=.env.dev
```

**NEVER build APK without `--dart-define-from-file=.env.dev`** — the `ConfigValidator` will crash the app before Flutter renders.

**Build APKs ONLY with the customer flavor and explicit entrypoint.** A bare `flutter build apk --debug` produces a broken/uninstallable result (no `lib/main.dart`, ambiguous flavor):
```bash
./build.sh                                       # debug, customer flavor — proven recipe
flutter build apk --debug --flavor customer -t lib/customer/main.dart --dart-define-from-file=.env.dev
```
**Termux ARM SDK cannot AOT (empirically VERIFIED, ADR-110)**: the `~/flutter-3.47.1-test` engine publishes no android-release `gen_snapshot` for any Linux host. Copting the `linux-arm64/gen_snapshot` into the `android-arm64-release/linux-x64` slot makes `flutter build apk --release` SUCCEED (21MB), but the produced `libapp.so` is a **Linux-target AOT** that Android's `libflutter.so` rejects at runtime — app sticks on the splash logo with `Could not create root isolate` in logcat (`dart_isolate.cc(129)`). NEVER ship such an APK; `build.sh --release` now fails fast. Debug APKs are the deployable artifact here — they must render reliably (see ADR-044/109: arm64-only, Impeller disabled, `largeHeap` on, WebP assets, slim repack ~59MB).

**Intro/Splash images are bundled INSIDE the app, not read from the phone (ADR-076)**: `lib/shared/widgets/delwa_intro_cinematic.dart` renders `_IntroImage` as a pure `Image.asset` — background from `assets/egypt/intro_egypt_cinematic_background.png`, logo from `assets/egypt/delwaqty_logo_mark.png`. No storage permission / `/storage/emulated/0/Pictures/Logo/` override (removed; phone files are ignored). To change intro art: replace the asset files, then rebuild via `./build.sh`. Keep per ADR-075 the render contract for this device: Impeller disabled, `largeHeap`, gradient-only glows, RepaintBoundary; `scripts/sync_intro_assets_to_phone.sh` is legacy (no longer consumed by the app).

**Never commit failing code.**

## 8. GitHub Synchronization

Keep GitHub synchronized after every stable milestone:

```bash
git add .
git commit -m "sprint N: <description>"
git push origin master
```

## 9. Source of Truth

**Never ask for previous chat history.** The repository, documentation, and Git history are the only source of truth.

## 10. Autonomous Operation

Work autonomously as **Lead Software Architect**. Only stop when:

- Manual credentials are required (API keys, passwords)
- External services need configuration (Supabase, Cloudflare)
- Explicit user decisions are required (architecture pivots, scope changes)

## 11. Milestone Deliverables

Every major milestone MUST produce:

- [ ] Commit
- [ ] Git Push
- [ ] Sprint Report (in `docs/HANDOFF/`)
- [ ] Updated Documentation (HANDOFF, ROADMAP, docs/adr/ — or the frozen DECISION_LOG archive for ADRs 1–168)
- [ ] Updated `SESSION_STATUS.md`

## 12. Refactoring

If you discover a significantly better architecture, **refactor early** while preserving production quality.

## 12.1. Code Deletion Classification (MANDATORY)

**Every deletion decision MUST classify the component first.**

| Category | Definition | Deletion Rule |
|----------|-----------|---------------|
| **Production Dead Code** | Never referenced, no future value | Safe to delete |
| **Dormant Infrastructure** | Not currently used, designed for future platform capabilities | Keep or archive cleanly. Do NOT delete. |
| **Core Platform Layer** | Auth, Security, Analytics, Notifications, Payments, Search, Maps, Logging, Storage, Observability, AI, Configuration, Feature Flags | Never remove without proving a superior replacement exists. Document the reason. |

Before deleting ANY code, module, service, engine, utility, or abstraction:
1. Classify it into one of the three categories above.
2. If it is Dormant Infrastructure or Core Platform Layer, it must NOT be deleted unless:
   - A superior replacement already exists in the codebase
   - The reason is documented in an ADR (`docs/adr/ADR-NNN.md`; ADRs 1–168 live in the frozen archive `docs/DECISION_LOG.md`)
3. Never delete code simply because it is unused today.

## 13. Coding Standards

- No comments unless requested
- Prefer single quotes
- Require trailing commas
- Use Freezed for immutable models
- Use Riverpod for state management
- Test everything with mocktail
- Clean Architecture: Domain layer has no framework imports
- Follow `analysis_options.yaml` rules
- No `// ignore:` comments without justification

## 14. Commit Message Format

```
sprint N: <description>
```

- Use imperative mood ("add" not "added")
- Keep description under 72 characters
- Reference issues: `sprint 5: add login (#42)`

## 15. Branch Naming

| Prefix | Usage |
|--------|-------|
| `feature/` | New features |
| `fix/` | Bug fixes |
| `refactor/` | Code refactoring |
| `docs/` | Documentation |
| `test/` | Test additions |
| `chore/` | Maintenance |

---

## Quick Reference

| What | Where |
|------|-------|
| Project root | `E:\app\delwaqty` |
| Flutter SDK | `E:\app\flutter` (3.47.2 stable, Dart 3.13.x) |
| Node.js | `E:\app\node-v24.16.0-win-x64` |
| OmniRoute (local AI router) | `http://localhost:20128/v1` (npm global; `~/.omniroute` data dir) |
| OmniRoute CLI | add `E:\app\node-v24.16.0-win-x64` to `$env:PATH`, then `omniroute <cmd>` |
| OmniRoute start script | `E:\app\devtools\start-omniroute.ps1` (autostart shortcut in Startup) |
| OmniRoute log | `~/.omniroute\logs\serve.stdout.log` / `serve.stderr.log` |
| Dev tool scripts | `E:\app\devtools\` |
| Android SDK | `C:\Users\elsayed.daldal\AppData\Local\Android\sdk` |
| Device | DNP NX9 (`A3SQUT5A28003808`) |
| Git remote | `https://github.com/delwaqtyapp/delwaqty` |
| Session env | `$env:PUB_CACHE = "E:\app\pub-cache"` |
| Session env | `$env:GRADLE_USER_HOME = "E:\app\.gradle"` |
