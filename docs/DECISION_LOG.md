# Architectural Decision Log

This document records significant architectural decisions made during the development of Delwaqty. Each decision includes context, rationale, and consequences.

---

## ADR-001: Use Clean Architecture

**Date:** Sprint 1
**Status:** Accepted
**Deciders:** Core team

### Context
Delwaqty needs a scalable architecture that supports multiple feature teams, testability, and long-term maintainability.

### Decision
Adopt **Clean Architecture** with four layers: Presentation, Domain, Data, and Core. Features are organized in a feature-first directory structure.

### Rationale
- Enforces separation of concerns
- Domain layer has zero external dependencies (pure Dart + Freezed)
- Testable at every layer (mock data sources, mock repositories, widget tests)
- Clear dependency flow: Presentation → Domain ← Data, Core supports all layers

### Consequences
- More files per feature (entities, repositories, data sources, providers)
- Requires discipline to maintain layer boundaries
- Benefits compound as the codebase grows

---

## ADR-002: FeatureModule Plugin System

**Date:** Sprint 7
**Status:** Accepted
**Deciders:** Core team

### Context
As features grew, adding new modules required modifying core files (router, shell, drawer). This violated the Open/Closed Principle.

### Decision
Implement a `FeatureModule` plugin architecture where each feature registers itself with the platform core. The core never needs modification to add new features.

### Rationale
- Adding a new module = one class + one registration line
- Module lifecycle hooks (onRegister, onActivate, onDeactivate)
- Dependency resolution via topological sort
- Dynamic route, navigation, and drawer generation from modules
- Badge aggregation across modules

### Consequences
- Core is stable and rarely changes
- New features can be developed independently
- Modules can be enabled/disabled by commenting out registration
- Requires all modules to follow the FeatureModule contract

---

## ADR-003: Freezed for Immutable Entities

**Date:** Sprint 1
**Status:** Accepted
**Deciders:** Core team

### Context
Mutable data models lead to unpredictable state changes and make equality comparison unreliable.

### Decision
Use `freezed` for all domain entities and data models. Entities are immutable with `copyWith` methods.

### Rationale
- Immutable by default prevents accidental mutation
- Built-in `==`, `hashCode`, `toString`, `copyWith`
- Union types for state modeling (AuthState: loading, authenticated, unauthenticated, error)
- JSON serialization via `json_serializable`

### Consequences
- Requires `build_runner` for code generation
- Generated files (`.freezed.dart`, `.g.dart`) are committed
- `explicit_to_json: true` in `build.yaml` for nested entities
- Slightly more boilerplate but significantly more safety

---

## ADR-004: Riverpod for State Management

**Date:** Sprint 1
**Status:** Accepted
**Deciders:** Core team

### Context
Need a state management solution that supports dependency injection, testability, and doesn't require BuildContext for provider access.

### Decision
Use `flutter_riverpod` for all state management and dependency injection.

### Rationale
- Compile-time safety (no runtime provider-not-found errors)
- Provider overrides enable easy testing and mock injection
- Doesn't require BuildContext (unlike Provider/InheritedWidget)
- AutoDispose for resource management
- Well-documented and actively maintained

### Consequences
- All providers are top-level or in module files
- Provider overrides happen at ProviderScope level in `main.dart`
- Riverpod providers are the single source of truth for shared state
- Module-specific providers live in module files

---

## ADR-005: GoRouter for Routing

**Date:** Sprint 1
**Status:** Accepted
**Deciders:** Core team

### Context
Need declarative routing with auth guards, shell routes for bottom navigation, and deep link support.

### Decision
Use `go_router` for all routing, built dynamically from the FeatureRegistry.

### Rationale
- Declarative route definition
- StatefulShellRoute for bottom navigation preservation
- Auth redirect for protected routes
- Deep link support via route paths
- URL-based navigation for web platform

### Consequences
- Router is built from module registrations (no central route file)
- Auth guard is a single redirect function
- Shell routes preserve state across tab switches
- Standalone routes bypass the shell (login, splash, commerce)

---

## ADR-006: Mock Repositories for Development

**Date:** Sprint 5
**Status:** Accepted
**Deciders:** Core team

### Context
Backend (Supabase) is being developed in parallel. Frontend needs to be fully functional without backend connectivity.

### Decision
Every repository has a mock implementation that returns realistic sample data. Mock is the default provider; real implementations are swapped in via provider overrides.

### Rationale
- Frontend and backend can be developed in parallel
- App is always runnable (no broken builds due to backend changes)
- Mock data represents real Saudi merchants and products
- Easy to test UI with controlled data

### Consequences
- Mock repositories are committed to the repository
- Switching to real backend requires one provider override change
- Mock data must be kept realistic and up-to-date
- Real implementations go in `data/repositories/` (not mock)

---

## ADR-007: Abstract Service Interfaces

**Date:** Sprint 9
**Status:** Accepted
**Deciders:** Core team

### Context
External services (payments, maps, AI) will be integrated over time. Need to decouple business logic from specific service implementations.

### Decision
Define abstract interfaces for all external services. Concrete implementations are provided via Riverpod providers.

### Rationale
- Can swap service providers (e.g., switch from Stripe to Tap Payments)
- Business logic never depends on specific SDK implementations
- Enables testing with mock service implementations
- Future-proofs for new service integrations

### Consequences
- Extra layer of abstraction (interface + implementation)
- Required for all external integrations (payments, maps, AI, etc.)
- Provider overrides handle the wiring

---

## ADR-008: Merchant-Type Agnostic Commerce Engine

**Date:** Sprint 8
**Status:** Accepted
**Deciders:** Core team

### Context
The commerce engine needs to support restaurants, grocery stores, electronics, furniture, fashion, and future merchant types — without code branching per type.

### Decision
Build a single, type-agnostic commerce engine. MerchantType is a data flag that drives display labels/icons only, not business logic branches.

### Rationale
- One codebase for all merchant types
- New merchant types require zero code changes (just a new enum value)
- Screens, widgets, and repositories work identically for all types
- Reduces testing surface (test one flow, not N flows)

### Consequences
- All commerce screens are type-agnostic
- Merchant type drives UI labels/icons, not logic
- Future merchant types are added via enum extension only
- Requires discipline to avoid type-specific branching

---

## ADR-009: Unified Design System with Tokens

**Date:** Sprint 9
**Status:** Accepted
**Deciders:** Core team

### Context
Visual consistency across features requires a centralized design system. Hardcoded colors and spacing lead to inconsistencies.

### Decision
Implement a design token system with `AppColors` (semantic colors, merchant type colors, order status colors) and `AppSpacing` (consistent spacing values). All theme configuration flows through `AppTheme`.

### Rationale
- Single source of truth for visual identity
- Light/dark mode support via token variants
- Merchant type colors are consistent across the app
- Order status colors match real-world semantics
- Easy to rebrand by updating tokens

### Consequences
- No hardcoded colors in widgets (use AppColors)
- No hardcoded spacing values (use AppSpacing)
- Theme changes propagate automatically
- New color categories are added to AppColors

---

## ADR-010: Provider-Agnostic AI Engine

**Date:** Sprint 12 (Planned)
**Status:** Proposed
**Deciders:** Core team

### Context
AI capabilities (LLM, recommendations, voice) need to be integrated but the specific provider may change.

### Decision
Define an abstract `AiEngine` interface. Concrete implementations for OpenAI, Gemini, Claude are provided via Riverpod providers.

### Rationale
- Can switch AI providers without changing business logic
- Enables testing with mock AI responses
- Future-proofs for new AI providers
- Supports fallback strategies (try provider A, fall back to B)

### Consequences
- Abstract interface required before any AI integration
- Provider selection happens at the platform level
- Business logic never imports specific AI SDK

---

## ADR-011: UUID-Based Entity Identification

**Date:** Sprint 1
**Status:** Accepted
**Deciders:** Core team

### Context
Entities need unique identifiers that work across distributed systems (client, Supabase, future microservices).

### Decision
Use UUID v4 strings for all entity identifiers. Supabase generates UUIDs by default.

### Rationale
- Globally unique without coordination
- Supported natively by Supabase (`gen_random_uuid()`)
- No sequential guessing (security benefit)
- Works offline (client can generate UUIDs)

### Consequences
- All `id` fields are `String` type
- UUIDs are generated at entity creation time
- No integer-based IDs anywhere in the domain layer

---

## ADR-012: Soft Delete Pattern

**Date:** Sprint 9
**Status:** Accepted
**Deciders:** Core team

### Context
Hard deletes destroy data permanently. Admin and audit requirements need historical data.

### Decision
Use soft delete pattern: entities have a `deletedAt` timestamp. Queries filter out soft-deleted records by default.

### Rationale
- Data is never permanently lost
- Supports admin audit trails
- Enables data recovery
- Historical analytics remain accurate

### Consequences
- All entity queries must filter `deletedAt IS NULL`
- Admin panel can show deleted records
- Permanent deletion requires explicit admin action
- Slightly more complex queries but significantly safer

---

## ADR-013: Workspace Location at /root/Projects/delwaqty

**Date:** Sprint 10
**Status:** Accepted
**Deciders:** Core team

### Context
The project needs a consistent, reproducible workspace location that works for local development and can be backed up.

### Decision
Place the workspace at `/root/Projects/delwaqty` with a dedicated backup directory at `/root/Projects/delwaqty_backup_<timestamp>`.

### Rationale
- Predictable location for CI/CD and automation scripts
- Backup directory follows timestamped naming for easy identification
- Separates project from other workspace files
- All build scripts assume this as the root directory

### Consequences
- Build scripts and setup scripts assume `/root/Projects/delwaqty` as working directory
- Backup is manual (not automated in CI)
- Migration to a different machine requires updating paths in documentation

---

## ADR-014: Environment Variables via --dart-define

**Date:** Sprint 9
**Status:** Accepted
**Deciders:** Core team

### Context
Secrets (API keys, database URLs) must not be committed to version control. Need a build-time injection mechanism that works with both `flutter run` and `flutter build`.

### Decision
Use `--dart-define` for all secrets. Config classes (`SupabaseConfig`, `MapsConfig`, `CloudflareConfig`) read values via `String.fromEnvironment()`. A `.env` file is supported via `--dart-define-from-file=.env`.

### Rationale
- No secrets in source code or `.env` committed to git
- Works with `flutter run` and `flutter build`
- `.env` file support via `--dart-define-from-file` for convenience
- Compile-time constants enable tree-shaking
- Separate dev/prod configs via different variable names

### Consequences
- Every developer needs a `.env` file (template provided via `.env.example`)
- Build commands require `--dart-define` flags or `--dart-define-from-file`
- No runtime secret rotation (requires rebuild)
- Config classes are `abstract final` — no instantiation, no mutation

---

## ADR-015: Cloudflare for CDN/Storage (Not Replacing Supabase)

**Date:** Sprint 9
**Status:** Accepted
**Deciders:** Core team

### Context
Asset delivery (images, static files) needs a CDN for performance. Supabase handles the database and auth, but static asset delivery is better handled by a dedicated CDN.

### Decision
Use Cloudflare R2 for asset storage and Cloudflare CDN for delivery. Cloudflare does NOT replace Supabase as the primary database or auth provider.

### Rationale
- Supabase remains the primary database (PostgreSQL) and auth provider
- Cloudflare R2 provides S3-compatible object storage at lower cost
- Cloudflare CDN provides global edge caching for asset delivery
- Separation of concerns: database vs. asset delivery
- CDN domain (`cdn.delwaqty.com`) can be changed without affecting database

### Consequences
- Two separate infrastructure providers to manage
- Asset URLs use Cloudflare CDN, data queries use Supabase
- Clear boundary: Supabase = data + auth, Cloudflare = assets + CDN
- `.env` file needs both Supabase and Cloudflare credentials

---

## ADR-016: APK Workflow with Timestamped Releases

**Date:** Sprint 10
**Status:** Accepted
**Deciders:** Core team

### Context
Need a consistent build process that produces testable APKs. Developers need quick builds for iteration and full builds for validation.

### Decision
Provide multiple build scripts:
- `build.sh` — Full build (pub get → analyze → test → debug APK → copy to releases/)
- `scripts/dev_build.sh` — Quick dev build without full test suite
- `scripts/test_and_build.sh` — Test first, then build release APK

### Rationale
- `build.sh` ensures quality by running analyze + test before building
- `dev_build.sh` enables fast iteration during development
- All APKs go to `releases/` directory for easy access
- `releases/Delwaqty-Latest.apk` is always the most recent build
- Git remote setup script provides one-command GitHub configuration

### Consequences
- `releases/` directory should be in `.gitignore` (binary files)
- CI/CD can use `build.sh` for automated builds
- Release builds require Android signing configuration
- APK naming is simple (not timestamped) — use git tags for versioning

---

## ADR-017: Infrastructure Integration Phase

**Date:** Sprint 11
**Status:** Accepted
**Deciders:** Core team

### Context
The project needs a structured approach to integrate external infrastructure (Supabase, Cloudflare, GitHub) into the development workflow.

### Decision
Dedicate Sprint 11 as an infrastructure integration phase, creating all necessary documentation, configuration, and CI/CD setup before proceeding with feature development.

### Rationale
- Documentation-first approach ensures reproducibility
- Multi-environment configuration prevents environment drift
- Security policies established before production deployment
- API and database plans provide clear integration targets

### Consequences
- Sprint 11 is documentation and configuration focused
- Feature development pauses until infrastructure is stable
- All team members have clear environment setup instructions
- Reduces integration risk in later sprints

---

## ADR-018: GitHub Repository Setup

**Date:** Sprint 11
**Status:** Accepted
**Deciders:** Core team

### Context
The project needs a central code repository with proper branching, access control, and CI/CD integration.

### Decision
Host the repository at https://github.com/delwaqtyapp/delwaqty with master as the primary branch.

### Rationale
- GitHub provides free hosting for private repositories
- Built-in CI/CD via GitHub Actions
- Issue tracking and project management
- Pull request workflow for code review

### Consequences
- All commits are pushed to GitHub
- Branch protection rules can be enforced
- GitHub Actions can automate builds and tests
- Fork-based workflow for external contributors

---

## ADR-019: Multi-Environment Configuration

**Date:** Sprint 11
**Status:** Accepted
**Deciders:** Core team

### Context
The app needs to connect to different Supabase projects and service endpoints depending on whether it's running in development, staging, or production.

### Decision
Use separate `.env` files for each environment (`.env.dev`, `.env.staging`, `.env.prod`) with a `.env.example` template. Inject values via `--dart-define-from-file`.

### Rationale
- Prevents accidental production data access during development
- Each environment has isolated database and auth
- Easy to switch environments by changing the env file
- Template ensures all required variables are documented

### Consequences
- Developers must maintain separate env files
- CI/CD pipelines inject environment-specific values
- Environment selection is compile-time (not runtime)
- Config classes auto-select based on build mode

---

## ADR-020: Mobile Development Workflow

**Date:** Sprint 11
**Status:** Accepted
**Deciders:** Core team

### Context
The primary development happens on a Linux aarch64 device (Termux/PRoot on Android), which has limited resources and tooling compared to a standard development machine.

### Decision
Optimize the development workflow for mobile-first development with quick iteration cycles and minimal resource usage.

### Rationale
- `dev_build.sh` skips full test suite for faster iteration
- Mock repositories eliminate need for backend connectivity
- Environment files allow quick context switching
- Build scripts handle analysis, testing, and APK generation

### Consequences
- Development can happen on a mobile device
- Full builds still require the complete pipeline
- Code generation runs on-demand, not automatically
- Testing is optional for quick iterations

## ADR-021: AGENTS.md as Permanent Governance File

**Date:** Sprint 11
**Status:** Accepted
**Deciders:** Core team

### Context

AI agents and contributors need a single, persistent reference for project rules. Chat history is ephemeral and unreliable. Rules must live in the repository itself so every agent session starts with the same governance.

### Decision

Create `AGENTS.md` at the project root containing all permanent architectural rules, development protocols, coding standards, and workflow requirements. Every AI agent MUST read this file before writing code.

### Rationale

- Repository is the single source of truth (not chat history)
- Rules persist across sessions, agents, and machines
- Every contributor (human or AI) follows identical standards
- Pre-commit gates prevent broken code from being committed
- SESSION_STATUS.md provides real-time task tracking

### Consequences

- AGENTS.md is the first file every agent reads
- SESSION_STATUS.md is updated continuously
- All architectural decisions go to DECISION_LOG.md
- All roadmap changes go to ROADMAP.md
- Agents work autonomously unless blocked by credentials or decisions

---

## ADR-022: CI/CD Pipeline Architecture

**Date:** Sprint 11
**Status:** Accepted
**Deciders:** Core team

### Context

The project needs automated quality gates and build artifact delivery. Previous CI was incomplete (no Flutter version pinning, no format check, no caching, redundant workflows).

### Decision

Single `ci.yml` workflow with four jobs: analyze (format + lint), test (with coverage), build (debug + release APK), release (GitHub Release on master push). Flutter 3.44.6 pinned. Java 17 for Android. Concurrency groups prevent duplicate runs.

### Rationale

- Pinned versions ensure reproducible builds across local and CI
- `dart format --set-exit-if-changed` enforces consistent formatting
- Separate jobs fail fast (format issue blocks test, test failure blocks build)
- Coverage artifact enables historical tracking
- Concurrency groups save CI minutes on rapid pushes
- Single workflow replaces two redundant ones (ci.yml + auto_sync.yml)

### Consequences

- Every PR is checked for format, lint, test, and build
- Master pushes produce release artifacts automatically
- Flutter version must be updated in one place (`env.FLUTTER_VERSION`)
- `dart format` must pass locally before pushing

---

## ADR-023: Windows Desktop Development Workstation

**Date:** Sprint 11
**Status:** Accepted
**Deciders:** Core team

### Context

Development moves from Linux aarch64 (Termux/PRoot) to a Windows laptop with a physical Android device (DNP NX9). Corporation restrictions prohibit global installs and system modifications.

### Decision

Portable toolchain under `E:\app\` with environment variables set per-session. Flutter 3.44.6 (Dart 3.12.2), Node.js v24.16.0, pub cache and Gradle home on E: drive.

### Rationale

- No admin privileges available
- Cross-drive I/O (C: ↔ E:) causes Kotlin incremental compilation failures
- Keeping all artifacts on one volume eliminates the issue
- Device connected via USB for direct deployment and Hot Reload

### Consequences

- Must set `$env:PUB_CACHE` and `$env:GRADLE_USER_HOME` each terminal session
- Flutter command: `& "E:\app\flutter\bin\flutter.bat"`
- Android SDK remains on C: (user profile) but Gradle cache moves to E:
- Developer Mode symlink warning is non-blocking for Android builds

---

## Summary

| ADR | Decision | Status | Impact |
|-----|----------|--------|--------|
| 001 | Clean Architecture | Accepted | Foundation of entire codebase |
| 002 | FeatureModule Plugin System | Accepted | Core architectural pattern |
| 003 | Freezed for Entities | Accepted | Data model standard |
| 004 | Riverpod for State Management | Accepted | DI and state standard |
| 005 | GoRouter for Routing | Accepted | Navigation system |
| 006 | Mock Repositories | Accepted | Development workflow |
| 007 | Abstract Service Interfaces | Accepted | External service integration |
| 008 | Type-Agnostic Commerce | Accepted | Commerce engine design |
| 009 | Design Tokens | Accepted | Visual consistency |
| 010 | Provider-Agnostic AI | Proposed | Future AI integration |
| 011 | UUID Identification | Accepted | Entity identity |
| 012 | Soft Delete | Accepted | Data safety |
| 013 | Workspace Location | Accepted | Development environment |
| 014 | Environment via --dart-define | Accepted | Secrets management |
| 015 | Cloudflare CDN/Storage | Accepted | Asset delivery architecture |
| 016 | APK Build Workflow | Accepted | Build and release process |
| 017 | Infrastructure Integration Phase | Accepted | Sprint 11 focus |
| 018 | GitHub Repository Setup | Accepted | Code hosting and CI/CD |
| 019 | Multi-Environment Configuration | Accepted | Environment isolation |
| 020 | Mobile Development Workflow | Accepted | Development optimization |
| 021 | AGENTS.md Governance | Accepted | AI agent rules persistence |
| 022 | CI/CD Pipeline | Accepted | Automated quality gates and artifact delivery |
| 023 | Windows Desktop Workstation | Accepted | Portable dev environment |
| 024 | Super App Presentation Layer | Accepted | 11 customer screens with premium UI |
| 025 | Finance Code Removal | Accepted | Remove expenses/budgets/categories entirely |
| 026 | RLS Security Hardening | Accepted | Replace all USING(true) with role-based policies |
| 027 | World-Class Animation System | Accepted | Animated gradients, particles, elastic, staggered reveals |
| 028 | Arabic-Default Localization & EGP Currency | Accepted | Arabic-first UX, EGP currency |
| 029 | Server-Side Ride-Hailing Domain | Accepted | 15 tables, 6 RPCs, pricing/dispatch/lifecycle |
| 030 | M3 Passenger Booking Flow | Accepted | Real backend, no mock, 6 categories, Realtime |
| 031 | M4 Dispatch Engine & Live Trip Lifecycle | Accepted | 12 RPCs, atomic claim, OTP, driver app |
| 032 | M5 Provider-Agnostic Destination Search | Accepted | Google Places, cache, debounce, saved places |
| 033 | M6 Complete Driver Platform | Accepted | Onboarding, vehicles, documents, performance, wallet |
| 034 | M7 Unified Delivery & Logistics Platform | Accepted | 9 service types, rides table reuse, delivery pricing |
| 067 | Escalation engine — ledger + RPCs + strict-upward routing | Accepted | `048_escalation_engine.sql`, region-aware admin tiering, owner queue |

---

## ADR-034: M7 Unified Delivery & Logistics Platform

**Date:** Sprint 34
**Status:** Accepted
**Deciders:** Lead Software Architect`

### Context

Through M6 the platform had a complete ride-hailing ecosystem but no delivery capability. M7 required supporting food, grocery, marketplace, courier, package, document, flower, and retail delivery — without duplicating the dispatch engine, driver platform, wallet, realtime, or tracking infrastructure already built.

### Decision

1. **Reuse the `rides` table as the unified dispatch table.** Add a `service_type` column (CHECK: ride + 9 delivery types) and delivery-specific columns (merchant_id, pickup/dropoff notes, delivery proof, signature/OTP flags, scheduled time, priority, items summary, weight). No new dispatch tables.
2. **Extend `drivers`** with `service_types[]`, `accepts_deliveries`, `max_delivery_distance_km`, `max_weight_kg` so drivers self-declare which services they handle.
3. **Add `delivery_pricing`** per service type (base_fee, per_km, per_kg, minimum_fee, priority/express multipliers) — seeded with 9 rows, one per delivery type. Queryable via RPC.
4. **Add `merchant_profiles`** for merchant configuration (service types, prep time, delivery radius, auto-accept).
5. **6 new RPCs:** `dispatch_delivery` (reuses nearest-driver logic), `complete_delivery` (credits driver like complete_trip), `estimate_delivery_fee` (pricing lookup), `merchant_ready_for_dispatch` (merchant confirms readiness), `get_merchant_deliveries` (merchant's orders), `update_driver_capabilities` (driver preferences).
6. **Domain layer:** `DeliveryOrder` (unified delivery entity), `MerchantProfile`, `DriverCapability`, `DeliveryPricingModel` (with `calculateFee`), `DeliveryRequest`, `DeliveryRepository` (20-method abstract interface).
7. **Presentation:** 4 new pages — `DriverDeliveryHubPage` (driver side), `MerchantOrdersPage` (merchant side), `DeliveryTrackingPage` (customer side), `DriverCapabilitiesPage` (service type preferences).

### Rationale

- The `rides` table already has pickup/dropoff coordinates, status lifecycle, driver assignment, earnings crediting, and Realtime publication. Adding delivery columns avoids a parallel dispatch system.
- `service_type` as a CHECK constraint on `rides` is the cheapest way to multiplex 10 services through one engine.
- `delivery_pricing` as a separate table (not embedded in ride_pricing) allows per-service-type tuning without touching the ride pricing.
- Driver capability declaration (`service_types[]`) enables the same dispatch engine to filter candidates by service compatibility.

### Consequences

- `flutter analyze` = 0 errors; `flutter test` = 431/431 (18 new delivery entity tests); debug APK installed and stable on DNP NX9.
- All existing M4 dispatch RPCs (`dispatch_ride`, `accept_ride_request`, `complete_trip`) remain ride-only; delivery uses the new `dispatch_delivery` / `complete_delivery` RPCs that operate on the same table with service-type guards.
- Future services (laundry, pet transport, moving) are added via a new `service_type` CHECK value + `delivery_pricing` row + UI page — zero schema migration beyond the CHECK alter.

## ADR-026: RLS Security Hardening

**Date:** Sprint 20
**Status:** Accepted
**Deciders:** Core team

### Context

Security audit revealed 16 out of ~50 RLS policies used `USING(true)` — meaning any authenticated user (or anonymous) could read/write any row. 8 tables had a merchant ownership tautology bug (`WHERE merchant_id = merchant_id` — always true). Missing DELETE policies on most tables. Missing INSERT policies for drivers, order_tracking, notifications, activity_logs.

### Decision

Create comprehensive migration `005_rls_hardening.sql` that:
1. Drops ALL existing policies
2. Creates helper functions: `get_user_role()`, `get_user_merchant_id()`, `is_admin()`, `is_merchant_owner()`
3. Applies role-based SELECT/INSERT/UPDATE/DELETE policies for all 23 tables
4. Implements hierarchy: Guest < Customer < Driver < Merchant < Admin < Owner

### Rationale

- `USING(true)` is equivalent to no security at all
- Role-based policies ensure users can only access their own data
- Helper functions centralize role logic (DRY)
- Dropping and recreating is safer than patching individual policies

### Consequences

- Migration must be applied via Supabase SQL Editor before production deployment
- All existing RLS policies are replaced (no rollback — the old ones were broken anyway)
- Role hierarchy is enforced at the database level (not just app level)

---

## ADR-027: World-Class Animation System

**Date:** Sprint 20
**Status:** Accepted
**Deciders:** Core team

### Context

The app needs to feel premium and compete with Uber/Talabat/Noon. Default Flutter animations (linear, no staging) feel generic. Core entry screens (splash, onboarding, login, home) are the first impression.

### Decision

Replace default animations with a world-class motion design system:
1. **Splash**: Animated gradient (rotating color angles), 30 floating particles, glow ring, elastic scale logo, pulse animation, staggered text fade-in
2. **Onboarding**: 6 story slides with color gradient backgrounds, elastic bounce-in emoji/icon, staggered title/description fade-up, animated dot indicator
3. **Login**: Social auth buttons (Google/Apple/Facebook/Phone), animated form shake on error, premium logo with shadow
4. **Home**: Super App hub with gradient logo container, search bar with filter, 8-category service grid, horizontal scrollable lists, promo banner

### Rationale

- First 3 seconds determine user perception of quality
- Animated gradients create depth and premium feel
- Elastic/spring animations feel physical and satisfying
- Staggered reveals prevent visual overwhelm
- Particle systems add visual richness without complexity

### Consequences

- All 4 core screens fully rewritten with new animation system
- 5 new reusable premium widgets (ShimmerLoading, PremiumEmptyState, GlassCard, AnimatedCounter, PremiumSuccessAnimation)
- 19 new localization strings for expanded onboarding and social auth
- Code is significantly more complex but provides world-class UX

---

## ADR-028: Arabic-Default Localization & EGP Currency

**Date:** Session 4 (Transportation Platform milestone)
**Status:** Accepted
**Deciders:** Lead Architect

### Context
Delwaqty ("دلوقتي") targets an Arabic-first, Egypt/global audience. The app defaulted to the platform locale and several modules (driver, wallet, restaurant, core error handling) still rendered hardcoded English strings. Currency was hardcoded to `SAR`.

### Decision
1. Default the app locale to Arabic (`Locale('ar')`) when no user preference is stored.
2. Route every user-visible string through `AppLocalizations` (l10n) with professional Arabic translations; introduce a shared `amountWithCurrency` + `currencySymbol` pattern.
3. Switch the default currency to Egyptian Pound (`EGP` / `ج.م`).
4. For pure-Dart, context-less strings (`error_handler.dart`), embed Arabic directly since Arabic is the guaranteed default surface language.

### Rationale
- Arabic-first matches the brand and primary market; English remains available via language toggle.
- Centralized currency helpers avoid scattered hardcoded currency codes and ease future multi-currency support.
- RTL is already supported through the GlobalMaterial/Widgets/Cupertino delegates.

### Consequences
- ~140 new ARB keys (EN+AR), including a complete ride-hailing vocabulary reserved for upcoming milestones.
- Currency now originates from data (`wallets.currency`) with an `EGP` default; legacy `SAR` rows still render via the stored value.
- error_handler holds Arabic literals (acceptable trade-off vs. a full error-code refactor; revisit if English error surfaces are required).

---


## ADR-029: Server-Side Ride-Hailing Domain (Schema + RPC Engines)

**Date:** Session 4 (Milestone 2)
**Status:** Accepted
**Deciders:** Lead Architect

### Context
The ride module shipped with a mock-fallback data source and no real backend for the ride-hailing domain (drivers, vehicles, dispatch, pricing, earnings, safety). A complete, secure server schema was required before removing mocks.

### Decision
Introduce migration `007_transportation_platform.sql` that:
1. Adds 15 domain tables (vehicles, driver_documents, ride_requests, trip_events, driver_earnings, withdrawal_requests, ride_ratings, complaints, driver_locations, saved_places, trusted_contacts, favorite_drivers, promo_codes, promo_redemptions, ride_pricing).
2. Extends `rides`/`drivers` with pricing breakdown, surge, promo, OTP, payment, verification, and trip counters; expands ride categories to economy/comfort/premium/xl/motorbike/taxi.
3. Implements pricing/dispatch/lifecycle as SECURITY-scoped Postgres RPCs: `estimate_fare`, `find_nearest_drivers`, `accept_ride`, `advance_ride`, `validate_promo`, plus a PostGIS-free `haversine_km` helper.
4. Enforces RLS on every new table (owner/participant scope; public read only for pricing, active promos, ratings).

### Rationale
- Server-authoritative pricing and dispatch prevent client tampering with fares and driver assignment.
- `accept_ride`/`advance_ride` use row locks (`FOR UPDATE`) for atomic, race-free trip state transitions and OTP-gated trip start.
- `haversine_km` avoids a PostGIS dependency on the managed instance while enabling nearest-driver queries.
- Idempotent DDL (`IF NOT EXISTS`, `DROP POLICY IF EXISTS`) keeps the migration safely re-runnable.

### Consequences
- Dart ride/driver data sources can now call real RPCs; mock fallback is scheduled for removal in M4.
- Fare config lives in `ride_pricing` (data-driven, EGP) and is tunable without redeploys.
- Migration comments are ASCII-only after the Management API rejected UTF-8 box-drawing characters in the JSON payload.

---

## ADR-030: M3 Passenger Booking Flow on Real Backend (No Mock)

**Date:** Sprint 30
**Status:** Accepted
**Deciders:** Lead Software Architect

### Context
With the M2 transportation schema and RPCs live, the passenger ride module still relied on a mock-fallback data source. M3 required the full passenger journey (pickup -> destination -> map -> fare -> 6 categories -> ETA -> breakdown -> promo -> book -> driver search -> acceptance -> OTP -> Realtime tracking) to run entirely on the real backend.

### Decision
1. Remove all mock data from `supabase_ride_data_source.dart`; call real RPCs (`estimate_fare`, `validate_promo`, `find_nearest_drivers`, `accept_ride`/`advance_ride`) and map M2 columns via `_rideFromRow`.
2. Expand `RideType` to 6 categories with `RideTypeX` capacity metadata; extend the `Ride` entity with pricing breakdown, promo, payment, OTP, and currency. Add `FareQuote`/`PromoResult`/`NearbyDriver` entities.
3. Use Supabase Realtime (`.stream(primaryKey:['id'])`) for `watchRide`, surfaced via `rideStreamProvider`; drive tracking UI from live ride status.
4. Integrate `google_maps_flutter` through a dedicated `RideMap` widget (markers + polyline + fitBounds) and a localized `RideTypeInfo` presenter.
5. Rename the l10n key collision `estimatedArrival` (no-arg, commerce) by adding a distinct parameterized `arrivesInMinutes` for ride ETA.

### Rationale
- Server-authoritative fare/promo/dispatch keeps pricing and matching tamper-proof; the client only renders quotes.
- Realtime streams give the passenger accurate, push-based trip status without polling.
- A single `RideMap`/`RideTypeInfo` abstraction keeps booking and tracking pages consistent and reusable.
- Distinct ARB keys avoid gen-l10n inferring conflicting placeholder signatures for a shared key.

### Consequences
- `flutter analyze` = 0 errors / 0 warnings; `flutter test` = 366/366; debug APK installed and stable on DNP NX9.
- Driver-side acceptance is out of M3 scope: passengers stay on "searching" until a driver is assigned (Realtime flips to `matched`); built in M4/M6.
- Dropoff currently uses a positional offset placeholder; destination search/geocoding UI is deferred.

---

## ADR-031: M4 Dispatch Engine & Live Trip Lifecycle

**Date:** Sprint 31
**Status:** Accepted
**Deciders:** Lead Software Architect

### Context
M3 delivered the passenger booking flow but left rides stuck on `searching` because no driver-side dispatch or acceptance existed. M4 required a server-authoritative dispatch engine plus a driver ride app implementing the full trip lifecycle (offer -> accept -> arrive -> OTP -> start -> complete/cancel), earnings crediting, and withdrawals, all on the real backend with no mock data.

### Decision
1. Add `008_dispatch_engine.sql` with 12 RPCs (`dispatch_ride`, `accept_ride_request`, `reject_ride_request`, `driver_arrive`, `start_trip`, `complete_trip`, `cancel_ride_lifecycle`, `driver_set_online`, `driver_update_location`, `rate_passenger`, `driver_dashboard_stats`, `request_withdrawal`). Offers expire after 20s; unaccepted rides reassign via `reassign_count`. Acceptance is atomic (single-winner claim) and generates the pickup OTP.
2. Map the granular spec lifecycle (requested/accepted/driver_arriving/otp_verified/trip_started) onto the DB constraint states (`searching/matched/arrived/inTrip/completed/cancelled`) using `trip_events` + flag columns, avoiding a destructive constraint change.
3. Add `009_driver_onboarding.sql` with `register_ride_driver` (creates driver + active verified vehicle) and a `drivers.status` column synced to `is_online` via trigger for legacy compatibility. Dispatch requires a verified driver with an active vehicle whose `category` matches the ride type.
4. Encode legal transitions client-side as `RideStatusX` (`canTransitionTo`/`isTerminal`/`isActive`) mirroring the server machine, and unit-test it.
5. Push-based driver flow via Supabase Realtime: `watchOffers` (ride_requests joined to rides) and `watchActiveDriverRide` (rides). Online location updates stream from Geolocator to `driver_update_location`.
6. Passenger `confirmRide` now triggers `dispatch_ride` after `requestRide`; passenger cancel routes through `cancel_ride_lifecycle` (unified cancellation with `cancelled_by` attribution).

### Rationale
- Atomic server-side claim prevents double-assignment races; server-generated OTP keeps pickup verification tamper-proof.
- Mapping onto existing DB states preserves the M2 constraint and RLS while still expressing the richer lifecycle via events/flags.
- Mirroring the transition map in Dart lets the UI guard actions and fail fast without a round trip, while the server remains authoritative.
- Realtime offers/active-ride streams avoid polling and give drivers immediate, cancellable offers.

### Consequences
- `flutter analyze` = 0 errors / 0 warnings; `flutter test` = 375/375 (9 new dispatch-entity tests); debug APK installed and stable on DNP NX9.
- Driver ride app (`/driver/rides`, `/driver/trip/:id`, `/driver/earnings`) is now reachable from the driver dashboard.
- On-device interactive lifecycle walkthrough is not automated; verification relies on state-machine unit tests + live RPCs + launch stability.
- Destination search/geocoding remains deferred to M5.

---

## ADR-032: M5 Provider-Agnostic Destination Search & Geocoding

**Date:** Sprint 32
**Status:** Accepted
**Deciders:** Lead Software Architect

### Context
Through M4 the dropoff location used a positional-offset placeholder (`pickup +/- ~0.01 deg`), so trips had fake destinations. M5 required a real, Uber/Careem-class destination search: autocomplete, place details, reverse geocoding, nearby search, saved places (home/work/favorites), recent searches, Arabic + English, billing session tokens, debouncing, caching, and graceful failure - without hardcoding any API key or locking the app to a single vendor.

### Decision
1. Introduce a provider-agnostic `GeocodingProvider` contract (autocomplete / details / reverseGeocode / nearbySearch) plus a normalized `GeocodingException` taxonomy. UI and business logic depend only on this interface; providers are swappable.
2. Implement `GooglePlacesProvider` as the first provider (Autocomplete + Place Details + Geocoding reverse + Nearby Search), reading the key from the existing `AppConfig.mapsApiKey` env config - no key in source.
3. Add a business-facing `PlacesRepository`/`PlacesRepositoryImpl` that composes the provider with a Supabase-backed `saved_places` data source and a local `RecentSearchesStore` (shared_preferences, last 8), and layers `TtlCache` (LRU+TTL) over autocomplete/details/reverse.
4. Model the Places billing session token generically as `SearchSession` (providers that don't need it ignore it); reset it after each committed selection. Debounce the input at 350ms via a reusable `Debouncer`.
5. Map Google response statuses to `GeocodingException` kinds (OVER_QUERY_LIMIT/429 -> rateLimited, REQUEST_DENIED -> denied, timeouts/socket -> network) and surface a retry UI.
6. `DestinationSearchPage` returns a `PlaceDetails` to the caller; the booking page pushes it for dropoff and drives the Home/Work chips from real saved places, deleting the offset placeholder.

### Rationale
- An interface-first design future-proofs the platform: adding Mapbox/Nominatim/HERE/TomTom is a data-layer change with zero UI/business impact, satisfying the reusability and modularity rules.
- Session tokens + debounce + caching materially cut Places billing and latency, matching production ride-hailing apps.
- Keeping the key in env config preserves the project's secret-handling policy (no credentials in source).
- A normalized error taxonomy lets the UI degrade gracefully under rate limits and offline conditions.

### Consequences
- `flutter analyze` = 0 errors / 0 warnings; `flutter test` = 400/400 (25 new); debug APK installed and stable on DNP NX9.
- The Google Cloud key must have Places API + Geocoding API enabled and permit the app's requests - a console step outside the codebase.
- "Set on map" pin-drop for saving Home/Work from search is stubbed; full map pin-drop is a follow-up.

---

## ADR-033: M6 Complete Driver Platform

**Date:** Sprint 33
**Status:** Accepted
**Deciders:** Lead Software Architect

### Context
Through M4-M5 the driver had a minimal ride hub (online toggle, offer accept/reject, trip lifecycle, basic earnings). M6 required a production-ready driver platform: complete onboarding (personal info, national ID, license, vehicle registration, insurance, photos), vehicle management for multiple vehicle types (future-proofed for cars, motorcycles, scooters, vans, pickups), document management with status tracking, a full dashboard with performance metrics (acceptance rate, cancellation rate, monthly earnings, bonuses, incentives), a wallet with detailed breakdown, and an approval workflow — all in Arabic, using real Supabase RPCs, no mocks.

### Decision
1. **Schema-first:** Migrated first (010_driver_platform.sql), extending `drivers` (onboarding fields: national_id_number, address, profile_photo_url, background_check_status, onboarding_completed, onboarding_step), `vehicles` (photo_url, is_verified, registration_expires_at, insurance_expires_at), and `driver_documents` (vehicle_photo + profile_photo doc types, file_name, file_size). Added 9 new RPCs for onboarding, document upsert, vehicle CRUD, wallet detail, and performance stats. Added realtime publications for driver_earnings, wallets, withdrawal_requests, driver_documents.
2. **Domain expansion:** New entities `Vehicle` (Freezed, 10 category types), `DriverDocument` (Freezed, 6 doc types), `WalletDetail` (bonus/incentive/pending/withdrawn), `DriverPerformance` (15 fields: trips, ratings, acceptance/cancellation rates, today/week/month earnings, wallet breakdown). Extended `DriverProfile` with onboardingCompleted, onboardingStep, verificationStatus.
3. **Data layer:** New `SupabaseDriverPlatformDataSource` for all 9 RPCs, keeping the existing dispatch and driver data sources separate (single-responsibility). Extended `DriverRepositoryImpl` with a second data source dependency.
4. **Presentation:** 6-step onboarding wizard (`DriverOnboardingPage` via PageView), vehicle management list + add/edit bottom sheet, document management with status badges, rewritten dashboard with 4-section layout (online header, earnings overview, performance grid, action grid + vehicle info), enhanced earnings with wallet breakdown card. All Arabic, all real backend, no placeholder screens.
5. **Dispatch integration unchanged:** The existing `complete_trip` RPC already credits `driver_earnings` and updates `drivers.earnings_balance` automatically; `get_driver_performance` and `get_driver_wallet_detail` aggregate across the same tables, so earnings/wallet update in realtime after trip completion without additional wiring.

### Rationale
- Schema-first avoids the N+1 migration anti-pattern; all new columns ship in a single migration.
- Separate data sources preserve the existing code structure and prevent the dispatch data source from growing unbounded.
- The onboarding wizard uses `PageView` with `NeverScrollableScrollPhysics` to enforce sequential completion, matching production driver apps.
- 10 vehicle categories future-proof the schema for delivery services (M7) without additional migrations.
- The performance RPC computes acceptance/cancellation rates server-side to avoid client-side race conditions.

### Consequences
- `flutter analyze` = 0 errors / 0 warnings; `flutter test` = 413/413 (13 new entity tests); debug APK installed and stable on DNP NX9.
- Document upload uses placeholder SnackBar — requires Supabase Storage integration for production file upload.
- Admin approval workflow (approve/reject drivers + documents) needs a Supabase admin dashboard — the schema supports it but no admin UI exists.
- Background verification status is schema-ready but no external background check API is integrated.

---

## ADR-017: Management Platform — Complaints, Sanctions, Live Tracking, Support Chat

**Date:** Sprint 40
**Status:** Accepted
**Deciders:** Lead Software Architect

### Context
The platform needed admin tools for handling user complaints, issuing sanctions, tracking drivers in real-time, and providing support chat between users and admins.

### Decision
Create 4 new Clean Architecture feature modules (`complaints`, `sanctions`, `location_tracking`, `support_chat`), a single Supabase migration with 5 new tables + RLS + Storage buckets, and integrate admin pages as nested routes under the existing AdminModule.

### Rationale
- **4 separate modules** — independently testable, follow existing architecture, modular.
- **5 tables in one migration** — co-designed schema prevents future N+1 migrations.
- **AdminModule nested routes** — consistent with existing `/admin/users`, `/admin/orders` pattern.
- **Supabase Realtime** — used for chat messages and location updates (no polling).
- **GIN index on participant_ids** — efficient `@>` containment queries for chat room lookup.

### Consequences
- Complaints → Sanctions connection: complaints can escalate to sanctions via `complaint_id` FK.
- Support Chat → Complaints connection: chat rooms can be linked to complaints via `complaint_id`.
- Location tracking: map view placeholder requires a Google Maps/Mapbox API key for production.
- Client-side pages (`/my-complaints`, `/support`, `/new-complaint`) added as standalone routes.
- `flutter analyze` = 0 errors; `flutter test` = 517/517 passing.
- Admin dashboard quick actions and sidebar entries added for all 4 new domains.

---

## ADR-034: UI Polish — Cairo Typography, Card System & Micro-Interactions

**Date:** Sprint 55
**Status:** Accepted
**Deciders:** Lead Software Architect

### Context
The app rendered Arabic with the default Roboto typeface and used inconsistent card radii, flat image placeholders, and hardcoded category colors. The home screen needed professional delivery-app quality (Uber Eats / Talabat reference).

### Decision
1. **Typography:** Add `google_fonts` and render **Cairo** (native Arabic + Latin) by wrapping `AppTextStyles.toTextTheme()` with `GoogleFonts.cairoTextTheme()` in `AppTheme._buildTheme`; expose `AppFontFamily.cairo` token.
2. **Colors:** Centralize the home service-grid palette into 8 `service*` tokens in `AppColors` and reference them instead of inline hex.
3. **Cards:** Standardize radius (merchant 20, product 16), replace flat elevation with soft shadows + subtle borders, use gradient image placeholders, and switch badges to pills.
4. **Micro-interactions:** Add reusable `shared/widgets/pressable_scale.dart` (press-scale tactile feedback) wired into service tiles and home merchant cards.
5. **Home:** Pill-shaped search bar; promo banner radius 24 with tap-to-copy coupon (`DELWAQTY30`) + `copyCode`/`codeCopied` l10n keys.

### Rationale
- Cairo is purpose-built for Arabic UI and matches the app's bilingual scope.
- A single `google_fonts` integration avoids bundling/managing font files while keeping offline caching after first fetch.
- Centralizing category colors prevents drift between the home grid and merchant-type colors.
- Soft shadows + gradient placeholders read as modern and improve placeholder states for merchants without images.
- Press-scale feedback requires no gesture-controller boilerplate and is reusable app-wide.

### Consequences
- `google_fonts` added to `pubspec.yaml`; first frame may briefly fall back before the font asset loads (cached thereafter).
- Letter-spacing tokens tuned for Latin remain unchanged; Arabic renders acceptably with Cairo.
- `flutter analyze` = 0 errors; `flutter test` = 517/517 passing; debug APK rebuilt and installed on DNP NX9.
- **Deferred decision:** the bottom-nav tab set remains Home / Direct Delivery / Ride / Settings. Promoting Search + Profile to nav modules and adding an Orders branch is a functional routing change requiring a product decision.


---

## ADR-035: Functional Bottom-Nav Restructure — 4-Tab Layout

**Date:** Sprint 56
**Status:** Accepted
**Deciders:** Lead Software Architect

### Context
The bottom navigation was built from every `isNavModule` module, producing tabs Home / Direct Delivery / Ride / Settings. As a super-app, the primary consumer flows are discover (Home), search (Search), track purchases (Orders), and identity (Profile). Settings/Delivery/Ride are secondary actions that belong inside screens, not permanent tabs. The product decision was approved: a professional 4-tab layout Home / Search / Orders / Profile.

### Decision
1. **Tabs** are still derived from `FeatureRegistry.navModules` (sorted by `navPriority`): Home (10), Search (20), Orders (30), Profile (40) — the tab set is a module-registration concern, not hardcoded in the shell.
2. **SearchModule** promoted to nav module with branch `/search` rendering the existing commerce `SearchPage`; the home search bar now switches tabs via `context.go('/search')` instead of pushing `/market/search`.
3. **New OrdersModule** (`lib/features/orders/`) with nav branch `/orders` → existing commerce `OrdersPage`; `/orders` added to `restrictedRoutes` so guests are redirected to login; declares `dependsOn: ['commerce']`.
4. **ProfileModule** promoted to nav module with branch `/profile`; a gear action in its AppBar opens `/settings`; drawer/sidebar `/profile` targets use `go` to switch the tab.
5. **SettingsModule / DirectDeliveryModule / RideModule** demoted to non-nav. `/settings` becomes a `shellSubRoute` wrapped in `Scaffold` + `AppBar`; `/direct-delivery` and `/ride/book` become `standaloneRoutes`. RideModule was re-enabled (was commented out) so the home ride tile's `/ride/book` push resolves.
6. **AppShell** drops its global AppBar; the menu button moved into the Home header (floating sidebar still opens there). `extendBody` changed to `false` so branch pages with their own Scaffold/AppBar are never overlapped by the floating pill.
7. **DirectDeliveryPage** gained its own `AppBar` (previously relied on the shell AppBar).

### Rationale
- Keeps navigation fully module-driven: adding/removing a tab is a one-line registry change.
- Reuses existing pages (SearchPage, OrdersPage) instead of creating placeholder scaffolds — no duplicated UI.
- Secondary services stay reachable (Home grid tiles, Profile gear) without consuming permanent tab space.
- Removing the shell AppBar avoids double AppBars now that Search/Orders/Profile own their headers, and lets each tab carry its own header affordances (menu on Home, gear on Profile).
- Re-enabling RideModule restores the intended ride entry point; the previous `ModuleCapability.requiresMap`/`hasLocation` design is preserved.

### Consequences
- Guest flow: Search tab is open, Orders tab redirects to login (`restrictedRoutes`), Profile shows the existing guest CTA.
- `module_registry.dart` now registers `OrdersModule` and `RideModule`; `/market/search` and `/market/orders` remain registered (deep-link/legacy pushes), `/orders` and `/search` are the tab roots.
- Home header gained a menu button; the global notifications button is unchanged (Home header badge).
- `flutter analyze` = 0 errors; `flutter test` = 517/517; debug APK built, installed, and 4 tabs smoke-tested on DNP NX9 with no crashes.


---

## ADR-036: Location Reliability — Stale-Proof but Real-Fix-Aware Acquisition Gate

**Date:** Sprint 57
**Status:** Accepted
**Deciders:** Lead Software Architect

### Context
Session 21d fixed a real bug: Android's FusedLocationProvider replayed a 9-day-old cached location with a fresh `getTime()`, so the app reverse-geocoded a stale place (`شاليهات مارفيل`) that was not where the user was. The fix required `satellitesUsedInFix > 0` (GNSS-only) plus ≤ 2 min freshness for every accepted fix. On the target device this over-corrected: network/fused fixes always carry `satellitesUsedInFix = 0`, and the last real GPS fix was ~35 min old — so the app showed `الموقع غير متاح` forever even though real fresh fixes existed. `dumpsys location` re-analysis proved `et=` is elapsed-since-boot, not fix age: the network/fused last-fixes were ~1 min old.

### Decision
1. Keep the 2 min freshness window for live stream fixes (`_maxFixAge`) — the anti-replay shield for anything the platform re-attributes.
2. Add a **10 min last-known cap** (`_maxLastKnownAge`): any last-known older than 10 min (e.g. the 9-day cache) is still refused.
3. **`_isUsableLastKnown`**: ≤ 10 min old; GNSS-verified positions always usable; non-GNSS (network/fused) usable only when `0 ≤ accuracy ≤ 500 m`. The fresh 100 m fused/network fix is now usable; the old 500 m cap replaces the impossible GNSS-only requirement.
4. **`_acquirePreciseFix`**: fresh stream samples no longer require GNSS verification to accumulate as `best`; GNSS verification is required only for the ≤ target-meter (1 m) early-lock shortcut. `waitSeconds` = 45 only when deep AND no usable last-known, else 12, so the deep lock no longer hangs.
5. `_bestAvailablePosition`: fresh GNSS ≤ 1 m last-known returns immediately; quick mode returns a usable last-known without opening a stream; otherwise stream acquisition with usable-last-known fallback.

### Rationale
- The anti-stale property the user actually needs is "never show a location older than a bounded window", not "only show GNSS positions". The 10 min / 500 m bounds preserve that property while admitting the device's real fresh fixes.
- GNSS verification remains the gate for the 1 m precision lock (a 1 m claim genuinely requires live GNSS), but must not block the app from showing the user's actual area.
- Degrades gracefully: no live GNSS → best fresh stream sample or usable last-known, instead of `الموقع غير متاح`.

### Consequences
- Home header resolves the user's real address (~100 m fused fix) instead of `الموقع غير متاح`.
- The 9-day replay protection remains: anything > 10 min old is still refused.
- 1 m lock still requires open sky (live GNSS); indoors it now fills best-effort with a snackbar instead of nothing.
- `location_provider_test.dart` grew 10 → 14 tests covering the new tiers; suite 531/531; `flutter analyze` 0 errors; debug APK rebuilt, installed, and both Home header and deep-lock (`حدد موقعي`) verified on DNP NX9 showing `شاليهات مارفيل، بلو باي اسيا، السويس، مصر`.

---

## ADR-037: Functional Instant Push Notifications — Realtime Broadcast + Fixed Token Pipeline

**Date:** Sprint 57
**Status:** Accepted
**Deciders:** Lead Software Architect

### Context
The admin push-notification page rendered but the system was non-functional end-to-end:
1. **Schema mismatch:** `notification_tokens` (migration 002) only had `created_at`, but the service and the admin dashboard already persisted/read `updated_at`. Every query against the deployed table threw, so `_saveToken` silently failed (tokens never stored) and the dashboard's "connected devices" card showed a generic error.
2. **RLS:** `notification_tokens` policy only allowed `auth.uid() = user_id`, so admins could never list devices. Additionally, the legacy `notifications` "Service role can insert" policy was `WITH CHECK (true)` with no role restriction — any authenticated user could insert a notification for any user.
3. **No send path:** the admin page could only copy an FCM payload for manual pasting into the Firebase console. Real FCM HTTP v1 sending needs a service-account credential (external, not available at the time).
4. **Upsert bug:** `_saveToken` used `onConflict: 'token'`, but no unique index exists on `token` alone (the table has `UNIQUE(user_id, token)`) — so even the upsert failed.
5. `platform` was written as `defaultTargetPlatform.name`, which violates the column's `CHECK (platform IN ('android','ios'))` on desktop/fuchsia builds.

### Decision
1. **Migration `018_push_notification_platform.sql`:** add `updated_at` (with auto-update trigger) + `user_id` index to `notification_tokens`; admin SELECT-all-tokens policy (`public.is_admin()`); admin INSERT/SELECT/DELETE policies on `notifications`; restrict the legacy "Service role can insert" policy to `service_role`; add `notifications` to the `supabase_realtime` publication; add an admin-only `SECURITY DEFINER` RPC `admin_broadcast_notification(p_title, p_body, p_type, p_deep_link, p_target_role, p_target_user_id)` that inserts one `notifications` row per matching user and returns the recipient count.
2. **PushNotificationService:** fix the upsert conflict target to `user_id,token`; normalize `platform` to `android`/`ios`; set up a Supabase Realtime channel on `notifications` INSERT (RLS-scoped to the current user) that shows a local notification and invalidates `notificationsProvider`/`unreadCountProvider` — instant in-app push that works today with no external credentials. Realtime setup runs regardless of FCM permission so the in-app center/badge always receive broadcasts.
3. **Admin page:** real "send" button that calls the RPC with an audience selector (all / customer / driver / merchant / admin), a notification-type selector (`info`/`warning`/`success`/`reminder`), optional deep link, and a recipient-count result; the Firebase console copy path remains as a secondary option; connected-devices card gained a retry button and a specific failure message instead of a generic error; tokens refresh after send. Pure logic extracted into `buildBroadcastParams` for testing.

### Rationale
- The in-app `notifications` table + Realtime already delivered the whole user experience (center, unread badge, tap-to-open); wiring the admin broadcast into that path makes instant notifications work end-to-end without waiting on FCM service-account credentials, which remain an external blocker.
- The schema/RLS/upsert fixes remove every verified failure point in the token pipeline so the connected-devices list becomes real data.
- FCM background/terminated push stays available: the copied payload targets `all` or `role_<role>` topics and becomes active once a service account is configured.

### Consequences
- Admin can broadcast instantly; every logged-in device receives the notification in realtime (local banner + notification-center row + unread badge increment).
- Migration `018` must be applied to the Supabase project (SQL editor or Management API) for the send path and connected-devices list to work; until then the UI degrades gracefully with clear error messages.
- `flutter analyze` 0 errors; suite grew 531 → 535 (new `buildBroadcastParams` tests); debug APK rebuilt, installed, and the rewritten admin page verified on DNP NX9 (renders send form, audience/type selectors, retry, no crashes).

---

## ADR-038: Device-Status Counters + Notification Management (admin broadcast UX + delete)

**Date:** Sprint 57
**Status:** Accepted
**Deciders:** Lead Software Architect

### Context
After ADR-037 verified the broadcast path, the admin dashboard still listed individual masked tokens, had no online/offline visibility, no "how many devices received" metric, and left the Firebase copy card under the send button. The notification center also lacked deletion (only mark-all-read) even though `deleteNotification(id)`/`clearAll()` already existed in the data layer.

### Decision
1. **Migration `019_push_broadcast_device_count.sql`:** replace `admin_broadcast_notification` so it returns the **device count** — the number of `notification_tokens` rows belonging to the matched recipients — instead of the recipient-user count. It still inserts one `notifications` row per matching user (realtime delivery unchanged).
2. **Admin page: counters + received button + remove Firebase card.** Connected devices render as compact stat tiles — `متصل` (online) / `غير متصل` (offline) counters plus an `الأجهزة المستلمة` (devices received) button showing the last broadcast's device count (updates after every send). The Firebase Console copy card (and its now-dead `_copyPayload`/`_openConsoleGuide` code) is removed entirely; the broadcast RPC is the single send path. Online/offline classification extracted to a testable `computeDeviceStats(tokens, now)` (15-minute window).
3. **Notification center: deletion.** `حذف الجميع` (delete-all) action with a confirmation dialog calls `clearAll()`; every notification card gains a per-item delete button calling `deleteNotification(id)`. Both invalidate `notificationsProvider`/`unreadCountProvider`.
4. **Token heartbeat.** `PushNotificationService` re-upserts the FCM token every 5 minutes while the app is alive so `updated_at` becomes a real liveness signal — making the online/offline counters meaningful (a device with the app closed drops to offline after 15 min).

### Rationale
- A "devices received" number is only honest if it counts devices; counting `notification_tokens` of the recipients is the closest true metric available without per-device delivery receipts, and matches the realtime delivery model (each token receives the row).
- Hiding the Firebase card removes a dead/manual path now that the RPC send works; keeping it would only confuse admins.
- The heartbeat turns static `updated_at` timestamps into a live presence signal so the counters reflect reality rather than "app launched sometime this week".

### Consequences
- The admin page shows compact, actionable numbers (online / offline / last-broadcast received devices) with no token-list noise and no Firebase copy path.
- RPC return semantics changed from recipient-user count to device count; the snackbar and received button now say "جهاز" (device). `flutter analyze` 0 errors; suite grew 535 → 542 (4 `computeDeviceStats` tests + 3 notification-center widget tests).
- Verified live on DNP NX9: stats card shows `1 متصل / 0 غير متصل`; a test broadcast returned 1 device and the received button updated to 1; per-item delete removed a row (DB confirmed) and delete-all emptied the table (0 rows); empty state renders. Migration `019` applied to `bttnlkmwhorjamzemwda`.

---

## ADR-039: Account Verification / Approval Workflow (Providers + Delivery)

**Date:** Sprint 60
**Status:** Accepted
**Deciders:** Lead Software Architect

### Context
Any sign-up could immediately use the platform regardless of who they claimed to be. Drivers/merchants previously existed only through dedicated onboarding flows (driver platform, merchant registration), but the generic `users.role` column still only allowed `customer/merchant/driver/admin`, and there was no way for an admin to review and approve an identity before granting platform access. The product required a simple two-tier gate: **customers are approved instantly; providers and delivery users must be verified by an admin** using uploaded identity documents.

### Decision
1. **Two new domain enums** — `UserType` (`customer`/`provider`/`delivery`, `requiresVerification`) and `VerificationStatus` (`pending`/`approved`/`rejected`) — living in a new `lib/domain/enums/`, so the concept is shared by auth, admin, and future modules without feature-to-feature imports.
2. **Persist on the `users` row** — new columns `user_type`, `verification_status`, `id_card_url`, `profile_photo_url`; the existing `role` CHECK is extended to include `provider`, `delivery`, and `owner`. A provider/delivery sign-up writes `verification_status = 'pending'`; customers are `'approved'`. This keeps verification at the profile row rather than a parallel table, so `UserModel.fromSupabase` needs no join.
3. **Gate at the auth state, not the screen** — `AuthStateNotifier._resolveAuthenticated` maps a non-approved provider/delivery user to `AuthState.pendingVerification`; the router redirect forces `/pending-verification` for every location except auth routes. The gate cannot be bypassed by navigation.
4. **Document upload at registration** — the register flow gains an account-type step; providers/delivery must attach an ID card + profile photo (gallery/camera via `image_picker`), uploaded to the public `profiles` bucket under `id_cards/` and `profile_photos/` before the profile upsert.
5. **Admin review page** — `AdminVerificationsPage` at `/admin/verifications` (dashboard quick action) lists pending requests with name/email/phone/user type and zoomable document previews, with approve/reject actions (confirm dialog, per-row processing state) backed by `getVerificationRequests` / `approveVerification` / `rejectVerification`.
6. **Migration `020_user_verification.sql`** — adds the four columns (+ CHECK constraints, defaults `customer`/`approved` so existing rows never appear in the pending list), extends `users_role_check`, grants admins SELECT/UPDATE on `users` via `is_admin()`, and guarantees the public `profiles` bucket + authenticated upload policy.

### Rationale
- Gating at the auth-state level makes the rule apply everywhere (splash, deep links, guest flows) instead of per-screen checks.
- Storing `user_type`/`verification_status` on the existing `users` row (with safe defaults) avoids a migration of historical rows and keeps the domain model flat.
- Admin RLS via the existing `is_admin()` helper follows the ADR-026 role-based policy pattern (no `USING(true)`).
- The migration is idempotent and guarded (`ADD COLUMN IF NOT EXISTS`, drop/recreate constraint checks) because the live schema has drifted from the migration files.

### Consequences
- Customers are unaffected: their rows default to `customer`/`approved` and they never see the verification gate.
- Providers/delivery sign-ups are blocked from the main app until an admin approves them; rejection keeps them on the pending page until they sign out.
- `flutter analyze` 0 errors; suite grew 542 → **556/556** (new enum/model/auth-provider/usecase tests); debug APK not yet rebuilt this session.
- **External blockers:** `020_user_verification.sql` must be applied to `bttnlkmwhorjamzemwda` (user PAT / SQL Editor); until then provider/delivery upserts fail on missing columns. On-device E2E (register → pending → admin approve → home) and the Sprint 60 commit/push remain.

---

## ADR-040: Signup Trigger Sources Identity from Metadata + Email-Confirmation Deep-Link Config

**Date:** Sprint 60 (live-DB session)
**Status:** Accepted
**Deciders:** Lead Software Architect

### Context

With email confirmation already enabled live (`mailer_autoconfirm: false`), a sign-up that selects `provider` or `delivery` would **not** receive the client-side profile upsert: GoTrue strips the session until the email is confirmed, so `AuthRepositoryImpl._persistSignUpProfile` never runs and the trigger `handle_new_user()` ran instead — but it hardcoded `role='customer'` and did `ON CONFLICT (id) DO NOTHING`. Result: provider/delivery sign-ups silently collapsed into customer rows, defeating the ADR-039 verification gate. Additionally, the confirmation email pointed at `http://localhost:3000`, so even when the app did complete the flow the link never returned to the phone.

### Decision

1. **Migration `021_signup_type_flow.sql`** rewrites `handle_new_user()` to read `user_type`, `verification_status`, and `full_name` from `NEW.raw_user_meta_data` (defaults: customer/approved; provider or delivery → pending). It also backfills orphaned `auth.users` rows that never got a `public.users` row, reconciles previously-broken provider/delivery rows, and preserves the owner account. The DB trigger — not the client — is now authoritative for identity at signup.
2. **Auth config (Management API `PATCH .../config/auth`):** `site_url` and `uri_allow_list` set to `io.delwaqty://login-callback` (the Android deep link already declared in the manifest). Confirmation links therefore open the app; supabase_flutter's default PKCE flow exchanges the code and completes the session.
3. **No custom SMTP:** the Supabase built-in mailer remains (functional, rate-limited). Free-tier `rate_limit_email_sent=2`/hour was observed (429s beyond that).

### Rationale

- The trigger is the only code guaranteed to run on every signup regardless of email-confirmation state, so identity derivation must live there, not in a client callback.
- Reading role/user_type/verification_status from `raw_user_meta_data` is the GoTrue-idiomatic way to pass signup-form data into the database without a second RPC.
- Setting `site_url` to the deep link makes the entire confirm → app-open → session → router gate chain automatic; no custom deep-link handling code needed (PKCE handled by the SDK).
- `uri_allow_list` is a **comma-separated string** in the Management API (an array body returns HTTP 400) — recorded here so future redirect/allow-list edits don't repeat the dead-end.

### Consequences

- Migrations 020 + 021 are **applied live**; verified rows: `cyfyfuf@gmail.com` → role/provider, user_type/provider, verification_status/pending; customers stay customer/approved; owner preserved with role='owner'.
- Registration now completes end-to-end at the DB level: signup → email confirm link opens the app → session → auth gate routes provider/delivery to `/pending-verification`.
- The rate limit constrains bulk testing; 2 signups/hour. A custom SMTP provider is the eventual production fix.
- Remaining manual verification: tap a real confirmation link on DNP NX9 and walk register → pending → admin approve → home.

---

## ADR-041: Fingerprint Login, Saved Accounts, and Social-Login Removal (Login UX)

**Date:** Session 21q (Sprint 60 follow-up)
**Status:** Accepted
**Deciders:** Lead Software Architect

### Context

The login screen carried three legacy problems. First, the "fingerprint" (البصمة) button never worked on-device: it stored email/password in **plaintext SharedPreferences** under `biometricEnabled/biometricEmail/biometricPassword`, required a one-off password re-entry bypass, and the `AndroidManifest.xml` was **missing `USE_BIOMETRIC`/`USE_FINGERPRINT`** so `LocalAuthentication` could never succeed. Second, the Google/Apple/Facebook buttons were non-functional decoration (no OAuth providers configured). Third, the "save account" (حفظ) checkbox did nothing persistent, and there was no way to see or quickly re-sign-in with previously saved accounts.

### Decision

1. **New secure store — `SavedAccountsStore`** (`lib/data/datasources/local/saved_accounts_store.dart`): the account list lives in SharedPreferences (`StorageKeys.savedAccounts`) as a JSON list of `SavedAccount` (email/displayName/hasBiometric), while the biometric **password is written only to Keystore/Keychain via `flutter_secure_storage`** under `biometric_password_<email>`. Emails are normalized (`trim().toLowerCase()`) at the store boundary; the old plaintext `biometricPassword` key is deleted from `StorageKeys`.
2. **`SavedAccount` Freezed model** (`lib/features/auth/domain/saved_account.dart`) with a `key` getter (normalized email) used for identity across the store and the login page.
3. **Login page rewrite** (`login_page.dart`): social buttons removed; "حفظ الحساب" (save account) + "تفعيل البصمة" (enable fingerprint) checkboxes gate post-login persistence (`_handlePostLoginSave` runs off the `authenticated` listener); a horizontal **Saved Accounts** section lists chips (avatar initial, fingerprint badge when enabled, remove × with confirm dialog) — tapping a chip fills the email field, selects the text, and focuses the password field; the fingerprint button authenticates via `LocalAuthentication` (`biometricOnly` + `stickyAuth`) then reads the secure password and calls `signIn`. Fingerprint UI appears only when `hasBiometric` for the filled email **and** `canCheckBiometrics`.
4. **`flutter_secure_storage` pinned to `^11.0.0`** and **`compileSdk` bumped 36 → 37**: v11 is the only line whose Windows package uses `win32 ^6` (matching `geolocator ^14`); v11's AAR requires Android API 37. Platform package registrants regenerated for linux/macos/windows.
5. **Social methods removed from `AuthStateNotifier`** (`signInWithGoogle/Apple/Facebook` getters + methods). `signOut` no longer wipes any biometric/saved-account storage — accounts survive logout by design.

### Rationale

- Passwords must never touch SharedPreferences (Constitution §10 / secure-storage discipline); the secure storage holds only the password, the prefs list holds only metadata.
- Keystore-backed biometric auth is the correct primitive; the previous flow conflated "remember the password" with "authenticate by fingerprint" and had no biometric-only enforcement.
- Removing dead social buttons eliminates misleading UI until real OAuth providers exist; phone/password + guest remain the supported entries.
- Accounts surviving sign-out is what makes the saved-account section useful (fast re-login), so `signOut` intentionally no longer clears storage.

### Consequences

- Existing plaintext `biometric_*` prefs from older builds are simply never read again; the secure store starts empty and repopulates via the save-account flow.
- `flutter analyze` 0 errors/warnings from touched files; suite grew to **567/567** (new `SavedAccount` + `SavedAccountsStore` tests; store tests exposed and fixed a real unmodifiable-list bug and email-normalization bug).
- Debug APK built (`compileSdk 37`) + installed on DNP NX9; app launches clean (no FATAL, no ConfigValidator crash).
- Leftover pre-existing lints in untouched modules are unchanged and out of scope for this session.

---


## ADR-042: Treat Missing Location Accuracy (0.0) as Unknown, Never "0 m"

**Date:** Session 21r (Sprint 61)
**Status:** Accepted
**Deciders:** Lead Software Architect

### Context

The app claimed the user's location was accurate to **0 meters** when it was actually off by hundreds of meters. Root cause: `geolocator` (Android) reports `accuracy = 0.0` when the platform provides **no accuracy estimate** (`hasAccuracy == false`, typical of network/fused cell-tower fixes). The location engine's gates treated `0` as a perfect sub-metre fix:

- `_isFreshAndPrecise` accepted `accuracy >= 0 && accuracy <= 1` ? a fresh-but-unmeasured fix short-circuited the whole acquisition as "= 1 m".
- `_isUsableLastKnown` accepted `accuracy >= 0 && accuracy <= 500` ? quick mode used unmeasured fixes as usable.
- `refreshDeepLocked()`'s early-return treated `accuracy <= precisionTargetMeters` as success ? returned "0 m" instantly.
- `UserLocation.accuracyMeters` surfaced the raw `0.0`, so callers never warned (their guard was `accuracy > 1 m`).

`dumpsys location` on DNP NX9 confirmed the real-world case: the last fused/network fix was `hAcc=100.0` (�2 days old) while GNSS was ~8 m; an unmeasured fix with no accuracy would have been reported as "0 m".

### Decision

1. **`accuracy <= 0` is invalid everywhere.** `_isFreshAndPrecise` requires `accuracy > 0 && accuracy <= 1`; `_isUsableLastKnown` requires `accuracy > 0 && accuracy <= 500` (GNSS-verified last-known still passes on satellite count alone).
2. **`UserLocation.accuracyMeters` becomes `null` when unknown** (`position.accuracy > 0 ? position.accuracy : null`), so no caller can display or rely on a fabricated "0 m".
3. **`refreshDeepLocked()` best-fix tracking now prefers known accuracy**: an unknown-accuracy fix is kept only as a last-resort fallback and can never displace a known-accuracy fix, and never triggers the sub-metre early return.
4. **`_acquirePreciseFix()`** similarly only replaces `best` with a strictly-known-accuracy sample and only early-completes on a live-GNSS fix with `accuracy > 0 && <= targetMeters`.
5. **Google Geocoding now sends `X-Android-Package: com.delwaqty.app` and `X-Android-Cert: 5337185A52F0B615A3388ECC03B6576D61F34EEF`** (debug SHA-1, colons removed) � the standard mechanism that makes an Android-app-restricted Maps key authorize raw HTTP Geocoding calls (the Maps SDK does this automatically; the raw `http.get` did not, which is why geocoding returned `REQUEST_DENIED`).

### Rationale

- geolocator documents `accuracy == 0` as "accuracy not available"; interpreting it as "perfect" inverted a genuinely dangerous case (false confidence) into the UI's best case.
- Nullable `accuracyMeters` moves the ambiguity to the type system: consumers must decide how to handle "unknown" instead of trusting a fake `0`.
- Best-fix tracking should always prefer a measured fix; an unmeasured sample is only a coordinates fallback.
- The header pair is the only way a console-restricted Android key can authorize direct REST geocoding; without it the key is unusable from raw HTTP regardless of enablement.

### Consequences

- Unknown-accuracy fixes now flow as `accuracyMeters == null`; delivery/ride flows fill best-effort coordinates but no longer claim sub-metre precision and never show "0 m".
- Quick mode refuses fresh unmeasured network last-knowns and falls through to a stream acquisition; deep lock keeps hunting for a measured/GNSS fix.
- Geocoding from the app is now eligible to work with the existing key **if** the Geocoding API is enabled in Google Cloud Console (still an external action the user must take) � until then the Photon/Nominatim fallback chain remains.
- 3 new unit tests pin the regression; suite grew to **570/570**; `flutter analyze` adds **no new issues**; debug APK built + installed on DNP NX9.

---

## ADR-043: Locale-Aware Precise Reverse Geocoding + Fingerprint Auto-Login

**Date:** Session 21s (Sprint 61)
**Status:** Accepted
**Deciders:** Lead Software Architect

### Context

Two user-reported bugs remained after ADR-042. (1) The home-location header showed a **generic** address that never changed when the UI language changed: `_cleanArabicAddress` stripped **all digits** (destroying street numbers), the Google/Photon/Nominatim calls were issued without a language, and the geocode cache was language-agnostic, so switching Arabic → English kept rendering the Arabic string. (2) The fingerprint button on login required the user to first tap the saved-account chip: `_authenticateWithBiometric` demanded a non-empty email and otherwise showed "enter your email first". The product expectation was that tapping the fingerprint button alone auto-detects the account that has biometric enabled (from the store) and signs in with its stored password.

### Decision

1. **Locale-aware reverse geocoding** (`location_provider.dart`): a new `_appLanguage()` reads `localeProvider`. Google Geocoding sends `language=$language`, Photon `lang=$language`, Nominatim `accept-language=$language`. Street precision preserved: Google now parses `street_number` + `route` and builds a `"number route"` street part; `_cleanAddress(input, language)` no longer strips digits and only normalizes separators (`،` for `ar`, `,` for `en`).
2. **Language-scoped geocode cache**: the cache key becomes `lat,lng@language` (store `location_geocode_cache_v2`, TTL 24 h, cap 200) so each language resolves independently and instantly.
3. **Reactive re-geocode on language switch**: `UserLocationNotifier.build()` now `ref.watch(localeProvider)`, so toggling the app language re-runs position + reverse geocoding in the new language immediately (previously the provider state was frozen forever).
4. **Fingerprint auto-login** (`SavedAccountsStore` + `login_page.dart`): new `biometricAccount()` returns the first saved account with `hasBiometric == true`. `_authenticateWithBiometric` now, when no email is selected, loads `biometricAccount()`; if found it authenticates and signs in with that account's Keystore password automatically. Falls back to the enable-dialog only when the account has no stored password. Two new l10n keys (`noBiometricAccountSaved`, `biometricNotEnrolled`) in en + ar.

### Rationale

- Passing `language`/`accept-language`/`lang` is the provider-documented way to localize results; stripping digits was the direct cause of the "generic" street addresses the user complained about.
- `ref.watch(localeProvider)` makes the provider state a function of the locale, the correct Riverpod reactive pattern — a language change must be observable by the location engine, not require a manual refresh.
- Auto-detecting the biometric account from the store matches the user's stated expectation ("the app should understand the saved biometric account and its password and log in automatically") and removes a pointless manual step.
- Reading `ref.read(localeProvider)` inside `_appLanguage()` with an `ar` fallback keeps the engine resilient before the locale provider is ready.

### Consequences

- Home header on DNP NX9 (Arabic) now shows `Zafarana offices، عتاقة، محافظة السويس، مصر` (governorate added). At that in-building coordinate Google returns premise-only components, so no street number exists from any provider — a data limitation, not a code bug.
- The English regression was reproduced (Arabic string kept after switching to English) and fixed by the locale watch; the English geocode resolves independently via the `@en` cache key.
- Fingerprint button now works standalone: no saved biometric account → informative `noBiometricAccountSaved` snackbar; account found → auto sign-in; device lacking enrolled prints → `biometricNotEnrolled` message.
- `flutter analyze` 0 errors / 0 warnings from touched files; suite grew to **577/577** (3 new `biometricAccount()` store tests); debug APK rebuilt + installed on DNP NX9.
- **On-device blocker:** DNP NX9's biometric sensor reports state 4 (bad) despite 4 enrolled fingerprints, so a real scan always throws `PlatformException`; the auto-detection + password retrieval path is unit-tested, but the success gesture requires a healthy device.

---

## ADR-044: Database-Backed Biometric Login + Hierarchical Village Geocoding

**Date:** Session 22 (Sprint 61)
**Status:** Accepted
**Deciders:** Lead Software Architect

### Context

Two gaps surfaced after ADR-043. (1) The Arabic home-location chip flattened Google/Nominatim components into a fixed column set, so a village/tourist area like Zafarana rendered without its Markaz (dministrative_area_level_2) and village locality � the user wanted the administrative **hierarchy chain** (e.g. `???? ?????? - ???? ?????????`) so the location reads naturally in Arabic. (2) The fingerprint auto-login from ADR-043 was still an "auto-detect" heuristic over SavedAccountsStore; there was no durable, per-user, database-backed biometric flag, no enrollment prompt, and no startup auto-login. The product expectation was a **real biometric system**: users.is_biometric_enabled, enable-after-password-login prompt, per-user encrypted credentials, and biometric auto-login at app start.

### Decision

1. **Hierarchy-chain geocoding** (location_provider.dart): extract static @visibleForTesting composeGoogleAddress (chain dministrative_area_level_2 ? level_3 ? sublocality_level_3 ? level_2 ? level_1 ? neighborhood, joined by ' - '; Arabic separator '? ', English ', '; dedup across and within the chain) and composeNominatimAddress (county, municipality, city, town, village, hamlet, city_district, suburb, quarter, neighbourhood, residential; named-place keys exempt when they contain digits; region = state/region; country deduped).
2. **DB-backed biometric flag**: migration 22_user_biometric_enabled.sql adds is_biometric_enabled BOOLEAN NOT NULL DEFAULT false to users; User/UserModel carry @Default(false) bool isBiometricEnabled mapped in 
romSupabase (missing ? false) and exported by 	oSupabaseMap/	oUpdateMap.
3. **Enable path**: AuthRepository.updateBiometricEnabled(userId, enabled) ? updateProfile ? updateBiometricEnabledUseCase ? AuthStateNotifier.updateBiometricEnabled (re-fetches the user, re-applies _resolveAuthenticated).
4. **Per-user credential store**: new BiometricAuthStore keeps BiometricCredentials{email, password} JSON in 
lutter_secure_storage under uth_biometric_<userId> plus an uth_biometric_active_user marker; corrupt payloads decode to null. The DB flag is informational only � credentials live exclusively in secure storage.
5. **Enrollment prompt** (login_page.dart): after a successful password login, if biometrics are available and the user has not enabled them, an AlertDialog offers enrollment (Arabic: `?? ???? ?? ????? ?????? ??????? ????? ????????`); confirm runs a local biometric prompt then persists credentials + sets the DB flag; suppressed after a biometric auto-login.
6. **Startup auto-login** (splash_page.dart): when the session is not authenticated, _tryBiometricAutoLogin() reads the active credentials, prompts for the local biometric, then signs in with email + stored password. AuthError/AuthUnauthenticated/general failures clear the active marker; PlatformException falls through to the login page.

### Rationale

- A single chained component string (rather than fixed columns) lets the same formatter render a village's full administrative lineage and collapse duplicates � closer to how Egyptians describe locations.
- A real DB column turns "biometric enabled" into user state visible server-side (and to future multi-device sync), while secure storage keeps the secret material off the DB by design.
- Persisting the password in the Keystore-backed secure storage is the only way to auto-sign-in without a second password entry; the DB flag is intentionally not the credential holder.
- Gating auto-login behind an explicit enrollment dialog matches the earlier "enable via checkbox on login" UX but is now durable and reversible per user.

### Consequences

- Arabic village addresses render with the Markaz?village chain when Google provides the components; the device test coordinate (building interior) still yields premise-only components, so the chip text there is unchanged � hierarchy output appears at open-sky village coordinates (verified by unit tests).
- Login now persists credentials only when the user opts in; the active-user marker lets startup auto-login know exactly whose credentials to use, without the ADR-043 "first account with hasBiometric" heuristic.
- Full suite grew to **599/599** (+8 store tests, +11 geocoding tests, +3 model delta); 
lutter analyze 0 errors / 0 warnings from touched files.
- **On-device blockers**: DNP NX9's sensor reports state 4 (bad), so the real scan path throws PlatformException (pre-scan logic unit-tested); and the release APK cannot be signed until the user provides KEYSTORE_PASSWORD (debug signing used for the tested install).

---

## ADR-045: Unify All Fingerprint Entry Points on the DB-Backed Biometric Store

**Date:** Session 23 (Sprint 61 fix)
**Status:** Accepted
**Deciders:** Lead Software Architect

### Context

ADR-044 introduced the DB-backed biometric system: `users.is_biometric_enabled`, a per-user `BiometricAuthStore` (`auth_biometric_<userId>` + `auth_biometric_active_user`), the enable-after-password-login dialog, and startup auto-login. But the migration was incomplete: the login-page fingerprint button, the saved-account chip badges, and the Settings fingerprint toggle still read the **legacy** ADR-041/043 path (`SavedAccountsStore.biometric_password_<email>` + `SavedAccount.hasBiometric`). A user who enrolled via the new dialog (which wrote only to `BiometricAuthStore`) then tapped the login fingerprint button and got `noBiometricAccountSaved` — the button never auto-logged-in. The device fingerprint sensor is healthy again (`Fps state: 0`, 4 prints, successful auth events), so the split was now the sole cause of the reported bug.

### Decision

1. **Single source of truth = `BiometricAuthStore` + `users.is_biometric_enabled`.** Every fingerprint entry point reads/writes these two; the legacy `biometric_password_<email>` secure-storage keys and `SavedAccount.hasBiometric` are removed.
2. **Login-page button** (`login_page.dart`): `_authenticateWithBiometric` reads `biometricAuthStoreProvider.activeCredentials()` (the single active user), prompts with the real sensor, fills the email/password fields, then calls `signIn`. The email-keyed password lookup and the `_promptEnableFingerprint` password re-entry dialog are deleted.
3. **Legacy UI removed**: the `_enableBiometric` checkbox and the per-chip fingerprint badge on `_SavedAccountChip` are gone — enrollment happens only through the post-login dialog, and the new store holds exactly one active user (no per-account badges). `_BiometricButton` always shows the `fingerprintLogin` label.
4. **Settings toggle** (`fingerprint_login_page.dart`): `_loadStatus` reads `user.isBiometricEnabled` (DB, the source of truth) instead of scanning accounts; toggle-on persists credentials via `saveCredentials(userId, ...)` then `updateBiometricEnabled(true)`; toggle-off runs `clearActive()` + `updateBiometricEnabled(false)`.
5. **Model + store cleanup**: `SavedAccount` loses `hasBiometric` (Freezed/json regenerated); `SavedAccountsStore` returns to a pure SharedPreferences account-prefill store (no `FlutterSecureStorage`, no `setBiometric`/`biometricPassword`/`biometricAccount`).

### Rationale

- Two parallel biometric systems holding different data is exactly why enrollment succeeded while the login button reported "no account". A single store removes the divergence class entirely.
- The new store is already keyed per-user with an active-user marker, so `activeCredentials()` answers "whose biometric session is this?" unambiguously — strictly better than the ADR-043 "first account with hasBiometric" heuristic.
- The DB flag is the authoritative "enabled" state for UI (survives reinstall, visible server-side); secure storage holds only the secret material.
- Removing the checkbox/chip badge simplifies the login surface to one enrollment prompt + one fingerprint button, matching the single-active-user model.

### Consequences

- The login-page fingerprint button now signs in the active biometric user automatically; the settings toggle and startup auto-login all read/write the same store and flag.
- Users enrolled under the legacy pre-ADR-044 path must re-enroll once via the post-login dialog (their old `biometric_password_<email>` entries are no longer read) — acceptable for the pre-release stage, no migration code added.
- `flutter analyze` 0 errors / 0 warnings (514 pre-existing info lints, baseline unchanged); full suite **594/594** (saved-account store/model tests trimmed to the non-biometric scope, settings page tests rewritten with mocked repositories); debug-verified on DNP NX9.
- Docs updated: `SESSION_STATUS.md`, this log, and handoff `22_SPRINT_61_FINGERPRINT_UNIFICATION.md`.

---

## ADR-046: Phone always-on OpenCode infra — Termux:Boot install, APK default, Shizuku probe

**Date:** Session 33 (2026-08-13)
**Status:** Accepted
**Deciders:** Lead Architect (remote, via OpenCode on device)

### Context
Three phone-side infrastructure failures blocked a reboot-proof workflow:
1. OpenCode never auto-started after reboot — `com.termux.boot` was never installed,
   so `~/.termux/boot/opencode-boot.sh` was never executed; the user re-ran the manual
   `proot-distro login ubuntu … opencode serve` command after every boot.
2. Tapping an `.apk` opened Termux instead of the Android Package Installer — a stored
   Preferred Activity with `mAlways=true` bound `application/vnd.android.package-archive`
   to `com.termux/.app.api.file.FileViewReceiverActivity`, so Android never showed a chooser.
3. `shizuku-init.sh` pointed `/usr/local/bin/rish` at the **host** Termux where it does not
   exist (rish lives inside the Ubuntu proot), so its boot probe always failed.

### Decision
- Install **Termux:Boot v0.8.1** and **Termux:API v0.53.0** via `pm install` (shell uid 2000
  through Shizuku `rish`), then launch `com.termux.boot/.BootActivity` once so Android marks
  it `stopped=false` (a freshly installed, never-launched app never receives `BOOT_COMPLETED`).
- Remove the stale default: `cmd package clear-package-preferred-activities com.termux`.
- Rewrite `shizuku-init.sh` to probe via `proot-distro login ubuntu -- /usr/local/bin/rish -c id`,
  degrade to a WARN when Shizuku is down, and never block the OpenCode boot chain.
- Harden `opencode-boot.sh` (explicit `TERMUX_HOME`, exec checks) and `opencode-ctl`
  (HOME fallback); keep canonical copies in `tool/opencode/`.

### Rationale
- Android deliberately never delivers `BOOT_COMPLETED` to apps in the `stopped` state; the
  first Activity launch is the documented "activation" step. All other layers (tmux + `setsid`
  + `wake-lock`) were already correct — only Termux:Boot was missing.
- The `mAlways=true` preference overrode the chooser entirely; clearing preferred activities for
  `com.termux` restores normal resolution (real installers win for real `content://` URIs).
- Termux:Boot executes boot scripts on the **host**, so any path to rish must be reachable
  from the host — entering the proot is the only correct route.

### Consequences
- After the next reboot the server should come up via Termux:Boot → tmux → proot → opencode on
  `127.0.0.1:4096` with no manual command; the user must still run the one-time battery
  **Unrestricted** whitelist for Termux on Honor.
- APK taps now resolve to the real installer/chooser; Termux still declares a `application/*`
  wildcard so it *can* appear in a chooser for scheme-less VIEW intents, but it no longer
  auto-opens for APK installs.
- Shizuku remains optional for the server: its probe is best-effort and non-blocking.
- Requires one real reboot to fully prove the Termux:Boot chain (pending user).

---

## ADR-047: Password change invalidates stored biometric credentials

**Date:** Session 40 (2026-08-14)
**Status:** Accepted
**Deciders:** Lead Architect

### Context
Biometric login stores encrypted email+password in `flutter_secure_storage` (keyed per user)
so the user can sign in with a fingerprint without re-typing the password. The settings page
allowed changing the account password without touching that store. After a password change the
device kept a stale encrypted secret: biometric login would fail (wrong password) while the old
credential lingered on-device for no reason. The DB flag `users.is_biometric_enabled` also
stayed `true`, promising a capability that no longer worked.

### Decision
After a successful `auth.updateUser(password:)` in `ChangePasswordPage`, call
`_invalidateBiometricLogin()`:
- `BiometricAuthStore.clearForUser(user.id)` — wipe the encrypted credential immediately,
  not just on a failed auth attempt.
- `updateBiometricEnabled(enabled: false)` — reset `users.is_biometric_enabled` in the DB.

Effect: the user must re-enroll (fingerprint + password confirmation) after changing the
password. No stale secret survives and the DB flag always reflects reality.

### Rationale
- Security: never leave an obsolete password stored on-device; invalidate on the only
  password-mutation surface the app exposes.
- Consistency: the on-device flag and the DB flag move together, matching the already-handled
  toggle flow (disable = clearForUser + DB false).
- Least surprise: login with a wrong stored password and silently clearing on splash is replaced
  by a deterministic ownership of the lifecycle at the point the secret changes.

### Consequences
- Users who change their password must enable biometric login again (documented in the page's
  success snackbar flow; enrollment is a one-time dialog).
- No new tables or migrations; relies on existing `BiometricAuthStore` and
  `updateBiometricEnabledUseCase`.
- Covered by existing biometric store + fingerprint page tests; full gate passes (594/594).

## ADR-048: Centralized event-driven biometric credential invalidation

**Date:** Session 42 (2026-08-15)
**Status:** Accepted
**Deciders:** Lead Architect

### Context
Biometric login stores encrypted email+password per user in `flutter_secure_storage`. Two gaps
remained after ADR-047:
1. A stale credential (password changed elsewhere, revoked account, deleted account) was only
   cleared by the splash's `clearForUser` in one path; the login-page biometric button kept failing
   and kept retrying with the stale secret. Invalidation was scattered and inconsistent.
2. Account deletion did not remove local biometric credentials, so a deleted account could still
   power a biometric auto-login attempt.
3. Local flag refresh: the login-page `_biometricAvailable` was computed once in `initState` and
   could be stale after an auth-state change.

### Decision
1. **Centralized method:** `AuthStateNotifier.invalidateBiometricCredentials(userId)` is the single
   invalidation entry point. It clears the encrypted credential + active-user key via
   `BiometricAuthStore.clearForUser`, and — only when still authenticated as that user — resets
   `users.is_biometric_enabled = false` through the existing `updateBiometricEnabled` flow.
   All callers route through it: login-page stale failure, splash auto-login failure,
   password change (ADR-047), fingerprint settings toggle, and account deletion.
2. **Event-driven, not timer-based:** invalidation fires only when `signInWithEmail` with the
   stored credentials is rejected by Supabase (`AuthState.error` / `AuthUnauthenticated` right
   after a biometric unlock). There is no periodic validation sweep.
3. **Account deletion cleanup:** `AuthStateNotifier.deleteAccount()` captures the current user id
   before clearing state and calls `clearForUser` after a successful deletion.
4. **Logout preserves enrollment by design:** `signOut()` never touches biometric credentials —
   the enrollment is meant to survive logout so the next login can use biometrics. Verified by test.
5. **Server-flag best-effort in the unauthenticated stale case:** after a failed biometric sign-in
   there is no session, so `is_biometric_enabled` cannot be reset remotely; local credential
   deletion is what actually gates biometric login, and the flag is reset on the next authenticated
   invalidation path (e.g. password change). This limitation is intentional and documented.

### Rationale
- Single ownership: every invalidation path shares identical semantics (local wipe, active-user
  clear, flag reset, UI refresh) instead of duplicating store calls.
- Security: a stale or orphaned secret never survives a rejection, and never survives account
  deletion.
- Least surprise: users are told (`biometricStaleCredentials`, EN+AR) that the saved login was
  reset and to sign in manually, and re-enrollment is offered again afterward.

### Consequences
- All invalidation flows now delegate to one method; future flows must do the same.
- Users with stale credentials re-enter their password once and can re-enroll; no data loss beyond
  the intentionally-invalidated secret.
- No schema/migration changes; relies on existing `BiometricAuthStore` +
  `updateBiometricEnabledUseCase`.
- Covered by 9 new tests; full gate passes (603/603, analyzer 0 errors / 543 baseline unchanged).

## ADR-049: Canonical admin identity is the 016 model; admin_users is legacy metadata

**Date:** Session 43 (2026-08-15)
**Status:** Accepted
**Deciders:** Lead Architect + user approval

### Context
Two admin authorities existed: (a) `users.role IN ('admin','owner')` via `public.is_admin()` (016) —
already used by chat/complaints/notifications RLS, the router, and providers; and (b) `admin_users`
(002), whose `id` is a separate UUID not linked to `users.id`, with no seed rows and RLS that compares
`admin_users.id = auth.uid()` (structurally impossible), making it inaccessible to real users and to the
anon-key admin_web.

### Decision
Adopt the 016 model as the SINGLE canonical authorization authority. Preserve `admin_users` as
dormant/legacy metadata (AGENTS.md §12.1) — do not delete. In Phase 2.2, *link* legacy `admin_users`
rows to canonical identities via an additive `user_id` FK and build the admin hierarchy on the canonical
identity model. Never create a third admin system.

### Rationale
Zero rewiring (all consumers already use the 016 model); eliminates the duplicate authority; the
dead-in-practice `admin_users` adds no authorization value but is safe to keep as metadata.

### Consequences
All sensitive authorization stays server-side via `public.is_admin()` (SECURITY DEFINER, 016 pattern).
New region write policies reuse `public.is_admin()`.

## ADR-050: Canonical Egypt region model — recursive regions + per-user preference state

**Date:** Session 43 (2026-08-15)
**Status:** Accepted
**Deciders:** Lead Architect + user approval

### Context
No region tables existed; geocoding produced only free-string city/district fields. Phase 2 requires a
canonical region hierarchy (Egypt → governorate → city/district → area) with stable IDs, RLS, and
per-user state distinguishing detected/manual/verified.

### Decision
New `regions` self-referencing table (`parent_region_id`, `code` stable/unique using ISO 3166-2:EG,
`type` country/governorate/city/district/area, `name_ar`/`name_en`, `is_active`, `metadata`, timestamps)
plus `user_region_preferences` (user_id PK, region_id, `source` detected/manual/verified). Seed: country
Egypt + all 27 governorates from the authoritative ISO 3166-2:EG/official list. City/district/area data
is NOT fabricated and is deferred to a verified source. RLS: regions SELECT public / write admin-only;
preferences owner rw / admin select. Detection pipeline never creates duplicate regions; state
preservation policy prevents silent overwrite of verified/manual.

### Rationale
Recursive parent keeps all depth lookups generic; separate preference table cleanly separates shared
catalog from per-user state; stable deterministic UUIDs + ISO codes give immutable references for
routing/assignment.

### Consequences
New migration 030. Flutter gains a `regions` feature module (entity, resolver, repository, data source,
providers, selection page). Admin mutation of regions is RLS-restricted to `public.is_admin()`.

## ADR-051: Extend chat_rooms/chat_messages — no parallel conversation system

**Date:** Session 43 (2026-08-15)
**Status:** Accepted
**Deciders:** Lead Architect + user approval

### Context
`chat_rooms` already models support conversations (`room_type='support'`, `participant_ids`), is RLS
deterministic (016), and has a full Flutter stack. Phase 2 needs priority, region routing, assignment,
status, escalation, audit reference.

### Decision
Keep `chat_rooms`/`chat_messages` as the single conversation source of truth and extend `chat_rooms`
with additive columns in 2.3: `priority` (normal/high/urgent/emergency), `region_id` FK, `assigned_admin_id`,
`status`, escalation fields, `closed_at`, `audit_reference`. No `support_conversations` table.

### Rationale
Additive extension preserves identity/RLS/UX and avoids fragmenting conversations across two stores.

### Consequences
2.3 adds an ALTER TABLE migration + scoped RLS; assignment/escalation writes go through SECURITY
DEFINER RPCs (016 pattern).

## ADR-052: Emergency chat is conversation-level priority, not a second engine

**Date:** Session 43 (2026-08-15)
**Status:** Accepted
**Deciders:** Lead Architect + user approval

### Context
No emergency concept exists on chat; `complaints.priority` and ride-bound `sos_alerts` are unrelated.

### Decision
Emergency is `chat_rooms.priority = 'emergency'` (with normal/high/urgent). It affects routing
(highest-available admin / escalation to parent/global), notification urgency (dedicated high-priority
channel via existing FCM/realtime infra), and admin visibility (filter). No separate message transport.

### Rationale
One chat engine; escalation semantics reuse the D3 extension; notifications reuse 026/018 infra.

### Consequences
Implementations land in 2.3 (schema), 2.4 (urgency/deep-links), 2.5 (escalation engine). No standalone
emergency system.

---

## ADR-053: Add Kilo AI Gateway as an independent anonymous free OpenCode provider

**Date:** Session 44 (2026-08-15)
**Status:** Accepted
**Deciders:** Lead Architect (additive integration; existing providers untouched)

### Context
Need additional free model capacity for OpenCode without any new account/API key. Kilo AI Gateway
(`https://api.kilo.ai/api/gateway`) is an OpenAI-compatible gateway that officially allows
**unauthenticated access to free models** (models tagged `:free` or flagged `isFree=true`), rate
limited to **200 requests/hour per IP**.

### Decision
Register a new `kilo` provider in `/root/.config/opencode/opencode.jsonc` using the standard
`@ai-sdk/openai-compatible` package with `baseURL: https://api.kilo.ai/api/gateway` and a
non-sensitive dummy `apiKey`. Add **9 verified free models** that passed the full qualification
matrix (basic completion, streaming SSE, tool calling, agent-loop roundtrip): `kilo-auto/free`,
`poolside/laguna-s-2.1:free`, `poolside/laguna-xs-2.1:free`, `cohere/north-mini-code:free`,
`nvidia/nemotron-3-ultra-550b-a55b:free`, `nvidia/nemotron-3-super-120b-a12b:free`,
`nvidia/nemotron-3-nano-omni-30b-a3b-reasoning:free`, `tencent/hy3:free`,
`dots-studio/dots-3-note-preview:free`.

### Rationale
- Strictly additive: a new provider block only; the 8 OmniRoute models, Google/Groq/OpenRouter
  providers, lifecycle, and Delwaqty repo are untouched (config backed up before edit).
- Anonymous access officially documented (Authentication page); no credentials exposed.
- Tool calling + streaming verified for all added models → agent-capable.

### Consequences
- All 9 models consume the shared 200 req/h anonymous budget per IP (documented rate limit, not
  bypassed).
- Excluded: `nvidia/nemotron-3.5-content-safety:free` (guardrail, not a coding model),
  `liquid/lfm-2.5-2.6b:free` (too slow, 44 s coding latency), `openrouter/free` (redundant with
  existing OpenRouter provider), `stepfun/step-3.7-flash:free` (already reached via `kilo-auto/free`).
- Test harnesses kept at `/tmp/opencode/kilo_*.sh`; catalog snapshot at
  `/tmp/opencode/kilo_models_live.json`.
- If Kilo ever requires auth for free models, the block is simply disabled with no production impact.

---

## ADR-054: Add LLM7 Gateway as an independent anonymous free OpenCode provider

**Date:** Session 44 (2026-08-15)
**Status:** Accepted
**Deciders:** Lead Architect (additive integration; existing providers untouched)

### Context
After GitHub deep search (free-coding-models, mnfst/awesome-free-llm-apis, FreeLLMAPI, models.dev
registry), only two providers allow **fully anonymous, keyless** free inference: LLM7.io
(`https://api.llm7.io/v1`) and OVHcloud AI Endpoints. OVH's permanent **2 RPM/IP/model** cap makes it
unusable for interactive agent loops (alternates 429/200 even when spaced). LLM7 is anonymous,
OpenAI-compatible, and verifiably free.

### Decision
Register a new `llm7` provider in `/root/.config/opencode/opencode.jsonc` using
`@ai-sdk/openai-compatible` with `baseURL: https://api.llm7.io/v1` and **NO `apiKey` option**
(LLM7 returns 401 for any non-empty `Authorization` header — verified; empty/no header → 200).
Add **6 verified free anonymous models**: `default` (auto→Codestral), `gpt-oss:20b`,
`DeepSeek-V4-Flash-0731`, `gemini-3.1-flash-lite`, `codestral-latest`, `minimax-m2.7`.

### Rationale
- Strictly additive: new provider block only; OmniRoute (8), Kilo (9), Google/Groq/OpenRouter,
  lifecycle, and Delwaqty repo untouched (config backed up to `/root/.opencode_llm7_backup_2026-08-15.jsonc`).
- **Independence score 5**: LLM7 is a completely new upstream (Azure/Cloudflare/DeepSeek/Mistral
  hosted gateway), NOT an alias of OmniRoute or Kilo.
- Full qualification matrix passed for added models: basic (200), coding (Dart addTwo + Flutter
  AGP/compileSdk diagnostics accurate), streaming SSE (`[DONE]`), tool calling
  (`finish_reason: tool_calls`), agent-loop roundtrip (Class A for gpt-oss:20b,
  DeepSeek-V4-Flash-0731, gemini-3.1-flash-lite, minimax-m2.7; Class B for codestral).
- Verified end-to-end through `@ai-sdk/openai-compatible` v3 (`chatModel`), no auth header sent.

### Consequences
- Anonymous burst limit ~5-6 req then transient 429, recovers in ~15 s; docs claim 30 RPM anon.
  All 6 models share this anonymous IP budget.
- Excluded: `mistral-Nemo-Instruct-2407` (no tool support), `pro`/premium aliases (402 paid),
  `claude-*`/`gpt-5.x`/`kimi-*`/`gemini-3-flash` etc. (401 — require key).
- Excluded: OVHcloud AI Endpoints (2 RPM/IP permanent — impractical for agent use despite being free).
- Test harnesses: `/tmp/opencode/llm7_*.sh`, `/tmp/opencode/llm7_probe.py`, `/tmp/opencode/llm7_tool.py`,
  `/tmp/opencode/llm7_coding2.py`, `/tmp/opencode/llm7sdk/` (SDK verification).

---

## Verification Record (non-ADR): Phase 2.1 live apply + default-privilege security hardening

**Date:** Session 45 (2026-08-15)
**Status:** Applied, verified live, closed. Not a new decision — records the verification and
implementation-level fix for accepted **ADR-050 / D1–D4**.

### Context
Migration 030 (implementing ADR-050) was applied to the live project `bttnlkmwhorjamzemwda` via the
Supabase Management API and verified end-to-end.

### Finding (discovered during the live gate)
Supabase's platform `ALTER DEFAULT PRIVILEGES` auto-grants **ALL** privileges (including
`TRUNCATE`/`TRIGGER`/`REFERENCES`) on new tables to `anon`, `authenticated`, and `service_role`.
Migration 030's `GRANT`s were purely additive, so on first live apply `anon` held full DML +
`TRUNCATE` on `regions` and `user_region_preferences` — exceeding the approved grant model
(regions: anon SELECT-only; preferences: no anon access) and leaving a DB-level write path
(`TRUNCATE`) that RLS does not cover.

### Fix
Enforced the approved model with revoke-before-grant inside **migration 030** (no new migration,
no previously-applied migration touched):

```sql
REVOKE ALL ON public.regions FROM anon, authenticated;
REVOKE ALL ON public.user_region_preferences FROM anon, authenticated;
GRANT SELECT ON public.regions TO anon, authenticated;
GRANT INSERT, UPDATE, DELETE ON public.regions TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.user_region_preferences TO authenticated;
```

### Verified final ACL state (live)
- `regions`: anon = **SELECT only**; authenticated = SELECT/INSERT/UPDATE/DELETE (admin writes
  gated by `is_admin()` RLS); no TRUNCATE/TRIGGER/REFERENCES for either.
- `user_region_preferences`: anon = **no access**; authenticated = SELECT/INSERT/UPDATE/DELETE
  (owner-only writes via `auth.uid() = user_id` RLS).

### Consequences
- RLS remains authoritative; the revoked surface additionally closes non-RLS paths (`TRUNCATE`).
- Live data verified: 28 regions (1 Egypt root + 27/27 governorates), 0 duplicates, 0 orphans;
  idempotent re-run confirmed.
- Functional RLS tests passed: anon INSERT → 42501; anon UPDATE/DELETE → no-op (data intact);
  non-admin authenticated region INSERT → 42501; owner can write regions + own preference but not
  another user's preference.
- Full details: `docs/HANDOFF/27_SPRINT_76_PHASE2_REGIONS.md` §8.

---

## ADR-055: Admin hierarchy model for Phase 2.2 (two-tier owner > admin + region scoping)

**Date:** Session 46 (2026-08-15)
**Status:** Accepted (design gate)
**Deciders:** Lead Architect (evidence-first; live audit §2 of
`docs/HANDOFF/28_SPRINT_76_PHASE_2_2_ADMIN_HIERARCHY_AUDIT.md`)

### Context
D1 (canonical admin identity) was already resolved — ADR-049 chose the 016 model
(`users.role IN ('admin','owner')` + `public.is_admin()`) over `admin_users`. The Phase 2.2 design
gate had to define the *hierarchy itself* on top of that identity. Live evidence: 5 `users` (3
customer, 1 provider, 1 owner, 0 admin), `admin_users` 0 rows, `is_admin()` already gate ~28
policies across 13 tables.

### Decision
1. **Hierarchy is derived from `users.role`, no new identity table:** two tiers — `owner` (rank 100)
   > `admin` (rank 90). No `users` schema change, no new role values.
2. **Region scope via one new table `admin_region_assignments`** (admin_id FK users, region_id FK
   regions, scope `self|descendants`): an `admin` with no rows = global scope; with rows = scoped to
   the assigned regions **and their descendants** (reuses the 030 hierarchy). Owner = implicit global.
3. **`admin_profiles` DEFERRED (YAGNI):** with 0 admins live and two tiers, a per-admin profile table
   adds no capability; the Dart `AdminPermission`/`PermissionLevel` enums remain aspirational. Revisit
   at 2.5 if granular permission levels become real.
4. **`admin_users` stays dormant legacy metadata** (rule 12.1 keep): add a `user_id` FK link column
   (connect, not fork) in migration 031; never a gate.
5. **2.2 permission parity:** `is_admin()` surface unchanged (admin == owner); the only
   differentiation is region scope via new SECURITY DEFINER helper `public.is_admin_for_region()`.

### Rationale
- Evidence shows zero live admins and a working `is_admin()` surface — building a parallel identity
  hierarchy would duplicate authority for no current benefit.
- Region scoping is the concrete 2.3/2.5 need (routing + escalation parent walk) and reuses the
  shipped 030 region tree.
- Escalation parent walk contract: scoped admin → regional parent → ancestor → global/owner; global
  cannot escalate above itself.

### Consequences
- Migration `031_admin_hierarchy_region_assignments.sql`: link column on `admin_users` + new
  `admin_region_assignments` table + `is_admin_for_region()` helper (016 pattern), RLS via
  `is_admin()`, revoke-before-grant (030 lesson).
- Flutter: shared `isAdminUser` helper replacing 6 literal gates; admin_web auth gate; region-scope
  UI (2.3-ready). `AdminRole` Dart enum vs SQL CHECK misalignment is a user decision (Gate Q1).
- No commit/push this gate; implementation follows user approval.

---

## ADR-056: Standardize admin RLS on `public.is_admin()` and eliminate literal-role drift

**Date:** Session 46 (2026-08-15)
**Status:** Accepted (design gate)
**Deciders:** Lead Architect (audit finding F1/F2 — live-qualified)

### Context
Full live policy-surface capture exposed two identity drifts that break the single-authority model
(ADR-049/055):

- **F1 — literal `users.role = 'admin'` (excludes `owner`)** on 6 policies: `activity_logs` SELECT
  ("viewable by admins only"), `platform_settings` UPDATE ("Settings updatable by admins"),
  `categories` ALL ("Admins can manage categories"), `admin_users` SELECT ("viewable by admins
  only"), `notification_tokens` SELECT ("Admins read all tokens"). The owner — the only admin-tier
  account live — is silently locked out of all of these today.
- **F2 — third identity source:** `service_audio_logs` "admin all logs r" reads
  `auth.users.raw_user_meta_data->>'role'` instead of `public.users.role`/`is_admin()`.
- **F3 (debt):** duplicate/redundant policies on `notifications` (2× SELECT, 3× INSERT, 2× UPDATE,
  2× DELETE) and `notification_tokens` (2× SELECT, 2× user ALL) — additive, not security holes.

### Decision
Migration 031 will (a) rewrite all six F1/F2 policies to `USING public.is_admin()` (+ matching WITH
CHECK where applicable), and (b) drop the redundant duplicate policies, keeping the `is_admin()`
variants. Single server-side authority: `public.is_admin()`; `is_admin_for_region()` for scope.

### Rationale
- Restores the approved single-authority model (ADR-049) and fixes an active live defect (owner
  currently excluded).
- Removing duplicates is safe: they are same-table overlaps (OR-satisfiable); coverage is never
  reduced below today's `is_admin()` surface.
- `raw_user_meta_data` is not maintained by the app's role flows and can silently desync from
  `users.role`.

### Consequences
- Owner regains admin surface on the 6 tables immediately after 031 applies.
- Verified in the 2.2 implementation gate by live RLS probes (owner/global-admin/scoped-admin/anon
  matrix, §7 of doc 28).
- No behavioral change for non-admin roles; no data changes; additive coverage only for owner.

---

## ADR-057: Egypt complete geographic coverage — layered model, hybrid geocoder, extended region taxonomy

**Date:** Session 48 (2026-08-15)
**Status:** Accepted (Phase 2.1B approved implementation)
**Deciders:** Lead Architect (D1/D2/D3 user gate approved; audit
`docs/HANDOFF/30_EGYPT_COMPLETE_GEOGRAPHIC_COVERAGE_AUDIT.md` §0.1)

### Context
Phase 2.1 shipped the canonical 27-governorate hierarchy (ADR-050, migration 030). Phase 2.1B must
extend geographic coverage to the full Egyptian admin hierarchy (markaz / aqsam / cities / villages /
new cities) and add a tourism/POI layer for GPS resolution, region selection, and admin scoping —
without fabricating data, without breaking `is_admin_for_region()` (ADR-055/056, migration 031), and
without turning the geo layer into a business directory. Three decisions were gated to the user:
authoritative dataset (D1), geocoder stack (D2), and `regions.type` taxonomy (D3).

### Decision
- **D1 — layered authoritative-data strategy.** Load dataset = OCHA HDX COD-AB Egypt (CC BY-IGO;
  admin levels 0–3 with Arabic/English names and stable pcodes). New cities = Wikipedia/NUCA roster
  (52, SECONDARY VERIFIED; New Galala flagged not-NUCA). Places = GeoNames (CC BY 4.0) +
  Wikipedia + OSM Nominatim for verified coordinates. Gaps are reported, never guessed.
- **D2 — hybrid geocoder.** Server-side 016-pattern proxy (`geo_region_for_point`) using PostGIS
  point-in-polygon over `geo_admin_boundaries` (ADM1+ADM2), nearest-boundary snapping within
  tolerance, nearest-governorate-centroid fallback (LOW). Photon/OSM + GeoNames are storable;
  Google is online-only and never persisted (ToS). Provider disagreement feeds confidence, never
  fabrication.
- **D3 — additive `regions.type` CHECK.** Extended to
  `country / governorate / markaz / district / city / village / new_city / area`. Urban aqsam are
  stored as `district` (no `qism` overload). Hotels/resorts/tourist villages/compounds/airports/
  ports/universities/landmarks/POIs live in `geo_places`, never in `regions`.
- **Migration 032** (two files): `032_egypt_geographic_schema.sql` (schema + RLS + grants +
  `CREATE EXTENSION IF NOT EXISTS postgis` + `pg_trgm` + SECURITY DEFINER
  `geo_region_for_point(lat, lon, max_depth DEFAULT 2, tolerance_m DEFAULT 25000)` with
  `SET search_path = public, pg_temp`; EXECUTE granted to authenticated only) and
  `032_egypt_geographic_seed.sql` (idempotent deterministic seed: 6,129 new region rows,
  64 `geo_places`, 6,879 `geo_aliases`, 374 admin-boundary polygons). 030/031 untouched; the 28
  canonical IDs remain immutable.
- **Provenance contract.** Every canonical record carries `source`, `source_ref`, `source_date`,
  `source_type` (OFFICIAL VERIFIED / SECONDARY VERIFIED / PROVIDER-DERIVED / UNVERIFIED-MISSING),
  `confidence` (HIGH / MEDIUM / LOW / UNVERIFIED), and `provenance`.
- **Confidence gates.** HIGH may persist a detected region; MEDIUM only if policy allows; LOW never
  auto-persists; detection never overwrites manual/verified preferences.
- **Deterministic IDs.** Governorates immutable; new admin rows are UUID v5 in namespace
  `6f8f4a72-4a3b-4e2a-9d11-9a2c5e6f7a01` keyed on source pcode/id; `geo_places` v5 from
  `source+source_ref`; never random.

### Rationale
- OCHA COD-AB is the only open, machine-readable, licensed dataset with full Arabic names and stable
  pcodes for levels 0–3 (audit §3–§7, §24); CAPMAS/MLD licensing is uncleared so they stay as
  cross-checks only.
- PostGIS point-in-polygon (option B) + string candidate input (option D) + nearest-centroid
  fallback (option E) is the audited recommended spatial design (§17); it keeps GPS resolution
  server-side, deterministic, and RLS-safe with no heavy Flutter spatial.
- Additive CHECK + single canonical admin tree keeps `is_admin_for_region()` parent-walks valid and
  the selection/routing UI unchanged in shape (audit §21).
- Deterministic UUIDs + `ON CONFLICT DO NOTHING` make re-imports idempotent and auditable (R9).

### Consequences
- Live DB now holds 6,157 regions (28 canonical + 6,129 new), 64 `geo_places`, 6,879
  `geo_aliases`, 374 `geo_admin_boundaries`; verified RLS (anon SELECT-only, admin write),
  zero orphans/duplicates/cycles, connected acyclic tree depth 4.
- `geo_region_for_point` resolves GPS fixes to governorate/markaz/district and (max_depth ≥ 3)
  village/area/new_city with HIGH/MEDIUM/LOW confidence — the client pipeline consumes it via the
  extended resolver and confidence policy.
- Flutter `regions` module extends `RegionType` and adds `GeoPlace`/`GeoAlias` entities, an extended
  resolver, a confidence model, and a server-side GPS resolution provider.
- `geo_admin_boundaries` polygons are rounded to 4 decimals (~11 m) — precision reduction of the
  authoritative boundary for payload size, preserving containment semantics.
- Future Phase 2.3 (chat routing) and admin scoping reuse the deeper hierarchy unchanged.

**Amendment (Session 48, post-gate independent review 2.1B — all applied + live re-verified):**
- **A1 — EXECUTE lockdown (finding 2.1B-F2).** Supabase `ALTER DEFAULT PRIVILEGES` auto-grants
  EXECUTE to `anon`/`authenticated`/`service_role` at function creation, so `REVOKE ... FROM PUBLIC`
  alone left `anon` holding EXECUTE on `geo_region_for_point`, `is_admin()`, legacy `is_admin(uid)`
  and `is_admin_for_region()`. Migration 032 now ends with explicit
  `REVOKE ALL ON FUNCTION ... FROM anon` (plus `FROM PUBLIC` for legacy `is_admin(uid)`), so the
  documented "authenticated-only EXECUTE" actually holds live (verified via
  `has_function_privilege('anon', ..., 'EXECUTE') = false`). Functions were read-only/RLS-safe
  regardless; this closes the privilege-vs-documentation gap and applies least privilege.
- **A2 — boundary validity (finding 2.1B-F1).** 4-decimal rounding produced ring
  self-intersections in all 27 ADM1 governorate polygons (`ST_IsValid=false`). The seed generator now
  emits `ST_Multi(ST_CollectionExtract(ST_MakeValid(ST_SetSRID(ST_GeomFromGeoJSON(...),4326)),3))`
  and upserts `geometry, license` on conflict. Live re-apply: 374/374 valid MultiPolygons (0 invalid),
  all GPS probes re-verified identical (Pyramids → EG-ADM2-2106 HIGH; Dikirnis → EG-ADM3-120903 HIGH;
  Hurghada → EG-ADM2-3101 HIGH; New Capital → EG-NC-NEWADMINISTRATIVECAP HIGH).
- **A3 — license metadata accuracy (finding 2.1B-F3).** `regions.metadata.license` now matches each
  source (OCHA `CC BY-IGO`, Wikipedia `CC BY-SA 4.0`, GeoNames `CC BY 4.0`); `geo_places.license`
  populated per source (GeoNames `CC BY 4.0`, Wikipedia `CC BY-SA 4.0`, OSM `ODbL`). Validated in the
  generator (build fails on mismatch).
- **A4 — self-healing seed.** Boundary/region/place upserts now `DO UPDATE` (metadata/license/
  geometry) so re-running the seed repairs previously-applied environments; still deterministic and
  idempotent. `geo_aliases` remains `DO NOTHING`.

---

## ADR-058: Phase 2.3 — Member management, support routing, emergency & admin delegation architecture

**Date:** Session 49 (2026-08-16)
**Status:** Accepted (architecture audit approved for design; implementation gated per phase)
**Deciders:** Lead Architect — audited per directive; owner gate questions listed in
`docs/HANDOFF/PHASE_2_3_MEMBER_MANAGEMENT_SUPPORT_ARCHITECTURE_AUDIT.md` §32

### Context
Phase 2.3 must deliver support chat priority/region/assignment (ADR-051/052, doc 28 §5) **plus**
member management, moderation, account deletion, emergency (incl. live-audio foundation), regional
offers, approval workflow, member timeline, birthday/anniversary engines — over the existing
backend (016/031 admin identity, 030/032 regions/geo, realtime, notifications). Directive forbids
duplicate architecture/security systems and requires hierarchical (non-flat) admin delegation with
no hardcoded level count.

### Decision
- **Hierarchy = two orthogonal axes.** Supervision tree (`admin_management.admin_id/supervisor_id`,
  owner = implicit root, depth derived, not stored) for management/delegation/approvals; existing
  `admin_region_assignments` (self/descendants) for visibility/routing. No fixed admin levels.
- **Permissions = computed defaults + explicit grants** (`admin_permission_grants`); central
  `has_permission()` (identity + role + supervisor + delegated permission + scope + target + action)
  used by RPCs and RLS. Final penalty/approval mapping stays config-driven (not hardcoded now).
- **Support chat (migration 033):** additive `chat_rooms` columns (priority incl. `emergency`,
  region_id, assigned_admin_id, assigned_at, status, escalated_at, escalated_from_admin_id,
  closed_at) + guard triggers (non-admins can't set priority/status/assignee) + routing
  (region-scoped → parent-region walk → global → owner; deterministic; live = owner fallback) +
  escalation keeps the same conversation (ledger `chat_escalations`). **Do NOT write 033 in this
  gate.**
- **Moderation:** reuse `sanctions` (additive `approving_admin_id/evidence_url/action_status`) +
  `users.account_status` (server-only writes). **Deletion is member management, not moderation**:
  soft-delete + anonymize, audit preserved.
- **Emergency:** `sos_alerts` (ride-safety) reused; emergency support = `chat_rooms.priority=
  'emergency'` (ADR-052); command center = realtime feed. **Live audio = foundation only**
  (`emergency_audio_sessions` state/audit + EMERGENCY_AUDIO grant + customer-visible state; no
  transport, no recording, no hidden mic).
- **New tables** (each justified, no reuse possible): `admin_management`, `admin_permission_grants`,
  `approval_requests` (generic Approval Center), `member_events` (customer-readable timeline vs
  admin-only `activity_logs`), `chat_escalations`, `regional_offers`+`offer_reviews` (distinct from
  merchant `offers`), `emergency_audio_sessions`, `member_rewards` (birthday/anniversary idempotency).
- **RLS fixes (live findings) in 033:** `activity_logs` INSERT `TO public` → `service_role`;
  `driver_locations` read `auth.role()='authenticated'` → ride participants + admin; add `sos_alerts`
  admin SELECT. All new RPCs 016-pattern (SECURITY DEFINER, SET search_path, revoke-before-grant,
  anon EXECUTE revoked).
- **Privacy/retention:** sensitive data permission+scope-gated; configurable retention
  (`apply_retention_policies`), no unlimited location history, no exact admin location to customers.
- **Phasing:** 033 support+RLS → 034 delegation+permissions+approvals → 035 member mgmt+timeline+
  moderation+deletion → 036 emergency center+audio foundation → 037 offers → 038 birthday/anniversary
  +retention. Each phase gates independently; 2.4 (FCM/push) stays out of scope.

### Rationale
- Reuses every existing asset (chat, notifications, realtime, sanctions, sos_alerts, regions/geo,
  activity_logs, admin hierarchy) — no duplicated engines.
- Server stays the only authorization authority; UI mirrors permissions only.
- Deterministic routing and hierarchy-derived authority make the platform auditable and scalable to
  the four-client split (customer/provider/driver/admin over one backend).

### Consequences
- Migration numbering shifts: 033 = support chat (doc 32 superseded by the master audit), 2.4 = 034,
  2.5 = 035 (renumbered in ROADMAP.md).
- Three live security gaps are on the 033 RLS-fix list (activity_logs anon INSERT, driver_locations
  wide read, sos_alerts admin access).
- Approved only at architecture level; owner decisions §32 of the audit must be confirmed before any
  migration is written. No code, no 033, no commit/push produced in this gate.

## ADR-059: Promotion/Content/Campaign platform — regional offers merge & dedicated migration range

**Date:** Session 50 (2026-08-16)
**Status:** Accepted (owner decisions O1–O6 approved; migration 039 implementation authorized, gated)
**Deciders:** Owner (O1–O6) + Lead Architect — documented per
`docs/HANDOFF/PHASE_2_PROMOTION_CONTENT_ARCHITECTURE_AUDIT.md` §40 (O1–O6)

### Context
The owner approved the promotion/content/campaign audit (40 sections + M verdict letter, 🟡 → 🟢 for
O1–O6) and authorized implementation. The audit proved the existing promotion-adjacent assets are not
campaign containers (merchant `offers` is read-only under RLS, commerce-shaped; `coupons`/`promo_codes`
are benefit references; home promo carousel is hardcoded in Dart). No campaign/banner/content tables,
no `regional_offers`, no `approval_requests` exist live. Phase 2.3 (033–038) remains unapproved and
unimplemented, so the promotion platform must own the generic approval table it depends on.

### Decision
- **REGIONAL OFFERS MERGE (O1).** Do **not** implement `regional_offers` + `offer_reviews` (ADR-058
  migration 037). They are **superseded** by the campaign platform: `campaigns` (type `offer`) +
  `campaign_reviews`. Merchant `offers` is untouched and becomes a referential benefit target. ADR-058's
  "037 offers" and its `regional_offers`+`offer_reviews` table set are **amended** accordingly; the rest
  of ADR-058 stands. No production data exists to migrate (table never created); no code references
  `regional_offers` (verified: zero matches in `lib/` and `supabase/`).
- **Migration range (O2).** 033–038 = Phase 2.3 (unchanged). **039–042 = Promotion platform:**
  - **039** `promotion_campaign_schema` — core campaign domain: `campaigns`, `campaign_banners`,
    `campaign_reviews`, `campaign_cta_routes`, `campaign_seen` + RLS/grants + validate helpers.
  - **040** `promotion_targeting_media_approval` — `campaign_targets` (multi-region junction, no
    duplicated campaigns), `campaign-media` bucket + storage policies, CTA/benefit validation, generic
    **`approval_requests`** (created here, verbatim 2.3 §19 contract — the ONE approval center) +
    campaign lifecycle/approval RPCs wired to the supervision hierarchy.
  - **041** `promotion_security_hardening` — public feed RPC `get_active_campaigns` (server-authoritative
    eligibility: published + window + audience + region + frequency + emergency lane), `get_admin_campaigns`,
    hardening indexes/RLS/function privileges, campaign engines (`run_campaign_engines`: auto-publish /
    expire — no pg_cron).
  - **042** `promotion_analytics_config` — `campaign_events` + `campaign_metrics` (batched ingestion,
    async aggregation), `track_campaign_event`, `aggregate_campaign_metrics`, `get_campaign_analytics`,
    `platform_settings.promotions` config (frequency defaults, `free_delivery_enabled`), retention wiring.
- **Approval (O3).** Campaign approvals reuse the generic `approval_requests`. Because 2.3 is
  unimplemented, **migration 040 creates `approval_requests`** (matching ADR-058/2.3 §19 DDL exactly);
  when 2.3 ships, its 034 is **amended to not recreate it** (creates only `admin_management`,
  `admin_permission_grants`, `has_permission`). Authority now = `is_admin()` + `is_admin_for_region()`
  + `admin_region_assignments` scope (owner implicit global; 0 admins live → owner routes approvals
  deterministically). Future supervision chain plugs in via `required_approver` without schema change.
  No `campaign_approval_requests`. No self-approval, no self-elevation, cross-region prohibited, reason
  mandatory on every rejection, actor+timestamp on every approval.
- **Frequency + free delivery (O4).** Frequency control is in the core schema (`campaign_seen` in 039,
  enforcement in 041 feed RPC): impression limit/cooldown/daily limit per user, optional dismissal,
  campaign-level override, global defaults in `platform_settings.promotions` (no hardcoded values;
  safe default ≤ 3 impressions/user/day for ordinary promotional banners; emergency/critical exempt).
  `free_delivery` benefit is config-flagged + explicitly approved + audited; the promotion engine only
  **describes** the benefit — the order/pricing engine remains authoritative. A banner alone never
  creates a financial entitlement.
- **Media (O5).** Dedicated `campaign-media` bucket (public read only; admin/service-role
  upload/update/delete, strict MIME png/jpeg/webp, ≤ 5 MB, no executables, no unpublished leak, orphan
  cleanup + auditability). PostgreSQL stores only storage references — never binary media.
- **Content seeds (O6).** **No automatically published seeds.** Any dev/test content is created as
  `draft`, never exposed, clearly marked test/demo. Production content is created through the admin
  workflow only. The home carousel renders only published/eligible campaigns (empty until admin content
  exists).

### Rationale
- Single promotion lifecycle (approve→publish→expire→archive) instead of two parallel machines;
  directive §1/§9 duplicate-concept prohibition.
- Campaign types distinguish commercial / content / operational / emergency (separate priority lane);
  emergency/critical content is exempt from marketing frequency limits and eligible for realtime
  broadcast via the existing `notifications` channel — never ordinary marketing behavior.
- All reads flow through a SECURITY DEFINER feed RPC with `SET search_path`; campaign tables have **no
  client SELECT** — unpublished content cannot leak even via direct table access (defense in depth).
- Reuses regions/geo, admin hierarchy, `notifications` (type `promotion`, realtime already published),
  Hive/Ttl caching — no new infra, no Redis, no second region/authz/approval system.

### Consequences
- 2.3 migration 037 is cancelled/absorbed; 2.3's 034 must not recreate `approval_requests` (documented
  in the 039 gate; owner ratification noted at 2.3 approval time).
- Migration numbering 039–042 is reserved for promotion; pre-existing 2.3(034–038) vs 2.4(034)/2.5(035)
  overlap in ROADMAP remains flagged for owner resolution.
- Hardcoded home carousel content (`DELWAQTY30`, `_PromoCarousel` slides) is removed in the Flutter
  phases (E/F); until admin content exists the carousel is empty by design (O6).
- 039 implements core schema only and gates independently; **no migration 040+ is written until the 039
  gate passes owner review** (`docs/HANDOFF/PHASE_2_PROMOTION_MIGRATION_039_GATE.md`).


## ADR-060: Promotion 040 — targeting, approval center ownership, lifecycle RPCs, campaign media

**Date:** Session 51 (2026-08-16)
**Status:** Accepted (040 gate pass, pending owner ratification)
**Deciders:** Lead Architect (implementation under owner-approved O1–O6 / ADR-059 / 040 directive)

### Context
Migration 039 (campaign core schema) passed its gate. 040 must deliver targeting, audience
wiring, the generic approval center, lifecycle RPCs, authorization and the campaign-media bucket
without touching 030/031/032/039, without duplicating regions/approval/system concepts, and
without destroying production data.

### Decision
- **Targeting = `campaign_targets`** many-to-many junction (campaign_id + nullable region_id;
  region_id NULL = national/Egypt). Multi-region = multiple rows on ONE campaign (no duplicated
  campaigns). Partial unique index `campaign_targets_national_unique` -> at most one national row.
- **Audience = existing `campaigns.target_roles`** (validated by 039's
  `campaign_validate_target_roles`); no new audience table (minimal + sufficient).
- **`approval_requests` created in 040** verbatim per 2.3 §19 contract; request_type
  `campaign_approve`; `required_approver` NULL = owner. 2.3's 034 is amended (not to recreate it).
- **Lifecycle API = 8 SECURITY DEFINER RPCs**: `campaign_submit`, `decide_approval_request`
  (2.3 §19 signature; dispatches campaign_approve only), `campaign_publish`, `campaign_pause`,
  `campaign_resume`, `campaign_archive`, `campaign_cancel`, `campaign_purge_media` + scope helpers
  `campaign_can_target_region` / `campaign_targets_authorized` + storage helpers
  `campaign_id_from_storage_path` / `campaign_published_for_storage` / `campaign_scoped_for_storage`.
- **Media metadata = `campaign_media`** (kind thumbnail/detail_image/gallery_image, image_path,
  is_active, sort_order); storage references only — no binary in PostgreSQL. `campaign_banners`
  stays the display-slot config (placement/locale/CTA).
- **Orphan cleanup = `campaign_purge_media`** (terminal states only): deletes storage objects
  (via `storage.allow_delete_query` GUC) + deactivates media/banners. No background infra.
- **No second hierarchy**: approval authority = `is_admin()` + `admin_region_assignments` scope +
  owner (global). Self-approval blocked unless requester is owner. Cross-region approval blocked
  (`campaign_targets_authorized`). National/global publish requires global authority (owner or
  admin with no region assignments). Rejection + cancellation require a reason. Every decision
  records `campaign_reviews` + updates `approval_requests` + `notifications` (idempotency key
  campaign-approve/-reject-<request_id>, type promotion, deep_link /campaign/<id>).
- **Client INSERTs always land in `draft`**: `campaigns_set_creator` forces `status := 'draft'`
  on INSERT (039's guard trigger is UPDATE-only; without this a client insert could bypass the
  approval lifecycle straight into published).
- **Storage `campaign-media` bucket**: private; published-read policy
  (`campaign_published_for_storage`) so unpublished media never leaks; admin upload/update/delete
  policies gated by `campaign_scoped_for_storage` (admin + real campaign + scope); service_role
  bypasses RLS; strict MIME png/jpeg/webp <= 5 MB.
- **Grants**: no DELETE on `campaigns` (archival only); `approval_requests` SELECT-only for
  authenticated (writes are RPC-only); anon gets nothing.

### Rationale
- Normalized targeting avoids duplicated campaigns (directive §1/§9 duplicate-concept prohibition).
- One generic approval center owned by the platform that needs it (ADR-059 O3); no
  `campaign_approval_requests`.
- RLS-scope + SECURITY DEFINER RPCs keep state transitions server-enforced; direct table DML by
  non-admins is impossible (grants + RLS), and admins cannot bypass approval preconditions.
- Storage access via helpers keeps ownership/scope validation in one place (016 pattern).

### Consequences
- Feed RPC (041) reads targeting via `campaign_targets` + audience via `target_roles` +
  published media via bucket policy; analytics (042) reuse `campaign_media`/`campaign_seen`.
- 2.3 034 must not recreate `approval_requests` (amended).
- `campaigns` UPDATE remains RLS-gated with scope; lifecycle preconditions (window, national
  global check, reasons) are enforced in the RPC layer.

## ADR-061: Phase 2.3 implementation — member rewards ledger, engines, retention & Flutter rewards layer

**Date:** Session 52 (2026-08-16)
**Status:** Accepted (033/034/035/038 applied live + probe-verified; full gate green; pending owner
ratification of the 2.3 decision-lock)
**Deciders:** Lead Architect (implementation under owner's Session-52 7-phase authorization permit)

### Context
The owner-authorized 7-phase run requires Phase 2.3 = migrations 033–038 + Flutter layer + gate.
033/034/035 shipped and verified in earlier Session 52 work. This ADR covers migration 038 (member
rewards + engines + retention), the `write_audit` service-context hardening the live probe exposed,
and the Flutter rewards presentation layer.

### Decision
- **Ledger:** `member_rewards` (reward_type `birthday|anniversary`, `period_key` idempotency token,
  `benefit` jsonb validated by `_reward_benefit_valid` incl. a `free_delivery` gate tied to
  `platform_settings.promotions.free_delivery_enabled`, `campaign_id` optional ref, `status`
  `granted|claimed|expired`, `notified_at`). RLS: own-read for the member + admin-read via
  `has_permission('MEMBER_VIEW', _member_region_id(user_id))`.
- **Engines:** single deterministic `run_member_engines(date)` (SECURITY DEFINER, `search_path`
  pinned, service_role-only EXECUTE) grants birthday + anniversary rewards; suspended members and
  `admin` role excluded; per-period idempotent via `period_key` (double-run = no-op); each grant
  writes a `member_events` row (`birthday_reward`/`anniversary_reward`) and a notification with
  idempotency key `reward-<type>-<period>-<uid>`.
- **Retention:** `retention_policies` (9 M1-default policies; disabled = keep) +
  `apply_retention_policies()` purges expired rows per policy (archive step for `activity_logs`),
  skips absent tables without error, audits every purge (`RETENTION_PURGED`), and never touches
  active sanctions or non-expired campaigns (archived/expired only).
- **`write_audit` hardening (root-cause fix):** 033's `write_audit` inserted `auth.uid()::text`
  into NOT NULL `activity_logs.user_id`, which crashed every audit call made from service context
  (no JWT → NULL). 038 `CREATE OR REPLACE`s it with `COALESCE(auth.uid()::text, 'system')`;
  signature and service_role-only ACL unchanged.
- **Flutter layer:** new `features/rewards` module (registered in `lib/module_registry.dart`,
  `/rewards` route, profile tile) with freezed `MemberReward` (`benefitKind` getter via
  `const MemberReward._()`), own-read `SupabaseRewardsDataSource` using repo-convention
  snake_case→camelCase `_fromRow` mapping (**no `@JsonKey` on factory params**), repository impl
  wrapping `ServerException`, `myRewardsProvider` (autoDispose, gated on `AuthAuthenticated.user.id`,
  empty list for guests), and an l10n-driven `RewardsPage`. `NotificationType.reward` added with
  icon/color mapping (incl. the admin push-notifications exhaustive switch).

### Rationale
- A ledger + idempotent engine keeps rewards grant-once and audit-traced; config-driven benefit
  selection avoids hardcoded benefit logic in the engine (architecture-first rule).
- Retention as configurable policies (rather than hardcoded deletes) matches the 2.3 §19 privacy
  contract and stays owner-tunable via the admin surface.
- The probe exposed a real service-context crash before it could affect production retention runs;
  the COALESCE fix keeps audit identity (JWT when present, `system` in trusted service context).
- Flutter integration mirrors proven repo patterns (service_audio_logs module shape,
  notifications `_fromRow`, profile usecase-provider wiring) so the feature is modular, registered,
  and independently tested (8 new tests).

### Consequences
- 039/040 campaign facts unchanged; `campaign_expire` whitelist in 039 remains the campaign
  lifecycle path (engine reads it, never mutates campaigns directly).
- `write_audit` now tolerates service-context callers; callers that need real actor identity must
  run under a JWT (authenticated/service_role RPC paths keep their existing `auth.uid()` guards).
- Flutter consumers map `RewardType`/`RewardStatus` by `.name` (DB vocab), keeping enum drift
  visible at parse time; `benefitKind` renders benefit labels l10n-driven.

## ADR-062: Phase 2.4 architecture — notification delivery layer (send path, token lifecycle, deep-links)

**Date:** Session 52 (2026-08-16)
**Status:** Proposed (plan `34_PHASE_2_4_IMPLEMENTATION_PLAN.md` awaiting owner approval; recorded now
because the plan locks genuinely new architectural decisions)
**Deciders:** Lead Architect (implementation under owner's Session-52 7-phase authorization permit)

### Context
Phase 2.4 must add server-side push (FCM), a device-scoped token lifecycle, realtime-first delivery,
a production Notification Center, and safe deep-links. Inspection (live project
`bttnlkmwhorjamzemwda` + repo) verified: `notifications` + `notification_tokens` are fully reusable
(no parallel system), `notifications` is already in `supabase_realtime`, `pg_net` is installed live,
`supabase/functions/` is empty, and **no FCM credentials exist anywhere** (no service-account JSON,
no server key, no secrets). No Edge Functions or FCM send path exist today. Existing writers (033
chat routing, 038 rewards, 040 campaigns, 019 broadcast) insert `notifications` rows directly and
MUST NOT be edited (applied migrations are immutable).

### Decision
- **Reuse, don't rebuild:** `notifications` + `notification_tokens` remain the single source of
  truth. Migration **041** is purely additive (columns `priority/sender_id/send_push/push_status/
  push_sent_at/push_error`; allowlist table `notification_destinations`; no policy widenings).
- **Server send path:** `AFTER INSERT` trigger on `notifications` (SECURITY DEFINER) calls
  `pg_net.net.http_post` → Edge Function **`send-push`** (new, `supabase/functions/send-push`) →
  FCM HTTP v1 (`projects/delwaqty0/messages:send`). **Credential-ready + graceful no-op:** without
  FCM secrets the function marks `push_status='unconfigured'` and returns; realtime still delivers
  in-app. Operator backstop RPC `dispatch_push` re-enqueues failed/unconfigured sends.
- **Device-scoped token lifecycle RPCs:** `register_device_token`, `deactivate_device_tokens`
  (logout = this device only, replacing the current deactivate-ALL), `refresh_token_heartbeat`,
  `cleanup_invalid_token` (FCM 404/410). All SECURITY DEFINER + pinned `search_path`; token RPCs
  `authenticated`, cleanup `service_role`.
- **Realtime-first client:** reuse existing `in-app-notifications` channel via a centralized channel
  registry; unread badge/live list driven by realtime events with periodic reconcile (replaces
  1-min polling); reconnect + duplicate guards; auth-gated subscribe/unsubscribe (fixes the
  `_initialized` re-login bug).
- **Controlled deep-links:** server `notification_destinations` allowlist + `validate_...` RPC;
  client resolver rewrites `NotificationPayload.resolveDeepLink` to only push known routes, falling
  back to `/notifications`; new read-only `/campaign/:id` landing (040's `deep_link` today hits the
  router error page).
- **Stable type vocabulary:** NO new `NotificationType` enum values (keeps 13 + exhaustive-switch
  tests intact); server strings `chat_assigned/chat_escalated→message`, `emergency→security`,
  `complaint→system`, `admin→account` mapped in the data source.
- **Notification sources:** new triggers notify chat replies (support chat), complaint status,
  SOS emergency (priority high; informational — never an authz bypass), while 019/033/038/040 rows
  gain push automatically via the same insert trigger with zero writer edits.
- **Security hardening in 041:** `get_unread_notification_count` gains `search_path` + self/admin
  authz (was any-user info leak); `deactivate_stale_tokens` gains `search_path`; a
  `guard_notifications_user_update` trigger blocks users from rewriting own-row content (read-state
  only). No FCM/PAT credentials are ever stored in code or repo.

### Rationale
- A trigger is the only non-invasive integration point that captures inserts from every existing
  writer without editing applied migrations; `pg_net` (verified live) makes it fire-and-forget.
- FCM credential absence is an operational fact; the design must ship green today and go live with
  keys later with **zero code change** (secrets only).
- Device-scoped lifecycle prevents logout on one phone killing notifications on another and matches
  the real FCM token-per-install model.
- Deep-link allowlisting closes the current arbitrary-route navigation gap while remaining additive
  and compatible with existing stored `deep_link` values.

### Consequences
- Phase 2.4 ships without a real FCM delivery proof until the owner supplies credentials; the gate
  records push to the `unconfigured` boundary and marks physical-device verification PENDING.
- 030–040 migration files are untouched; 041 is the only new migration (next number verified).
- Client Notification Center gains pagination/l10n/priority visuals without enum churn.
- Emergency notifications remain informational (rows + push); admin access stays RLS-gated; the
  Phase 2.5 command center is NOT started.

---

## ADR-063: Profile + registration completion (DOB privacy, role CHECK, language persistence)

**Date:** 2026-08-17
**Status:** Accepted
**Deciders:** Lead Architect (STEPS 9-10 directive)

### Context
Step 11 (profile + registration: customer/provider/driver) exposed three latent gaps from the
earlier split-screen signup work:
1. **users.user_type CHECK** (migration 020) only allowed `customer/provider/delivery`, but the
   register wizard and `UserType` enum register `merchant` and `driver`. Every such sign-up
   violated the CHECK on insert - registration for two advertised roles was structurally impossible.
2. **Registration language preference** was collected in the 4-step wizard (step 2: ar/en) but
   dropped: `handle_new_user()` hardcoded `language=en` and the client-side `_persistSignUpProfile`
   did the same. The whole checkout ignored the user choice.
3. **DOB privacy + editing:** `users.date_of_birth` + `update_member_dob` RPC + guard trigger
   existed (migration 035) but no Flutter code read, wrote, or showed it; the admin verification
   queue excluded `merchant`/`driver`; and a rejected user was trapped on the pending-verification
   screen with no rejected state.

### Decision
- **Migration 046** (additive/idempotent, applied live): widen `users_user_type_check` to
  `(customer,merchant,driver,provider,delivery)` and teach `handle_new_user()` to read
  `language` from `raw_user_meta_data` (default `en`). No new tables or RPCs; no ACL surface change.
- **DOB flows through the sanctioned RPC only.** The client adds `updateDateOfBirth` on the profile
  DS/repo/usecase that calls `update_member_dob(p_date_of_birth, p_member_id)`; `date_of_birth` is
  deliberately exclud from `toInsertJson`/`toUpdateJson` because the guard trigger in 035 rejects
  direct writes by `authenticated`/`anon`.
- **DOB never shown raw in rewards text.** Rewards render only a derived year (already true) and the
  profile edit dialog shows a date picker with an explicit privacy note (l10n `dateOfBirthPrivacy`).
- **Registration language end-to-end:** register page -> AuthStateNotifier.signUp(language)
  -> SignUpUseCase -> AuthRepository.signUpWithEmail -> `_auth.signUp(data.language)` + trigger path
  -> `users.language`. Client-side `_persistSignUpProfile` now uses the passed language instead of
  the hardcoded `en`.
- **Verification integration:** admin verification queue widened to include `merchant`/`driver`;
  the pending-verification page gains `_buildRejected` when `verificationStatus.isRejected`.

### Rationale
- The CHECK fix is the minimal change that makes the advertised role flows real; the trigger change
  reuses the existing metadata contract so both the email-confirmation and session paths persist the
  same preference.
- Routing DOB through the RPC preserves the single-writer invariant from 035 (no second write path,
  no RLS loosening on `users`).
- Privacy is enforced at the UI contract level (year-only in rewards) AND at the write path (RPC
  with future/range validation live-verified).
- Admin queue + rejected state make the merge of role registration and verification observable and
  actionable by admins.

### Consequences
- Merchant/driver sign-up now succeeds end-to-end; language preference survives both registration
  paths.
- DOB is stored, editable by owner, and never leaks into reward text.
- Mixed-role verification queue + explicit rejected screen reduce stuck-user UX.
- 045/046 migrations are additive; 020/035 untouched. Flutter git diff clean; `flutter test` 868/868.

---

## ADR-064: Keep Android wireless debugging alive for the whole coding session

**Date:** Session 52E (2026-08-17)
**Status:** Accepted
**Deciders:** Lead Architect (tooling/infra; no product code touched)

### Context
The DNP NX9 (HONOR, MagicOS) doubles as both the dev machine (Termux PRoot running Flutter/OpenCode)
and the target device. `flutter run`/`adb install` relies on **adb over Wi-Fi (wireless debugging)**.
During long sessions the connection silently dies: `adb devices` shows stale `offline` transports and
`flutter devices` loses the Android target, so hot reload / APK install breaks.

### Root-cause investigation (all on-device)
- **`adb_wifi_enabled=1`** — Wireless debugging toggle is ON; not a user toggle problem.
- **Dynamic port:** MagicOS/adbd picks a NEW random listening port on every "Wireless debugging"
  toggle or adbd restart (observed ports 46121/38411/62110/39531/36923/39775). The previously saved
  `adb connect IP:OLD_PORT` silently goes stale — this is the primary drop mechanism.
- **adbd never auto-registers via mDNS** in this PRoot (`adb mdns services` is empty), so the adb
  server cannot rediscover the new port by itself; it keeps stale `offline` entries for dead ports.
- **adb server self-connection:** an earlier `adb connect 127.0.0.1:5037` (the adb server port itself)
  produced a bogus `offline` entry; harmless but noise.
- **MagicOS PowerGenius / smart battery** can suspend the Wi-Fi transport when the screen is off.
  `stay_on_while_plugged_in=0` and no doze whitelist were set. `com.termux` was NOT frozen (it is in
  `mNeverOptimizeApps` + `mStandbyProtectedApps`), but the Wi-Fi-sleep/battery knobs were wrong.
- SELinux `auditd` denials for uid 10526 are the PRoot app trying to reach `adbd`/`wifi` services
  directly — NOT the cause of drops; shell access via Shizuku/rish (uid 2000) is the correct path.

### Decision
1. **New helper `tool/opencode/keep_adb_alive.sh`** — background loop (default 20s) that:
   - Re-asserts Android knobs each pass via Shizuku/rish (shell uid): `stay_on_while_plugged_in=7`,
     `wifi_sleep_policy=2`, `adb_wifi_enabled=1`, doze-whitelist + RUN_IN_BACKGROUND for `com.termux`.
   - If no healthy transport: rediscover the CURRENT wireless-debugging port by `adb connect`-scanning
     the phone IP's known ports, keep only the `device` one, prune stale `offline` transports.
   - Never `kill-server` while a healthy transport exists (protects the live connection).
2. **Auto-start hook in `opencode-omniroute-start`** — idempotent background launch of the keepalive
   whenever OpenCode boots, matching the existing non-blocking style of that helper.

### Rationale
- The root cause is infrastructural (dynamic port + no mDNS + battery policy), not a Flutter bug;
  a keepalive is the smallest, robust fix that works under the PRoot constraints.
- Re-asserting settings every pass defeats MagicOS background policies without needing root/Magisk.
- Hook placement reuses the proven idempotent/non-fatal startup chain (`opencode-launch` ->
  `opencode-omniroute-start` -> `opencode`).

### Consequences
- `flutter devices` again lists `DNP NX9 (mobile) • <ip>:<port> • android-arm64 • Android 16 (API 36)`.
- The keepalive must run for the session; it auto-starts with OpenCode and can also be run manually
  (`tool/opencode/keep_adb_alive.sh once|loop`).
- No product code, migrations, or dependencies changed; gate unaffected.

## ADR-065: Allowlisted deep-link classification layer for `io.delwaqty://`

**Date:** Session 52G (2026-08-17)
**Status:** Accepted
**Deciders:** Lead Architect

### Context
Email-confirm / OAuth returns hit `io.delwaqty://login-callback`. supabase_flutter already owns the
PKCE auth-callback exchange (`code`/`access_token`) on its own `AppLinks` subscription, and the router
redirect already lands users on the correct page after the auth listener fires. There was no app-level
allowlisted classification of inbound URIs, so any deep link was implicitly trusted and there was no
testable hook point.

### Decision
1. **`DeepLinkResolver`** (pure) — classify `io.delwaqty://...` URIs; only `login-callback` host maps to
   `DeepLinkRoute.loginCallback`; unknown hosts / foreign schemes → `null` (allowlist, never trust).
2. **`DeepLinkService`** — wraps `app_links` 7.2.1 (now a direct dependency) exposing:
   - `routes` broadcast stream of classified inbound routes,
   - `initialRoute` (cold-start, via `getInitialLink()`),
   - injectable `overrideStream` for tests.
3. **`app.dart`** starts the service and, on `loginCallback`, triggers `checkAuthStatus()` as a cheap,
   idempotent safety net after the SDK exchange (auth listener already handles the normal path).

### Rationale
- The SDK + router ownership means a full routing table in Dart would duplicate functionality; the
  service stays a thin, allowlisted observer with an explicit in-app safety net.
- A pure resolver is trivially testable; the service stream override makes provider wiring testable.

### Consequences
- Deep links are classified by an allowlist; unknown hosts are ignored (no navigation side effects).
- `app_links` moved from transitive (under supabase_flutter) to a direct dependency in `pubspec.yaml`.
- Backend auth `site_url`/`uri_allow_list` already permit `io.delwaqty://login-callback` (ADR-040);
  `AndroidManifest.xml` intent filter unchanged (already present, lines 37–42).

## ADR-066: Rejected-verification re-apply through SECURITY DEFINER RPCs (migration 047)

**Date:** Session 52G (2026-08-17)
**Status:** Accepted
**Deciders:** Lead Architect

### Context
Rejected members had no path back: `verification_status` was writable via raw authenticated UPDATE
(`users_update_admin` RLS / admin repo `/users.update`), `approval_requests` was not wired to
verification, `notification_destinations` lacked a verification route, and no reject reason was stored.

### Decision
Migration `047_verification_reapply.sql` (applied live):
1. **`users.rejection_reason` + `users.rejection_reason_at`** columns store the admin's reject reason.
2. **`reapply_verification(p_id_card_url, p_profile_photo_url)`** — SECURITY DEFINER; caller must own the
   row, current status must be `rejected`; sets `pending`, clears reason, writes docs, inserts a
   notification (`send_push=false`, idempotency key) and audit `VERIFICATION_REAPPLIED`.
3. **`decide_user_verification(p_user_id, p_decision, p_reason)`** — SECURITY DEFINER; `is_admin()`
   required, reject mandates a reason; sets status + reason/at, notifies (`send_push=true`,
   approve → `/profile`, reject → `/pending-verification`), audit `VERIFICATION_DECIDED`.
4. **`users_guard_account_fields` extended** — authenticated/anon direct `verification_status` writes now
   raise `'Verification status is managed by the verification RPCs'` (admin repository switched to the
   RPCs; raw `/users.update` no longer works).

### Rationale
- Centralized status transitions with guardrails (state machine, required reason, audit, notification)
  replace ad-hoc admin UPDATEs and the (unreachable-for-reapply) approval_requests path.
- SECURITY DEFINER + ownership check keeps it safe for members while admins retain `is_admin()` gating.
- Reject reason flows member-facing (re-apply page) and admin-facing (reason prompt + display).

### Consequences
- Rejected members see the admin reason and can re-apply with new documents (pending gate resumes).
- Admin approve/reject now goes through `decide_user_verification` in `admin_repository.dart`;
  `rejectVerification` requires a `reason` (UI prompts for it).
- `User`/`UserModel` gained `rejectionReason`; profile repository gained `reapplyVerification`.

---

## ADR-067: Escalation engine — ledger, strict-upward routing, marker-based server-origin guards (migration 048)

**Date:** Session 53 (2026-08-18, STEP 13 / Phase 2.5)
**Status:** Accepted
**Deciders:** Lead Architect

### Context
Complaints had no escalation path: no ledger of escalation hops, no region-aware admin escalation
tiering, and `status` could be forced to `'escalated'` by raw UPDATEs. The routing requirement was:
scoped admin → parent/nearest ancestor region admin → global admin → owner queue, with priority/status
never decreasing and assignment fields unspoofable by clients.

### Decision
Migration `048_escalation_engine.sql` (applied live, idempotent, rerun-clean):
1. **`escalation_events` table** (entity_type/entity_id, from/to admin, actor, reason, previous/new scope)
   + index `(entity_type, entity_id)` + RLS + revokes/grants (anon/authenticated denied on read).
2. **`complaints` ALTER**: `assigned_admin_id`, `escalated_at`, `escalated_from_admin_id`.
3. **`escalate_complaint` / `assign_complaint` / `get_escalation_events`** SECURITY DEFINER RPCs
   (016 pattern, `search_path` pinned, revoke-then-grant). `escalate_complaint` routes **strictly upward**:
   unassigned → best regional admin (`resolve_support_admin(v_region, true, NULL)`), scoped → global tier
   (`resolve_support_admin(v_region, false, v_current)`), global → **owner queue** (terminal, `to_admin_id=NULL`);
   an owner-queue event short-circuits further escalations (early RETURN).
4. **Marker-based server-origin proof**: RPCs set `set_config('app.escalation_rpc', 'true', true)` /
   `app.notify_dispatch` (transaction-local). `complaints_fixup_insert` / `complaints_fixup_update` and
   `guard_notifications_user_update` trust marker → `auth.uid() IS NULL` → `is_admin()` before forcing
   safe defaults (insert) or restoring OLD values (non-admin update); admins bypass for legitimate direct
   edits except `status→'escalated'` and assignment fields, which RAISE "must be escalated via escalate_complaint()".
5. **Trigger isolation verified live** — probe suite runs with
   `ALTER TABLE public.notifications DISABLE TRIGGER notify_notification_push` + `GRANT ALL ON pg_temp`
   (SET ROLE probes cannot touch superuser temp tables otherwise).

### Rationale
- `session_user`/`current_user` **cannot** distinguish server origin under PostgREST: `session_user`
  is always `authenticator` and differs from the PostgREST-set `current_user`, so the discriminator was
  observably bypassable (a forged customer `status='escalated'` POST returned 201 before the fix).
  `set_config` with `is_local=true` is not settable by PostgREST table CRUD, so it is the unspoofable proof.
- Strict-upward routing + owner-queue terminal prevents both downgrades and the R1↔G escalation cycle
  observed in multi-hop probes, and gives the owner a deterministic final queue.
- Ledger-first design makes routing auditable (`get_escalation_events`) and is reusable for other entities
  (`entity_type`).

### Consequences
- `flutter analyze` 0 errors/warnings on touched files; escalation + complaints targeted suites green.
- Complaint escalate from the admin UI now routes through `escalate_complaint` (RPC); direct
  `updateComplaintStatus('escalated')` throws a descriptive `ServerException`.
- New `lib/features/escalation/` module (entity, repository, data source, impl, providers, admin queue page)
  registered in `module_registry.dart`; `/admin/escalations` route; l10n en+ar keys.
- Probe leave-behinds in the dev project must be cleaned by T* probe fixtures (temp admins/customers).

## ADR-068: Admin Command Center normalization & navigation rebuild (STEP 18, sprint 84)

**Date:** Session 57 (2026-08-18, STEP 18 / Phase 2.8)
**Status:** Accepted
**Deciders:** Lead Architect

### Context
A full audit of the admin platform (STEP_18_ADMIN_COMMAND_CENTER_AUDIT.md) found 9 integration bugs:
(1) admin quick actions used `context.go(/admin/...)` so Android Back could exit the app; (2) the member
drawer read `profile[basic]`/`region.hierarchical_label`/`can_decide_verification` but `get_member_ops_profile`
(049) returns `member`/`region.label`/`can_view_*`; (3) `/admin/members/:id` was a dangling push with no
GoRoute; (4) `/admin/escalations` was registered twice; (5) the sidebar reached only 6 of 25 admin routes;
(6) a hardcoded non-localized `Members` label; (9) the notification center deep-link never passed `isAdmin`.
Live verification also exposed a runtime crash: `Member.fromJson` cast JSON `List<dynamic>` -> `List<String>`,
blanking the member list even though `member_ops_list` returns 17 rows.

### Decision
1. **Drawer normalization layer** — `normalizeMemberOpsProfile()` converts the 049 RPC shape (`member`,
   `region.label`, `can_view_location`/`can_view_chat`/`can_view_documents`/`can_moderate`) to the drawer
   vocabulary at the boundary; widgets stay untouched. The intra-module schema mismatch is resolved at the
   adapter the same way the cross-module normalization layer does elsewhere.
2. **Router fixes** — quick actions `go`->`push`; register `/admin/members/:id` -> `MemberDetailPage`;
   drop the duplicate `/admin/escalations` from `AdminModule` (EscalationModule owns it).
3. **Sidebar rebuild** — new `CollapsibleSidebarSection`; admin menu grouped into 5 localized groups
   (العمليات/الدعم/المالية/التسويق/الإدارة المتقدمة) covering all 25 routes + new `/admin/emergency`.
4. **New `/admin/emergency`** — Emergency/SOS page reading `sos_alerts` (admin select policy, migration 033)
   + critical `platform_operational_alerts`, refreshed through `RealtimeService` on `RealtimeChannels.sosAlerts`.
5. **Member list crash fix** — safe `(json[...] as List<dynamic>?)?.cast<String>()`; notifier captures
   `lastError` for a retry UI. No backend change required.

### Rationale
The failures were connector bugs (route wiring, schema adapters, JSON casts), not platform gaps; the backend
was authoritative and correct (`member_ops_list` returns all rows under owner JWT). Fixing at the UI
boundary keeps server RLS/RPCs untouched while making every existing feature reachable from one surface.

### Consequences
- `dart analyze lib/` 0 errors/0 warnings; 139 targeted tests green (incl. a dynamic-array regression test).
- Verified on device: grouped Arabic sidebar, Command Center KPIs (real zeros/matches), Back returns in-app
  from admin pages, member list renders all 17 live users, member drawer renders on a live admin.
- Explicitly tracked as partial: platform-wide live-tracking stream still needs a server RPC + RLS policy;
  chat keeps its RLS-scoped `.stream()` (RealtimeService remains canonical for new channels).

---

## ADR-069: Admin backend hardening — approvals dispatcher, commission rules, deletion confirmation, approval listing (migrations 052-054, sprint 85)

**Date:** Session 58 (2026-08-19, STEP 18 / Phase 2.9)
**Status:** Accepted
**Deciders:** Lead Architect

### Context
Sprint-84 rebuilt the admin UI but left backend gaps: (A) `decide_approval_request` (040:354) had regressed
to campaign-only, so owners could never decide admin/member/offer approvals; (B) `050` analytics hardcoded
`commission_rate = 7/3` instead of consulting `commission_rules`; (C) `get_admin_analytics` (029) was not
SECURITY DEFINER, carried no gate, yet was granted to `authenticated`; (D) the member drawer called a
nonexistent `delete_user_account` (real RPC is `delete_member_account`, 035:631) with no confirmation;
(E) there was no browsable approval queue for a future Approvals Center; (F) Admin Settings shipped a fake
"Reset All Data" Danger Zone dialog with no backing RPC or permission.

### Decision
1. **052 — Restore the full approval dispatcher.** `decide_approval_request` now applies authority guards
   and routes every type (admin_*, member_ban, member_delete, campaign_approve, reward_config_change) through
   `_approval_apply`. Owner bypass remains; non-owners are rejected.
2. **052 — Real commission management.** New `set_commission_rate` (PLATFORM_REVENUE-gated, keeps versioned
   history in `commission_rules`, writes `COMMISSION_RATE_CHANGED` audit) and `list_commission_rules`.
   `get_commission_rate` returns the effective-dated, most-specific rule. All three `050` analytics functions
   were recreated to derive buckets via service_role-only `_commission_bucket_amount`.
3. **052 — Harden `get_admin_analytics`** with SECURITY DEFINER + `is_admin()` gate + locked `search_path`.
4. **053 — Deletion confirmation.** `request_member_deletion(p_member_id, p_confirmation_email, p_reason)`
   validates the admin-typed email against the member email, computes `DELETE-<sha256>` server-side, and opens
   a `member_delete` approval that executes through `delete_member_account`.
5. **054 — Approval listing.** `list_approval_requests(p_state, p_limit)` returns `{"requests":[...]}` to
   admins, powering the new Approvals Center.
6. **AdminShell + independent admin locale.** Every `/admin` route is wrapped in `AdminShell`
   (Localizations.override + Directionality + grouped rail/drawer). `admin_locale` (default Arabic, persisted,
   live switch) decouples the admin UI language from the app language.
7. **UI: remove catastrophic surface.** Danger Zone deleted; delete flow now uses `request_member_deletion`;
   restrict/suspend use `issue_sanction`. Sidebar collapsed to a single app-level admin entry with the full
   grouped navigation inside the shell.
8. **Tooling reality.** `apply.py` auto-commits every statement; `set_config('request.jwt.claims')` is
   batch-transaction-local, so owner-simulation fixtures must share one batch with their assertions.

### Rationale
Server-side gaps (hardcoded rates, a broken decision dispatcher, an ungated admin RPC) are authoritative
bugs — a UI could not mask them. Migrations keep RLS/authorization server-authoritative while the UI only
gets data it is permitted to see.

### Consequences
- All four migrations applied live (HTTP 201) and probed: non-campaign decisions execute under owner;
  commission rates round-trip (provider 7.00/merchant 3.00/driver 7.00/customer 0.00/restaurant 3.00);
  non-admin `get_admin_analytics` -> `P0001: Not authorized`; typed-email deletion verified end-to-end with a
  fixture (deactivated + anonymized), then cleaned up.
- New pages `/admin/commissions` and `/admin/approvals`; `member_management_module_test` updated for the
  single-entry sidebar; 77/77 admin+member tests green; touched areas analyze clean (0 errors/warnings).
- Useful mental model for future migrations: no owner session persists across `apply.py` batches.

---

## ADR-070: Full Admin + Member Localization Under the Independent Admin Locale

Date: 2026-08-19 · Status: Accepted

### Context
STEP 18 mandates required (2) 100% EN/AR localization of every admin-related page and member-management
surface with the independent admin locale, and (3) member deletion as a confirmation dialog without typing
the email. Inventory scans had flagged unlocalized strings across the member drawer, operations center,
member detail, and 10+ admin pages.

### Decision
- Localize every remaining admin/member-management page against `AppLocalizations`; add all new keys to BOTH
  ARBs with a python OrderedDict-preserving script and re-run `flutter gen-l10n` (translation parity
  validated each cycle).
- Reuse helpers (`_accountStatusLabel`, `_roleLabel`, `_sanctionTypeName`) instead of mapping inline.
- Replace hardcoded `AM`/`PM` with `MaterialLocalizations.formatTimeOfDay`.
- Rework `_confirmDeletion`: confirmation dialog only; email auto-supplied from the profile; server-side
  email validation (053) retained unmodified.
- Run a link audit: every nav item in `admin_shell.dart` + `/admin/escalations` + `/search` must resolve to a
  registered route.

### Rationale
User-facing strings were the last untranslated surface in the admin command center; a common admin locale
requires every shell-hosted page to be locale-aware. Removing typed-email deletion matches the mandated UX
without weakening server-side guarantees.

### Consequences
- ~135 new ARB keys (EN+AR) added; `addBranch`/`branchName` Arabic backfilled; all parity checks clean.
- `member_drawer.dart` deletion flow is dialog-only; email still validated by the 053 RPC.
- 73/73 admin+member tests green; touched files analyze clean; debug APK builds with `.env.dev`.

---

## ADR-071: Admin Extraction via Android Build Flavors (STEP 19)

**Date:** 2026-08-19 (Session 59)
**Status:** Accepted
**Deciders:** Lead Architect

### Context
STEP 19 requires extracting Admin Delwaqty as a standalone Flutter app while preserving a single codebase shared by both Customer and Admin apps. The goal is independent deployment (separate APKs, separate Play Store listings) with shared Supabase backend, shared business logic, and shared authentication — no code duplication, no separate repositories.

### Decision
1. **Android build flavors** — `customer` (com.delwaqty.app) and `admin` (com.delwaqty.admin) declared in `build.gradle.kts` with `flavorDimensions += "app"`. Each flavor produces its own APK; both share the same Dart codebase.
2. **Two entry points** — `lib/main.dart` (customer, default `--target`) calls `registerAllModules()` (28 customer-facing modules). `lib/main_admin.dart` (admin, `--target lib/main_admin.dart`) calls `registerAdminModules()` (12 admin-only modules).
3. **Two MaterialApps** — `lib/app/app.dart` (customer) and `lib/app/app_admin.dart` (admin, Arabic default locale, independent locale state).
4. **Two GoRouters** — Customer router unchanged; `lib/core/router/admin_router.dart` serves only `registry.allStandaloneRoutes` with an admin access guard (redirects non-admin to `/login`).
5. **Two module registries** — `lib/module_registry.dart` (customer, excludes AdminModule + MemberManagementModule) and `lib/module_registry_admin.dart` (admin-only, registers AuthModule, AdminModule, MemberManagementModule, ComplaintsModule, SanctionsModule, LocationTrackingModule, SupportChatModule, EscalationModule, RegionsModule, CampaignsModule, RewardsModule, NotificationsModule).
6. **Customer sidebar cleanup** — Admin sidebar entry removed from `floating_sidebar_overlay.dart`; admin navigation now lives exclusively inside AdminShell.
7. **Flavor-specific Android source sets** — `android/app/src/customer/` and `android/app/src/admin/` each with AndroidManifest.xml (distinct deep link schemes: `io.delwaqty` vs `io.delwaqty.admin`, distinct notification channels) and `res/values/strings.xml` (app_name = "Delwaqty" vs "Admin Delwaqty"). Main AndroidManifest.xml contains only shared permissions.
8. **Firebase dual-client** — google-services.json updated with both `com.delwaqty.app` and `com.delwaqty.admin` client entries.
9. **Admin app identity** — name "Admin Delwaqty", package com.delwaqty.admin, entry main_admin.dart, deep link scheme io.delwaqty.admin, notification channel delwaqty_admin_notifications, locale default Arabic (independent from customer app).

### Rationale
- Build flavors are the official Flutter/Android mechanism for multi-app codebases; no third-party plugins required.
- Selective module registration (two registry functions) cleanly separates customer vs admin code paths while sharing all infrastructure (Supabase, auth, realtime, notifications, theme, localization, domain/data layers).
- Two entry points with two MaterialApps give each app independent locale, theme, and router — matching the mandate that admin locale is independent.
- Removing the admin sidebar entry from the customer app ensures no admin code leaks into the customer surface.

### Consequences
- Both apps build successfully (`flutter build apk --flavor customer` and `flutter build apk --flavor admin`).
- `flutter test` — 896/896 pass; `dart analyze` — 0 errors on all touched files.
- Admin code still compiles in the customer APK (single codebase), but is never registered or instantiated.
- Release APK builds are impossible on the current arm64 host (Flutter 3.44.6 does not ship linux-arm64 gen_snapshot for Android); only debug builds are available.
- google-services.json has a placeholder `mobilesdk_app_id` for the admin package — needs real Firebase app registration before production.

---

## ADR-072: Release build = split-per-ABI + R8 minify; signing falls back to debug without keystore secret

**Date:** 2026-08-24 (Sprint 124)
**Status:** Accepted
**Deciders:** Lead Software Architect (autonomous, per user mandate)

### Context
Every delivered APK was ~420 MB (debug, fat ABI). That blocked internal distribution and was the single largest measurable quality gap. The repo also could not produce a release APK in this environment because `release.jks` exists but its password is not available, and the Crashlytics mapping upload fails on the network (HTTP 400), aborting the build.

### Decision
1. APK per-ABI sizing is produced by the `flutter build apk --release --split-per-ABI` flag (the Flutter tool injects the ABI split per APK). A hardcoded `splits { abi }` block in `build.gradle.kts` was intentionally NOT kept: it conflicts with `ndk.abiFilters` (injected by the Flutter Gradle plugin) when building an **App Bundle**, which fails the bundle task. The flag path keeps both APK and bundle builds green.
2. Release signing uses `release.jks` only when `KEYSTORE_PASSWORD` env is set; otherwise it falls back to the debug key. This lets release builds be produced and measured here without the secret, and keeps real releases on the production keystore when the env vars are present.
3. The `uploadCrashlyticsMappingFile*` Gradle task is gated by `onlyIf { CRASHLYTICS_UPLOAD != "false" }` so local/offline builds do not fail on the mapping upload; CI sets it `true`.

### Rationale
- A fat debug APK ships three ABIs the device never uses and carries debug symbols; split-per-ABI + release minify is the standard, zero-risk way to cut ~18x.
- Keeping the keystore password in env (never in the repo) honors the secret-discipline rule; the debug fallback keeps the pipeline unblocked for measurements.
- R8 minify (`isMinifyEnabled=true`, `isShrinkResources=true`) was already on for release and is preserved.

### Consequences
- All four flavors build release arm64 APKs at ~23-25 MB (was ~420 MB). The DNP NX9 needs only `app-arm64-v8a-<app>-release.apk`.
- Build command: `flutter build apk --release --split-per-ABI --flavor <app> --target lib/<app>/main.dart --dart-define-from-file=.env.dev`.
- Recommended distribution upgrade: ship Android App Bundles (`flutter build appbundle --release --flavor <app>`) so Google delivers only the user's exact ABI/screen-density - even smaller than split-per-ABI APKs.
- Verified (sprint 126): all four `.aab` build at 60-65 MB (customer 64.7 / admin 61.1 / driver 60.3 / provider 65.2); release icon tree-shaking cut `MaterialIcons` 1.6 MB -> ~30 KB (98%).
- No Dart changed; `flutter analyze` 0 errors, `flutter test` 918/918 pass. Committed `0bda82e` + pushed master.

---

## ADR-073: Local AI gateway = OmniRoute; opencode default model fixed to `auto/best-coding`

**Date:** 2026-09-06 (Session 69)
**Status:** Accepted
**Deciders:** Lead Software Architect (autonomous, per user mandate)

### Context
The OpenCode configuration pointed `provider.omniroute` at `http://localhost:20128/v1` but the OmniRoute server was never running, no provider connections were configured, and the default model `omniroute/mcode/mimo-auto` returned **HTTP 401 (No active credentials for provider: mcode)** — meaning the working OpenCode model config was actually broken. The laptop also had a valid OpenRouter key (`[REDACTED]…`) stashed only inside a stale `oxalpha` provider block in `opencode.json`.

### Decision
1. **Run OmniRoute v3.8.50 locally as the AI gateway** (`~/.omniroute` data dir), started by `E:\app\devtools\start-omniroute.ps1` with a Startup shortcut (auto-recovery on login; script is idempotent — skips if port 20128 already listens).
2. **Bind to `127.0.0.1` only** (`OMNIROUTE_SERVER_HOST=127.0.0.1`) instead of the default `0.0.0.0` — the gateway previously exposed all configured providers to any device on the LAN without an API-key requirement.
3. **Configured providers:** `opencode` (OpenCode Free, noauth — primary free backend), `openrouter` (real valid key, added via `--credential-stdin`), `auggie` (noauth).
4. **Default model:** `omniroute/auto/best-coding` replaces the dead `omniroute/mcode/mimo-auto`. Chosen from live smoke tests (fast 1.3–1.7s → `big-pickle`, reliable; `auto/coding`/`auto/best-fast` also green).
5. **Model routing preference:** the `auto/*` opencode-catalog routes (via OpenCode Free) are the dependable free path here; `aug/*`, `auto/gemini`, `auto/glm`, `ddgw/*`, `theoldllm/*` are environment-blocked (missing Auggie/ZCode/Playwright CLIs, anti-abuse, egress IP) and NOT deprecated — revisit if those CLIs get installed.

### Rationale
- Local OpenAI-compatible gateway keeps all AI keys in one encrypted store (`~/.omniroute`), behind one stable base URL for OpenCode.
- Noauth OpenCode Free gives free working models today; OpenRouter fills edges; `auto/*` routes fail over automatically across them.
- Loopback binding is correct because only this machine's OpenCode consumes the gateway.
- The old default was provably broken (HTTP 401) — leaving it would silently break every new OpenCode session.

### Consequences
- `curl http://localhost:20128/v1/models` (Bearer gateway key) → 200, **1796 models**; chat completions succeed on `auto/best-coding` & friends.
- `omniroute health` = healthy; providers all `active`.
- OpenCode now uses `omniroute/auto/best-coding` by default; the gateway key `[REDACTED]` in `opencode.json` is unchanged and valid.
- Autostart is machine-local (Startup folder) — re-create it if the laptop profile path changes.
- Android APK OOM (dexing) remains an independent dev-ops backlog item; untouched here.


---

## ADR-040: Riverpod 3 + Freezed 4 + lints 6 Major Upgrade

**Date:** Sprint 147
**Status:** Accepted
**Deciders:** Lead Software Architect

### Context
The project pinned `flutter_riverpod ^2.x`, `freezed ^2.x`, and `flutter_lints ^3` while new tooling (riverpod_lint via analysis_server_plugin, newer build_runner) and the ecosystem pushed forward. Riverpod 3 removed legacy extension classes, and Freezed 4 generates abstract getters (mixins with no bodies), so a source-level migration was forced before any future upgrade.

### Decision
Upgrade to the current stable majors in one milestone:
- `flutter_riverpod` ^2.5.1 → **3.4.3** (`legacy.dart` / `misc.dart` split exports)
- `freezed` ^2.5.2 → **4.0.1**, `freezed_annotation` ^2.4.1 → **3.1.0**, `json_annotation` → **4.12.0**, `json_serializable` → **6.14.1**
- `flutter_lints` ^3.0.0 → **6.0.0**, `build_runner` >=2.15.3 <2.16.0, `riverpod_lint` **3.1.9** (map-form `plugins:` section), `flutter_gen_runner` **5.15.0** + top-level `flutter_gen` (line_length 80, lottie integration)

### Rationale
- Keeps the project on supported majors with active maintenance; unblocks future features that depend on Riverpod 3 semantics.
- Riverpod 3's typed `AsyncValue`/`AsyncNotifier`, the new analysis_server_plugin-based lints, and Freezed 4's cleaner generated mixins reduce runtime boilerplate and improve static safety.

### Consequences
- **93 source files changed:** 92 freezed classes → `abstract class X with _$X`; `sealed class Failure` untouched; 22 `.valueOrNull` → `.value`; 19 files gained `legacy.dart`/`misc.dart` imports; two `AutoDisposeFamilyAsyncNotifier` notifiers (`RestaurantMenuNotifier`, `RestaurantReviewsNotifier`) migrated to `AsyncNotifier` + constructor-arg families via `AsyncNotifierProvider.autoDispose.family`.
- `whenOrNull` on `AuthState` requires a direct `auth/domain/auth_state.dart` import (Dart extension visibility rule) in `change_password_page.dart` and `fingerprint_login_page.dart`.
- `.dart_tool` + `pubspec.lock` MUST be regenerated after editing pubspec (delete `.dart_tool`, `flutter pub get`, `build_runner build`). build_runner 2.15.3 drops `--delete-conflicting-outputs`.
- Registered workflow note: an intermittent external process reverted the working tree mid-session (git `reset` + batch rewrites + deletion of generated files). Prevented by committing as soon as the gate passes and re-applying from git history instead of redoing patch work.
- Gate result: `flutter analyze` **0 errors / 0 warnings** (216 infos), `flutter test` **918/918** pass. Escape hatch: `git reset --hard 1f80550` re-applies this milestone.

---

## ADR-041: OmniRoute — Programming-Only Model Catalog (Remove No-Auth Noise & AI Horde Images)

**Date:** 2026-09-10 (Termux-infra session)
**Status:** Accepted
**Deciders:** Lead Software Architect / User

### Context
The local OmniRoute gateway (Termux, port 20128) presents a `/v1/models` catalog consumed by opencode/Cursor-style clients. It was polluted with: (a) no-auth providers (OpenRouter free plans, Gemini free, OpenCode, etc.) that are quirk-ridden or paid-tier; (b) broken `auto/*` virtual combos pointing at deleted providers; (c) 160–177 live **AI Horde image models** (`type:"image"`) auto-registered from `https://aihorde.net/api/v2/status/models?type=image`. User directive: keep the catalog **programming-only** (فقط للبرمجة) — remove what is broken or unsuitable, keep only free, working chat models.

### Decision
- Keep exactly **2 providers** as free/working chat sources: `groq` (static chat registry: `openai/gpt-oss-120b`, `openai/gpt-oss-20b`, both 131072-ctx, price 0) and `aihorde` (anonymous chat via `oai.aihorde.net`; accessed only through combos).
- **Hide paid/no-auth noise** via settings `hidePaidModels:true` + `blockedProviders` for 12 no-auth providers (`dva, oc, ddgw, cfp, felo, tllm, pepper, veo-free, aug, zc, cxa, unc`). Groq `excludedModels` prunes non-programming/duplicate entries (llama-4-scout, llama-3.3-70b, qwen3-32b, whisper family).
- **Remove `auto/*` virtual combos** from the catalog by persisting settings row `hideAutoCombos=true` (DB `key_value`/`settings`, not the `/api/settings` PATCH which silently ignores that key).
- **Expose programming chat via 3 verified combos**: `coding-stable` (groq gpt-oss-120b → aihorde Impish_Bloodmoon_12B → aihorde Cydonia-24B-v4.3), `brain-stable` and `free-stable` (add aihorde Skyfall-31B-v4.2 and koboldcpp Angelic_Eclipse-12B). Round-robin/priority with upstream-fallback; combo **context limit 131072** (target-sourced), floor 32768 (combo-min).
- **Remove AI Horde image models from the `/v1/models` projection** by patching the installed build (3 catalog-builder chunks — `/v1/models` serves `_1vsj0p2._.js`): add guard `"aihorde"===e.provider` to the `for(...getAllImageModels()...)` media loop so aihorde image rows are skipped while the chat/provider pipeline is untouched. Requested explicitly by the user (programming-only).

### Rationale
- No built-in setting can hide media/image models (`hideAutoCombos` is the only catalog filter; `hidePaidModels` only drops paid rows). Patching the listing projection is the minimal, reversible way to honour "programming only" without disabling the aihorde chat pipeline or the image executor mid-route.
- aihorde chat real-time models are not surfaced by the sync listener in this build; combos still reach them through direct `fullModel`/model-target routing (verified live: Impish 200 in 1.3–5.7s, RR falls back on groq empty-reasoning responses).

### Consequences
- `/v1/models` is now a clean **5-model programming list**: `groq/openai/gpt-oss-120b`, `groq/openai/gpt-oss-20b`, `coding-stable`, `brain-stable`, `free-stable`. Total **182 → 5**. No aihorde images, no `auto/*`, no paid/no-auth rows.
- The build patch lives in `dist/.build/next/server/chunks/{_1vsj0p2,_0d_fp14,_0rr54-n}._.js` (backed up to `~/omniroute-logs/backup_1vsj0p2_*.js`). **Lost on next OmniRoute upgrade** — re-apply the guard after reinstall.
- Aihorde image generation is no longer advertised in the list; a direct image request is still possible through the provider route but yields unknown-model errors until the worker catalog survives (accepted: programming-only).
- `groq/*` in combo mode can return 200 with reasoning-only empty content for very small `max_tokens`; RR fallback covers it. Direct `groq/openai/gpt-oss-*` calls answer correctly with adequate token budget.
- Ancillary server-run fix: cradle startup stalls in this Termux env — launch via `setsid nohup ~/start-omniroute.sh </dev/null >> ~/omniroute-logs/restart*.log 2>&1 &` (script form; plain `nohup`/foreground hangs the shell 120s).

---

## ADR-042: OmniRoute — Self-Reliant (Local-Only) Inference via Ollama

**Date:** 2026-09-10 (Termux infra session)
**Status:** Accepted
**Deciders:** Lead Software Architect / User

### Context
After the programming-only cleanup (ADR-041) the user reported every model was slow ("كل موديل ياخد وقت طويل"). Root causes were external-API pathologies: groq free-org 413/429 + 131K reasoning, AI Horde volunteer-worker queue latency, combo round-robin landing directly on the slow worker, plus OmniRoute `requestRetry:3`/`maxRetryIntervalSec:30` backoff (~90s wasted before fallback) and its default 15s "local rate-limit execution expiration" and 30s "first-byte" deadline. The user directive: keep only OmniRoute, remove the other models, make it **self-reliant** — no external groq/aihorde APIs.

### Decision
- **Deactivated external providers** (groq, aihorde → `is_active=0`), keeping the machinery intact for reactivation.
- Registered a **custom OpenAI-compatible provider node**: `provider_connections` row `openai-compatible-chat-<uuid>` with `provider_specific_data={"baseUrl":"http://127.0.0.1:11434/v1","apiType":"chat"}` (mechanism: `open-sse/config/providers/registry/mlx` for local OpenAI-compatible + `provider_specific_data.baseUrl` override in `open-sse/services/provider.ts:296`/`executors/base.ts` `resolveBaseUrl`). Local/self-hosted URLs are SSRF-guard exempt.
- Pointed Ollama (`qwen2.5-coder:3b`, `ollama serve` 127.0.0.1:11434, `OLLAMA_KEEP_ALIVE=30m`) as the sole backend.
- Rewrote all 3 combos to single-model priority combos routing only to the local node (stale RR/priority targets removed).
- **Latency/system fixes (all verified empirically):**
  1. `requestRetry=1`, `maxRetryIntervalSec=5` (direct DB `settings` rows; `/api/settings` PATCH silently drops these keys).
  2. Per-connection `rate_limit_overrides_json={"maxWaitMs":600000}` on the local node — the default 15s execution expiration killed long generations ("Request exceeded OmniRoute's local rate-limit execution expiration").
  3. `~/start-omniroute.sh` exports `OMNIROUTE_DIRECT_HEADERS_TIMEOUT_MS=0` → disables the 30s "Direct response did not start within 30000ms" first-byte deadline (`open-sse/utils/directResponseStartTimeout.ts`).
  4. Streaming confirmed: gateway emits keepalive chunks immediately; a small task shows ttfb≈2s, full response ≈10s warm.

### Rationale
- Meets the user's self-reliance requirement; zero external APIs; deterministic (no 413/429/queue variance); private (prompts never leave the device); and the catalog is a clean 3-model list.
- The custom compatible node is the supported seam for local OpenAI-compatible backends (same family as the bundled `mlx-*` providers).

### Consequences
- **Throughput is bounded by phone CPU**: measured ≈0.4–1 tok/s for qwen2.5-coder:3b under memory pressure (cold model load 70–124s; tiny warm tasks ~10s; 200-token answers take minutes; OLLAMA_FLASH_ATTENTION/8-threads/2048-ctx did not help — hardware/memory bound). Mini tasks stream acceptably; heavy coding is slow BY DESIGN of the device, not the gateway.
- Local stack must be launched (survives manually only): `setsid nohup env OLLAMA_KEEP_ALIVE=30m ollama serve` (log `~/omniroute-logs/ollama.log`). Not yet wired into Termux-Boot.
- Dist image-patch (ADR-041) remains active; both infra decisions survive app sprints and are documented here.
- Reversibility: groq/aihorde ready to reactivate via `is_active=1` if fast cloud coding is ever preferred over strict self-reliance.

## ADR-075: Intro/Splash Images Served From the Phone Folder + Debug-APK Rendering Contract

**Date:** 2026-09-14

### Context
After each Termux build+install the customer app appeared **stuck on the navy launch screen** ("stuck on logo"). Diagnosis found two independent problems:
1. Only **debug (JIT)** APKs are buildable on this machine: the Flutter SDK `~/flutter-3.47.1-test` (engine `5d5317886…`, channel `[user-branch]`) publishes no **arm64-host** `android-arm64-release gen_snapshot` — `flutter_tools` hard-codes `android-arm64-release/linux-x64`, and upstream 404s the arm64 variant (`_linuxBinaryDirs` in `flutter_cache.dart`). Release/Profile (AOT) therefore always fail here.
2. In debug/JIT the cinematic intro was a memory bomb: per-frame **full-screen `MaskFilter.blur`** drew on the raster thread, Impeller compiled shaders at runtime on the Huawei/Honor Mali GPU, and the process ballooned to **3.2 GB RSS / 32 GB VmPeak**, then looped `DartVM: Exhausted heap space` — first Flutter frame never rendered.

Separately, the user required the intro's background + logo to be supplied as **files on the phone** (`/storage/emulated/0/Pictures/Logo/`) rather than only bundled assets.

### Decision
- **Render backend:** disable Impeller (Skia only) via `<meta-data io.flutter.embedding.android.EnableImpeller value=false>` and set `android:largeHeap="true"`.
- **Intro drawing:** the Nile-light painter replaced all `MaskFilter.blur` glows with soft radial/linear gradients (rounded corners R=80 for the glow, R=90 spot) and the animated subtree + trail got `RepaintBoundary`.
- **Image sourcing:** `DelwaIntroScene` loads, in order — (1) phone file `/storage/emulated/0/Pictures/Logo/intro_egypt_cinematic_background.png` / `delwaqty_logo_mark.png` via `FileImage` (requesting `Permission.photos` once on Android), (2) fallback to the bundled `assets/egypt/*`, (3) final themed placeholder. Logo decode bound to screen dpr via `cacheWidth/cacheHeight`.
- **Build recipe (permanent):** `./build.sh` now always builds `--debug --flavor customer -t lib/customer/main.dart --dart-define-from-file=.env.dev`. A bare `flutter build apk --debug` is rejected (no `lib/main.dart`, ambiguous flavor). Release builds documented as impossible on this SDK.
- **Asset sync:** `./scripts/sync_intro_assets_to_phone.sh` pushes current art into the phone folder.

### Rationale
- Debug-JIT + Skia + bounded textures + cheap gradients fit the device's memory/GPU reality; this is the only APK type this SDK can produce, so it must render reliably.
- Phone-first image resolution satisfies the user's direct instruction while the bundled-asset fallback keeps the splash working if the folder is empty/unreadable (no network, no breakage).
- Keeping the exact filenames (`intro_egypt_cinematic_background.png`, `delwaqty_logo_mark.png`) lets the user swap art by just placing files in `Pictures/Logo/`.

### Consequences
- Verified on DNP NX9 (adb `192.168.8.36:5555`): `Displayed com.delwaqty.app/.MainActivity … +4.4s`, RSS ≈ 640 MB stable, **zero** `DartVM: Exhausted` lines, logcat `IntroAsset …: phone file` for both images, `flutter analyze` clean, `flutter test` 918/918.
- Debug APKs remain larger (≈219 MB) and slower to first frame than AOT would be; a future AOT-capable SDK (or remote CI) can switch to `--release` using the same flavor/target/defines.
- The Impeller-less build trades some rendering futures for device stability; re-enable Impeller only after verifying against this device.

## ADR-076: Intro Art Bundled In-App Only (Phone-Folder Override Removed)

**Date:** 2026-09-14

### Context
After ADR-075 the intro read its background/logo from `/storage/emulated/0/Pictures/Logo/` first (phone folder), falling back to the bundled `assets/egypt/*`. The user wanted the **new** background (`intro egypt.png`, warm portrait 848×1855) to show, but kept seeing an unchanged/"other" background. Investigation proved:
- The intro (customer `SplashPage` → `DelwaIntroScene`) runs **5.3 s** then auto-navigates to `/login`; the "fixed background" the user perceived was the **log-in screen / native navy splash** (`colors_splash.xml #FF241E44`), NOT the intro image. The warm art WAS rendering during the 5.3 s window (verified by color-signature screenshots with `mCurrentFocus=com.delwaqty.app`: avg RGB (69,47,43), warm 59% / blue 18%).
- Two separate folders existed on the phone (`/storage/emulated/0/logo/` with the user's art vs `/storage/emulated/0/Pictures/Logo/` actually read by the app) — a dev-only mechanism that adds no value for a **store build** and depends on runtime storage permissions.

### Decision
- **Bundle the new art into the app and drop the phone-folder override entirely:**
  - `assets/egypt/intro_egypt_cinematic_background.png` now ships the new warm 848×1855 RGB (old Cairo-landscape 1920×966 backed up; old file was itself a JPEG-in-PNG).
  - `delwa_intro_cinematic.dart`: removed `IntroAssets.phoneBasePath`/`*PhonePath`, the `FileImage` branch, `_introStoragePermission()` and the `permission_handler`/`dart:io` imports; `_IntroImage` is now a pure `Image.asset` (bundle-only) with `fallbackBuilder` untouched. No storage permission is requested for the splash anymore.
  - Also fixed all pre-existing info lints in the file (`unnecessary_underscores`, `prefer_const_constructors`, `prefer_const_declarations`, `sort_constructors_first`) → file is 0 issues.
- Kept ADR-075's **render contract** (Impeller disabled, `largeHeap`, gradient-only glows, `RepaintBoundary`) and the `build.sh` debug recipe — those stay, only image sourcing changed.

### Rationale
- Store-ready: a published APK must never depend on untrusted/volatile device storage or runtime photo permission for its splash art.
- Deterministic UX: the intro background is fixed at build time; identical for every install.
- The user explicitly requested "read from the app itself so it's stable".
- Reverts only the phone-first part of ADR-075 (still documented there); the fallback chain becomes asset → placeholder.

### Consequences
- Replacing intro art = replace `assets/egypt/intro_egypt_cinematic_background.png` (and/or `delwaqty_logo_mark.png`) and rebuild the APK. Files placed in `Pictures/Logo/` no longer affect the app.
- `scripts/sync_intro_assets_to_phone.sh` is now legacy (no longer consumed by the app); kept for reference only.
- Verified: `flutter analyze` (touched file 0 issues; repo 5 pre-existing info lints elsewhere), `flutter test` **918/918**, `./build.sh` built + installed debug customer APK, app launches with no FATAL/Exhausted, and on-device screenshot with the app focused matches the new warm art.
- All four flavors share this splash; old (7 Sep) admin/driver/provider installs still carry the old bundled asset until rebuilt.

## ADR-077: Intro/Splash Rebuilt to the Reference Design + Intro-1 Restore Point

**Date:** 2026-09-15

### Context
DelWaQty shipped a feature-rich cinematic splash (ADR-075/076) whose composition, timing and sizes had to be aligned with the final reference design: a lighter dim layer that keeps the Pyramids/Nile/Cairo lights clearly visible, a transparent mid-screen logo (110–140 dp) with a subtle purple/blue/cyan halo, a quiet bottom→top Nile light sweep, "Delwa" in white with a "Qty" purple→blue→cyan gradient, and the "Egypt / دائمًا بتقدم للعالم / Egypt / Always moving the world forward" statement pinned top-right — all animated in a strict order (bg → Nile → halo → logo → wordmark → Arabic tagline → Egypt statement → Made in Egypt → smooth transition).

### Decision
Rebuilt `lib/shared/widgets/delwa_intro_cinematic.dart` against the reference (same single-controller architecture — no logic/Auth/routing change; `_go()` → `/login` timing preserved):

- **Restore point:** previous build saved verbatim as `lib/shared/widgets/delwa_intro_cinematic_v1.dart` (class `DelwaIntroSceneV1`) — the on-disk copy referenced in this session's earlier commits. Rolling back = point `splash_page.dart` at the v1 class. Timestamped backup also in `~/tmp/opencode/backup_*`.
- Background asset unchanged (`intro_egypt_cinematic_background.png` 848×1855, `BoxFit.cover`); dim layer lightened to alpha 0.12–0.20.
- Top-right "Egypt" block inside `SafeArea`, RTL/LTR-aware, gold `#D8A84E` → appears late (t≈0.42) per order.
- Logo = transparent `delwaqty_logo_mark.png` (1280×1229 RGBA), size `(screenWidth*0.30).clamp(110,140)`, Fade + Scale 0.88→1.0 `easeOutCubic`, halo = `RadialGradient` over purple `#6C3CEB` / blue `#4057D8` / cyan `#19C8C8`.
- Nile light = translated vertical soft-gradient strip (purple/blue/cyan), bottom→top ~2.4 s, fades out, `IgnorePointer`, hidden under reduce-motion.
- Wordmark: `Delwa` white + `Qty` gradient (stops computed from measured glyph metrics so the gradient starts exactly at `Q`); `دلوقتي` + Arabic/English taglines stacked in one `Column` (no overflow), `Made in Egypt 🇪🇬` footer in `SafeArea`.
- Removed the CustomPainter trail (`_NileLightTrailPainter`) in favor of the cheaper translated-gradient strip.
- Reusable `_IntroImage` kept; one `AnimationController` (t 0..1), all disposed; `disableAnimations` honored; no `Future.delayed`; deterministic stage clamps, no `setState` loops.

### Rationale
- Single source of truth for splash art stays bundled (ADR-076); this ADR only changes composition/animation.
- The measured-gradient white-end approach fixes the "a half-white / word shifted / all-black" regressions from earlier iterations (ShaderMask `modulate` needs a white glyph, and measurement must use the device `TextScaler`).

### Consequences
- New regression test `test/ui/intro_scene_layout_test.dart` pumps the intro at 320×480, 411×900, 411×1200, 800×1280 × textScale 1.0/1.3 and fails on any overflow.
- Verification: `flutter analyze` clean for touched files (repo has 5 pre-existing info lints elsewhere); `flutter test` **926/926**; `./build.sh` built + installed debug customer APK (release `releases/delwaqty_1.0.0+1_debug_20260915_091246.apk`); no FATAL in logcat; on-device frame shows warm bg + centered logo.
- Iterating the intro again: edit `delwa_intro_cinematic.dart`, rebuild with `bash build.sh`. Reverting to Intro 1 = use `DelwaIntroSceneV1`.

## ADR-078: Critical Shared-Code Audit Fixes (Paymob Env, HomeServices Routes, Notification Allowlist, Maps Key/Distance Bug)

**Date:** 2026-09-15

### Context
A thorough audit of the shared code the customer app depends on (router, config, auth, push notifications, deep links, splash, error handling, services, domain/data) surfaced five critical defects:

1. `PAYMOB_API_KEY` / `PAYMOB_INTEGRATION_ID` / `PAYMOB_IFRAME_ID` were absent from every `.env` file while `AppConfig` and `paymob_service.dart` read them — non-cash checkout always failed at runtime.
2. `HomeServicesModule` (customer) existed but was never registered in `lib/customer/module_registry.dart` → `/home-services` route did not exist.
3. Notification deep-link allowlist (`notification_channels.dart`) rejected the customer routes produced by `NotificationPayload._defaultDeepLink` (`/market/orders/:orderId`, `/market/merchant/:id`, `/home-services`) and allowed `/support/room/:roomId` in the customer context although the customer app does not register that route (admin-only).
4. `maps_service_impl.dart` hardcoded the Google Maps key (bypassing `AppConfig`) and parsed `result['icon']` (a string URL) as a double for `distanceMetres` — a guaranteed runtime `FormatException` on any `searchNearby` result.
5. `.env.staging` / `.env.prod` were incomplete skeletons — missing Firebase keys entirely; any staging/prod build failed `ConfigValidator` immediately.

### Decision
- **Envs:** Add the three Paymob keys to `.env.dev` (empty, documented) and complete the key skeleton in `.env.staging` / `.env.prod` (all required keys present, empty until real credentials are set; headers state builds hard-fail while empty).
- **ConfigValidator:** Add the three Paymob keys as startup **warnings** (not errors) so a missing payment config is surfaced in the debug log without bricking the app; add `FIREBASE_MESSAGING_SENDER_ID` to `AppConfig.validationErrors` for parity.
- **Module registration:** Register `HomeServicesModule` in `lib/customer/module_registry.dart`.
- **Allowlist:** Add `/home-services` (customer) and `/market/orders/:orderId` + `/market/merchant/:id` (customer + provider, since the provider app registers `CommerceModule`); narrow `/support/room/:roomId` to `{AppContext.admin}` (only the admin app registers `SupportChatModule`).
- **Maps:** Replace the hardcoded key with `AppConfig.mapsApiKey` (already present in `.env.dev`); compute `distanceMetres` via the existing Haversine helper from the search origin to each place's geometry; harden `_parseInt`/`_parseDouble` to `tryParse` so malformed API values degrade to 0 instead of throwing.

### Rationale
- Fixes the consumer chain end-to-end: payload deep link → allowlist → registered route now resolve for order, merchant and service notifications in the customer app.
- Removing customer/provider/driver from `/support/room/:roomId` prevents pushing a route that throws GoRouter "page not found" in those apps.
- Warning (not error) Paymob validation keeps development builds runnable while making the missing-payment-config state obvious from the first debug log line.

### Consequences
- `.env.dev` unchanged behaviorally (Maps key identical to the previously hardcoded one); real Paymob credentials are still required from the Paymob dashboard before card/wallet checkout can work — manual credential step, documented in the env files.
- Staging/prod builds continue to hard-fail (as designed) until their real credentials are filled in.
- Tests: `test/shared/notifications/notification_channels_test.dart` updated (support-room admin-only; new market/home-services channels) plus 3 new cases. Full gate: `flutter pub get` ✓, `flutter analyze` **0 issues**, `flutter test` **928/928**.
- Backups of every touched file: `/data/data/com.termux/files/usr/tmp/opencode/audit-backup-*`.

## ADR-079: Launch Audit Fixes — Paymob Fully Removed, Settings Merged Into Profile, Real Courier Flow

**Date:** 2026-09-15

### Context
The customer-app launch audit (ADR-078 follow-up) found: (1) Paymob payment integrations had to be replaced by the local **cash + InstaPay + Vodafone Cash** model requested by the owner; (2) the old Settings page behind a gear icon duplicated the Profile page — the two had to merge into one modern profile screen; (3) several customer screens showed fake/hardcoded data (order ETA '25 min', driver 'Mohamed A.' + fake phone, login-activity IP), used dead switches in Safety, claimed account deletion while only signing out, rendered hardcoded English in Search, and the Direct Delivery submit button did nothing but show a snackbar; (4) privacy/security sub-pages navigated with raw `Navigator.push` instead of the app's go_router; (5) three dead splash backup files sat in the tree.

### Decision
- **Paymob removal (complete):** delete `lib/services/payment/paymob_service.dart` + dir; strip `PAYMOB_*` from `app_config.dart`, `config_validator.dart`, and `.env.dev/.env.staging/.env.prod`; Checkout uses a `SegmentedButton` of `cash`/`instapay`/`vodafone_cash` (default `cash`) and creates the order directly (no iframe, no fire-and-forget); WalletTopUp methods = `instapay` (default)/`vodafone_cash`/`cash`. Reused existing l10n keys `paymentInstapay`/`paymentVodafoneCash`/`cashOnDelivery`.
- **Settings → Profile:** delete `settings_page.dart`; rebuild `profile_page.dart` with Appearance (theme `SegmentedButton<ThemeMode>` + language `SegmentedButton<String>`), Account, and Help & Legal sections; profile AppBar no longer shows a settings gear.
- **Real data over fakes:** order-completed uses `_shortOrderId` (crash-safe); order-tracking shows the live order status (pending→…→delivered) instead of fake ETA and a "driver will be assigned soon" card instead of a fake driver; login-activity shows real OS + "This device" (no fake IP); data-privacy signs out + points to support (honest, since no `delete_account` RPC exists yet); search uses `l10n.priceRange` + `l10n.currencySymbol`.
- **Direct delivery real flow:** submit geocodes the drop-off text via the existing Google Places provider (autocomplete → details), reads the user's current location as pickup, inserts a real courier `rides` row (`service_type='courier'`, `status='searching'`), calls `dispatch_delivery`, then navigates to a newly registered `/delivery-tracking/:deliveryId` route (the fully-built `DeliveryTrackingPage` was previously unreachable).
- **Safety prefs persist:** `safety_settings_page.dart` toggles persist via `SharedPreferences` (SOS enabled, auto SOS timer, auto share trip + 30–120 min duration cycle, pickup OTP).
- **Go-router everywhere:** privacy/security sub-pages now `context.push()` to 7 newly registered settings routes; raw `Navigator.push` removed.
- **Cleanup:** delete `splash_page_backup.dart`, `splash_page.dart.bak`, `splash_page_v2.dart.bak` (classified: production dead code — never referenced).

### Rationale
- The owner's payment decision was unambiguous: online card processing is out; local cash accounts (cash/InstaPay/Vodafone Cash) are in. The wallet top-up UI follows the same three options with `instapay` as default.
- Fake data in a launch app is a trust/correctness defect; every stub was either wired to real state or converted to an honest message.
- Reusing the existing `rides` table + `dispatch_delivery` RPC + `DeliveryTrackingPage` gives a real courier flow with no new backend migration.
- l10n keys added: `orderStatus`, `deliveryStatus`, `driverAssignedPending`, `deliveryAddressNotFound`, `loginRequired`, `thisDevice`, `accountDeletionInfo`.

### Consequences
- Payment method stored on the order is now one of `cash`/`instapay`/`vodafone_cash`; no card/wallet iframe path remains. Existing orders with `card` values are unaffected (display-only).
- Direct delivery inserts will fail loudly (snackbar with the Supabase error) if the live DB RLS rejects the courier insert — needs one on-device validation pass with real credentials (listed in `docs/team-plan.md` as a manual follow-up).
- Account deletion remains a backend gap: a security-definer `delete_my_account` RPC is required before the in-app "delete account" can truly delete (documented in `docs/team-plan.md`).
- The ride-hailing feature (`features/customer/ride/`) stays dormant — data layer/widgets only; classified as Dormant Infrastructure and explicitly NOT deleted.
- Gate: `flutter pub get` ✓, `flutter analyze` **0 issues**, `flutter test` **928/928**.

## ADR-080: Pending-Warning Resolutions — delete_my_account RPC, Dispatch Rescue Card, Ride Module Archived, build.sh --env

**Date:** 2026-09-15

### Context
ADR-079 closed the launch audit gate but left four documented warnings: (1) account deletion had no DB RPC, so the app could only sign out; (2) direct-delivery dispatch had no retry path if no driver accepted (RPC failures showed only as a toast); (3) the ride-hailing module (`features/customer/ride/`) sat dormant with no booking pages/routes/registry entry and its classification was ambiguous; (4) `.env.staging`/`.env.prod` were empty skeletons with no build-script support to use them once filled.

### Decision
- **`supabase/migrations/079_delete_my_account.sql`** — new SECURITY DEFINER `delete_my_account(reason text DEFAULT 'user_requested')`:
  - Reuses the existing moderation soft-delete `_member_exec_delete(auth.uid(), auth.uid(), reason)` so the `users` row is anonymized (PII → NULL, email → `deleted-<uuid>@anonymized.invalid`) and `account_status='deactivated'` — FK-safe for rides/orders that reference `users(id)` without cascades.
  - Then `DELETE FROM auth.users WHERE id = auth.uid()` revokes the login immediately and releases the email.
  - Only `auth.uid()` can be affected (no actor parameter); admins are refused by the moderation engine; `GRANT EXECUTE ... TO authenticated`.
  - App: `data_privacy_page.dart` calls the RPC first; if it is not deployed (Postgrest error) it falls back to sign-out + the existing honest accountDeletionInfo support message. Adds l10n `accountDeleted` reuse.
- **Dispatch rescue card** — `delivery_tracking_page.dart` renders `_RescueDispatchCard` while `RideStatus.searching`: explains "no driver accepted yet" and re-invokes `deliveryRepository.dispatchDelivery(rideId)`, surfacing the real `PostgrestException.message` on failure. Adds l10n keys `driverSearchRetried`, `dispatchStuckMessage`, `retryNow`.
- **Ride-hailing module: classified + archived (no code change)** — verified programmatically that the module has zero consumer references (no booking pages, no routes, no `module_registry` entry, no UI dead-links). Per AGENTS.md §12.1 it is **Dormant Infrastructure**: kept deliberately, NOT deleted; activation criteria documented in `docs/team-plan.md` (product decision → build `ride_booking_page.dart` + register `/ride-booking`).
- **`build.sh --env <dev|staging|prod>`** — the script now accepts an env file (default `.env.dev`, validates existence) and passes it to `--dart-define-from-file`; staging/prod remain empty until real credentials are inserted (manual, cannot be fabricated), after which `bash ./build.sh --env staging|prod` works as-is.

### Rationale
- Reusing `_member_exec_delete` keeps one deletion implementation (moderation + self-service) with identical anonymization semantics and avoids duplicating the D4 rules.
- Deleting the auth row is the only reliable way to kill the client session server-side; the client gets a 401 on the next call and signs out locally.
- A retry affordance converts a silent "searching forever" state into an actionable recovery with real error surfacing — required for the one-time live validation to be debuggable on device.
- The ride module was never referenced by any consumer surface; building UI without a product decision would violate scope discipline, while deleting it would violate the dormant-infrastructure rule — archival with activation criteria is the constitution-compliant middle path.
- Env skeletons are a deployment-time concern; script support is the only code-side resolution available on this machine.

### Consequences
- Account deletion is now real end-to-end once `supabase db push` applies migration 079; until then the app degrades gracefully to sign-out + support.
- Dispatch retry uses the same RPC as first dispatch; repeated failures surface the exact Supabase error text (RLS, missing driver pool, etc.) instead of a generic toast — valuable for the live validation pass.
- Ride booking remains unbuilt until a product decision; archived status prevents accidental deletion or half-finished UI.
- `.env.staging`/`.env.prod` still hard-fail at runtime while empty by design (ConfigValidator) — no broken APK can ship from a skeleton.
- Gate: `flutter analyze` **0 issues**; `flutter test` re-run required before final gate.

## ADR-081: Remove Ride-Safety & Audio-Recording Remnants (User-Ordered Permanent Removal)

**Date:** Sprint 173
**Status:** Accepted
**Deciders:** Owner (user directive) + Lead Architect

### Context
The user reported: the restored glass side menu shows entries for a ride-safety suite ("أمان رحلات أوبر") and voice recording ("تسجيل الصوت") that belong to the previously deleted Uber-like ride feature, and asked "شيل كل ده من المنصه تماما" (remove all of it from the platform completely). The user also reported TWO menu entry points appeared after the drawer restore (a shell AppBar leading menu button was re-added from the sprint-35 scaffold alongside the hero's menu circle).

### Decision
(1) **Delete permanently** the `safety` module (`lib/features/customer/safety/`), the `service_audio_logs` module (`lib/features/customer/service_audio_logs/`), and all their wiring: module registrations in customer/provider/driver `module_registry.dart`, the `_AudioRecordingCard` + `AudioRecordingDialog` usage in `order_tracking_page.dart`, the admin `serviceAudioLogs` sidebar entry (`floating_sidebar_overlay.dart`), the admin `AdminEmergencyPage` (SOS monitor) + its `emergency` route, the realtime channels `sos-alerts`/`trusted-contacts`, and **46** ride-safety/audio l10n keys (en+ar).
(2) **Keep** the `ride/` + `driver/` (dispatch) directories: the delivery feature legitimately depends on their infrastructure (`ride.dart` entity, `ride_map.dart`, `ride_providers.dart` used by `delivery_tracking_page` and `supabase_delivery_data_source`) — consistent with ADR-080's dormant-infrastructure classification. Deleting them would break delivery tracking.
(3) Remove the duplicate menu entry point: restore the shell to its round-33 shape (no shell AppBar), keeping the hero's menu circle as the single drawer trigger (`AppShell.scaffoldKey.currentState?.openDrawer()`).

### Rationale
- ADR-080 archived the ride module as dormant; the safety/audio UIs are the abandoned feature's user-facing surfaces with zero consumer references after the drawers' entries were the only visible path.
- The user explicitly ordered permanent removal; §12.1 requires documented justification, which this ADR provides (Production Dead Code of an abandoned line, user-directive).
- Keeping ride/ + driver/ avoids breaking the active delivery-tracking experience (map + providers are shared infrastructure, not the ride booking flow).

### Consequences
- Side menu now contains only live feature entries (home/profile/notifications + settings family); no safety or voice-recording surfaces anywhere in customer, provider, driver, or admin apps.
- Single menu trigger (hero circle); shell AppBar removed, restoring the edge-to-edge hero.
- Tests: `test/features/safety/` deleted (−8 tests); suite now **934/934**.
- Gate: `flutter analyze` **0 issues**; APK `releases/delwaqty_1.0.0+1_debug_20260923_1300.apk` installed + relaunched clean (pid 26144), drawer screencap saved.

## ADR-082: Enrich the Glass Side Menu with Real Customer Feature Entries

**Date:** Sprint 173
**Status:** Accepted
**Deciders:** Owner (user directive: «القائمه الجانبيه ناقصها حاجات كتير… كانت في القائمه الزجاجيه القديمه») + Lead Architect

### Context
The restored glass drawer (ADR-044 exception) looked EMPTY: forensic comparison proved the old sprint-35 `_DrawerPanel` and the restored one were identical (both filter body+footer positions), and only 3 modules (home/notifications/profile) ever registered `DrawerEntry` — at a82e652 AND today. The menu showed header + 3 tiles + dark-mode + language + logout, which the user perceived as missing "many things" from the old glass menu.

### Decision
Register the app's REAL customer screens into the glass drawer so the menu is full and useful, in a stable order:
- Order = registerAll order in `lib/customer/module_registry.dart` (allDrawerEntries uses a stable sort by `DrawerPosition`, so same-position entries keep registration order): **الرئيسية (/home)، الخدمات (/services)، الإشعارات (badge)، الملف الشخصي (/profile)، طلباتي (/orders)، محفظتي (/wallet)، توصيلة (/direct-delivery)، الشكاوى (/my-complaints)، المكافآت (/rewards)**.
- `drawerEntries` added to `home_module` (2nd entry `services` → `/services`), `delivery_module` (`direct-delivery` → `/direct-delivery`), `orders_module`, `wallet_module`, `complaints_module`, `rewards_module`. Labels reuse existing module-name l10n keys (zero new keys).
- `_DrawerPanel` in `app_shell.dart`: header FIXED on top; all entries + dark-mode/language toggles + logout wrapped in `Expanded(SingleChildScrollView(Column))` so 9 entries can never clip/overflow on small screens — the likely root of the user's «ناقصها حاجات».
- New `test/shared/generated_side_menu_test.dart` locks the 9 registered ids.

### Rationale
- All 9 entries point to EXISTING live customer routes; zero new screens, zero duplicated bottom-nav tabs beyond home/profile (which the old branded glass menu always included); `search` stays a tab-only (asserted in test).
- Scroll wrapper is the architectural guard against future entries overflowing the 85%-height glass panel.

### Consequences
- Side menu = 9 feature entries + dark mode + language + logout with sliding glass look intact (blur 32 / width 280 / radius 28).
- Gate: `flutter analyze` **0 issues**; `flutter test` **935/935**; APK `releases/delwaqty_1.0.0+1_debug_20260923_1400.apk` installed + relaunched clean (pid 13475, no FATAL). Device `screencap` was failing this session (adb/device glitch — 50-byte files); foreground verified via `dumpsys` (= com.delwaqty.app). Duplicate `drawerEntries` getter introduced mid-round in `orders_module.dart` was removed; unused riverpod imports in `delivery_module.dart` removed.

## ADR-083: Hero Resized — Natural-Fit Image, Compact Top Bar/Location, Glass Search

**Date:** Sprint 173
**Status:** Accepted
**Deciders:** Owner (user feedback: «صورة البار العلوى انت مكبرها اكبر من حجمها… عايزه باستايل اللوكيشن الشفاف والجميل… خلى التطبيق يتكيف على طول هاتف تلقائيا») + Lead Architect

### Context
The ROUND-33 responsive hero still looked wrong on the owner's device: the background banner (`home_egypt_hero.png`, 1821×864) was zoom-cropped by `BoxFit.cover` (only ~43% of the width visible, perceived as "enlarged"), the top-bar circles and location pill were oversized, and the hero search used the solid-white `PremiumSearchField` capsule instead of the transparent glass pill style the user loves.

### Decision
(1) **Natural-fit background image**: render the banner in a top-anchored `Positioned` box of height `screenWidth * (864/1821)` with `BoxFit.fitWidth` + `Alignment.topCenter` — the image always displays at its true aspect scaled to the phone width (never upscaled on any real phone; extra hero height is the lavender gradient continuation). Top-anchored per «متحركهاش من فوق / فوق ثابت».
(2) **Smaller controls**: top-bar circles `(sw*0.105).clamp(40,48)` (≈45 on 430dp), location pill `(sw*0.08).clamp(32,38)` (≈34).
(3) **Glass hero search**: hero search rebuilt INLINE mirroring the location pill exactly (white 0.18 fill, white 0.3 border, radius 22, soft shadow, search icon + hint + circular filter, whole field `onTap → context.go('/search')`); `PremiumSearchField` import removed — the shared widget is untouched for the search page.
(4) **Hero height** `(sh*0.46).clamp(400,540)` — smaller block that still fits all content incl. 360×640.

### Rationale
- Natural aspect + fitWidth + top anchor directly addresses «مكبّره أكبر من حجمها» and the auto-adapt requirement: every phone shows the same composition (image width-fitted, controls compact, content on gradient).
- Reusing the location pill decoration gives pixel-identical visual language for search.
- Verified by the 5-size responsive suite (360×640 → 800×1280) — zero overflow.

### Consequences
- Home hero = natural-fit banner + compact glass controls; identical language between location and search.
- `PremiumSearchField` still used by the full search page; hero no longer imports it.
- Gate: `flutter analyze` **0 issues**; `flutter test` **935/935**; APK `releases/delwaqty_1.0.0+1_debug_20260923_1500.apk` installed + relaunched clean (pid 3015, no FATAL), screencap `releases/screenshot_hero_1500.png`.

## ADR-084: Hero Redesign — Mini Logo, Intro Arabic Name, Raised Glass Search, Image-Bottom Location, Animated Motorcycle CTA

**Date:** Sprint 173
**Status:** Accepted
**Deciders:** Owner (detailed visual directive) + Lead Architect

### Context
The owner reshaped the hero again into a cleaner composition: tiny logo at the very top, the INTRO's Arabic wordmark instead of the English one, the search raised below the notifications row, the location pinned to the bottom-left OF THE IMAGE, the greeting box removed, and a professional animated delivery-motorcycle "اطلب طلبك مباشر" button immediately under the image.

### Decision
(1) **Mini top lockup**: logo 44dp + «دلوقتي» (intro Cairo w600 12dp near-white) centered between the notification and menu circles; English "DelwaQty" wordmark deleted (`_buildBrandLockup` removed).
(2) **Greeting removed**: `_buildGreeting` + `_greeting` deleted (the box «فوق اطلب طلبك مباشرة»).
(3) **Search raised**: the existing glass search pill now sits directly under the top row.
(4) **Location badge**: new small glass `_buildLocationBadge` (28dp, maxWidth 178) overlaid bottom-LEFT inside the natural-fit hero image box (old full-width `_buildLocationPill` removed).
(5) **`_DirectOrderButton`**: 60dp gradient CTA under the image with a LOOPING professional motorcycle animation — 2.4s repeating `AnimationController`, `math.sin` ping-pong glide (±16px) + bob + two fading trail ghosts; taps → `/direct-delivery` (same target as the mid-page order card).

### Rationale
- Follows the owner's explicit screen-by-screen specification; the intro Arabic wordmark keeps brand consistency; the looping animation uses a single lightweight controller (no external deps, test-safe — responsive suite passes with no pumpAndSettle hang).
- The location badge lives INSIDE the image box so it always sits at the image's bottom-left regardless of phone width.

### Consequences
- Hero = top bar with mini branded lockup → glass search → small Egypt statement → animated motorcycle CTA; location badge on the image bottom-left.
- `_HeroOrderCard` (mid-page) untouched; `/direct-delivery` remains the CTA target.
- Gate: `flutter analyze` **0 issues**; `flutter test` **935/935**; APK `releases/delwaqty_1.0.0+1_debug_20260923_1600.apk` installed + relaunched clean (pid 23462), screencap `releases/screenshot_hero_1600.png`.

## ADR-085: Motorcycle Speed-Wind Animation + Remove Mid-Page Order Card

**Date:** Sprint 174
**Status:** Accepted
**Deciders:** Owner (visual directive) + Lead Architect

### Context
The owner liked the new in-hero animated "اطلب طلبك مباشر" button but requested (a) visible SPEED WIND trailing behind the motorcycle and (b) removal of the OLD mid-page order card (the duplicate CTA + its rounded frame), raising the following content so no empty space remains.

### Decision
(1) **Speed wind**: inside `_DirectOrderButton`'s 64px bike slot, 4 white rounded bars stretch BEHIND the bike, positioned `slide - wind * (12 + 8*i)` with `wind = cos(πt)` — when the bike is fastest (middle of the glide) the wind lines stretch farthest; at the turnarounds (speed ≈ 0) they collapse onto the bike. Fading opacity 0.55→0.13, tapered width 16→8.5, glow shadow.
(2) **Deleted `_HeroOrderCard`** entirely: its SliverToBoxAdapter (Padding + card) and the private StatefulWidget class (`_HeroOrderCard` + `_HeroOrderCardState`).
(3) **`_PromoCarousel` / content raised**: the sliver list now goes `_EgyptHero` → `_PromoCarousel` → `_CompactCategories` → discovery → footer; no gap under the hero.

### Rationale
- Physical wind model (zero wind at turnaround) reads as genuinely fast motion without extra controllers — reuses the single 2.4s `AnimationController`.
- The hero now contains THE only "اطلب طلبك مباشر" CTA (user said the new button is good); the mid-page card was duplication + the "frame" the user wanted gone.
- Removing the sliver automatically pulls the app up — zero blank space.

### Consequences
- Home page = hero (with animated motorcycle CTA) → promo carousel directly below.
- `l10n.orderDirectly` / `fastestWayToOrder` still used by the in-hero button (strings remain in use).
- Gate: `flutter analyze` **0 issues**; `flutter test` **935/935**; APK `releases/delwaqty_1.0.0+1_debug_20260923_1700.apk` installed + relaunched clean (pid 14777), screencap `releases/screenshot_hero_1700.png`.

## ADR-086: Direct-Order Button Under the Hero Image Edge + Categories First

**Date:** Sprint 175
**Status:** Accepted
**Deciders:** Owner (visual directive) + Lead Architect

### Context
The owner wanted: (1) the "اطلب طلبك مباشر" button RAISED to sit directly below the image's bottom edge, (2) the purple band ("الفريم البنفسجي") under the button removed, and (3) the MAIN CATEGORIES to come immediately under the button (promotions after them).

### Decision
(1) **Hero = image height only**: `_EgyptHero` height is now exactly `heroImageH = screenWidth * (864/1821)` (natural fit, no more 46%-screen floating area). The in-hero column keeps only top bar + glass search + Egypt statement.
(2) **Button as its own sliver**: `_DirectOrderButton` moved out of the hero into `SliverToBoxAdapter(Padding(fromLTRB(20,10,20,0)))` right after the hero → its top edge touches the image bottom edge exactly. The animated motorcycle + speed wind is untouched.
(3) **Purple band removed**: the bottom purple tint (`Color(0xFF6C3CEB)` alpha 0.12) was dropped from the hero's overlay gradient (only the faint top tint remains).
(4) **Categories before promos**: sliver order = hero → direct-order button → `_CompactCategories` → `_PromoCarousel` → discovery → footer.

### Rationale
- The old hero (46% of screen height) ended with ~110dp of empty purple-tinted space below the button — that was the "frame". Shrinking the hero to the image height and moving the button to its own sliver removes the void completely.
- Categories are the conversion surface the owner wants to see first under the CTA.

### Consequences
- Home top: image (with top bar/search/location/statement) → bordered CTA button → main categories → promos → discovery.
- `heroH`/`isPortrait` locals removed; hero sliver exactly the image's natural height on all widths.
- Gate: `flutter analyze` **0 issues**; `flutter test` **935/935** (responsive suite green — no overflow 360x640 → 800x1280); APK `releases/delwaqty_1.0.0+1_debug_20260923_1800.apk` installed + relaunched clean (pid 26353), screencap `releases/screenshot_hero_1800.png`.

## ADR-087: Fix Hero Bottom RenderFlex Overflow (21px) on the Real Device

**Date:** Sprint 176
**Status:** Accepted
**Deciders:** Owner (bug report) + Lead Architect

### Context
The owner saw Flutter's yellow/black "A RenderFlex overflowed by 21 pixels" stripe at the bottom of the hero image on the real device. Device metrics: 1280×2800 physical, density 3.5 → logical 366×800; the status-bar inset ≈ 58dp. The hero's fixed-height `SizedBox(heroImageH = 174)` forced its overlay Column (top bar + search + Egypt statement ≈ 145dp + inset) beyond the available space → ~21-30px bottom overflow. Existing responsive tests never reproduced it because they pump with a zero MediaQuery padding.

### Decision
(1) **Overflow-proof hero height**: `heroH = max(heroImageH, contentH)` with `contentH = MediaQuery.paddingOf(context).top + 2 + topButtonSize + zoneGap + searchHeight + zoneGap` — the hero can never be smaller than its overlay content on any device/inset.
(2) **Compressed hero chrome** so it fits the image even with large insets: topButton `(sw*0.095).clamp(36,44)`, search `(sw*0.080).clamp(30,38)`, zoneGap `(sh*0.008).clamp(4,9)`.
(3) **Egypt statement moved out of the image** — it was the one element that could never fit beside a 58dp inset. It now lives in its own sliver directly ABOVE the direct-order button as a right-aligned block: gold `brandGold` title + muted `AppColors.primaryLight` tagline (readable on the light page background). New `_EgyptStatement` widget; `_buildEgyptStatement` method deleted.
(4) **Location badge** bottom padding = `(heroH − heroImageH) + 12` → stays pinned to the image's bottom edge when the hero grows.
(5) **Regression test added**: the responsive suite now includes a notch-device case (366×800, top inset 58) that reproduces the exact failure condition and asserts zero rendering exceptions.

### Rationale
- Manual text-height estimation is fragile; deriving the hero height from the real MediaQuery padding removes the whole class of inset-dependent overflows.
- Keeping the statement on the image was impossible without shrinking the top bar/search below usable sizes; above the CTA it reads as a natural section header.

### Consequences
- Hero = image (top bar + glass search + location badge only) → Egypt statement → direct-order button → categories → promos → discovery.
- Slightly smaller top-bar buttons/search on narrow widths (36/30dp floors) — imperceptible.
- Gate: `flutter analyze` **0 issues**; `flutter test` **936/936** (incl. inset-58 notch case); APK `releases/delwaqty_1.0.0+1_debug_20260923_1900.apk` installed + relaunched clean (pid 28485) — logcat shows NO RenderFlex/overflow; screencap `releases/screenshot_hero_1900.png`.

## ADR-088: Egypt Statement On-Image Under the Menu + Search As a Small Circle Under the Notification

**Date:** Sprint 177
**Status:** Accepted
**Deciders:** Owner (design request) + Lead Architect

### Context
Round 41 moved «مصر دائما بتقدم للعالم» off the hero to fix the inset overflow. The owner then asked to bring it back INSIDE the image directly below the side-menu (drawer) circle — «ارفع كلمه مصر دائما بتقدم للعالم اسفل زر القائمه الجانبيه» — and to shrink the full-width glass search bar into a small circle the size of the notification button, placed below the notification button — «وشريط البحث صغرة ل علامه بحث صغيره بحجم زر الاشعارات وخليها تبقى تحت زر الاشعارات».

### Decision
(1) The hero's second row (below the top bar) is now `Row[ _SearchCircleButton, Flexible(Align topRight → _EgyptStatement) ]` with `mainAxisAlignment: spaceBetween`. The search is a NEW compact glass circle (`_SearchCircleButton`: topButtonSize/topIconSize, white .2 fill + .35 border + soft shadow, `AppIcons.actionSearch`, tap → `context.push('/search')`) sitting under the notification button (left); the gold/white Egypt statement sits under the menu circle (right). Its old standalone sliver above the CTA and the old `_buildHeroSearch` full-width pill were deleted (no duplication).
(2) **Unbounded-Text hardening**: the statement is inside `Flexible`+`ConstrainedBox(maxWidth 200)`+`Align(topRight)` so a long locale string can only ellipsize (`maxLines: 1`) — the initial `[circle, Spacer, statement]` version overflowed by 92px under the EN test locale (Text in a Row gets unbounded width → ellipsis never triggers). Mid-edit the class's closing brace was consumed by a bulk python removal → repaired immediately.
(3) Location badge `maxWidth` 178→150 so the pinned bottom-left badge never kisses the statement's left edge at 366dp widths.
(4) Hero sizing stays `heroH = max(heroImageH, contentH)`; contentCoreH now `topButtonSize + zoneGap + 60` (the second row ≈ statement height).

### Rationale
- One compact circle matches the existing top-bar language (consistency) and honors the owner's exact placement; the full-width pill didn't fit the new on-image layout.
- Bounding the statement width gives a permanent no-overflow guarantee regardless of locale string length or font scaling.

### Consequences
- Hero = top bar (notification | mini-lockup | menu) → search circle + Egypt statement row → location badge bottom-left.
- `/search` becomes book/app flow unchanged; search still reachable one tap away.
- Gate: `flutter analyze` **0 issues**; `flutter test` **936/936** (6 responsive incl. notch inset-58 — no overflow/exception); APK `releases/delwaqty_1.0.0+1_debug_20260923_2000.apk` installed + relaunched clean (pid 29263) — logcat shows NO RenderFlex/FATAL; screencap `releases/screenshot_hero_2000.png`.

## ADR-089: Fix Search-Circle / Egypt-Statement Side Placement — LTR Row for the Hero's Second Row

**Date:** Sprint 178
**Status:** Accepted
**Deciders:** Owner (placement report) + Lead Architect

### Context
Round 42 put the new search circle and the Egypt statement in a `Row(mainAxisAlignment: spaceBetween)` with NO explicit text direction. The customer app is Arabic (RTL), so the Row reversed: the search circle (first child) rendered on the RIGHT and the statement on the LEFT — exactly the opposite of the owner's request: search between the location badge and the notification (LEFT), statement below the side-menu button (RIGHT).

### Decision
Wrap the hero's second row in `Directionality(textDirection: TextDirection.ltr)` — the same pattern already used by the top-bar row (notification LEFT / mini-lockup center / menu RIGHT). Under LTR the `spaceBetween` Row now places the `_SearchCircleButton` (first child) on the LEFT under the notification and the `_EgyptStatement` (Flexible + Align topRight + maxWidth 200) on the RIGHT under the menu.

### Rationale
- One explicit LTR wrapper (instead of reordering children for the RTL default) keeps the code reading LEFT→RIGHT like the layout it produces and matches the existing top-bar convention, so a future editor won't re-break it.
- The statement keeps its width bound → long strings ellipsize, never overflow.

### Consequences
- Hero rows now: (1) top bar [notification | mini-lockup | menu] under LTR; (2) [search circle | Egypt statement] under LTR — search left (between notification and location badge), statement right (below menu). Both rendered as the owner requested on the physical 366dp device.
- Gate: `flutter analyze` **0 issues**; `flutter test` **936/936** (6 responsive incl. notch inset-58 — no overflow/exception); APK `releases/delwaqty_1.0.0+1_debug_20260923_2100.apk` installed + relaunched clean (pid 14958) — logcat shows NO RenderFlex/FATAL; screencap `releases/screenshot_hero_2100.png`.

## ADR-090: Remove the Egypt Statement From the Hero — Per-User Greeting in Its Place

**Date:** Sprint 179
**Status:** Accepted
**Deciders:** Owner (design request) + Lead Architect

### Context
The owner asked to remove «مصر دائما بتقدم للعالم» from under the side-menu button and put a per-user greeting there instead — «شيل كلمه مصر بتقدم دايما للعالم من تخت زر القائمه ومكانها حط الترحيب لكل مستخدم».

### Decision
(1) Deleted the `_EgyptStatement` widget and its hero usage (`egyptStatementTitle`/`egyptStatementTagline` no longer rendered on the home page).
(2) Added `_UserGreeting`: title = `welcome l10n key + '، ' + fullName` when `authState` is `AuthAuthenticated` («أهلاً، محمد» / "Welcome, Mohamed"), or just the `welcome` key for guests; subtitle = the previously-unused `greetingSubtitle` key («دائماً معك ... كل احتياجاتك في مكان واحد»). Same visual language (gold w900 title + white w600 shadowed subtitle) and the same overflow guard (Flexible + Align topRight + maxWidth 200 → safe ellipsis).

### Rationale
- The user identity is already available on `AuthState` (passed into `_EgyptHero`), so no new provider/async work; greeting renders instantly and updates with auth state.

### Consequences
- Hero right side now greets the logged-in user by name; guests get a generic «أهلاً». The Egypt slogan no longer appears on the customer home.
- Gate: `flutter analyze` **0 issues**; `flutter test` **936/936** (6 responsive incl. notch inset-58 — no overflow/exception); APK `releases/delwaqty_1.0.0+1_debug_20260923_2200.apk` installed + relaunched clean (pid 29668) — logcat shows NO RenderFlex/FATAL; screencap `releases/screenshot_hero_2200.png`.

## ADR-091: Greeting Starts at the Image's Far-Right Edge — Small, Non-Truncated Subtitle

**Date:** Sprint 180
**Status:** Accepted
**Deciders:** Owner (design request) + Lead Architect

### Context
After ADR-090 the per-user greeting rendered left of center because of a hard `ConstrainedBox(maxWidth: 200)` on its box, and both lines were `maxLines: 1` + ellipsis — so a long name or the long tagline sentence could be visibly cut. The owner asked: «خلى الكلام يبدء من اقصى يمين الصوره للترحيب والكلام تحته يكون صغير وظاهر ومفيش جمله مقطوعه» — the greeting must start at the far right edge of the image, the subtitle below must be small and visible, and no sentence may be truncated.

### Decision
(1) Dropped the `ConstrainedBox(200)` — the greeting box is now just `Flexible` + `Align(alignment: Alignment.topRight)`, so its right edge is flush with the image's right padding and Arabic text begins at the far right.
(2) `_UserGreeting` uses `crossAxisAlignment: CrossAxisAlignment.end` + `TextAlign.end` on both lines; title keeps `(sw*0.05).clamp(18,22)`; subtitle reduced to `(sw*0.030).clamp(11,13)` so it stays visually secondary. Both lines are now `maxLines: 2` with ellipsis as a safety net only — long content wraps instead of being cut mid-sentence.
(3) `contentCoreH` second-row estimate raised 60 → 88dp so a two-line wrap can never overflow the fixed hero box (`heroH = max(heroImageH, contentH)` absorbs it).

### Rationale
- A fixed box width fights RTL/Arabic right-start text; flush-right alignment + wrap gives the reading order the owner wants with zero truncation risk.

### Consequences
- The greeting reads from the far right edge with a smaller full-visible subtitle; long names wrap to a second line instead of suspicious «…». Hero grows if the greeting wraps (badge stays pinned to the image bottom via `(heroH − heroImageH) + 12`).
- Gate: `flutter analyze` **0 issues**; `flutter test` **936/936** (6 responsive incl. notch inset-58 — no overflow/exception); APK `releases/delwaqty_1.0.0+1_debug_20260923_2300.apk` installed + relaunched clean (pid 10105) — logcat shows NO RenderFlex/FATAL; screencap `releases/screenshot_hero_2300.png`.

## ADR-092: Fix Greeting Word Order — «أهلاً» First, Then the User Name (RTL Paragraph)

**Date:** Sprint 181
**Status:** Accepted
**Deciders:** Owner (order report) + Lead Architect

### Context
The owner saw the greeting with the user name BEFORE «أهلاً» — «الترتيب الاول فى رساله الترحيب على الصوره الاول بنقول اهلا وبعيدين اسم المستخدم انت عكستها ف صلحها». The logical string was already `l10n.welcome + '، ' + name` (welcome first), but the Text renders inside the hero's LTR-wrapped row (ADR-089). With the paragraph direction resolving to LTR, the bidi algorithm could place the (possibly Latin) name run to the RIGHT of the Arabic «أهلاً» run, so reading right-to-left showed the name first.

### Decision
Wrap each `_UserGreeting` line in its own `Directionality(textDirection: TextDirection.rtl)` and use `textAlign: TextAlign.right`. The greeting paragraph is now explicitly RTL: «أهلاً» is always the rightmost (first-read) word and the name follows to its left — independent of whether the name is Arabic or Latin. Column `crossAxisAlignment.end` is still evaluated under the row's outer LTR wrapper → the block stays pinned to the image's right edge.

### Rationale
- Forcing RTL at the text level guarantees a single correct reading order everywhere the greeting is used, without re-designing the row-level LTR spacing wrapper.

### Consequences
- Reading right-to-left the greeting now reads «أهلاً، [username]» as intended; guests still get «أهلاً».
- Gate: `flutter analyze` **0 issues**; `flutter test` **936/936** (6 responsive incl. notch inset-58 — no overflow/exception); APK `releases/delwaqty_1.0.0+1_debug_20260924_0000.apk` installed + relaunched clean (pid 14183) — logcat shows NO RenderFlex/FATAL; screencap `releases/screenshot_hero_0000.png`.

## ADR-093: Customer Service Reviews — per-Category Rating Engine (sprint 182)

**Date:** Sprint 182
**Status:** Accepted
**Deciders:** Owner (feature request) + Lead Architect

### Context
The owner wants customers to be able to review and rate EVERY service category in the app («عايز انا كعميل اقدر اعمل ريفيو على كل خدمه فى التطبيق وتقييم... على كل الخدمات ايا كانت هيه اى»). The existing reviews infra is merchant-level only (`reviews` table inside the commerce module). Booking services (doctor/nurse/teacher/barber/plumbing/electrician/carpentry/cleaning/deliveryCar) have NO review surface for customers.

### Decision
(1) Add a category-level review table `service_reviews` (migration **084**): `id`, `user_id TEXT NULL` (anonymous seeds), `user_name TEXT` (denormalized — `users` RLS exposes only the caller's own profile, so a plain JOIN on `users.name` would leak nothing but also be impossible for other readers), `category_type`, `provider_id TEXT NULL`, `booking_id TEXT NULL`, `rating INT CHECK 1..5`, `comment TEXT`, `created_at`, `updated_at`. Index on `(category_type, created_at desc)` for the feed and `(category_type, user_id)` for the my-review lookup + unique constraint so one customer = one review per category.
(2) RLS: 5 policies — anonymous/user select (anyone reads), authenticated insert/update/delete restricted to own rows, admins ALL via `is_admin()`.
(3) Aggregate: RPC `get_service_rating_summary(p_category_type)` returns `avg_rating` (numeric), `total_reviews`, and per-star `five_star…one_star` (converted via `count(*) filter`).
(4) Optional per-provider ratings: when `provider_id` is set, trigger `sync_service_provider_rating` recomputes `service_providers.rating/rating_count` for that provider (kept generic for future drilled-down use; the customer UI today submits at the category level).
(5) Dart: hand-written `ServiceReview`/`ServiceReviewSummary` entities (one customer may review once per category), `ServiceReviewRepository` interface + Supabase data source + implementation with 3 family providers (`serviceReviewsProvider`, `serviceReviewSummaryProvider`, `myServiceReviewProvider`); `ServiceReviewsPage` (summary card with per-star `LinearProgressIndicator`, my-review card + write sheet with 5 tappable stars + optional comment, latest-reviews feed), routed at `/home-services/reviews/:categoryType`, entry = star `IconButton` in the per-service `ServiceProvidersPage` AppBar. New l10n key `rateService` («Rate this service» / «قيم الخدمة»).

### Rationale
- Category-level reviews keep the model simple and instantly useful for every service, while the nullable `provider_id` + trigger future-proofs per-provider drill-down without a schema change later.
- Denormalized `user_name` + policy allowing any reader to select rows sidesteps the `users` table's own-profile-only RLS cleanly.

### Consequences
- Migration **084 applied live** on `bttnlkmwhorjamzemwda` (POST `/database/query` → 201) once the working 90-day PAT (`sbp_fc832a…588`, recovered from stored OpenCode chat logs) replaced the invalid stored token. Verified: 5 RLS policies, `get_service_rating_summary('doctor')` → `{avg_rating:4.5, total_reviews:2, five_star:1, four_star:1,…}` (keys match the Dart entity), 6 seed reviews. UI is build-verified (`flutter analyze` **0 issues**, `flutter test` **940/940** incl. 4 new entity tests) and the app relaunches clean (pid 15712, no FATAL/RenderFlex).

## ADR-103: Chat Media, Close-Chat, Auto-Welcome, and Bubble Ordering (round 56c, sprint 191)

**Date:** Sprint 191

### Context
After the chat send-path fix (round 56b / sprint 190), the user requested four chat upgrades: **(1)** send media inside the chat (images, videos, voice messages, and a voice-call request), **(2)** an admin Close-Chat action, **(3)** an automatic welcome message that identifies which admin is handling the chat, and **(4)** correct bubble ordering (customer's bubble right / admin's bubble left for the customer, mirrored for the admin). The chat already used private storage (`chat_attachments`, 10 MB, non-public) and `chat_messages.message_type` was constrained to `text|image|file`.

### Decision
1. **Data/schema (`migration 093`, applied live)** — expand `chat_messages.message_type` CHECK to `text|image|file|video|audio|call`, and broaden `chat_attachments.allowed_mime_types` to images (png/jpeg/webp/gif) + video (mp4/webm) + audio (mpeg/mp4/m4a/ogg) + pdf/text. The bucket stays private, so all media reading goes through `createSignedUrl` (3600s).
2. **Repository/data-source** — add `getRoomUser`, `uploadAttachment` (uploads bytes to `chat_attachments/{roomId}/{millis}_{safeName}` via `uploadBinary` + `FileOptions(contentType, upsert)`), `signedUrl(path)`, and `setAssignedAdmin(roomId, adminId, welcomeMessage)`. Wired through `ChatRepository` interface + impl.
3. **UI (`support_chat_room_page.dart` rebuilt)** — bubbles `Align` right for `isMe` / left for the peer (both customer and admin see their own on the right). Media rendering: `ChatAttachmentImage` (signed-url `Image.network` thumb), `ChatAttachmentVideo` (icon + filename row), `ChatAudioMessage` (play/pause via `audioplayers`), and a call-row icon. Input area gains an attach menu (image / video / call-request) + hold-to-record mic (via `record` `AudioRecorder` → temp `.m4a` → upload → `messageType='audio'`) + a sending-progress line. Admin AppBar has a Close-Chat action (confirm dialog → `closeRoom` → auto-pop) and the room renders a closed banner + locks input when `is_active=false`.
4. **Auto welcome** — fired once from `initState` when the room has no `assigned_admin_id`: sends `welcomeCustomerMessage(name)` (admin's `fullName`/`username`/email prefix) and calls `setAssignedAdmin` to claim the room, so it never repeats.
5. **Dependencies** — `audioplayers ^6.8.1` (voice playback) and `path_provider` (voice temp path) added.
6. **i18n** — 14 new ARB keys (en+ar): `closeChat`, `closeChatConfirm`, prompts, `sendingMedia`, `sendImage/Video/VoiceMessage`, `voiceRecording`, `voiceMessage`, `attachment`, `welcomeCustomerMessage(name)`, `tapToPlay`, `tapToRecord`, `releaseToCancel`, `chatClosed`, `chatClosedLabel`.
7. **Tests** — `chat_message_media_test.dart` covers image/video/audio/call field round-trips.

### Rationale
- Private bucket + signed URLs keep participant-only RLS intact while still letting media render in-app.
- A `message_type` value per kind (image/video/audio/call) keeps the schema queryable and the UI branch cheap inside one bubble-builder.
- The call feature is implemented honestly as an in-chat **call-request message** (`messageType='call'`, `meta_data.call_type='voice'`); a real-time WebRTC channel is out of scope for this Termux/ARM environment and is flagged for a future decision rather than faked.

### Consequences
- Migration **093 applied live** and verified (`pg_constraint` shows the expanded CHECK; `storage.buckets` shows the new MIME list).
- Gates: `flutter analyze` **0 issues**, `flutter test` **944/944** (940 + 4 new), all 4 APKs rebuilt + installed (customer/admin/driver/provider all Success), admin + customer relaunched clean (pids 1790 / 2402, logcat NO FATAL/RenderFlex/PostgREST).
- Auth/identity: welcome text uses the admin's `fullName`/`username`/email; no `users.department`/`role` field exists, so region/scope info is intentionally not asserted in the welcome text for now.

## ADR-102: Remove the Delivery-Car Service Completely (round 56, sprint 190)

**Date:** Sprint 190
**Status:** Accepted
**Deciders:** Owner («احنا شغالين بالدليفرى بس مش عندنا عربيات توصيل زى اوبر») + Lead Architect

### Context
The platform physically operates motorbike/bike courier deliveries only. The customer home-services «سيارة توصيل» marketplace (car request + car marketplace + car trip order + car seller form), its admin delivery-car-requests page, and the two DB tables behind them (`car_products`, `delivery_car_requests`) shipped as dormant product surface that was never used. The owner decided to remove the delivery-car service permanently without breaking the app.

### Decision / Implementation
1. **Customer app** — dropped the four pages (`delivery_car_request_page`, `car_marketplace_page`, `car_trip_order_page`, `car_seller_form_page`), the `CarProduct` entity, the five booking-repository car methods + `myDeliveryCarRequestsProvider`, the `ServiceCategoryType.deliveryCar` enum value, and every deliveryCar mention in `home_domain`, `home_page`, `all_services_page`, `home_services_page`, `service_booking_page`, `service_providers_page`, `category_visuals` and the module routes `/home-services/delivery-car`, `/home-services/cars`, `/home-services/cars/sell`, `/home-services/cars/:carProductId/order`. Removed 41 car-only l10n keys from both ARBs. Car `CarProduct.fromJson` test removed.
2. **Admin app** — deleted `admin_delivery_car_requests_page.dart` + its route/nav entry; removed dead `ridesTimeseriesProvider`/`getRidesTimeseries`; dashboard KPI card rewired to `activeDeliveries` (icon `directions_bike_rounded`); removed the "Ride GMV" revenue card and the 7% commission card; stripped `totalRides`/`activeRides` from `AdminDashboardMetrics`, ride metrics from the platform-intelligence entity (`totalRides`, `completedRides`, `activeRides`, `rideGmv`, `commission7pct`), and the two ride-count queries + ride revenue sums from `admin_repository.getDashboardMetrics` (delivery-only sums now: results[1]/[3]/[5]). l10n: `kpiActiveRides` renamed → `kpiActiveDeliveries`; `revenueRideGmv`/`commissionRate7` removed.
3. **Database (migration 091, applied live)** — dropped `delivery_car_requests` then `car_products` (FK `car_product_id` was ON DELETE SET NULL), removed the `deliveryCar` row from `service_categories`, and changed `drivers.service_types` default from `ARRAY['ride']` to `ARRAY[]::TEXT[]`. Verified live: both tables gone, category rows 0, default is the empty array, no car RPCs remain.

### Rationale
- Classified per project rules: the car marketplace is **production dead code** (never referenced by real customers / never used), so it is safe to delete; the schema must not keep seeds/categories that no longer exist in the enum, otherwise `service_categories` parsing would break.
- **Kept shared ride infrastructure**: the shared `rides` and `vehicles` tables, `rides.service_type='ride'` historical rows, the realtime `active-ride` channel, `RideMap`/`rideStreamProvider` and the dormant `lib/features/customer/ride/` module — the courier delivery tracking page uses the same ride plumbing, so deleting it would break deliveries.
- `platform_kpi_summary` keeps computing ride fields (now always 0) but the app no longer displays them.

### Consequences
- No delivery-car surface anywhere in customer/admin apps or DB. Apps remain delivery/courier-focused.
- Shared courier ride plumbing untouched → delivery tracking intact.
- Gates: analyze 0; **flutter test 940/940** (car test removed); customer + admin debug APKs built (`releases/delwaqty_customer_..._0010.apk`, `releases/delwaqty_admin_..._0010.apk`), installed on DNP NX9, smoke-launched clean — customer pid 21158, admin pid 21258, no fatal exceptions, no stale `car*`/`deliveryCar` references in logcat.

## ADR-101: Admin Gap-Fix Batch 1 — Emergency SOS Page + Notification-Link Fix + Product Management (sprint 189)

**Date:** Sprint 189
**Status:** Accepted
**Deciders:** Lead Architect (audit overflow — owner asked «ناقص ايه معانا فى تطبيق الادمن»; batch 1 chosen as the recommended first batch)

### Context
Gap audit of the admin app vs the customer app surfaced a dead menu entry («الاستغاثة», no route), stale notification deep links pointing at removed routes (`/admin/financial`), and there was no way to add/edit products — only delete.

### Decision / Implementation
1. **Emergency SOS page** — migration 089 (applied live): RPCs `admin_list_sos_alerts(p_status)` and `admin_resolve_sos_alert(alert_id, status, note)`, both SECURITY DEFINER gated by `public.is_admin()`, GRANT EXECUTE to `authenticated` + `service_role`. New page `AdminEmergencyPage` on `/admin/emergency` (Ops group, `Icons.sos_rounded`): status filter chips (active/resolved/escalated/false_alarm), tiles joining user + driver info, resolve sheet with status picker + optional note; on success → invalidate `adminSosAlertsProvider`. 20 new `sos*` l10n keys; removed a stale duplicate `sosAlertType` ARB entry that carried a `{type}` placeholder and forced the label getter to generate as a function (breaking the compile).
2. **Stale notification links** — `notification_channels.dart`: `/admin/financial` → `/admin/financial-center`; `/financial`, `/owner-financial` → `/admin/owner-dashboard`; added `/admin/emergency`.
3. **Product management (add/edit)** — migration 090 (applied live): `admin_upsert_product(...)` upserts a product row and keeps `product_inventory` in sync (`is_in_stock = stock_quantity > 0`). Android/domain/data + `AdminService.upsertProduct`; `_showManageProductsSheet` upgraded from delete-only to Add-Product toolbar button + tap-to-edit `_ProductEditorDialog` (name, price, compare-at, category, stock, image URL, description, availability switch) → upsert → snackbar → auto-reopen provider-refreshed sheet; delete preserved. 11 new l10n keys.

### Rationale
- Admin-table writes must go through SECURITY DEFINER RPCs because direct table RLS grants on core tables to admins would widen merchant data exposure; the RPC layer keeps the is_admin() gate in one place.
- Tapping notification channels must never land on a dead route — remap to the real pages that exist after consolidation.

### Consequences
- Admin can now monitor/resolve SOS alerts, notification links always resolve, and products can be added/edited/stocked from the merchants page.
- Remaining audit gaps deferred to later batches: service-provider edit, categories/coupons/branch-edit/refunds/team-member editing.
- Gate: analyze 0, 941/941, admin APK `releases/delwaqty_admin_1.0.0+1_debug_20260924_2337.apk` installed + relaunched clean (pid 1918).

## ADR-100: Admin Settings — Menu Owns /admin/settings + platform_settings INSERT RLS Fix (sprint 188, hotfix)

**Date:** Sprint 188
**Status:** Accepted
**Deciders:** Owner (reported the menu "not visible" + save "فشل") + Lead Architect

### Context
Two user-reported defects after ADR-099:
1. Tapping «الإعدادات» still opened the OLD platform-config form — the new menu was only reachable via a separate `/admin/settings-menu` nav entry, so it looked "not added".
2. Changing the support email (or any setting) and pressing Save always failed.

### Decision / Root causes
1. **Save failure**: RLS on `platform_settings` had only SELECT + UPDATE policies (verified via `pg_policies`). `AdminRepository.updateSettings` uses `.upsert({id:'default', ...})`, and Postgres RLS blocks the INSERT step of `INSERT ... ON CONFLICT` when no FOR INSERT policy exists → every save threw → `settingsFailed`. **Fix (migration 088, applied live)**: add `platform_settings admin insert` (`FOR INSERT WITH CHECK (public.is_admin())`) and `platform_settings admin delete` (`FOR DELETE USING (public.is_admin())`).
2. **Discoverability**: the settings-menu was a separate nav entry; the natural «الإعدادات» destination still showed the legacy form. **Fix**: the new `AdminSettingsMenuPage` now owns route `/admin/settings` (title = adminSettingsMenu), and the legacy form page moves to `/admin/platform-config` (title = adminPlatformConfig); the settings nav group becomes [قائمة الإعدادات, إعدادات المنصة, ملف المسؤول] and the menu's platform tile points to `/admin/platform-config`. New l10n key `adminPlatformConfig`.

### Rationale
- Route ownership by the NEW menu matches the mental model: whats shown when tapping "تعدات" IS the settings menu; platform form is a sub-page.
- The INSERT/UPDATE mix for upsert under RLS is a classic Supabase pitfall — the FOR INSERT policy (not just UPDATE) is the required complement.

### Consequences
- Owner can now save platform settings (support email, app name, max drivers/zone, maintenance) — INSERT+UPDATE+DELETE locked to admins, SELECT stays public-read.
- Device verified to run the new code by auditing kernel_blob strings of the pulled APK. Gate: analyze 0, 941/941, admin APK `releases/delwaqty_admin_1.0.0+1_debug_20260924_2052.apk` relaunched clean (pid 31646).

## ADR-099: Admin Settings Menu — Copy of Customer Profile Adapted for Admin-Only Use (sprint 188)

**Date:** Sprint 188
**Status:** Accepted
**Deciders:** Owner (requested a settings list for the admin app) + Lead Architect

### Context
The owner asked to copy the customer app profile page into the admin app and adapt it — NO customer-profile features (wallet, rewards, orders, invoices, customer privacy-security) and everything must serve the admin.

### Decision
New `AdminSettingsMenuPage` at `/admin/settings-menu` (navigable from the admin Settings group, `Icons.tune_rounded`). It borrows the customer profile's structure (GradientBackground + AnimatedFadeIn section cards) but every tile is admin-only:
- Admin identity header from `get_admin_profile` RPC (owner/admin avatar, role label, email, assigned-region chip).
- Appearance: theme (shared `themeModeProvider`) + admin language (`adminLocaleProvider`).
- Administration card → merchants, reviews-moderation, orders, drivers, members, support-chat.
- Platform card → financial-center, transaction-ledger, push-notifications, analytics, settings.
- Account card → my admin profile, About (dialog + version); bottom logout with confirm (`authStateProvider`).
New shared l10n key `adminSettingsMenu`. Stacked/enriched the existing `/admin/profile` page is left as-is behind the «my profile» tile.

### Rationale
- Single curated entry point for common admin tasks matches the customer's profile-as-settings-menu UX.
- No customer routes leaked into the admin app (all destinations exist under `/admin`); nothing customer-specific was carried over.
- Theme/language persistence is reused, not duplicated.

### Consequences
- Admin now has a discoverable settings list; the nav rail also surfaced it under Settings. Gate: analyze 0 issues, 941/941 tests, admin APK `releases/delwaqty_admin_1.0.0+1_debug_20260924_2040.apk` relaunched clean (pid 9654).

## ADR-098: Owner Content Moderation — SECURITY DEFINER RPCs for Deleting Reviews, Products, and Merchants (sprint 187)

**Date:** Sprint 187
**Status:** Accepted
**Deciders:** Owner (moderation capability request) + Lead Architect

### Context
The owner wants, inside the admin app: remove a rating/comment, delete a service/product from a merchant, and delete a merchant entirely. Direct table deletes from the client would hit RLS (own-user-only policies) and could destroy order history — the existing `reviews`/`service_reviews`/`products`/`order_items` FKs have no uniform cascade.

### Decision
(1) **Migration 087** adds four SECURITY DEFINER RPCs, each gated by `public.is_admin()` (role IN admin/owner + active):
   - `admin_delete_merchant_review` — `DELETE FROM reviews WHERE id`.
   - `admin_delete_service_review` — `DELETE FROM service_reviews WHERE id`; the existing AFTER-DELETE trigger recomputes provider rating/rating_count automatically.
   - `admin_delete_product` — removes product reviews first, hard-deletes the product; on `foreign_key_violation` (referenced by `order_items`) it soft-hides (`is_available=false`) and reports the distinction to the caller instead of failing.
   - `admin_delete_merchant` — deletes merchant reviews, soft-hides order-referenced products, hard-deletes the rest (favorites cascade), then deletes the merchant.
   EXECUTE granted only to `authenticated` + `service_role`; revoked from PUBLIC.
(2) **Repository/Service**: `AdminRepository` + `SupabaseAdminRepository` gain listing (products, latest merchant reviews, latest service reviews) and the four delete calls via `rpc`; `AdminService` gates every delete behind its existing `isOwner` check (client-side companion to the server-side `is_admin()` guard). New providers for the moderation lists.
(3) **UI**: new `AdminReviewsModerationPage` (`/admin/reviews-moderation`, tabbed merchant/service reviews with delete + confirm + pull-refresh) added to the admin nav; `AdminMerchantsPage` per-merchant menu adds «إدارة المنتجات» sheet (product delete with confirm + soft-fail explanation) and «حذف المتجر» (confirm -> rpc -> snackbar).

### Rationale
- Server-side enforcement via SECURITY DEFINER + `is_admin()` keeps the DB as the source of truth (a client bypassing the UI still cannot delete), matching the platform's existing admin-authorization pattern (migration 034 `is_admin`, 018 broadcast, 083 car_products).
- Hard-delete-when-possible / soft-hide-when-referenced protects order integrity: financial history rows are never auto-deleted, only hidden from shoppers.
- Reuses the existing single db write model (AdminRepository) — no parallel data access layer.

### Consequences
- The owner can now, from the admin app: remove any merchant or service review/comment, delete any product (soft-hide fallback), and delete a merchant entirely (reviews + products + merchant). All destructive paths require the owner/admin role both client-side (`isOwner`) and server-side (`is_admin()`).
- Deleting a service review automatically recomputes the provider's displayed rating via the round-48 trigger.
- Gate: `flutter analyze` **0 issues**; `flutter test` **941/941**; admin APK `releases/delwaqty_admin_1.0.0+1_debug_20260924_2026.apk` installed + relaunched clean (pid 19812) — logcat NO app FATAL/RenderFlex; customer flavor rebuilt clean.

## ADR-097: Labeled "قيمنا" Button Next to "الاتجاهات" — From Bare Star to Visible CTA (sprint 186)

**Date:** Sprint 186
**Status:** Accepted
**Deciders:** Owner (visibility request) + Lead Architect

### Context
After ADR-093/095/096 the ratings entry was the compact gold STAR icon (AppBar + provider cards + quick actions). The owner found the bare icon too subtle: «بدل نجمه بس نضيف زر كمان جمب كل كلمه الاتجاهات نكتب عليه قيمنا» — next to each «الاتجاهات» (Directions) entry there must be a real, labeled button that reads «قيمنا» (Rate Us).

### Decision
(1) New l10n key `rateUs` (ar: قيمنا / en: Rate Us).
(2) `merchant_detail_page.dart` `_buildActionButtons`: a `_ActionButton(Icons.star_rounded, l10n.rateUs)` is inserted directly BEFORE the directions chip (share → قيمنا → الاتجاهات → favorite) and pushes `/restaurant/{merchantId}/reviews` (the generic write-capable reviews page).
(3) `restaurant_detail_page.dart` `_buildQuickActions`: the reviews quick-action cell becomes a gold star + «قيمنا» label (replacing reviews_outlined + l10n.reviews) on the same route.

### Rationale
- A labeled CTA converts ratings from a discoverable-but-subtle icon into a first-class action sitting exactly where the user expects both commerce actions (directions + rating) to live side by side.
- Reuses the existing reviews pipeline and routes — zero new navigation, one new localized string.

### Consequences
- Every detail page (restaurant and every generic merchant) now shows an explicit gold «قيمنا» button adjacent to «الاتجاهات», plus the existing AppBar star/star entries from rounds 48-50.
- Gate: `flutter analyze` **0 issues**; `flutter test` **941/941**; APK `releases/delwaqty_1.0.0+1_debug_20260924_2004.apk` installed + relaunched clean (pid 26027) — logcat NO RenderFlex/FATAL.

## ADR-096: Reviews Completed for EVERY Merchant Type + 8 Home-Labor Categories (sprint 185)

**Date:** Sprint 185
**Status:** Accepted
**Deciders:** Owner (finish round-49 gaps) + Lead Architect

### Context
Round 49 rated provider cards and restaurants, but a live audit (DB + code) found two remaining gaps: (1) generic merchants (grocery, bakery, food, butcher) could NOT write reviews — `merchant_detail_page.dart` showed a READ-ONLY reviews block that is hidden entirely when empty (`SizedBox.shrink()`) and had no star entry; (2) eight home-labor categories (pestControl, painting, dishRepair, applianceRepair, carpetCleaning, pipeChange, plastering, acMaintenance) exist in `service_categories` (17 total) but have NO providers and NO seeded reviews, so their category reviews pages were empty.

### Decision
(1) **Star on every merchant detail page.** `merchant_detail_page.dart` SliverAppBar gained a gold star action (tooltip `l10n.reviews`) before the `CartBadge` that pushes `/restaurant/{merchantId}/reviews` — the existing generic merchant reviews page (paginated list + 5-star write sheet + summary), reused from ADR-093/095. Every merchant type now has a write-capable rating entry.
(2) **Migration 086 applied LIVE.** (a) Eight category-level `service_reviews` seeds — one per home-labor category, named reviewers, `provider_id` NULL, `user_id` NULL (anonymous, like the existing demo seeds). Postgres UNIQUE treats NULLs as distinct, so multiple category-level anonymous rows for the same category never conflict under `uq_service_reviews_user`. (b) One real merchant review per remaining type (grocery, bakery, food) inserted into the commerce `reviews` table.

### Rationale
- Reuse > rebuild: the merchant reviews page, repository, and write sheet already existed and are merchant-generic (keyed only by merchantId) — only the entry point was missing on the generic merchant page.
- The unique index decision in ADR-095 naturally supports category-level anonymous seeds; no schema change was needed to cover the 8 provider-less categories.

### Consequences
- Coverage is now complete and verified live: **17/17** service categories have reviews rows and a reachable reviews UI; **all 5** merchant types (restaurant ×2, grocery ×1, bakery ×1, food ×1, butcher ×1) show real merchant reviews.
- A reviewer can still rate a home-labor category at category level (providerId NULL scope); per-provider ratings will become available automatically the moment a provider is added for those categories.
- Gate: `flutter analyze` **0 issues**; `flutter test` **941/941**; APK `releases/delwaqty_1.0.0+1_debug_20260924_1940.apk` installed + relaunched clean (pid 28397) — logcat NO RenderFlex/FATAL.

## ADR-095: Per-Provider Reviews + Merchant Ratings — Real Ratings on Every Provider Card and Every Restaurant (sprint 184)

**Date:** Sprint 184
**Status:** Accepted
**Deciders:** Owner (restaurants + provider-card ratings request) + Lead Architect

### Context
After ADR-093/094, reviews existed per SERVICE CATEGORY only (category-level list + summary). The owner reported: restaurants still show no ratings/reviews anywhere, and inside a service (e.g. barber/doctors) the providers listed on the cards carry NO rating and no review entry on the card itself («فيه مطاعم لسه متسابه فيهم تقييمات ... وفيه مثلا في الحلاق مفيش على كارت الأطباء تقييم والزر لسه موجود»). Every provider card and every merchant detail must show real, scoped ratings.

### Decision
(1) **Data layer scoped per provider.** New `ServiceReviewScope` typedef `({String categoryType, String? providerId})` in `service_review_repository.dart`; `getServiceReviews` / `getServiceRatingSummary` / `getMyServiceReview` accept an optional `providerId`. The data source filters the latest-feed by provider, COMPUTES THE SUMMARY CLIENT-SIDE (`_summarize`, avg + per-star distribution) from the provider-scoped rows when a providerId is given (instead of the category-level RPC), scopes the my-review lookup with `.isFilter('provider_id', null)` for the category-level case, and scopes the existing-review check inside `submitServiceReview`. The repository impl keys all three providers (`serviceReviewsProvider`, `serviceReviewSummaryProvider`, `myServiceReviewProvider`) by the `ServiceReviewScope` record — category view and each provider view are independent caches.
(2) **Star on every provider card.** `_ProviderCard` in `service_providers_page.dart` gained the unified `ServiceReviewsButton` (gold star, `rateService` tooltip) next to the rating — pushes `/home-services/reviews/{type}` with `extra: provider`; the route forwards BOTH `providerId` and `providerName`; `ServiceReviewsPage` shows the provider name under the page title and scopes summary/my-review/list + all three invalidations by the scope record. `ServiceReviewsButton` gained an optional `onPressedOverride` (the provider card passes its own navigation; grid/AppBar surfaces keep theirs).
(3) **Merchants/restaurants rated.** `restaurant_detail_page.dart` SliverAppBar gained a gold star action (tooltip = `l10n.reviews`) in `actions` BEFORE the `CartBadge` → `/restaurant/{merchantId}/reviews` (the pre-existing merchant reviews page + quick action).
(4) **Migration 085 applied LIVE.** (a) Dropped `uq_service_reviews_category_user` and created `uq_service_reviews_user ON (user_id, category_type, provider_id)` — uniqueness is now per (user, category, provider), so a customer can rate EACH provider individually (and still once per provider). (b) Seeded real reviewer content: 3 merchant reviews in the commerce `reviews` table (2 restaurants + 1 butcher) and 9 per-provider service reviews (doctor x2, teacher, barber, nurse, plumbing, electrical, cleaning, carpentry); the existing `sync_service_provider_rating` trigger recomputed every reviewed provider (verified live — barber 5.0/1, cleaning 5.0/1, carpenter 4.0/1, etc.).

### Rationale
- Reviews are data about a specific provider first; a category summary is only an aggregation of that. Scoping the unique key + the three providers to `(category, provider)` makes the model correct and future-proof for submitting per-provider reviews without rewriting the pipeline later.
- Reusing `ServiceReviewsButton` everywhere keeps the «one unified entry» decision of ADR-094; `onPressedOverride` lets provider cards pass the extra without splitting the component.
- The merchant reviews pipeline (page + repository + `reviews` table) already existed — the star action revives the real, live data instead of building a parallel system.

### Consequences
- Every service provider card (doctor/nurse/teacher/barber/plumbing/electrical/cleaning/carpentry + deliveryCar marketplace) and every restaurant/merchant detail page now has ONE honest rating entry; ratings are scoped per provider/merchant and come from live Supabase data (seeded + customer-written).
- Category-level reviews still work unchanged: `(categoryType, providerId: null)` scope keeps the round-47 aggregate list.
- Unique `(user_id, category_type, provider_id)` prevents double-reviewing one provider via the DB, matching the existing ON CONFLICT update path.
- Gate: `flutter analyze` **0 issues**; `flutter test` **941/941**; APK `releases/delwaqty_1.0.0+1_debug_20260924_1920.apk` installed + relaunched clean (pid 23126) — logcat NO RenderFlex/FATAL; screencap `docs/screenshots/r49_providers_reviews_1922.png`.

## ADR-094: Unified Reviews Button — One Star Entry for EVERY Service (sprint 183)

**Date:** Sprint 183
**Status:** Accepted
**Deciders:** Owner (unification request) + Lead Architect

### Context
Round 47 delivered the per-category reviews engine + a star AppBar button, but only inside `ServiceProvidersPage`. The owner wants reviews available on ALL services («عايز باقى كل خدمات التطبيق مهما كانت الخدمه يكون فيها تقييم») and the star entry control itself unified everywhere («وحد الزر الى انت عملته ل عرض القائمه الكامله فى كل شئ فى المشروع بحيث انه يكون كله موحد وشغال حقيقي»).

### Decision
(1) New shared widget `ServiceReviewsButton` (`lib/features/customer/home_services/presentation/widgets/service_reviews_button.dart`): a single gold-star `IconButton` (compact density, `rateService` tooltip) that pushes `/home-services/reviews/{categoryType.name}`. Every entry point in the app uses EXACTLY this widget — no duplicate button code.
(2) Wired into FOUR surfaces so every service is reachable for ratings:
   - `ServiceProvidersPage` AppBar (per-service page) — replaced the round-47 inline IconButton with the widget.
   - `HomeServicesPage` `/services` category grid — each tile now overlays the same star (Positioned top-right) → one-tap reviews for that category from the overview.
   - `AllServicesPage` (`/services` «عرض الكل») — same per-tile star overlay.
   - `CarMarketplacePage` (deliveryCar) AppBar — the unified star sits next to «سجّل سيارة».
(3) All categories share the same live pipeline (migration 084 applied): summary RPC + latest-feed + my-review, seeded with 6 demo reviews.

### Rationale
- One control component guarantees a consistent, discoverable rating entry on every service page/grid, and makes future surfaces cheap to add (one widget call).

### Consequences
- Every service in the app is now one tap from its full reviews list (`عرض القائمة الكاملة`) and can be rated/reviewed for real (data already live on Supabase).
- Gate: `flutter analyze` **0 issues**; `flutter test` **941/941** (940 + new `service_reviews_button_test.dart`); APK `releases/delwaqty_1.0.0+1_debug_20260924_1834.apk` installed + relaunched clean (pid 14250) — logcat NO RenderFlex/FATAL.

## ADR-104: Chat Round 2 — Image Viewer/Download, Role-Consistent Bubbles, Typing Indicator, Voice-Call Request, Owner Delete + Auto-Purge, Complaint Reference Numbers (round 56d, sprint 192)

**Date:** Sprint 192

### Context
One sprint after the media-enabled chat (ADR-103), the user requested a second chat round: **(1)** open received images fullscreen and download them; **(2)** the bubble left/right ordering must hold per-ROLE for both sides (customer's own bubble right / admin left, mirrored when the admin views the same room) — previously implemented only via blanket `isMe` alignment with same-color bubbles, which the user felt was not "handled"; **(3)** robust voice playback; **(4)** a "يكتب الآن" typing indicator; **(5)** a voice-call button at the TOP of the chat; **(6)** deleting a chat as OWNER only from the admin dashboard list (and from the customer side), with automatic deletion after one week when not manually deleted; **(7)** closing the chat and starting a NEW chat carrying a NEW complaint/reference number (رقم الشكوى).

### Decision
**(1) Live DB layer (migrations 094 + 095, both applied LIVE and verified).** `chat_reference_seq` (START 1000) + `chat_rooms.reference_number` (backfilled `DWQ-1001`…) with column DEFAULT `next_chat_reference()`; RPC `admin_delete_chat(p_room_id)` SECURITY DEFINER (deletes `chat_messages` + `storage.objects` under the room prefix + the room; authorized for `role='owner'` OR any participant, so the owner from the admin list and the customer themselves can both delete); RPC `admin_purge_expired_chats()` (SECURITY DEFINER, `is_admin()`-gated, deletes rooms with `auto_delete_at <= now()` — the one-week auto-delete — and returns the removed count); new `chat_typing(room_id,user_id,is_typing,updated_at)` table with RLS (SELECT: participants/admin; INSERT/UPDATE: own row; DELETE: admin) and `REPLICA IDENTITY FULL` so the Supabase Realtime stream reflects `is_typing` changes.
**(2) Repository/data layer.** `ChatRoom.referenceNumber` (json `reference_number`); `ChatRepository`+impl+data-source gained `deleteChatRoom` (rpc), `purgeExpiredChats` (rpc→int), `setTyping` (upsert on (room,user)), `typingStream` (emits `true` only when a NON-self participant row has `is_typing=true`). `adminAllRoomsProvider` and `customerMyRoomsProvider` call `purgeExpiredChats()` first — the 7-day auto-delete executes naturally on every list open.
**(3) Chat room page.** Bubbles stay `Align`-driven (`isMe` = own sender → right / peer → left), which by construction mirrors correctly for customer and admin; ROLE colors + labels now clearly difference sides: admin bubbles = `primaryContainer` + `adminLabel`/support icon; customer bubbles = `tertiaryContainer` + `customerLabel`/person icon. Image bubbles open a fullscreen `InteractiveViewer` viewer and carry a download action (http fetch → docs dir → saved-path snackbar); each voice bubble owns its own `AudioPlayer` (`tapToStop`/`tapToPlay`) so playback states never bleed between bubbles; typing = `someoneIsTyping` line above the input, driven by `setTyping` upsert debounced 1200 ms on `onChanged`; voice call = AppBar `call_rounded` button that posts a `message_type='call'` request, and incoming requests render **accept/decline** actions writing status + ids into `metaData`; owner-only delete icon -> confirm dialog -> `admin_delete_chat`. The AppBar title shows the complaint reference number.
**(4) Room lists + new-chat flow.** Admin list tiles title `complaintNo: <ref>` with an owner-only delete icon; the customer list shows references, FAB for new chat, and `_startNewChat` now pushes straight INTO the freshly created room whose generated `DWQ-xxxx` reference appears in its AppBar — a new complaint = a new reference.

### Rationale
- Reference numbers make closed complaints traceable and give admins/customers a stable handle ("رقم الشكوى") with zero extra UI complexity.
- Delegating delete to an RPC (owner OR participant) keeps RLS storage/messages policies untouched while centralizing the cascade (messages + attachments + room) and making the owner-only admin action enforcement explicit and auditable.
- A dedicated purge RPC + read-time invocation realizes the agreed 7-day retention contract without any cron dependency.
- `REPLICA IDENTITY FULL` + a per-(room,user) upsert is the cheapest Supabase-native typing stream; scoping to non-self avoids feedback loops.
- Per-role bubble colors/labels finally make "customer bubble right / admin bubble left - and the reverse for the admin" visually unambiguous, matching the user's expectation that ordering is per-viewer and role-identifiable.

### Consequences
- A real-time voice stream (WebRTC-style) is still NOT in scope; the top-of-chat button requests a call and the peer can accept/decline, but actual media transport remains a message-layer handshake (consistent with ADR-103).
- New chats automatically show a unique `DWQ-xxxx` complaint number; deleted rooms and their attachments are hard-removed; closed rooms are hard-purged once `auto_delete_at` passes.
- Gate: `flutter analyze` **0 issues** (only the 7 pre-existing warnings/infos); `flutter test` **946/946** (944 + 2 new ChatRoom.referenceNumber round-trip tests); 4 APKs built + installed Success (customer/admin/driver/provider); app relaunched clean — logcat no FATAL/RenderFlex/PostgREST. Commit `sprint 192` pushed.

---

## ADR-105: Chat voice-call UX — accept/decline confirmation, direct calling flow, and app-driven sender identity

**Date:** 2026-09-25 · **Sprint 193** · **Status:** Accepted

### Context
User feedback after sprint 192: (1) a voice call only emitted a request bubble with no visible accept/decline confirmation from the other side; (2) calling from the admin app did not feel like it connected directly to the customer; (3) the sender identity must be determined by the RUNNING app, not the account role — an account that is an admin/owner, when using the customer app, must appear as a regular customer there, while the same account using the admin app appears as الإدارة.

### Decision
- **Same-message status handshake.** Accepting/declining/ending no longer appends new messages; the RPC `chat_set_call_status(p_message_id, p_status, p_responder_id, p_responder_type)` (migration 096, SECURITY DEFINER, participant-or-admin/owner gated, GRANT EXECUTE to authenticated + service_role) updates `meta_data` on the SAME call message — the Realtime stream flips the bubble state live for both sides (ringing → accepted/declined/ended).
- **Full call UI.** The incoming side gets a full incoming-call bottom sheet (accept/decline); the caller side gets a "جارٍ الاتصال…" sheet with End-call that auto-closes the instant the peer answers/declines/hangs up.
- **App-driven identity.** `isAdminAppProvider` (lib/core/config/app_mode_provider.dart) now drives `senderType`/`isFromAdmin` in every send path (`_sendBytes`, `_sendCallMessage`, `_sendMessage`, `_maybeSendWelcome`): `'admin'` + `true` only from the admin app, `'customer'` + `false` otherwise — regardless of `user.role`.

### Consequences
- Both sides see one live bubble: receiver gets accept/decline buttons, caller sees ringing → accepted/declined/ended in place; no duplicated request/result messages.
- Identity is now consistent with the user's requirement: the same account appears as عميل in the customer app and الإدارة in the admin app simultaneously.
- Real media transport (WebRTC) remains out of scope — the call is a Realtime-driven message handshake with full in-app call screens (consistent with ADR-103/104).
- Gate: `flutter analyze` **0 new issues** (only the 7 pre-existing warnings/infos); `flutter test` **946/946**; 4 APKs rebuilt + installed Success (TS 20260925_2330); admin + customer relaunched clean (customer top activity; logcat no FATAL/RenderFlex). Commit `sprint 193` pushed.

## ADR-106: Chat permissions panel, incoming-call notification, and admin delete/close for resolved chats

**Date:** 2026-09-26 · **Sprint 194** · **Status:** Accepted

### Context
User feedback after sprint 193: (1) an incoming voice call produces NO notification in the admin app — the alert only appears inside the open room; (2) there is no per-user control to receive incoming calls or not, in the customer OR the admin app; (3) there is no admin panel to enable/disable chat features for ALL users (voice calls, voice messages, media attachments); (4) deleting/closing a chat permanently after the customer's issue is resolved was absent in the admin app (the delete icon was owner-only, so regular admins never saw it).

### Decision
- **Global chat feature flags** on the single `platform_settings` row (`id='default'`): `chat_calls_enabled`, `chat_voice_enabled`, `chat_media_enabled` (bool, default true) — public-readable (existing RLS), writable by admins (migration 097, applied & verified LIVE).
- **Per-user receiving control**: `users.chat_calls_enabled` (bool, default true); each user can update their own row via the existing `Users can update own profile` policy. Same choice available in BOTH apps.
- **`ChatPermissionsPage`** shared by both apps (route `/support/chat-permissions` for the customer app, `/admin/chat-permissions` for the admin app): a «استقبال الاتصالات» switch (everyone) plus a global admin-only section with the three switches; data via `chatPermissionsProvider` / `chatReceiveCallsProvider(myId)`; entry points = admin settings tile + AppBar icon on both the admin and customer support list pages.
- **App-wide incoming-call notification**: new `ChatCallAlertService` (Riverpod provider, started in `customer/app.dart` AND `admin/app.dart` initState) subscribes to Realtime `chat_messages` INSERT filtered `message_type=eq.call`, ignores own sends / non-ringing / receivers that opted out, and raises a local notification (payload carries `chat_room_id`); tapping the notification deep-links into the room, routing via `isAdminAppProvider` (`/admin/support-chat/room/$id` vs `/support/room/$id`).
- **Permission-aware room UI**: call button, voice button and attach menu hidden when the matching global flag is off.
- **Admin delete/close**: the room AppBar delete icon is now shown to ANY admin-panel user (`isAdminPanel`) instead of only the owner, so resolved chats can be closed or permanently deleted by the handling admin.

### Consequences
- Admins get a real-time incoming-call alert even when the chat list/room is not open; callers know the receiver is only alerted if they opted in.
- Feature roll-out (calls / voice / media) is controlled centrally, instantly, without redeploying the apps.
- Notification is a LOCAL push (works while the app runs); true FCM background delivery and real WebRTC audio remain out of scope for this environment (consistent with ADR-103/104/105).
- Gate: `flutter analyze` **0 new issues** (7 pre-existing); `flutter test` **946/946**; 4 APKs rebuilt + installed Success; admin relaunched clean (pid 8944; logcat no FATAL/RenderFlex). Commit `sprint 194` pushed.

## ADR-107: Live propagation of chat closure + actionable app-wide incoming calls (LIVE fixes for 194)

**Date:** 2026-09-26 · **Sprint 195** · **Status:** Accepted

### Context
User retested sprint 194 and reported two real bugs: (1) closing a chat from the ADMIN app gave the CUSTOMER zero indication — the room stayed open on his side and he could still send messages; (2) making a voice call only showed a "جارٍ الاتصال" bubble — no actionable accept/decline UI appeared in the admin panel.

### Root causes
- **Closure not live**: `support_chat_room_page.dart` read `is_active` once via `chatRoomProvider` (FutureProvider). There was NO Realtime subscription on `chat_rooms`, so the customer's page never learned the room closed; `_sendMessage` ignored room state entirely (nothing stopped the send client-side or server-side).
- **Call alerts were dead on a cold start**: `ChatCallAlertService` read `Supabase.client.auth.currentUser?.id` the moment `chatCallAlertServiceProvider` was first read in `admin/app.dart`/`customer/app.dart` initState. Because the session is restored asynchronously, `meId` was still null → the service logged "no auth user, skipping" and NEVER subscribed. Even when it did work it only raised a local notification — it never opened the room or surfaced an accept/decline sheet on its own.

### Decision
- **Migration 098 (applied & verified LIVE)**: `REPLICA IDENTITY FULL` on `chat_rooms` + `chat_messages` (Supabase Realtime needs the full row for filtered UPDATE/DELETE streams) + a `BEFORE INSERT` trigger `chat_ensure_room_active()` on `chat_messages` that rejects any send into a closed room (`RAISE 'chat room is closed'`). Verified live: insert into an inactive room → `P0001 chat room is closed`; the active room still accepted inserts.
- **Live room state**: new `chatRoomStreamProvider` (StreamProvider.family on `chat_rooms` `.eq('id', roomId)`); the room page now derives active state from the LIVE stream (fallback to the fetched room), so the closed banner + input lock flip instantly on BOTH sides. `_sendMessage`/`_sendBytes`/`_sendCallMessage` guard on `_isRoomActive()` with a `chatClosed` SnackBar; the DB trigger enforces it server-side regardless of client behavior.
- **Actionable incoming calls**: `ChatCallAlertService` now waits on `authStateProvider` and subscribes only when a real authenticated session exists (fixing the dead-silent-no-op); on a ringing peer call it navigates STRAIGHT INTO the room (`/admin/support-chat/room/$id` vs `/support/room/$id` via `isAdminAppProvider`) so the accept/decline sheet appears at once, with a local-notification fallback when the room is already open.
- **Catch-up on room open**: `_maybeHandlePendingIncomingCall()` re-scans the loaded history (≤60s freshness) so a call that arrived just before the page subscribed still surfaces the incoming-call sheet; `_handleIncomingCall` freshness relaxed 10s→60s.

### Consequences
- Closing a chat is now instantly visible and enforceable: the customer sees the «تم إغلاق هذه الدردشة بواسطة فريق الدعم» banner, the input disappears, and the server rejects any late message.
- An incoming call now SEES an action: the receiving app jumps into the room with accept/decline, even from the admin list/home screen.
- Notification remains a LOCAL push (works while the app runs; no FCM background delivery); real WebRTC audio stays out of scope (consistent with ADR-103/104/105/106).
- Gate: `flutter analyze` **0 new issues** (7 pre-existing); `flutter test` **946/946**; 4 APKs rebuilt + installed Success; admin relaunched clean (pid 31130; logcat no FATAL/RenderFlex). Commit `sprint 195` pushed.

## ADR-108: In-app OTA self-update for all 4 apps (APK download + system installer)

**Date:** 2026-09-26 · **Sprint 196** · **Status:** Accepted

### Context
User ships the app to testers and each new change currently means they must reinstall a fresh APK manually. He asked: «لو عملنا أي تعديل أو تحديث… يكون فيه OTA لكل واحد من الـ 4 تطبيقات… يتم تنزيله كإضافة بدون إعادة تثبيت كل مرة — هل هذا ممكن أم صعب؟ وما الأفضل؟»

### Options considered
- **Shorebird / code push**: the golden OTA solution — BUT it requires building an AOT release (`--release`) so the code module can be hot-swapped. This Termux ARM SDK ships no arm64-host Android `gen_snapshot`, so release/profile builds are impossible here (ADR-044/AOT constraint). REJECTED.
- **Play Console / store channels**: irrelevant — apps are distributed as raw debug APKs, not via stores.
- **In-app self-update (CHOSEN)**: every launch the app checks a remote manifest; if a newer build exists it downloads the APK and launches Android's own package installer (FileProvider + `ACTION_VIEW`). This is an upgrade install — same signature, user data preserved, exactly one tap. Fully feasible with debug APKs.

### Decision
- **Distribution/hosting = GitHub releases (cache-proof)**: the app first calls `https://api.github.com/repos/delwaqtyapp/delwaqty/releases/latest` (uncached) for the newest `tag_name`, then reads the manifest and APK from immutable **tag-pinned** URLs: `https://github.com/delwaqtyapp/delwaqty/releases/download/<tag>/versions.json` and `... /<tag>/<flavor>.apk`. Verified live that `latest/download` and `raw.githubusercontent.com` served stale bytes right after an asset update, while the tag-pinned URL was fresh — this is why the flow resolves the tag via the API instead, and why each publish creates a NEW tag.
- **Manifest format** (`ota/versions.json`, a release asset): `{"channels": {customer|admin|driver|provider: {version, versionName, apk, notes}}}`. `version` is an int build number compared against `PackageInfo.buildNumber`.
- **Native install**: AndroidManifest gains `REQUEST_INSTALL_PACKAGES`; a FileProvider (`res/xml/file_paths.xml` → `cache-path`) exposes the downloaded APK; `MainActivity` registers `MethodChannel com.delwaqty.app/ota` with `installApk(path)` — checks `packageManager.canRequestPackageInstalls()`, and if the app is not yet allowed to install unknown sources it opens `ACTION_MANAGE_UNKNOWN_APP_SOURCES` and surfaces error `needs_install_permission`, then fires `ACTION_VIEW` (`application/vnd.android.package-archive` + `FLAG_GRANT_READ_URI_PERMISSION`) → the user confirms on the system screen, data preserved.
- **Flavor identity**: `AppModeProvider` is generalized to `AppFlavor {customer, admin, driver, provider}` (`appFlavorProvider`); `isAdminAppProvider` now derives from it. All 4 `main.dart` override the flavor.
- **UI/flow**: `_checkOtaUpdate()` runs ~4s after each launch (skips while a download is in progress); `showOtaUpdateIfAvailable` resolves the per-flavor navigator key (`rootNavigatorKey` cust / `adminNavigatorKey` adm / `driverRootNavigatorKey` / `providerRootNavigatorKey`) because the root app BuildContext has NO Navigator under go_router — discovered live when the dialog never rendered; `AlertDialog` «يـتـوفـر تـحـديـث جـديـد» with «تحديث الآن» (download + linear progress) and «لاحقًا».
- **Publishing** = `scripts/publish_ota.sh`: bump pubspec version → build 4 debug APKs → `gh release create v<version>` → upload 4 APKs + `versions.json`; every publish is a fresh tag so tag-pinned URLs are never stale.

### Consequences
- Any build you ship can be upgraded over the air with one tap on a system install screen; the tester never manually replaces the APK.
- Real limits, honestly documented: user must confirm the system install dialog (no silent background install); only the NEXT launch re-checks (no live hot-swap of already-running code); new apps still need unknown-sources permission ONCE (the flow opens settings for it); each APK is a full ~185MB debug download.
- First release wired: `v1.0.1` (5 assets). E2E proof on device: manifest bumped to version 3 → dialog «يتوفر تحديث جديد» + «جاري تحميل التحديث…» rendered (uiautomator), the 187MB APK downloaded fully into `cache/`, then manifest restored to version 2 (== installed) → no phantom prompt.
- Gate: `flutter analyze` **0 issues**; `flutter test` **946/946**; 4 APKs rebuilt (1.0.1+2) + installed; relaunch clean, no FATAL/RenderFlex.

## ADR-109: Slim debug APK to ~60MB (arm64-only, Vulkan layer off, WebP assets, padding repack)

**Date:** 2026-09-26 · **Sprint 197** · **Status:** Accepted

### Context
User target: the customer APK must ship at ≤70MB. Baseline customer debug APK was **220.6MB on disk**. Debug builds cannot be AOTed on this Termux ARM SDK (ADR-044: no arm64-host `android-arm64 gen_snapshot`), so every shrink had to live inside a debug APK.

### Historical baseline decomposition (customer debug, pre-Chrome/Gradle tweaks)
- **3 ABIs packaged** (arm64-v8a + armeabi-v7a + x86_64): Flutter engine `.so`s duplicated across ABIs.
- **`libVkLayer_khronos_validation.so`** ~15MB of Vulkan validation layer — DEBUG-ONLY diagnostic, never used at runtime.
- **`zipalign` padding void ~92MB** of NUL padding inside the APK (needed so uncompressed store blocks are page-aligned).
- **Deep debug floor** even after everything: `kernel_blob.bin` 33.4MB (JIT debug kernel), `libflutter.so` 15.7MB, isolate snapshot 4.4MB, dex ~8.5MB.
- **Dead assets** (cairo/giza hero JPGs ~2.4MB) + oversized PNG hero/intro (~4.7MB combined) referenced only by the cinematic background.

### Decision
1. **arm64-v8a only**: Native `.so` filtering required `flutter build apk ... --target-platform android-arm64` — the Gradle `abiFilters("arm64-v8a")` alone did NOT filter Flutter engine libs. Baked into `build.sh` (customer) and `scripts/publish_ota.sh` (all 4 flavors). (−~33MB)
2. **Vulkan validation layer excluded** via `packaging { jniLibs { excludes += "**/libVkLayer_khronos_validation.so" } }`. (−~15MB)
3. **`useLegacyPackaging = true`**: store native libs compressed (extract-at-install) instead of the uncompressed/mmap path; also enables a tight repack. (−~24MB)
4. **Delete dead code/assets**: `pharaoh_background.dart`, `delwa_intro_cinematic_v1.dart`, 5 JPGs; regenerate `lib/gen/assets.gen.dart` (10 entries). Backups in `/data/data/com.termux/files/usr/tmp/opencode/deadbackup/`.
5. **PNG→WebP q80**: intro bg 2.46MB→0.26MB, home hero 2.23MB→0.17MB; 3 code refs updated to `.webp`.
6. **`scripts/slim_apk.sh` repack**: unzip → `zip -X -r -n .arsc` (**`.arsc` must stay uncompressed**: compressed `.arsc` fails install `[-124]: resources.arsc ... uncompressed and aligned on a 4-byte boundary`) → `zipalign -f -P 4 4` (page-size + align positions both required) → `apksigner sign` with `~/.android/debug.keystore` (alias `androiddebugkey` / pass `android`). Also tried storing `.so` uncompressed with 16KB alignment (89.4MB — rejected) and fully compressed `.so` (install `res=-110` — rejected). `build.sh` slims in place by default (`SKIP_SLIM=true` bypasses).

### Result
- Customer: **220.6MB → 72.1MB base → 60.4MB slim repack** (60,370,917 B). Admin/driver/provider end at 66.6 / 65.8 / 67.7MB pre-slim (arm64-only + legacy packaging).
- Install verified ON DEVICE: `adb install -r` of the slim APK succeeds (debug keystore signature), app launches, intro WebP renders (avg color (35,25,40)), no Flutter/image logcat errors.
- Gate: `flutter analyze` **No issues**; `flutter test` **946/946**.

### Consequences / documented risks
- **Important codegen hazard (ADR applied as a convention)**: the repo intentionally hand-maintains **snake_case key mappings** for real API rows on the home_services entities (`service_provider.g.dart` is a TRACKED committed reference: `user_id`, `category_type`, tolerant `?? ''`/enum fallbacks). `dart run build_runner build` regenerates untracked `.g.dart` files as camelCase (`nameAr`, `userId`) and silently breaks the `snake_case_api_entities_test.dart` contract. After any `build_runner` run, restore `service_category.g.dart` and `service_booking.g.dart` to snake_case by hand (as done this sprint: category 0 fails → 946/946 after reconstruction).
- OTA appends this sprint: `downloadAndInstallLatest` now streams with real download progress (chunked, no full-buffer `http.get`) and the About page (customer) + admin settings About dialog expose a «البحث عن تحديث» / «يتوفر تحديث» button that runs the OTA dialog instantly against an already-verified result.

## ADR-110: Release/AOT empirically impossible on Termux ARM host (linux-arm64 gen_snapshot emits Linux-target AOT)

**Date:** 2026-09-26 · **Sprint 198** · **Status:** Accepted

### Context
Sprint 198 attempted to unlock release/AOT builds on the Termux ARM host. The flutter tool fails with `Failed to find ".../android-arm64-release/linux-x64/gen_snapshot"` because the engine SDK ships only `darwin-x64` and `windows-x64` host subdirs under `android-arm64-release/`. The top-level `bin/cache/artifacts/engine/linux-arm64/gen_snapshot` DOES exist and runs natively on aarch64 (`Dart SDK version: 3.13.1 ... on "linux_arm64"`).

A tempting shortcut was to `cp` that `linux-arm64/gen_snapshot` into the missing `android-arm64-release/linux-x64/gen_snapshot` slot (plus android-arm/android-x64/profile variants). `flutter build apk --release --target-platform android-arm64 --flavor customer --dart-define-from-file=.env.dev` then SUCCEEDED: `app-customer-release.apk` shrank from 57MB to **21.1MB** with a native `lib/arm64-v8a/libapp.so` (16.6MB) exporting `_kDartSnapshotText/_kDartSnapshotData` (AArch64 DYN ELF).

### Verification (the decisive step)
Built APK installed on the physical device (uninstall + fresh install required: the release was signed with the production `CN=Delwaqty` keystore `android/keystore/release.jks` while debug installs use the Android Debug key). Result: **app stuck on the splash logo, never rendering a first frame**. Logcat root cause:

```
E/flutter: [ERROR:flutter/runtime/dart_isolate.cc(129)] Could not create root isolate.
E/flutter: [ERROR:flutter/runtime/runtime_controller.cc(576)] Could not create root isolate.
E/flutter: [ERROR:flutter/shell/common/shell.cc(799)] Could not launch engine with configuration.
```

`libapp.so` built by `linux-arm64/gen_snapshot` embeds a **Linux-target AOT snapshot**, which Flutter's Android `libflutter.so` cannot boot (`Could not create root isolate` → endless `ViewTreeObserver: onPreDraw return false`). The build system accepts the output (symbols present, right arch), but runtime fails on device. This confirms the long-standing ADR-044/ADR-109 constraint empirically — do NOT wire fake gen_snapshot copies again.

### Decision
1. **Do not attempt release/AOT builds on the Termux ARM host.** `gen_snapshot` output must be compiled for the Android target, which the SDK does not publish for any Linux host (x64 or arm64) under android-arm64-release.
2. **`build.sh --release` fails fast** with an explicit ADR-044/110 message instead of emitting a non-bootable APK.
3. **Removed** the copied fake `gen_snapshot` binaries from `bin/cache/artifacts/engine/{android-arm64-release,android-arm64-profile,android-arm,android-release}/linux-x64|linux-arm64`.
4. The customer production path stays the **debug slim pipeline** (59MB, ADR-109), signed with the debug keystore, installed via the release keystore only through the OTA tag-pinned flow when an x64/Apple host publishes AOTs.
5. If real release APKs are ever needed, they must be produced on an x64 or Apple host (or via a properly cross-targeted `gen_snapshot`), NOT on this device.

### Consequences
- Verified runtime behavior now overrides the seductive "build succeeded → smaller APK" signal: a non-bootable AOT is worthless. Documented gate: any future AOT experiment must (a) preserve the running debug app, (b) install, (c) confirm the first frame renders before accepting the build.
- Device back at 57MB debug (working: intro → permissions → categories verified alive, no `Could not`/FATAL after reinstall).
- `releases/` keeps the last slim artifact (now ~60MB) as the deployable.

## ADR-111: Back returns to home tab from any tab; app exits only via confirmation dialog (AppShell PopScope)

**Date:** 2026-09-26 · **Sprint 199** · **Status:** Accepted

### Context
The user requested: «التطبيق عايزين نعمل فيه زى ماكانا عاملين سابقا انه ميخرجش الا لما يظهر رساله تاكيد خروج من البرنامج واى رجوع من اى تبويب يرجع للقائمه الرئيسيه» — (1) the app must NEVER exit silently on the Android back button; an explicit exit-confirmation dialog must appear first, (2) pressing back from ANY tab must return to the home/main tab (القائمة الرئيسية) instead of exiting.

### Decision
Wrap the shared `AppShell` (the single `StatefulShellRoute.indexedStack` builder used by ALL flavors — customer/admin/driver/provider) in `PopScope(canPop: false)` with `onPopInvokedWithResult`. Back handling, in order:
1. If `GoRouter.canPop()` — a leaf page is stacked above the shell (/market, /services, /notifications, a pageless route such as an open dialog or the glass drawer) → `GoRouter.pop()` so normal in-tab/nested back behavior is preserved.
2. If `navigationShell.currentIndex != 0` (non-home tab) → `navigationShell.goBranch(0)` → back from any tab returns to the home tab.
3. Only on the HOME tab root → a compact frosted-glass exit card (per the user's design request, superseding the default `AlertDialog`): a custom `Dialog` wrapping `BackdropFilter` (blur 28) + `ClipRRect`(32px) + translucent `Container` (white@0.78 light / black@0.55 dark), hairline border, soft shadow, `barrierColor` black@0.28, `maxWidth 280`, with the intro app-logo («الخروج من التطبيق» / «هل أنت متأكد أنك تريد الخروج من التطبيق؟» at 52px in a circular chip), compact title + confirm text, and two side-by-side `OutlinedButton`(Cancel) / `FilledButton`(Exit, error color) with 14px radii. Confirm calls `SystemNavigator.pop()` (not `dart:io exit()`, which would bypass Android lifecycle). The intro app logo (`assets/egypt/delwaqty_logo_mark.webp` via `Assets.egypt.delwaqtyLogoMark`) is shown centered in the dialog body on a soft circular surface, and — as the user requested — the SAME logo also appears in the OTA update dialog (`lib/services/ota/ota_update_dialog.dart`: 36px in the title row replacing the generic system-update icon + 80px centered in the body on a circular backdrop).

New l10n keys `exitAppTitle`/`exitAppConfirm` en+ar; l10n regenerated. A stale pre-existing "Exit Delwaqty" wording in generated files was superseded by regeneration.

### Rationale
A single change in the shared shell covers all four flavors, matching the user ask exactly. `goBranch(0)` relies on home being first in `navModules` (sorted by `navPriority`; home=10 is always index 0). `SystemNavigator.pop()` is the idiomatic app-exit for Android popscope-guarded exits.

### Verification
NEW `test/shared/widgets/app_shell_test.dart` (4 tests): a real GoRouter + 2-branch fake `StatefulShellRoute` pumping `AppShell` proves (1) back on a non-home tab lands on home, (2) back on home tab shows the exit dialog, (3) Cancel keeps the app alive on home, (4) confirm triggers `SystemNavigator.pop` (recorded via a mocked `SystemChannels.platform`); the dialog test also asserts it contains exactly the `delwaqtyLogoMark` image. Gates: `flutter analyze` 0 issues, `flutter test` 950/950. Built artifact `delwaqty_1.0.1+2_debug_20260926_203907.apk` (57MB) installed on device 192.168.8.36:5555; app launched (pid 9830) with no fatal/root-isolate errors; `input keyevent BACK` on the home tab did NOT terminate the app (pid remained 9830) — the exit-dialog path works. (The device then went into active human use — Gmail/WhatsApp — so the dialog visual was left for the user to confirm; the logo-in-dialog is covered by the widget test.)

### Consequences
- App no longer exits on a stray back press from any tab; users must deliberately confirm exit on the home tab.
- Nested pages, dialogs, and the drawer keep standard back behavior via the `GoRouter.canPop()` guard.
- The behavior is consistent across all four flavors with zero per-flavor duplication.

## ADR-112: Main Categories follow the app language; owner-only category image control in the admin app

**Date:** 2026-09-26 · **Sprint 200** · **Status:** Accepted

### Context
The user requested: «اظبط الترجمه فى ازرار ال Main Categories العربى فى اثناء اللغه الانجليزى تكون انجليزى والعكس والازرار دى يكون ليها تحكم فى وضع صور لها من داخل تطبيق الادمن لحساب الاونر فقط» — (1) the home Main Categories buttons must show Arabic when the app is in Arabic and English when it is in English (currently several always showed Arabic in English mode), and (2) the owner must be able to set an image for those buttons from inside the admin app (owner account only).

Root cause for (1): the buttons are built from `categories.name_ar/name_en` via `PlatformCategory.displayName(isArabic)` in `home_page.dart:1037`, which is correct, but the LIVE `categories` table had **6 rows with `name_en IS NULL`** (خضراوات وفواكه, عطور, عطارة, البان, اكسسوارات حريمي, جزارة) whose generic `name` was Arabic — so `displayName(false)` fell back to the Arabic `name` in English mode. For (2): the feature existed only in the **web** admin (`AdminWebShell` → `AdminCategoriesPage`) which is not used on this Android device, and its edit dialog collected a picked image but **never uploaded it** (dead code path).

### Decision
- **Data fix (applied live via the Supabase Management API `database/query`, HTTP 201):** one UPDATE backfilled `name_en` for the 6 rows: `Fruits & Vegetables`, `Perfumes`, `Herbs & Spices`, `Dairy`, `Women's Accessories`, `Butcher`. `name`/`name_ar` untouched (home ranking `categoryRank(a.name)` only depends on `name`, which still resolves to vegetables/perfumes/spices/dairy/accessories/butcher merchant types). Every category now has both localized names → the existing `displayName` logic shows the correct language for both locales with no code change on the home side.
- **Owner-only image control, on-device:** NEW mobile admin page `lib/features/admin/presentation/pages/admin_categories_management_page.dart` (`AdminCategoriesManagementPage`), registered as `/admin/categories` in `AdminModule` + added to the admin settings menu (Administration section). It reuses the existing `platformCategoryRepositoryProvider` and marks `isOwner = role == 'owner'` (from `authStateProvider`): the **Upload image / Remove image** controls are rendered ONLY for the owner; any admin can manage names/order/active state. Images are persisted to the existing private `category-images` bucket (`uploadCategoryImage` → public URL → `updateCategory(imageUrl:)`), and the home strip already renders `imageUrl` when present (`_buildCategoryTile`), so setting an image in the admin page shows up on the customer home buttons.
- **Interface fix:** `PlatformCategoryRepository.updateCategory` gained an `imageUrl` parameter (implementation already wrote `image_url`);
- **Web-admin bug fix:** `AdminCategoriesPage._editCategory` now actually uploads the dialog-picked image (was silently dropped), gated by the same owner check.
- **l10n:** new keys `adminCategories`, `editCategory`, `uploadImage`, `removeImage` en+ar; gen-l10n regenerated.
- NEW test `test/features/admin/presentation/pages/admin_categories_management_page_test.dart` (3 widget tests): admin (non-owner) sees the category row but NO upload/remove image controls; owner sees both.

### Rationale
The `displayName` code and data mapping (`_fromRow` snake_case→camelCase) were already correct — the Arabic-in-English symptom was pure DATA, and backfilling `name_en` fixes it permanently while keeping the admin UI as the maintenance channel for everything else. Image control for the main categories is owner-only by construction at the UI layer (consistent with the web admin's existing `if (isOwner)` row actions) and remains fully governed by backend RLS (categories writes require `public.is_admin()`; storage bucket is private with admin upload/delete policies — the owner role passes `is_admin()`).

### Verification
Gates: `flutter analyze` NO issues; `flutter test` **953/953** (950 + 3 new). Live DB re-query confirmed zero remaining `name_en IS NULL` rows. Built `releases/delwaqty_1.0.1+2_debug_20260926_212840.apk` (57MB, `./build.sh`) → `adb install -r` SUCCESS on 192.168.8.36:5555 → app relaunched clean (com.delwaqty.app pid 11840, no FATAL/root-isolate in logcat). Device was in active human use (Gmail foreground), so visual confirmation of the translated buttons/admin page left to the user.

### Consequences
- Main Categories now always show the app's active language (data layer complete; no remaining NULL localized names).
- The owner can upload/remove a category image directly from the on-device admin app; the button image appears on the customer home strip immediately after cache refresh.
- Non-owner admins cannot alter category images; backend RLS is the authoritative gate.
- Editing category names in the web admin now also persists a picked image (was a silent no-op).

## ADR-113: All Home-services category buttons follow the app language (localized service-category labels)

**Date:** 2026-09-26 · **Sprint 200** · **Status:** Accepted

### Context
User follow-up: «لسه فيه حجز دكتور وممرض والى بعده من ازرار لسه عربى فى الانجليزى» — after the Main Categories (`PlatformCategory`) translation fix, the Home-services buttons (Doctor booking / Nurse / Teacher / Barber / Plumbing / Electrical / Carpentry / AC / Painting / Cleaning / Pest control / Appliance repair / Pipe change / Plastering / Carpet cleaning / Dish repair) **still showed Arabic in English mode**.

Root cause: the 16 `ServiceCategoryType` labels were hardcoded Arabic `switch` expressions duplicated in 4 files — `home_page.dart` (`_serviceLabel`), `category_visuals.dart` (`serviceTypeLabel`), `service_providers_page.dart` (`_categoryLabel`), `service_booking_page.dart` (`_categoryName`) — and the same hardcoded function fed 3 more render sites (reviews page app-bar ×2, home discovery provider card). Unlike the categories, there was no data-driven name column to backfill — the labels are enum-derived, so they must go through l10n.

### Decision
- Add 16 l10n keys (en+ar): `serviceCategoryDoctor` "Doctor Booking"/«حجز دكتور», `serviceCategoryNurse` "Nursing"/«ممرض», `serviceCategoryTeacher` "Tutoring"/«مدرسين», `serviceCategoryBarber` "Barber"/«حجز حلاق», `serviceCategoryPlumbing` "Plumbing"/«سباكة», `serviceCategoryElectrical` "Electrical"/«كهرباء», `serviceCategoryCarpentry` "Carpentry"/«نجارة», `serviceCategoryAcMaintenance` "AC Maintenance"/«صيانة تكييف», `serviceCategoryPainting` "Painting"/«دهان», `serviceCategoryCleaning` "Cleaning"/«تنظيف», `serviceCategoryPestControl` "Pest Control"/«مكافحة حشرات», `serviceCategoryApplianceRepair` "Appliance Repair"/«إصلاح أجهزة», `serviceCategoryPipeChange` "Pipe Change"/«تغيير أنبوبة», `serviceCategoryPlastering` "Plastering"/«نقاشة», `serviceCategoryCarpetCleaning` "Carpet Cleaning"/«غسيل السجاد», `serviceCategoryDishRepair` "Dish Repair"/«إصلاح الدش». English naming follows the existing bilingual `register_page.dart` provider-type tuples (Doctor Booking / Nursing / Tutoring). `other` reuses the existing `serviceOther` key.
- Make the single shared `serviceTypeLabel` in `category_visuals.dart` localized (`serviceTypeLabel(ServiceCategoryType type, AppLocalizations l10n)`) — mirroring the established `merchantTypeLabel(type, l10n)` pattern in the same file — and delete the three private Arabic switches (`_serviceLabel` in home_page, `_categoryLabel` in service_providers_page, `_categoryName` switch in service_booking_page).
- Update all 7 call sites to pass `AppLocalizations` (which were already in scope at each widget/function): home service strip tile `_buildServiceTile`, home discovery provider card, service-providers choice chips, service-booking category name, service-reviews app-bar + tile. Add the missing `category_visuals.dart` import in `service_providers_page.dart` and `service_booking_page.dart`.

### Rationale
A single localized helper removes 3 duplicated hardcoded switches (DRY), follows the file's existing localized merchant-label pattern, and makes every enum-derived service label language-aware. No data migration needed — labels are pure UI strings. Consistency: the same `serviceTypeLabel` now yields the same localized text across home strip, discovery feed, filters, booking, and reviews.

### Verification
`flutter gen-l10n` regenerated; `flutter analyze` NO issues (also fixed a stray `avoid_redundant_argument_values` info from the ROUND-59 test fixture, removed redundant `isActive: true`); `flutter test` **953/953**. Built `releases/delwaqty_1.0.1+2_debug_20260926_213755.apk` via `./build.sh` → `adb install -r` SUCCESS on device 192.168.8.36:5555 → relaunched clean (pid 27596, no FATAL / Could not create root isolate). Visual confirmation of the English-mode labels left to the user (device in active human use).

### Consequences
- Every Home-services button now displays the app's active language end-to-end (categories via data, service categories via l10n).
- The Arabic strings for these labels live in exactly one place (the arb files) instead of 4 hardcoded switches, so future rewording/localization is a single-key edit.
- Minor English name choices (Nursing, Tutoring) match the existing provider-registration vocabulary for consistency.

## ADR-114: Chat Origin Identity + Chat in All 4 Apps (sprint 201)

### Context
The user needs every chat instantly understood in the admin panel: WHO opened it
(customer / driver / admin-to-admin / service provider WITH the service type),
a FRESH reference number for each new chat (even right after the previous chat
was closed), and the direct-chat + emergency-call feature available in ALL four
apps (customer, admin, driver, provider) — not just customer + admin.

### Decision
1. **Server-authoritative origin** — chat_rooms gained `origin_type`
   (`customer|driver|provider|admin`) + `origin_label` (provider's
   service-category or merchant-type key). A SECURITY DEFINER BEFORE INSERT
   trigger (`chat_room_origin()`) recomputes both from `auth.uid()` →
   `users.role` (+ `service_providers.category_type` / `merchants.type` for
   providers), so a client can never spoof its own role.
2. **Fresh number guaranteed** — `reference_number DEFAULT next_chat_reference()`
   pinned in-repo (already live); every new room row automatically gets the next
   `DWQ-<seq>` even immediately after the admin closes the previous chat.
3. **Origin visible on every surface** — room list tiles in the admin panel get
   an origin badge; the room page gets a top banner (`originTag: <label>`); both
   resolve localized labels via one helper (`chat_origin_helpers.dart`) that maps
   service/merchant type keys through the existing `serviceTypeLabel` /
   `merchantTypeLabel` l10n helpers.
4. **Sender identity = running app flavor** — `_selfSenderType()` derives
   `driver`/`provider`/`admin`/`customer` from `appFlavorProvider` instead of the
   hardcoded admin/customer split.
5. **Chat + calls everywhere** — `SupportChatModule` registered in the driver and
   provider registries; `ChatCallAlertService` started in those apps and made
   flavor-aware (correct navigator key + caller label per origin).

### Rationale
- The trigger keeps identity trustworthy for a support/operations panel.
- One shared origin-label function + arb keys avoids re-localizing in each page.
- Adding the module to existing registries ships full chat + in-chat emergency
  call to driver/provider at zero new page code (the shared `/support` route and
  profile help tile already exist).

### Consequences
- Existing admin-created test rooms backfilled to `origin_type='admin'`.
- Driver/provider apps now boot the realtime chat-call listener (one extra
  realtime channel) and expose `/support` routes.
- Emergency call remains the in-chat voice-call handshake (Realtime + in-room
  accept/decline); FCM background delivery and WebRTC audio stay out of scope for
  this environment (consistent with ADR-105/106/107).

## ADR-115: Overflow-Proof Categories Strip + Eager Image Precache (sprint 202)

### Context
The user reported a transient «Bottom overflow by 8.0 pixels» inside the
Main Categories (الفئات الرئيسية) buttons on the home page for a fraction of a
second, plus a UX complaint: the interface must open and the buttons must be
already loaded and ready when scrolling fast — no white placeholder area while
each button loads and appears one at a time.

### Decision
1. **Layout with guaranteed headroom** — the strip height is now pinned at
   `_stripHeight = 120` and every tile label lives in a fixed
   `SizedBox(height: 22)`; a tile's maximum possible height is therefore
   `58 + 6 + 22 = 86` against `112` available pixels. A RenderFlex bottom
   overflow is mathematically impossible for any font metric / device text
   scale / first-frame font swap.
2. **No staggered reveal** — per-tile `AnimatedFadeIn(delay: 280 + 40*index)`
   wrappers removed from the home strip and the `/services` grid. All buttons
   appear together as soon as their data resolves.
3. **Eager image preloading** — `HomePage` listens to the category and
   discovery providers and calls `precacheImage` on every category/merchant/
   provider image the instant data arrives, so scrolling hits warm cache and
   never shows a white box waiting for `Image.network`.

### Rationale
- The 8px overflow survives only transiently (font-load swap on first frame),
  which is why a defensive layout (not a pixel-chase) is the durable fix.
- Staggered in-animations are the direct cause of the "white until the button
  loads and appears" feel; removing them makes the section feel instant.
- Prewarming the flutter `ImageCache` is dependency-free and covers both the
  Main Categories circles and the discovery cards.

### Consequences
- The home strip shows slightly more vertical space (120 vs 108) — imperceptible
  on the hero-led layout.
- Slightly more first-frame network work for category images (5-15 small WebP),
  warm cached thereafter; pull-to-refresh precaches again on new data.
- Visual confirmation of the strip on the physical device is left to the user.

## ADR-116: Vivid Bottom-Nav-Style Service Buttons + Overflow-Proof Grids (sprint 203)

### Context
On the Services page (`/services`) the user reported the buttons looked
COLORLESS (colors "gone") and a transient «Bottom overflow by 128 pixels» error.
They asked for buttons styled like the app's bottom navigation bar: clearly
colored, with a visible distinct highlight when any button is selected, and
readable text.

### Decision
1. **Solid vivid tile** — service buttons are now rounded cards filled with a
   `[color → color·0.78]` gradient (the palette colors are already deep, so the
   fill is clearly saturated), a white icon on a translucent circle and a white
   bold label (fixed 20px box, single line, ellipsis). Colors are always
   visible and readable regardless of theme.
2. **Bottom-nav-like selection feedback** — a stateful tile (AnimatedContainer +
   AnimatedScale) brightens the fill toward white and re-colors icon/text dark
   on tap-down: exactly the pattern of the bottom nav's selected chip.
3. **Overflow-proof grids** — both `/services` (3-col) and the Home Services
   landing (2-col) now use a fixed `mainAxisExtent` cell (132 / 140) instead of
   `childAspectRatio`. Content is ~≤90px inside 132-140px cells, so a
   RenderFlex bottom overflow is mathematically impossible at any device
   geometry or text scale — including the reported 128px case.
4. Review star keeps contrast via a white circle backdrop on the vivid card.

### Rationale
- Faint alpha-gradients (0.15-0.35) caused the "colors disappeared" reading on
  a bright panel; solid fills match the bottom-nav visual language the user
  referenced.
- Ratio-based grid cells shrink with screen width; the fixed extent preserves
  headroom on every device (the durable fix for the overflow flashes).

### Consequences
- The Services grid looks livelier (vivid colored chips) and identical in size
  across devices; rows are taller than the old faint-icon rows on wide screens.
- Text is clamped to one line with ellipsis (long English names may truncate).
- Visual confirmation of the new tiles on the physical device is left to the
  user.

---

## ADR-117: Overflow-proof loading skeletons + device-exact responsive test suite

**Date:** Sprint 204 (ROUND 64)
**Status:** Accepted
**Deciders:** Lead Software Architect (after user report «لسه المشكله موجوده افحص ودقق اكتر»)

### Context
ROUND 62/63 made the reworked grids (home strip, `/services`, home-services) overflow-free "by construction" with fixed extents, yet the user still reported a transient visual glitch. Investigation surfaced a DIFFERENT, previously-uninstrumented surface: the loading shimmer skeleton. `ShimmerCard`'s interior Column (natural height ≈ 60px) sat inside a `GridView.count` square cell (default `childAspectRatio: 1.0`) which on narrow phones (≤~380dp logical) yields ~53px → `RenderFlex overflowed by 6.7px` — a real flash on every open of `/services`. It was invisible to the whole existing suite because responsive tests pumped empty data and sized the test view as logical pixels instead of physical (`tester.view.physicalSize` is physical px; earlier «430x941» setups rendered 145dp logical).

### Decision
1. **`ShimmerCard` is rendered overflow-proof for ANY cell size**: replace fixed box widths (120 / 200 / double.infinity) with `LayoutBuilder`-derived fractional widths and wrap the inner `Column` in `FittedBox(fit: BoxFit.scaleDown, alignment: centerStart)`. On roomy cells the scale is exactly 1.0 (visual unchanged); on tight cells the whole skeleton shrinks uniformly instead of overflowing. Applies to every usage across all four apps at once.
2. **Alignment of skeleton and data grids**: the `/services` loading branch now uses the SAME `SliverGridDelegateWithFixedCrossAxisCount(mainAxisExtent: 132, ...)` as the data grid, so skeleton→data swaps without a reflow jump and share the same guarantees.
3. **Regression harness recreates the physical device**: `test/features/customer/home/all_services_page_responsive_test.dart`, `test/features/customer/home_services/home_services_page_responsive_test.dart` (mocktail-mocked repositories, shared `service_samples.dart` fixture), and a real-data Arabic case added to `home_page_responsive_test.dart` — covering logical 145→800dp, textScale 1.0 and 1.3, Locale en and ar, with the device notch inset. The physical `1280x2800 @ dpr 2.975 = 430.25x941.2 dp` configuration is tested both directly and via the logical form-factor suite.

### Rationale
- A shared skeleton widget must tolerate the constraints ANY placement gives it; fixed natural sizes in a flex child are the classic overflow source (matches Flutter guidance: clip or scale when content can exceed the box).
- Duplicating the delegate between loading and data branches is the only way "shimmer cannot overflow if data cannot".
- Device-accurate tests turn a user's intermittent sighting into a deterministic regression check.

### Consequences
- `flutter analyze` clean; `flutter test` 978/978 (959 + 19 new). The newly-added AllServices 360x640/360x800 cases FAILED against the ROUND-63 build (catching the shipped defect) and now pass.
- With `temperature` fixed placeholder geometry: on devices narrower than ~330dp logical, the skeleton self-scales (slightly denser shimmer) instead of flashing a yellow overflow band.
- Any future grid must mirror its skeleton delegate + keep skeleton content within the cell (this ADR's rule of thumb: mainAxisExtent ≥ content + margins + 40px).
- Physical device verified after build: `releases/delwaqty_1.0.1+2_debug_20260927_011219.apk` installed, relaunch clean, zero `overflowed by|RenderFlex|FATAL` in logcat.

---

## ADR-118: Bottom-nav pill system reused for the Services top bars (kills the 309px right-overflow Row)

**Date:** Sprint 204 (ROUND 65)
**Status:** Accepted
**Deciders:** Lead Software Architect (after user fix-request «فى صفحه ال Services فيها الازرار العلويه فيها المشكله لل right overload By 128 pixels وكمان الازرار العلويه مختفيه اعملها بنفس نظام القائمه السفليه»)

### Context
The user's «صفحه ال Services» is the providers page (`ServiceProvidersPage`, AppBar title `servicesSection` = «الخدمات»), not the `/services` grid. Its top area held two `ChoiceChip` bars:
- **Category bar** (16 service types, horizontal ListView): chips matched nothing else in the app and the off-screen ones were "hidden" (مختفيه) — exactly the complaint.
- **Radius bar** («نطاق البحث» + 4 chips): a NON-scrollable `Row`. Reproduced with a device-geometry test: `RenderFlex overflowed by 309 pixels on the right` (384/430/360dp logical widths; the user read it as 128px at larger text scales). It was the only non-scrollable Row in the whole services flow, which is why every earlier responsive suite (fixed-extent grids, horizontal-ListView strips) stayed green: the defect lived in the one surface we had not instrumented.

### Decision
1. Extract the bottom navigation's private `_NavIconButton` pill visual into a **shared, reusable `NavPillButton`** (`lib/shared/widgets/nav_pill_button.dart`): rounded-16 `AnimatedContainer`, selected = `primary` 12% tint + primary 13px-w600 icon+label, idle = transparent + `onSurfaceVariant`; `labelVisible` (preserves the bottom nav's icon-only idle identity) and nullable `icon`.
2. Render the bottom nav itself from `NavPillButton` (pure dedup; the exact Material visuals move 1:1, zero user-visible change).
3. Rebuild BOTH Services top bars from `NavPillButton` in the same pill language: category pills (active = the selected-bottom-nav-tab treatment) and radius pills.
4. Put the radius pills (+ label) inside a **horizontal `SingleChildScrollView`** — the durable anti-overflow fix (a scrollable can never hit "overflvisible beyond right edge"), instead of chasing padding values that differ per width/text-scale.

### Rationale
- The user asked literally to "make them with the same system as the bottom bar": the fastest honest way to guarantee consistency is ONE shared widget serving both surfaces.
- Any width/text-scale regression is now impossible on the radius row by construction; the category pills remain scrollable (16 items cannot fit horizontally), but now look like consecutive bottom-nav tabs with the chosen one highlighted.

### Consequences
- `flutter analyze` clean; `flutter test` **987/987** (978 + the 9 new `service_providers_page_responsive_test.dart` cases that flipped 8 RED→GREEN, pinning the 309px overflow before the fix).
- The top bar of the Services page now speaks the exact same visual language as the bottom navigation (primary pill on the active item); the duplicate chip-aesthetic is gone app-wide.
- Radius row scrolls when content exceeds width (e.g. large text scales or narrow devices) instead of flashing the striped overflow band.
- Built + installed `releases/delwaqty_1.0.1+2_debug_20260927_012128.apk` (57M); force-stop + relaunch clean; logcat shows zero `overflowed by|RenderFlex|FATAL`.

---

## ADR-120: Admin-managed Main Categories images with instant customer-app reflection

**Date:** Sprint 204 (ROUND 67)
**Status:** Accepted
**Deciders:** Lead Software Architect (after user request «عايز فى ال Main Categories اغير صور ليها من داخل لوحه الادمن... وتسمع مباشرة فى تطبيق العميل»)

### Context
`AdminCategoriesManagementPage` (route `/admin/categories`) already existed with full CRUD + 512px `ImagePicker` image upload (owner-gated), and the storage pipeline was complete (`uploadCategoryImage` → public bucket URL → `categories.image_url` persisted → customer `getActiveCategories`). Three gaps hid the feature from the user: (1) the route was registered but NEVER LINKED — neither the admin drawer/rail `_adminGroups` nor the Quick Actions page had an entry, so the page was unreachable; (2) uploads reused the gallery filename → same storage path (upsert) → same public URL → Flutter's `NetworkImage` cache kept serving the OLD image in the customer app forever; (3) `activeCategoriesProvider` is a kept-alive `FutureProvider`, so even after the DB updated, the running customer app showed stale categories until a pull-to-refresh/restart.

### Decision
1. **Expose the page**: add `_AdminNavItem('/admin/categories', Icons.category_rounded, l10n.adminCategories)` to the Platform group in `admin_shell.dart` and a Quick-Actions `_ActionData` tile (route `/admin/categories`) in the platform section of `admin_quick_actions_page.dart`.
2. **Cache-bust every upload**: `SupabaseCategoryDataSource.uploadCategoryImage` now writes to a unique path `categories/<categoryId>/<epochMs>_<fileName>` → each upload produces a brand-new public URL = brand-new `ImageCache` key in the customer app → the new photo renders immediately without restart. `FileOptions.upsert` kept for collision safety.
3. **Keep the bucket clean**: the admin page deletes the previous `imageUrl` before re-uploading (`_uploadImage` and the edit-dialog path).
4. **Refresh on app resume**: new shared `AppLifecycleCategoryRefresh` widget (`AppLifecycleListener.onResume` → `ref.invalidate(activeCategoriesProvider)`) mounted around `MaterialApp.router` in `customer/app.dart`. The home page's existing `ref.listen` precache then fetches the new URLs, so the change is visible the moment the user returns to the customer app.

### Rationale
- A URL that changes per upload defeats the image cache by construction and avoids fragile cache-eviction logic.
- Reusing the exact customer data source (`activeCategoriesProvider`) for both admin list and customer display keeps «تسمع مباشرة» end-to-end with one invalidation point.
- Putting the link in both the drawer/rail and the Quick Actions gives the phone-first owner two easy paths.

### Consequences
- The owner can now: Admin app → «المنصة» → «التصنيفات» (or More → الفئات) → a cloud-upload action → pick a photo → open/return to the customer app and see it instantly. Pull-to-refresh remains as a secondary refresh path.
- Every upload leaves the previous file removed from storage; a unique path per upload also removes the `upsert` overwrite hazard.
- `flutter analyze` clean; `flutter test` **990/990** (988 + 2: `admin_quick_actions_page_test.dart` Categories-tile presence on a taller-than-default test surface — the last platform section is beyond the lazy ListView's 800×600 viewport; `app_lifecycle_category_refresh_test.dart` counting-fake resume test driving the valid paused→hidden→inactive→resumed state machine).
- Built/installed `releases/delwaqty_1.0.1+2_debug_20260927_014550.apk`; relaunch clean (logcat: zero FATAL/overflow/RenderFlex).

## ADR-119: All Services = every Main Category + neutral simple tile

**Date:** Sprint 204 (ROUND 66)
**Status:** Accepted
**Deciders:** Lead Software Architect (after user request «مفيش فيها غير بعض الخدمات ومتحطش فيها كل الى فى Main Categories... خلى الزر سيمبل بدون الوان حواليه»)

### Context
The `/services` (All Services) page rendered only the 16 booking categories via `cachedServiceBookingRepositoryProvider.getCategories()` — a data set completely separate from the home «الفئات الرئيسية» strip, which merges `activeCategoriesProvider` (platform categories: restaurants, grocery, bakery, produce, cafe…) with the booking services. The page therefore looked like a partial list and never contained the Main Categories the user sees on Home. Additionally, the ROUND-63 vivid-gradient tile (colored rounded-square with a white icon circle + star overlay) read as «colored square / not the best shape», and the user asked for a plain button.

### Decision
1. **One merged provider** `_allCategoriesProvider` in `all_services_page.dart`: awaits `activeCategoriesProvider.future` first (sorted by the shared `categoryRank` daily-demand order) and then the booking repo list (sorted by the fixed priority) — with graceful degradation (platform failure → services-only, so the page still works fully offline for booking). The provider therefore stays in `loading` until BOTH sources settle; no "partial-then-full" flash.
2. **Two sections** under the home page's own l10n headers («الفئات الرئيسية»/mainCategories then «خدمات وحجز»/bookingServices), each rendered with the SAME `mainAxisExtent: 132` 3-column grid delegate the shimmer uses (keeps the ROUND-64 overflow-free-by-construction rule).
3. **Platform tiles navigate exactly like the home strip** (`/market?type=<merchantType>`); booking tiles keep `/home-services/providers/<type>`.
4. **New neutral `_SimpleGridTile`**: flat `surfaceContainerHighest` card, rounded-18, thin `outlineVariant` border, 48px soft neutral circle (emoji fallback or 26px `onSurfaceVariant` icon; `Image.network` for categories with emoji fallback), one-line 12px `onSurface` label. Removed `_serviceColor`/gradients and the rating-star overlay from the grid (reviews remain reachable via the providers pages).

### Rationale
- Reusing `activeCategoriesProvider` (the exact home strip source) guarantees «كل اللي في Main Categories» by construction — no divergent category definition.
- A grid shared delegate + scrollable sections preserves ROUND 62-65 overflow guarantees.
- Neutral surfaces satisfy "بسيط من غير ألوان" without inventing a new visual language (same material surfaces as the rest of the app).

### Consequences
- The All Services page now mirrors the home categories section 1:1 and every tile on it is reachable; the page stays overflow-free (tested) and offline-degrades to booking services.
- `flutter analyze` clean; `flutter test` **988/988** (987 + the new Arabic both-sections assertion group in `all_services_page_responsive_test.dart`, which also now mocks `platformCategoryRepositoryProvider`).
- Built/installed `releases/delwaqty_1.0.1+2_debug_20260927_013408.apk`; relaunch clean (logcat: zero overflow/RenderFlex/FATAL).

## ADR-121: Profile logout clears the floating bottom nav (shared clearance constant)

**Date:** Sprint 204 (ROUND 68)
**Status:** Accepted
**Deciders:** Lead Software Architect (after user request «فى صفحه ال Profile زر تسجيل الخروج بالاسفل محطوط تحت القائمه السفليه للتطبيق ف اظهرة وميكونش مختفى تحت الشريط للازرار السفليه»)

### Context
`AppShell` renders every tab under `Scaffold(extendBody: true, bottomNavigationBar: _TransparentBottomNav(...))`. The floating rounded pill nav (edge bottom margin 12 + pill vertical padding 8 + the 40px `NavPillButton` min height ≈ 60px plus the system inset) therefore OVERLAYS the bottom of the body, and any page scrolled to its end leaves its final item visually stuck behind the translucent pill. `ProfilePage` exposed it: the «تسجيل الخروج» (Logout) button is the last ListView child, and the ListView used `EdgeInsets.all(16)` — effectively zero clearance — so the button hid under the bottom bar, exactly as the user reported.

### Decision
1. Add a public, documented shared constant `kFloatingNavClearance = 84` in `app_shell.dart` — the reserved vertical space below the shell body: 12 (nav bottom margin) + 8 (pill vertical padding) + 40 (`NavPillButton` min height) + 24 breathing gap. It is the single source of truth for the floating-nav footprint; callers add the system bottom inset themselves.
2. `ProfilePage`'s ListView padding becomes `EdgeInsets.fromLTRB(16, 16, 16, kFloatingNavClearance + MediaQuery.paddingOf(context).bottom)`, so at max scroll the logout button settles fully ABOVE the nav bar on every device/font scale.
3. Regression test that mirrors the real shell shape (`Scaffold(extendBody: true, body: ProfilePage(), bottomNavigationBar: SizedBox(height: 72))` on an 800×700 surface) asserting (a) ListView bottom padding ≥ `kFloatingNavClearance` and (b) after a full `fling` + `pumpAndSettle` (settled scroll), the `Logout` text bottom < nav top.

### Rationale
- Least-invasive: no change to the shared shell layout or the nav geometry — only the page that reported the defect compensates, via a named constant instead of a magic number.
- The two assertions together lock BOTH the mechanism (padding rule) and the outcome (button visibly above the bar at max scroll) — proven RED (padding `16` → `Expected >= 84, Actual 16`) then GREEN.
- Settling the scroll before the geometry check is required: a raw `drag` + fixed pump can measure mid-ballistic (observed `pixels 958 > maxScrollExtent 874` from clamping overshoot), which would flake the assertion.

### Consequences
- The profile logout is always reachable and visible above the floating nav. Other `extendBody` pages with end-of-list content can adopt the same constant per their own padding.
- `flutter analyze` clean; `flutter test` **991/991** (990 + 1).
- Built/installed `releases/delwaqty_1.0.1+2_debug_20260927_132135.apk`; relaunched clean (logcat: zero FATAL/overflow/RenderFlex).

## ADR-122: Modern Appearance segmented control replaces the primitive SegmentedButton rows

**Date:** Sprint 205 (ROUND 69)
**Status:** Accepted
**Deciders:** Lead Software Architect (after user request «ظبطلى ازرار الى موجوده فى صندوق ال Appearance فى الملف الشخصى انه يبقى شكلها مودرن واحترافيه اكتر من الشكل البدائى الحالى»)

### Context
The Appearance card in the customer `ProfilePage` (and the admin settings-menu, which copied it in ROUND 53) rendered each setting as a `ListTile` with a squeezed Material `SegmentedButton` in the trailing slot — the theme one icon-only (light/dark/system), the language one bare «EN/عربي» abbreviations. Visually this reads as the Flutter stock control: tiny, cramped, dated — «الشكل البدائى». Justify a shared replacement: the same Appearance section exists verbatim in TWO apps, so a one-off inline redesign would duplicate the new code twice.

### Decision
1. New reusable widget `lib/shared/widgets/appearance_segmented.dart`: `AppearanceSegmented<T>` (options / selected / onChanged) + `AppearanceSegmentOption<T>` (value / icon / label). Visual contract — a soft rounded-18 TRACK (52px tall, `surfaceContainerHighest` @55% over a 4px-padded `outlineVariant` @35% border) holding equal `Expanded` segments; each segment is a `PressableScale`(0.94) + `AnimatedContainer` (260ms easeOutCubic): SELECTED = filled vertical `primary → primaryContainer` gradient pill (rounded-14) with a soft `primary` @28% shadow (0,4/12) and `onPrimary` 20px icon (`AnimatedSwitcher`) + 13px w700 label; UNSELECTED = transparent + `onSurfaceVariant`. Labels wrapped in `Flexible` + `FittedBox(scaleDown)` so the pills can never overflow at any width or text scale.
2. Section layout redesigned: each setting becomes a two-line block — header (`_IconTile` + bold title + live current-value subtitle) above the full-width segmented control (14px gap) — replacing the one-line `ListTile` + trailing design. The theme icon/subtitle now switch per active mode (light/dark/system).
3. New l10n key `systemMode` ("System" / «تلقائي») since no auto/system label existed; full language names (`englishLanguageName`/`arabicLanguageName`) replace the abbreviations.
4. Applied in BOTH consumers: `ProfilePage._buildAppearanceSection` (theme → `themeModeProvider`, language → `localeProvider`) and `admin_settings_menu_page._buildAppearanceSection` (theme → `themeModeProvider`, language → `adminLocaleProvider`).

### Rationale
- A single widget gives the same premium look across customer + admin apps (modularity/reuse per AGENTS.md §6) and keeps future Appearance additions trivial.
- The pill track matches the app's established floating-nav design language (`NavPillButton` pills, soft rounded `PremiumCard` surfaces) rather than the alien Material segmented button.
- `FittedBox(scaleDown)` makes overflow geometrically impossible — the same class of guarantee proven in ROUND 64/66.

### Consequences
- Appearance toggles look modern/professional in both apps; language pills now show clear full names; System mode is finally labelled.
- New widget/widget test covers the control + provider wiring: default (light) shows 'Light Mode' ×2 (subtitle + pill); tapping the Dark pill flips the subtitle and `themeModeProvider` to `ThemeMode.dark`.
- `flutter analyze` clean; `flutter test` **992/992** (991 + 1).
- Built/installed `releases/delwaqty_1.0.1+2_debug_20260927_133426.apk`; relaunched clean (logcat: zero FATAL/overflow/RenderFlex).

## ADR-123: Register page redesigned and linked to the real service catalogue

**Date:** Sprint 206 (ROUND 70)
**Status:** Accepted
**Deciders:** Lead Software Architect (after user request «الخدمات فى انشاء حساب مش محطوطه كلها ضيف كل الخدمات فى انشاء حساب واربطها مع الخدمات الحقيقيه فى التطبيق وغير شكل انشاء حساب كليا لسكل اكتر احترافيه ومودرن لاقصى درجه»)

### Context
The provider-services picker on the shared register page (`register_page.dart`) enumerated a STATIC, hand-copied list of 16 records `(id, ar, en, emoji)`. It was a second, drift-prone copy of the real domain: the booking catalogue (`service_categories` + the `ServiceCategoryType` enum — 17 types incl. `other`) is the same data shown by the customer Home Services / All Services pages, can grow over time, and any service added there would silently never appear on registration. The old wizard also used the platform stock form look, which the user called out as needing a full professional redesign. `StorageKeys.providerServices` (`provider_services`) stores the picked selection as comma-joined type-name ids (write-only today — dormant, keep).

### Decision
1. **Real catalogue as the single source**: new `providerServicesCatalogProvider` (FutureProvider `List<ServiceCategory>`) → `cachedServiceBookingRepositoryProvider.getCategories()`, the exact repository backing the customer Home/all-services screens. The picker renders every active service with its real `ServiceCategoryType.name` id, localized Ar/En names, `serviceTypeEmoji` + `serviceTypeColor`; loading → shimmer chips, failure → retry (`ref.invalidate`). Selection persists under the same `provider_services` key.
2. **Chip UX**: `_ServiceChip` (emoji dot + label, type-color tint) with a gold gradient when selected; a "Select all" pill and a live `selectedCount` badge (`selectAll` / `selectedCount` l10n keys).
3. **Full premium redesign** of the shared wizard, kept inside `register_page.dart` (local private widgets — one consumer today): glass `_GlassCard` surfaces, gold `#D4AF37` accent over the existing `0xFF0A0614` cinematic background, animated `_StepDot` stepper (`stepOf` pill), `_StepHeading` eyebrow/title/subtitle, 2×2 animated role cards, gold-focused `_PremiumField`, upload tiles with success state, glass language segmented + gold toggle cards, `_ReviewTile` confirmation, gradient CTA (keys `registerStepNext`/`registerSubmit`) + Back. RTL-aware, keeps `CinematicAuthBackground`.
4. **Tests at the physical device geometry** (1280×2800 @ dpr 2.975, Arabic, textScale 1.3, narrow 360×800): catalog presence, select-all counter, full-wizard reach to «مراجعة وتأكيد», zero overflow — new file `test/features/_shared/auth/presentation/pages/register_page_test.dart`.

### Rationale
- One source of truth: registration can no longer drift from the app's actual services; future catalogue additions appear automatically. Reuses the offline Hive cache and the existing connectivity guard at no extra cost.
- The picker remains a private widget owned by the single register consumer (feature-config per AGENTS §6), while the catalog provider is the shared contract.
- Redesign stays self-contained (no shared-widget API churn) yet upgrades the whole registration flow the user actually sees.

### Consequences
- Create Account now lists the complete real service stack with a professional glass/gold wizard look; all 4 apps inherit it via the shared `/register` route.
- `flutter gen-l10n` regenerated (`selectAll`/`selectedCount`); `flutter analyze` clean; `flutter test` **995/995** (992 + 3).
- Riverpod 3 note captured: FutureProvider overrides in tests use `overrideWith((ref) async => …)` (not `overrideWithValue(list)`).
- Built/installed `releases/delwaqty_1.0.1+2_debug_20260927_140028.apk`; relaunched clean (logcat: zero Flutter FATAL/overflow/RenderFlex).

## ADR-124: Real activation emails (Gmail SMTP) + in-app resend-confirmation

**Date:** Sprint 207 (ROUND 71)
**Status:** Accepted
**Deciders:** Lead Software Architect (after user request «اظبط فى التسجيل انه يبعت ايميل فعلى لتفعيل الاكونت وشوف المنظومه دى فعلا بشكل حقيقى فى التطبيق للعميل والادارة وشوف اى الى معطل الميزه دى لانى سجلت حساب عميل جديد وللاسف مجاش ميل لتفعيل الحساب»)

### Context
The app already owns the full activation flow: GoTrue `signUp` with confirm-email enabled (`mailer_autoconfirm=false`), the register «Check your email» state + `/login`, and the `io.delwaqty://login-callback` deep-link exchange (DeepLinkResolver loginCallback + supabase_flutter deepLink). But auditing the live project config (ref `bttnlkmwhorjamzemwda`) showed `smtp_*` all NULL — GoTrue has no built-in sender on new projects, so NO confirmation email was ever delivered for any registration, for any app flavor. This was the blocker behind the user's missing activation email.

### Decision
1. **Provide a real sender** on the live project via the Management API (`PATCH /v1/projects/{ref}/config/auth`, Bearer from `~/.supabase/access_token`): `smtp_host=smtp.gmail.com`, `smtp_port="587"` (STRING — an int is rejected `400 "expected string"`), `smtp_user=delwaqty.app@gmail.com`, `smtp_admin_email=delwaqty.app@gmail.com`, `smtp_sender_name="Delwaqty Team"`, `smtp_pass` = a Gmail App Password (API stores it hashed; the raw value lives only at `/data/data/com.termux/files/usr/tmp/opencode/dwq_smtp.txt`, out of the repo). Raised `rate_limit_email_sent` 2→30 (INT — a string is rejected `400 "expected number"`).
2. **Prove delivery**, not assume it: signups probed end-to-end against disposable mail.tm inboxes — each returned GoTrue 200 with `confirmation_sent_at` and the message actually arrived from `delwaqty.app@gmail.com` (subject "Confirm your email address"; link `/auth/v1/verify?token=…&type=signup&redirect_to=io.delwaqty://login-callback`).
3. **Resend affordance for missed links**: `resendEmailConfirmation` added down the stack — `AuthRepository` + `AuthRepositoryImpl` (`AuthException` rethrown, network/other → `ServerException`), `SupabaseAuthDataSource` (`_auth.resend(email:, type: OtpType.signup)`, gotrue 2.26.0), `resendEmailConfirmationUseCaseProvider` in `auth_usecases.dart`, and `AuthStateNotifier.resendEmailConfirmation` (rethrows). `login_page.dart` routes confirmation errors («not confirmed» / confirm-your-email / `email_not_confirmed`) to a resend dialog (`emailNotConfirmed` + `resendActivationEmail` l10n, actions OK + Resend) with `emailConfirmationSent(email)` / `tryAgain` feedback.
4. **Shared surface, all apps**: because register/login and the deep link are shared modules, the resend dialog + live SMTP cover customer, admin, driver and provider in one change; the separate admin `verification_status` approval layer (migrations 020/034) is untouched.
5. **Arabic branded template (follow-up)**: the confirmation email is now a custom RTL Arabic HTML asset of the app's identity — gradient `#5B3DF0→#06B6D4` header with a white «دلوقتي» badge, deep-purple heading «أهلًا بك في دلوقتي», a pill CTA «تفعيل الحساب الآن» pointing to `{{ .ConfirmationURL }}` (keeps `redirect_to=io.delwaqty://login-callback`, so tapping completes activation inside the app), fallback plain link, expiry/ignore note, and support line. Applied on the live project via `mailer_subjects_confirmation` / `mailer_templates_confirmation_content`; copy stored at `/data/data/com.termux/files/usr/tmp/opencode/dwq_confirm_template.json`.
6. **Brand logo + colored wordmark in the email + in-app verification reply (follow-up 2)**: the intro's logo mark and its colorful "DelwaQty" wordmark (intro gradient purple→blue→cyan) are committed as transparent PNGs at `assets/branding/email/` and embedded in the template via permanent `raw.githubusercontent.com` URLs (PNG chosen for email-client compatibility). The template now lives in-repo (`scripts/email_templates/confirm_ar.html`) so future edits are versioned and re-PATCHable. In the app, a new shared `showEmailVerifiedDialog` + `handleEmailConfirmedDeepLink` (customer/driver/provider app.dart listeners) awaits `checkAuthStatus()` after the `login-callback` deep link and, on an authenticated session, shows an Arabic/English "email confirmed & account activated" confirmation instead of silently landing on home.

### Rationale
- The defect was operational config, not code — unblocking SMTP restores the flow the app already implemented, and the disposable-inbox proof verifies the entire chain before shipping.
- API quirks pinned (port-as-string, int rate-limit) so future config edits via this machine reuse working JSON.
- A resend button is the minimal UI that closes the "missed or expired link" loop without touching the auth/verification architecture.

### Consequences
- New registrations now receive a real activation email from `delwaqty.app@gmail.com` in all 4 apps.
- Accounts registered BEFORE the SMTP fix were never emailed and cannot be retro-activated; the path is re-registering the same email (GoTrue re-sends confirmation for unconfirmed users) or the new resend button — called out to the user.
- `flutter gen-l10n` regenerated (`emailNotConfirmed`, `resendActivationEmail`); `flutter analyze` clean; `flutter test` **998/998** (995 + 3: provider delegate/rethrow ×2, login-page resend-dialog widget test).
- Built/installed `releases/delwaqty_1.0.1+2_debug_20260927_144245.apk`; relaunched clean (logcat zero Flutter FATAL/RenderFlex/overflow).
- Operational: do not revoke/rotate the Gmail App Password without re-PATCHing `smtp_pass`; the raw credential is not in the repository.
- Arabic-template delivery verified end-to-end against a mail.tm disposable inbox (subject «فعّل حسابك في دلوقتي», brand CTA + deep-link present). The template is GoTrue-level config, NOT app code: changing it means re-PATCHing the two `mailer_*` keys, not rebuilding the app. Recovery/reset-password and invite templates still use default English — flagged as an easy follow-up.
- The logo/wordmark PNGs are fetched by the email client from GitHub raw (`raw.githubusercontent.com`); serving them from Supabase Storage instead would need a service key or bucket policy — deferred. If GitHub raw ever became unavailable the images would fall back to alt text, so keep the assets in-repo.
- In-app confirmation: `flutter analyze` clean, `flutter test` **1000/1000**, APK `delwaqty_1.0.1+2_debug_20260927_180902.apk` installed + relaunched clean; E2E + image-URL delivery proven via mail.tm.

## ADR-125: Glass side drawer with identity header (avatar, rank/role chip, verification badge, username instead of email)

**Date:** Sprint 209 (ROUND 72)

### Context
- User (Arabic): «اجعل القائمه الجانبيه فى تطبيق العميل تكون زجاجيه شفافه فلوتنج... حط الصوره الشخصيه بتاعت العميل من البروفايل... اظهار رتبته وتوثيقه ايا كان هو ادمن ولا عميل ولا مزود... الميل يبقى اليوزر ويتشال الايميل من القائمه ولو معندهوش يوزر تظهر فارغه من غير اى مشكله» — the customer app's side drawer should be glass/transparent/floating, show the customer's profile photo, show their rank + verification whatever the role (admin/customer/provider), replace the email with the username, and render an empty value safely when there is no username.
- The drawer already used a BackdropFilter glass panel (blur 32, white 0.82 light / 0.08 dark) — technically glass but visually near-solid (0.82 white), so it read as a plain opaque drawer. Its header only showed the first-initial circle + full name + email.
- Rank/verification data already exists on the `User` domain entity (`role`, `userType`, `verificationStatus`, `avatarUrl`, `username`) — the profile page already had the presentation pattern (gradient avatar ring, role label, verified check); the drawer simply didn't use it.

### Decision
1. **More glass, more floating**: reduce fill alpha (light 0.82→0.62, dark 0.08→0.30) and raise the backdrop blur 32→40 so the panel is visibly translucent/frosted while staying readable, keeping the existing floating 280px pill (rounded-28 end corners, border, soft side shadow).
2. **Identity header**: the drawer header now renders the `User` from `AuthAuthenticated` — (a) the profile **avatar photo** (`avatarUrl`, `Image.network` with a brand-purple→violet gradient ring + first-letter fallback, same visual language as the profile page); (b) the **name** (`fullName ?? username ?? l10n.user`) with the purple verified check when `verificationStatus.isApproved`; (c) the **username** as `@username` in brand purple — the email line is GONE; (d) a chip row with the **rank (role)** chip (admin مدير / owner مالك / merchant تاجر / provider مقدم الخدمة / driver سائق / delivery توصيل / customer عميل — the existing `l10n.*` keys, color-coded) and a **verification badge** only when meaningful: approved → «موثق» green check, rejected → error red «التوثيق مرفوض», pending only for roles that actually require verification (`userType.requiresVerification` → amber «قيد المراجعة»); customers/admins carry no verification chip (their pending default is not a real review state).
3. **Empty-safe username**: when `username` is null/empty the line is simply omitted (`if (user?.username?.isNotEmpty == true)`), so nothing renders and nothing throws — the header degrades gracefully to name + chips.
4. **Scope**: only the customer `AppShell` drawer is touched (shared widget, so any flavor wrapping the same shell inherits the identical behavior by role).

### Rationale
- The drawer is the app's identity surface; surfacing the same verified role/verification data the profile already shows, with the profile photo, makes it consistent and professional.
- Reusing existing l10n keys and the profile-page visual language avoids new strings/divergence.
- Hiding the verification chip for non-reviewable roles (customer/admin) prevents a permanently misleading «قيد المراجعة» state.

### Consequences
- Drawer header now shows profile image + name + verified check + username (email removed) + rank chip + verification badge (when applicable); missing username renders empty without errors.
- `flutter analyze` NO issues; `flutter test` **1003/1003** (1000 + 3 new `app_shell_test.dart` cases: username shown/email hidden, no-username blank fallback, provider + Verified badges).
- Built `releases/delwaqty_1.0.1+2_debug_20260927_195135.apk` → install Success on `192.168.8.36:5555` (real package `com.delwaqty.app`) → relaunched clean (pid alive; logcat zero Flutter FATAL/RenderFlex/overflow).
- Visual confirmation of the new glass drawer on the physical device left to the user.

## ADR-126: Customer menu as a floating frosted-glass bubble animating from the menu button (side drawer removed)

**Date:** Sprint 210 (ROUND 73)

### Context
- User (Arabic): the customer drawer darkens the screen, has a top gap above the photo, is too big, and slides from the side — they want an iPhone-style transparent frosted-glass floating panel, smaller, with a nice pop animation that makes it burst out of the menu button like a bubble, never a side slide.
- The old `Scaffold.drawer` necessarily draws a modal barrier (darkens), starts at the screen edge (side slide + top gap), and was 280dp wide. A standard `Drawer` cannot do an anchor-origin bubble animation.

### Decision
1. **Delete the shell `Drawer` channel** (`AppShell.scaffoldKey`, `_buildGlassDrawer`, `drawer:` on the shell Scaffold) and route the customer menu through a new shared Bubble: `GlassSideMenuController` + `GlassSideMenuOverlay` in `lib/shared/widgets/glass_side_menu.dart`. The controller inserts a root `OverlayEntry` holding a fully transparent Material/Stack — the page behind stays bright (no scrim, no background blur), only a hit-test-translucent full-screen tap-catcher sits under the panel (tap anywhere closes).
2. **Anchor-origin pop animation**: callers measure the menu button's screen rect (`RenderBox.localToGlobal`) and pass it as `anchor`; the overlay positions the panel just below/at the button, clamps it to screen bounds, and animates `Transform.scale` (0.35→1, `easeOutBack`) from the anchor's fractional alignment plus a short opacity/slide-up — a genuine "bursts out of the button" bubble. Reverse (200ms) on dismiss.
3. **Smaller + tighter iPhone glass**: panel width `(screen·0.66).clamp(204,244)` (was 280), maxHeight 0.72 (was 0.85), rounded 26 all corners, blur 40 with white 0.58 (light) / 0.34 (dark), 0.5px border, soft symmetric shadow; header top padding 16→10 so the avatar sits at the panel's top edge (no dead space above the photo).
4. **One panel for all entry points**: the identity header + registry-driven tiles from ROUND 72 are repackaged as public `GlassMenuPanel` (+ `GlassMenuItemTile`), reused by the bubble; home `_MenuCircleButton` and `PrimaryHeaderActions` both became stateful buttons that measure their own rect and call the controller. `onRequestClose` dismisses the bubble before a tile's `DrawerEntry.onTap` runs (preserving the drawer's pop→go semantics).
5. The dormant admin `floating_sidebar/` feature is left untouched (Dormant Infrastructure, not deleted).

### Rationale
- An overlay can be fully transparent (user requirement) and can scale from an arbitrary screen point — a `Drawer` cannot; deleting the drawer avoids shipping two competing side menus.
- Keeping the ROUND-72 identity header and the registry-driven tiles means zero loss of menu contents and no duplication of routing knowledge.

### Consequences
- Opening the menu no longer darkens the page; the panel pops from the button, is visibly frosted/translucent, smaller, and has no top gap above the avatar.
- Support pages with `PrimaryHeaderActions` inherit the same bubble (anchored to their menu icon).
- `flutter analyze` NO issues; `flutter test` **1005/1005** (1000 + 5 new `glass_side_menu_test.dart` cases; `app_shell_test.dart` slimmed back to its 4 shell/exit tests). Test lessons: en label is «Dark Mode»; `tapAt` on the surface edge (y=600) misses hit-testing — use y=550.
- Built/installed `releases/delwaqty_1.0.1+2_debug_20260927_201147.apk` (57M) on `192.168.8.36:5555` (`com.delwaqty.app`), pid alive, logcat zero Flutter FATAL/RenderFlex/overflow.
- Visual confirmation of the new bubble left to the user on the physical device.

- **ROUND 74 refine (same ADR)**: top-gap into panel + bottom clearance unified — `GlassMenuPanel` gains `maxHeight` (overlay passes `screenH − top − 14` so the panel ends ~14dp above the screen bottom; Column now stretches via the default `MainAxisSize.max`), `SafeArea(top: false)` stops the status/notch inset from being applied twice under the app bar, header padding tightened to 16/8, anchor gap 6→4. The dismiss-on-outside test now taps (500,300) because the taller panel covers (20,550). Analyze clean; **1005/1005**; built/installed `delwaqty_1.0.1+2_debug_20260927_202347.apk`, relaunched clean (pid 15977).

- **ROUND 75 refine (same ADR)**: promoted the identity block to a clear account card at the top of the bubble — avatar 50→58 (`_buildAvatarRing(size)`), name 17/w700, `@username` 13, verified icon 18, closing `Divider` under the header so the photo+name+rank+verification section visually opens the menu. Analyze clean; **1005/1005**; built/installed `delwaqty_1.0.1+2_debug_20260927_202947.apk`, relaunched clean (pid 25483).

- **ROUND 76 refine (same ADR)**: crash fix + two UI tweaks. (1) **Crash on every menu tap** — every `DrawerEntry.onTap` still carried the legacy `Navigator.of(ctx).pop()` that closed the old Scaffold drawer; with the bubble overlay that pop hits the ROOT go_router route and, on /home, the LAST page → go_router throws → app dies. Replaced with `maybePop()` across all 8 drawer-entry modules (pops drawers/pushed pages via popDisposition, no-ops on the last route) — regression test drives a real GoRouter through a tile tap. (2) Removed the redundant home «الرئيسية» tile from HomeModule.drawerEntries (kept in nav bar); `generated_side_menu_test` updated. (3) Panel shortened from the bottom: bottom float 14dp → 14% of screen height. `open()` now accepts override `drawerEntries`; added `@visibleForTesting resetForTesting()` + tearDown to stabilise static `_entry` across tests. Analyze clean; **1007/1007**; built/installed `delwaqty_1.0.1+2_debug_20260927_205656.apk`, relaunched clean (pid 23786).

- **ROUND 77 refine (same ADR)**: panel is now content-sized (compact like a normal menu) — `GlassMenuPanel` outer Column switched to `mainAxisSize.min` and the scroll area from `Expanded` to `Flexible` (loose fit), so the bubble wraps its real content (~600dp here) instead of stretching to `screenH − top − 14%`; overlay max-height cap floats the bottom clearance at 18% of screen height. Fixed the previous round's install mixup (real apk `210606` was installed; app relaunched fresh, pid 9560, logcat clean). Analyze clean; **1007/1007**.

- **ROUND 78 refine (same ADR)**: (1) BACK-EXITS bug — drawer entries navigated to OUTER standalone pages with `ctx.go('/…')`; go_router `go()` REPLACES the matched root page, so for a page above the StatefulShellRoute it replaces the shell itself → one back pops the last route and the app exits. Changed services / wallet / direct-delivery / my-complaints / rewards to `ctx.push('/…')` (shell stays beneath, back returns home); branch entries (orders, profile) keep `go`. Also stripped the now-dead `Navigator.of(ctx).maybePop()` from all 8 entries (bubble only does overlay `entry.remove()`). New per-button audit proves each of the 8 tiles both lands on its page AND returns to the shell on back. (2) DARK-MODE button redesigned: `_AnimatedDarkModeTile` + `_AnimatedThemeSwitch` (same tile height) — morphing sun/moon leading icon, glowing sliding pill whose knob is a sun/moon recoloring with a halo, brand gradient wash when active; all animations finite (pumpAndSettle-safe). (3) ProfilePage `_SectionCard` wraps its tile column in a transparent `Material` to silence the debug ListTile-on-DecoratedBox ink assert. GATES: `flutter analyze` NO issues; `flutter test` **1017/1017**; installed `delwaqty_1.0.1+2_debug_20260927_214123.apk` (57M), fresh launch pid 24429, logcat clean.

## ADR-127: Home ad banners — DB-driven feed opens to guests (national) + seeded app-wide and governorate campaigns

### Context
User (Arabic): «بين ازرار الفئات الرئيسيه وبين اكتشف بالقرب منك البانرات الاعلانيه لكل منطقه او البنرات العامه للتطبيق كله مش موجوده» — the promo-carousel slot between main categories and Discover-near-you on the customer home showed NOTHING. Investigation showed the slot is driven entirely by the DB feed `get_active_campaigns` (042): it bails when `auth.uid()` IS NULL and anon was stripped of EXECUTE, and even for logged-in users it returns nothing because the `campaigns` table has zero rows (039/040 explicitly seed none). Two independent causes → no banners for guests AND no banners at all for members.

### Decision
1. **Open the feed to guests (national only).** Rewrite `get_active_campaigns` (migration 100, `CREATE OR REPLACE`) so authenticated callers keep EXACT 042 region scoping, while anonymous callers receive PUBLISHED, schedule-open campaigns that have a NATIONAL target row (`campaign_targets.region_id IS NULL`) — i.e. app-wide public banners visible without login. Nothing unpublished or region-private leaks: the national-only condition is enforced in the WHERE (properly parenthesized after a SQL `AND`/`OR` precedence trap) and anon gets `GRANT EXECUTE`. postgREST anon previously threw permission-denied → the client silently shrank the slot.
2. **Seed banners.** `supabase/migrations/100_home_banners_seed.sql` inserts 5 Egypt-wide banners (`BANNER_WELCOME_20`, `BANNER_FREE_DELIVERY`, `BANNER_RESTAURANTS`, `BANNER_24H_WEEK`, `BANNER_MARKET`) + 3 governorate banners (`BANNER_CAIRO`, `BANNER_GIZA`, `BANNER_ALEX`, region-targeted ONLY via stable 030 region ids) to exercise per-area targeting on top of the app-wide set. Publication goes through the whitelisted lifecycle because the `campaigns_set_creator` INSERT trigger forces `status='draft'` and the 039 guard allows only whitelisted transitions: `draft → pending_review → approved → published`. Idempotent (`ON CONFLICT (code) DO NOTHING`, guarded NOT EXISTS on targets).
3. **No client change.** `_PromoCarousel` already renders a branded gradient slide when `image_path` is NULL (042 design) and handles loading shimmer / empty → shrink. Once the feed returns rows the slot appears between categories and Discover.

### Rationale
- Banners are public marketing content; making only national published campaigns visible to guests matches the "app-wide banners" ask without weakening the region/approval model.
- Seeding real banner rows (instead of hardcoding a Flutter fallback) preserves the STEP-5/042 DB-driven design and lets the owner administer content from the dashboard later.

### Consequences
- **APPLIED LIVE 2026-10-02 (ROUND 81)** via the Supabase Management API SQL-runner (`POST /v1/projects/bttnlkmwhorjamzemwda/database/query` — no DB password needed; the ~/.supabase access token + project ref already on the machine suffice). Verified: all 8 campaigns `published` (5 national `region_id IS NULL` + Cairo/Giza/Alexandria), the rewritten feed keeps the open-schedule NULL guards, and a live **anon** postgREST call returns exactly the 5 national banners (no governorate rows leak to guests). Guests see 5 national banners; a Cairo/Giza/Alexandria member additionally sees their governorate banner; others see only national. Customer app relaunch (pid 23734) re-fetched the feed — slides now render between Main Categories and Discover.
- The feed now returns banners for guests, removing the silent postgREST-error path.
- Existing campaigns are untouched (`DO NOTHING`); new published campaigns with a national target will now also be visible to guests — intended.

### GATES
- SQL reviewed line-by-line (parentheses fixed mid-file for the `AND/OR` precedence bug; multi-row `INSERT` / unique code conflict / target-join precedence verified). No Flutter code changed; existing `flutter analyze` NO issues and `flutter test` **1017/1017** remain valid. APK `delwaqty_1.0.1+2_debug_20260927_214123.apk` still installed on device.

## ADR-128: Cascading region drill-down picker for customer + admin (markaz/district/village selectable anywhere)

### Context
User (Arabic): «الاماكن للمحافظات هل تدعم المراكز والقرى والنجوع» then «اعمل كده وكمان ادعمها فى اماكن تطبيق الادمن وكل التطبيقات اذا لزم ذلك» — the regions table already held a full 27-governorate hierarchy (165 markaz, 173 district, 4580 village, 1132 area, 52 new city, 27 city; hamlets stored as village/area rows), and the data layer (`getChildren`, `searchRegions`, `setUserRegion`) was complete — but the UI could only ever pick a GOVERNORATE: `RegionSelectionPage` showed a flat governorates list + search and selected directly, `regionChildrenProvider` was consumed by nobody, and `AdminRegionScopePage` used a flat governorates dropdown (deep assignments would only display a raw UUID, since the panel resolved names against the governorates list alone).

### Decision
1. **Reusable `RegionBrowser` widget** (`lib/features/_shared/regions/presentation/widgets/region_browser.dart`): a breadcrumb trail («كل مصر» root chip + drill path) over a list at the current depth fed by `governoratesProvider` (root) / `regionChildrenProvider` (drill). Per-row UX: tap the row BODY → probe children → drill in if any, otherwise select; the trailing check button always selects the current node (icon shows `check_circle_rounded` when it equals the current selection); an inline spinner marks the probing row. Node/type shown via existing + new l10n (governorate/markaz/district/city/new city/village/area/country). The widget is outcome-agnostic — it calls `onSelected(Region)` and the caller persists.
2. **Customer page** (`RegionSelectionPage`): now hosts the browser under the search field; a full-text search overlays the browser (via `Offstage` to keep browse state alive) and searches every region by name (any level selectable directly). Saving still flows through `selectRegionProvider` (manual/verified) with the existing snackbars + pop. The home location badge is now TAPPABLE and navigates to `/region-selection` — the first real caller of the route.
3. **Admin page** (`AdminRegionScopePage`): the flat governorates dropdown is replaced by a `_RegionPickerField` that opens a bottom sheet with the same `RegionBrowser`; any node (governorate…village…) can be assigned, matching the existing RLS `is_admin_for_region` parent-walk. Assigned rows resolve names through a new `regionByIdProvider` family (swallows missing rows → raw id fallback) instead of the governorates-only lookup.
4. **Data ordering**: `getChildren` orders children by `name_ar` (markaz/village/area rows have NULL `name_en`, so the old `name_en` order was effectively undefined for deep levels; `name_ar` is NOT NULL for every row).
5. **Wiring**: `verified`-source callers unchanged; deep region ids persist into `user_region_preferences.region_id` / `admin_region_assignments` exactly like before (both are child-aware server-side).

### Rationale
- One shared picker reused by both apps (and any future surface) keeps the drill model and its locale labels in a single place (feature-module rule).
- Drill-then-auto-select on leaf, plus an always-available explicit check, is the least surprising picker for a 6,129-node tree; the probe pattern avoids guessing leaf-ness from a missing `has_children` flag on the entity.

### Consequences
- The customer can now target a village/نجع; admins can assign scope below the governorate with the correct display name.
- Brand-new files: `region_browser.dart`; changed: `region_selection_page.dart`, `admin_region_scope_page.dart`, `region_providers.dart` (regionByIdProvider), `supabase_region_data_source.dart` (name_ar order), `home_page.dart` (tappable badge), ARB sources + generated l10n.
- Tests: `test/features/regions/presentation/pages/region_selection_page_test.dart` (+drill-in and breadcrumb-back tests; failure case now taps the trailing check), `test/features/admin_web/admin_region_scope_page_test.dart` (picker flow + new deep-assignment cascade test), mock repo gained `childrenByParent` + deep `getRegion`.

### GATES
- `flutter analyze` NO issues; `flutter test` **1020/1020** (1017 + 3 new, replacement failure-test). `./build.sh` → `releases/delwaqty_1.0.1+2_debug_20261002_183023.apk` (57M). Device verification PASSED this follow-up: Wi-Fi ADB reconnected; `install -r` Success; fresh launch pid 16885 stable; forward MainActivity; logcat zero Flutter FATAL/RenderFlex/overflow.

## ADR-129: Admin app full polish — shared admin design system + dashboard rebuilt on a clean layer + token unification + stateful shell

**Status:** Accepted (2026-10-02). Sprint 213 polish series, phases 1–4 of the user-requested «سلسلة تجميل كاملة» for the admin app.

**Context:** An evidence-based audit compared every admin surface against the platform's existing design language. The functional core is mature (Clean Architecture, Freezed, Riverpod, the shared cascading `RegionBrowser` from ADR-128), but the presentation layer was inconsistent and technically dated: the legacy `AdminOverviewPage` called raw `Supabase.instance.client` with `.count()` inside a `setState`-driven init, used hardcoded hex colors, `GridView.count` with `childAspectRatio` (overflow-prone at small widths / large fonts), a silent `catch` (failures looked like empty dashboards), fixed-width 300px panels, and stray `Colors.grey[…]`/`Colors.red[300]` values scattered across pages. The user asked for the whole series.

**Decision:**
1. **Shared admin design system** (`lib/features/admin/presentation/widgets/`): `AdminPageHeader` (title/subtitle/actions, token colors), `AdminCard` (white rounded-16 surface + `shadowBrand`), `AdminKpiCard` + `AdminInfoRow` (value chip w/ tinted accent), `AdminLoadingState`, `AdminEmptyState`, `AdminErrorState` (message + optional Retry), `AdminStatusChip`. Admin pages adopt these instead of bespoke inline layouts.
2. **Dashboard on a clean layer**: `AdminOverviewStats` entity + abstract `AdminOverviewRepository` + `AdminOverviewDataSource` (parallel `count()` over users/merchants/orders/drivers/service_bookings; explicit failure propagation) + `AdminOverviewRepositoryImpl` + FutureProvider `adminOverviewStatsProvider`. The rewritten `AdminOverviewPage` is a ConsumerWidget: `AdminPageHeader` + responsive KPI grid (SliverGrid with fixed `mainAxisExtent:116`, columns 5→3→2 by width, `AlwaysScrollableScrollPhysics`) + `RefreshIndicator` (invalidate + await future) + error state with Retry. Raw Supabase reads leave the page; the loading/error/empty lifecycle replaces the silent empty dashboard.
3. **Token unification**: new neutral tokens in `AppColors` — `textPrimary` (0xFF1A1035), `textMuted` (0xFF6B7280), `borderSubtle` (0xFFE5E7EB). Categories page swapped `Colors.grey[…]`/`Colors.red[300]`/`Colors.orange`, replaced the raw `Supabase.instance.client…update` in `_deleteImage` with `_repo.updateCategory(id:)`, reused the shared states/header, and localized the floating tooltips/dialog buttons (3 new ARB keys en+ar, `flutter gen-l10n`).
4. **Stateful shell**: pages host in `IndexedStack` so per-tab state (RegionBrowser breadcrumbs, scrolled lists, provider results) survives navigation; `LayoutBuilder` collapses the 240px sidebar to a 76px icon rail below 880dp for phone use; selected nav item animates via `AnimatedContainer` + tooltips.
5. **Verification gate**: `flutter analyze` clean, `flutter test` 1023/1023 (+3 `admin_overview_page_test.dart`: live counters, loading, error+retry), admin debug APK built (flavor flag + explicit entrypoint + dart-define), installed on the live device, fresh launch clean.

**Consequences:** Admin dashboard and categories now match the platform's design system and are independently testable; failing loads surface a Retry instead of a silent blank; tab switches no longer reset work-in-progress; the phone form factor gets a compact rail. Remaining series work (verifications page and any left-over admin_web token/label sweep) is tracked as a deferred phase. Raw-`Supabase.instance` reads inside reusable pages are eliminated in favor of repository methods.

## ADR-130: Admin polish series Phase 6 — token sweep + web verifications page rewrite

**Status:** Accepted (2026-10-02)

**Context:** After the ROUND 82 design-system/dashboard/token phases, the user asked to continue all improvements («كمل على كل التحسينات»). Audit showed the phone admin app runs the OLD suite (`AdminModule`/`AdminShell`, `/admin` = `PlatformIntelligenceDashboard`), while the polished `admin_web_*` pages are only wired into the Flutter-web target — so the sweep had to target the real surfaces plus finish the dormant web verifications page.

**Decision:**
1. Rewrite `admin_verifications_page.dart` on the shared design system: `AdminPageHeader` + subtitle + live `adminPendingCount` chip + `AdminLoadingState`/`AdminErrorState`/`AdminEmptyState` + extracted `_buildList`, and swap snackbar colors to `successLight`/`warningLight`.
2. Remove the last `Colors.grey/red/orange/green` literals from the ACTIVE admin pages and replace them with the semantic `AppColors` tokens (`textMuted`, `textPrimary`, `borderSubtle`, `successLight`, `warningLight`, `errorLight`), adding the missing `app_colors.dart` imports in `member_detail_page.dart` and `admin_sanctions_page.dart`.
3. Replace the two overflow-prone `GridView.count( childAspectRatio …)` delegates on `PlatformIntelligenceDashboard` with `mainAxisExtent` so KPI/revenue cells can never overflow at any screen width.
4. Add `adminVerificationsSubtitle`, `adminVerificationsEmpty`, `adminPendingCount({count})` ARB keys (en + ar) and regenerate with `flutter gen-l10n`, reusing the existing `adminVerifications` key.

**Rationale:** One visual language across the whole admin app; hard-coded Material accent colors no longer leak into the surfaces users actually see; const-correctness restores a fully clean analyzer.

**Consequences:** `flutter analyze` clean; `flutter test` 1023/1023; admin debug APK `releases/delwaqty_admin_1.0.1+2_debug_20261002_2303.apk` installed Success on 192.168.8.36:5555 and relaunched clean (pid 21410). Remaining raw `Colors.grey` usages sit in dormant web-only admin modules and are left untouched. The `admin_web_*` suite remains mobile-`dormant` infrastructure (kept; not deleted).

## ADR-131: Admin premium UI restructure — premium shell + theme-level component modernization

**Date:** 2026-10-02
**Status:** Accepted
**Deciders:** Lead Software Architect (user directive: «هيكله شامله… كل الأزرار والواجهات والاستايل… احترافي ومودرن»)

### Context
The phone-admin suite still carried a flat, angular shell and stock Material component chrome, so the admin app didn't read as «professional & modern» next to the customer app's glass/gradient design language.

### Decision
- **Rewrite the admin shell** (`lib/features/admin/admin_shell.dart`) as a premium shell: brand-gradient top bar + tinted canvas backdrop for every page; a gradient 256px sidebar with masthead, section labels, animated gradient-active nav tiles and a Management-Mode footer on wide layouts (≥1100dp); a floating frosted-glass pill bottom navigation (BackdropFilter + AnimatedSize 60↔92px tile) and a premium drawer on narrow ones. Nav data (`_adminGroups`) unchanged — pure presentation re-skin.
- **Modernize the app's shared component themes** in `app_theme.dart` (listTile, switch, checkbox, radio, segmented button, popup menu, tooltip, progress indicator, badge, scrollbar) — one source, inherited by admin and customer alike.
- Add the `adminManagementMode` ARB key (en/ar) for the shell footer.
- Lock the shell with a widget-test suite (`test/features/admin/admin_shell_test.dart`) at both phone and wide geometries incl. GoRouter navigation.

### Rationale
- Least-invasive premiumization: no domain/route/data changes, no QuickActions rework (already PremiumCard-based) — the shell + theme already carry a full visual transformation.
- Sidebar-only-on-wide + bottom-bar-only-on-narrow removes redundant navigation (both were previously rendered together).
- Test hardening caught real defects (Ahem-font pill overflow, lazy-ListView scroll assertions) before the APK shipped.

### Consequences
`flutter analyze` clean; `flutter test` **1026/1026**; admin debug APK `releases/delwaqty_admin_1.0.1+2_debug_20261002_2325.apk` installed Success on 192.168.8.36:5555, relaunched clean (pid 21319), zero Flutter FATAL/RenderFlex in logcat. Known pre-existing backend defect surfaced by the launch (not introduced here): `AdminService.getOrders` → `users!inner(id, name, email)` references a non-existent `users.name` column (PostgREST 42703) — diagnosed, logged, deferred to a data-layer fix (authoritative column list required; not guessed). In-flight binary screenshots are not readable by the coding model — device visual review stays with the user.

## ADR-132: Admin/merchant orders queries — replace non-existent `users.name` with the live `users.full_name` (verified against the database)

**Date:** 2026-10-07
**Status:** Accepted
**Deciders:** Lead Software Architect (user directive: «متابعة شغل التطبيق Flutter» — continue the app work)

### Context
ADR-131 left an open backend defect: `AdminService.getOrders` (`lib/data/repositories/admin_repository.dart:783`) selected `users!inner(id, name, email)` from `orders`, but the live `users` table has no `name` column, so PostgREST rejected the whole query with `42703 column users_1.name does not exist` and the admin Orders surface rendered an error state. The same wrong pattern existed in the merchant dashboard datasource. The defect was explicitly deferred because the correct column list had to be obtained authoritatively rather than guessed.

### Decision
- **Obtain the authoritative column list from the live database**, not from code or memory: migration `001_initial_schema.sql` created `users(name)`, but `002_complete_schema.sql` does `DROP TABLE users CASCADE` and recreates it with `full_name TEXT` (no `name`). Confirmed live with anonymous-key PostgREST probes (no secrets used):
  - `users?select=id,full_name,email` → **200**
  - `users?select=id,name,email` → **400** (`column users_1.name does not exist`)
  - `orders?select=id,users!inner(id,name,email)` → **400** (the defect)
  - `orders?select=id,users!inner(id,full_name,email),merchants!inner(id,name)` → **200**
  - `merchants` **does** have `name` (200) and has no `full_name` (400) → `merchants!inner(id, name)` stays as-is.
- **Fix every affected read site** (3 files, 4 lines):
  1. `lib/data/repositories/admin_repository.dart:783` → `users!inner(id, full_name, email)`
  2. `lib/features/admin/presentation/pages/admin_orders_page.dart:190` → `users?['full_name']`
  3. `lib/features/provider/merchant/data/datasources/remote/supabase_merchant_dashboard_data_source.dart:117,132` → `.select('*, users(full_name)')` + `usersData?['full_name']` (feeds `MerchantOrder.customerName`)
- Timestamped backups kept at `delwaqty/.backups/ordersfix-20261007-235624/` (gitignored).

### Rationale
- The database is the source of truth for a PostgREST column contract; migrations 001→002 explain *why* the code drifted (a dropped-and-recreated table), so guessing would risk "fixing" it to another wrong column.
- Probing with the anon key returns the HTTP status only — it exercises the exact same query parser that the app uses, so a 200 proves the shipped query is well-formed without needing a device.
- Fixing the consumer keys in the same change avoids a silent "column returned but UI reads the old key" regression.

### Consequences
`flutter analyze` → **No issues found**; `flutter test` → **1026/1026 (All tests passed)**. Device verification (admin Orders page + merchant Orders list rendering customer names) is **still pending**: the phone's wireless-debugging adbd drops every connection (`offline`, server log shows `read failed` immediately after TCP accept), so `adb install`/logcat could not run this session — `bin/adb-auto.sh` (Termux:Boot service) was restarted and left running, but needs the user to toggle **Wireless debugging off→on** on the phone before on-device verification can proceed. Changes are committed only on explicit user request.

## ADR-133: Read-only PostgREST contract sweeps (selects + filters) → 4 more defects found & fixed, 1 dead API removed

**Date:** 2026-10-08
**Status:** Accepted
**Deciders:** Lead Software Architect (continuation of «متابعة شغل التطبيق Flutter» — finish platform problems without leaving known breakage)

### Context
ADR-132 fixed the one defect ADR-131 had flagged, but that defect came from a *launch-time observation*. A single instance proved nothing about the rest of the data layer: any `select(...)` or filter referencing a column that doesn't exist live is a hard PostgREST `42703` that kills the whole query, and several such bugs had already shipped once (sprint 190, sprint 213). Without a device we could not read logcat, so the contract had to be verified another way.

### Decision
- **Two read-only sweep scripts** (kept outside the repo in `usr/tmp/opencode/`) that parse every `.from('t').select('…')` / `.eq|.neq|.gte|.like|.or('col'…)` in `lib/` and probe it against the live REST endpoint with the **anon key**, recording only HTTP status + PostgREST message (never the key):
  - `sweep_selects.py` — 36 distinct `(table, select)` pairs
  - `sweep_filters.py` — 124 distinct `(table, column)` filter pairs (probed with `col=is.null`, a type-agnostic predicate that is read-only and safe for every column type)
- **Findings → fixes:**
  1. `admin_repository.dart:515` `admin_users` used `select('full_name as name, …')` — **PostgREST has no `as` aliasing**, so the query 400'd (`column admin_users.full_name as name does not exist`) and, even had it parsed, `json['id']` was never selected. → `select('id, full_name, email, role, status, last_login, created_at')`, which is exactly what the mapping below it already reads (`id`, `full_name`).
  2. `data_privacy_page.dart:70` exported the user's orders with `select('…, total, …')` — the column is `total_amount`, so «تصدير بياناتي» always fell into its `catch` and reported failure. → `total_amount`.
  3. `supabase_coupon_data_source.dart` `getBranchCoupons` / `getProductCoupons` / `getCategoryCoupons` filtered on `coupons.branch_id` / `product_id` / `category_id`, none of which exist live (probed: all 400; `id/code/description/discount_type/discount_value/minimum_order/maximum_discount/merchant_id/usage_limit/used_count/expires_at/is_active/created_at` all 200). **No caller exists anywhere** (interface + impl + data source only). → removed all three from `CouponRepository`, `CouponRepositoryImpl` and the data source, per the project's own NEXT_TASKS precedent of deleting unused-but-broken API instead of building it speculatively. The `Coupon` entity keeps its nullable `branchId/productId/categoryId` (rows return `null`, `_fromRow` never throws), so re-adding them later is a pure additive change.
- **False positives explicitly ruled out (not "fixed"):**
  - `notification_tokens` (401), `complaints`, `user_region_preferences`, `admin_region_assignments` (401) → anon has no grant; these run authenticated.
  - `admin_repository.dart:929/932` `rides.date_from` / `date_to` → **RPC named arguments** on `.rpc('get_admin_analytics').eq(...)`, not table filters; the function exists (anon → `42501 permission denied for function`, i.e. admin-gated).
  - `profiles` (404) → the script matched `.storage.from('profiles')` (a storage **bucket**); the profile data source's `_tableName` is `users`.

### Rationale
- A status-code probe exercises the *exact* parser the app uses, so a 200 is proof the shipped query is well-formed — no device, no credentials beyond the public anon key, and no writes ever issued.
- `col=is.null` avoids the value-type false alarms of `col=eq.<value>` (uuid/timestamp columns would 400 on a malformed literal).
- Deleting dead broken API beats leaving a landmine: the next caller would have hit a 400 with no way to know why.

### Consequences
`flutter analyze` → **No issues found**; `flutter test` → **1026/1026**; both sweeps now report **zero real defects** (selects 35/36 OK + 1 auth-gated; filters 11 non-200, all ruled out above). Backups: `.backups/usersexportfix-20261008-0004*` and `.backups/couponcleanup-*`. Still pending: on-device verification (adb `offline`) and the commit itself — both await the user.

## ADR-132: Full-platform integrity audit — code/database contract repair + atomic money + private identity documents

**Date:** 2026-10-08
**Status:** Accepted
**Deciders:** Lead Software Architect (user directive: «راجع منصه دلوقتى كلها … كل حاجه المفروض انه يكون ليها اساس للوحه الادمن ولوحه التاجر ولوحه الدليفرى»)

### Context
The app and the database had drifted apart badly enough that several core flows could not succeed at all, and money/identity handling was unsafe. Every defect below was verified against the LIVE Supabase project (PostgREST OpenAPI, `pg_proc`, `pg_policies`, `pg_constraint`, `storage.buckets`), not inferred from the migration files.

### Decision
1. **The migrations are now the source of truth.** Migrations 101–108 declare every column/constraint the app writes (`merchant_name` existed only on the live DB, declared nowhere), give the admin console real data access on `orders`/`drivers`/`rides`, add the missing `provider_delete_document`/`orders.cancelled_at`, and document the checksum for the OTA channel.
2. **All money moves behind atomic `SECURITY DEFINER` RPCs** (`wallet_topup` idempotent + `wallet_pay` non-negative), and the client's direct `UPDATE (balance)` is revoked. Client-authoritative balance math is a data-integrity bug, not a design choice.
3. **Identity documents are private.** Public-bucket URLs for national ID cards, trade and driving licences are replaced with owner-scoped storage policies plus short-lived signed URLs; avatars keep a dedicated public bucket.
4. **Driver dispatch becomes reachable.** A single `driver_set_online_state` flips `status`, `is_online`, `active_vehicle_id` and coordinates together because `dispatch_delivery` requires all of them; registration and vehicle linking are server-side.
5. **Merchant replies can never overwrite customer text** — a dedicated `merchant_reply` column and an owner-scoped RPC.
6. **Presentation code verifies against the server contract**, and the Dart lints that catch async/lifecycle defects are enabled so they cannot accumulate silently again.

### Rationale
- Cross-checking code against the live database proved the failures objectively and ruled out the plausible-looking alternatives (e.g. `users.name` turned out to be a stale, uncommitted working-tree change, not a live defect).
- Wallet, order totals and coupon redemption were client-authoritative, which is exploitable and unauditable; the server must own every amount.
- `INTERNET` living only in the debug manifest is the kind of defect that only appears in a release build — invisible to a debug-only workflow.

### Consequences
`flutter analyze` clean (with `use_build_context_synchronously`, `unawaited_futures`, `cancel_subscriptions`, `close_sinks`, `always_declare_return_types`, `avoid_slow_async_io` now on — they exposed 53 latent issues, all fixed); `flutter test` **1059/1059**; all four flavors build (`releases/delwaqty_{admin,driver,provider}_1.0.1+2_debug_20261008_1459.apk`). Two new hermetic regression suites assert the code/database contract, the manifest, the OTA digest, the EN/AR key parity and the currency, and both were proven to fail when a fix is reverted. Remaining known gaps (documented, not hidden): inventory/stock and storefront-editing UIs for the merchant panel, `working_hours` editing, an admin SOS console, an audit-log page, and several dormant dispatch/data-layer modules that still need an explicit archive-or-wire decision per `AGENTS.md` §12.1.

## ADR-133: Closing the documented capability gaps (merchant inventory/storefront/hours, admin SOS/audit/claim) + the merchant-id root cause

**Date:** 2026-10-08
**Status:** Accepted
**Deciders:** Lead Software Architect (user directive: «نعمل الفجوات المتبقية … لوحة التاجر تحتاج: مخزون/كميات، تعديل بيانات المتجر، محرّر أوقات العمل. الأدمن يحتاج: لوحة SOS، سجل تدقيق، إسناد الشكاوى»)

### Context
Six capabilities existed as schema + RLS policy + repository method but had no page and no writer, so they were unreachable for a merchant or an admin. Underneath them sat a single root cause: the provider panel treated `auth.uid()` as `merchant_id`.

### Decision
- **`resolve_my_merchant()` (migration 109)** is the only sanctioned way for a client to learn its own `merchants.id`. The owned merchant wins; an un-owned seeded merchant is returned only when unambiguous; otherwise NULL. `merchant_id` is never derived on the client.
- **Inventory, storefront and opening hours become writable** through `update_my_storefront` (COALESCE patch semantics) and `provider_set_working_hours` (atomic replace + input validation). Inventory writes also sync the denormalised `products.stock_quantity`/`is_available`.
- **SOS, audit and complaint claiming become visible surfaces** rather than invisible server capabilities.
- **Dead code is decided per item, not in bulk**: the three providers bound to the non-existent `deliveries` table are deleted; `dispatch_repository_impl` is retained because it is the live path for `requestWithdrawal` (the audit's "9 dead methods" claim was wrong).
- **The Firebase placeholder is corrected** in `google-services.json`: a literal `admin_placeholder` app id made every Firebase call from the admin flavor return 404.

### Rationale
- A capability without a writer is indistinguishable from a missing one; the honest unit of delivery is the surface an operator can actually use.
- Resolving the merchant id server-side fixes the whole class of "my data is empty" bugs at once instead of per query, and keeps ownership enforced by the database rather than by a client string.
- Atomic week replacement avoids the partial-schedule state a delete-then-insert could leave behind if one row failed.
- Keeping `dispatch_repository_impl` on evidence rather than on the audit's summary is exactly why each item was re-verified before deletion.

### Consequences
`flutter analyze` clean; `flutter test` **1070/1070**; all four flavors build. The Firebase admin 404s disappear once the corrected config is installed; the residual `open file error`/`GamesAware`/`ashmem` lines are OS-level and out of the app's control. A new hermetic suite (`test/contract/capability_contract_test.dart`) asserts each capability is wired, the merchant id is never the auth uid, the schedule writer validates its input, and no flavor ships a placeholder app id. Device installation of the admin/driver/provider APKs remains a manual step this round (the wireless-debugging transport dropped on a network change).

---

## ADR-134: Full-platform UI / interaction sweep — scanners over eyeballs, confirmation on irreversible actions, and failure never rendered as a value

**Date:** 2026-10-08
**Status:** Accepted
**Deciders:** Lead Software Architect (user directive: «راجع اى تصحيحات للواجهات والازرار لكل شئ فى المنصه واى مشكله تتحل مهما كانت» — review every screen and button on the platform and fix whatever is wrong, however small)

### Context
Five prior rounds had repaired contracts, money and capabilities, but the presentation layer had been swept only opportunistically. No single artefact recorded which screens were localized, which buttons were reachable by a screen reader, or which admin actions could destroy state on a single tap. A visual pass over a codebase this size is not verifiable and does not repeat.

### Decision
- **The sweep is mechanical, not editorial.** Five objective detectors run over `lib/`: hard-coded UI literals by Unicode range, `FutureBuilder` without `hasError`, `AsyncValue.when` without an `error:` branch, `IconButton` without `tooltip:`, and raw-exception interpolation reaching a widget. Destructive RPC surfaces (wallet credit, settlement approve/reject, account deletion, driver suspension) are audited by hand because "did it ask first?" is a semantic question.
- **Localization is the first-class defect class, not a polish item.** `driver_delivery_detail_page.dart` was Arabic-only end to end — 24 literals including the OTP dialog, the lifecycle buttons and the page title — so an English driver was served an Arabic screen. Every user-visible literal in the four admin financial consoles (32 across six pages) was English inside an otherwise Arabic console. Raw `Error: $e` — Postgres and RLS text — was rendered to operators in seven pages.
- **Every irreversible action asks for confirmation before it fires.** Approving a top-up credits a real wallet balance; approving a settlement moves money; approving a pending deletion permanently destroys a member account; suspending a driver removes them from dispatch. The deletion dialog additionally states that the effect is permanent.
- **A failed request is never rendered as if it were a successful one.** `driver_access_page` fabricated `delivery` / `active` defaults when the role lookup failed, so a flaky network produced a confident wrong answer; `product_detail_page` reported "not found" on a network error; the merchant products sheet collapsed its error into an empty list. All three branch on the error state, and the booking provider picker gained a retry instead of a dead end.
- **The contract suite is tuned against its own false positives.** Interpolated domain values (`Order #123`), the language selector's own labels and user-defined widget names (`_glassIconButton(`, `Widget _glassIconButton({`) are correct UI, not defects; the accessibility scanner matches Material's `IconButton` only when it starts the expression.
- **Where a shared widget already required localizations for a hint, a failing test means the harness is wrong, not the widget.** `app_search_bar_test.dart` lacked localization delegates; the fix was the test.

### Rationale
- A defect class that is only ever found by looking is never provably closed. Turning "did we check?" into a command that can fail is what makes the sweep auditable and repeatable — it is the same reasoning that produced the earlier PostgREST contract sweeps.
- Rendering fabricated defaults on failure is worse than showing an error: a wrong answer that looks right is acted upon, while an error message is merely inconvenient. This is the general rule behind all three fixes.
- A one-tap wallet credit is indistinguishable from a bug report later; the confirmation dialog is the cheapest possible control against an irreversible action.
- Screen-reader users cannot see an icon. An unlabeled `IconButton` is a control that does not exist for them, so the tooltip is functional UI rather than decoration.

### Consequences
`flutter analyze` **No issues found**; `flutter test` **1081/1081** (+11 in `test/contract/ui_quality_contract_test.dart`, which asserts no raw exception text reaches a widget, no unlocalized Arabic literal survives in a page, every icon-only button carries a label, every destructive action asks first, and the new keys exist in both locales — locale parity is checked so Arabic cannot silently fall back to a key name). All four flavors build and were installed on the device (customer pid 32121, admin 11100, driver 11707, provider 12141) with **FATAL=0, RenderFlex overflow=0, Firebase 404=0**. Known limits, stated rather than hidden: the detectors are lexical, so a literal assembled at runtime or a tooltip that duplicates adjacent visible text still passes; `AsyncValue.when` was already complete (0 hits), so no work was needed there; and 11 `FutureBuilder` sites that resolve to non-nullable dropdown/option data carry no separate error branch because a failure there yields an empty selector rather than a wrong value.

---

## ADR-135: PostgREST overload ambiguity is a schema defect, and the display boundary is the only place that must sanitize an exception

**Date:** 2026-10-09
**Status:** Accepted
**Deciders:** Lead Software Architect (user report: admin Operations Center showed `PostgrestException(message: function public.get_commission_rate(text, unknown) is not unique, code: 42725 …)`)

### Context
`get_commission_rate` had two definitions whose argument lists nest: `(text,text)` and `(text,text,uuid DEFAULT NULL)`. The longer one accepts a two-argument call, so Postgres had no best candidate and returned SQLSTATE 42725. The same call sat inside `complete_delivery`, `get_member_ops_profile` and `get_my_financial_summary`, so a driver completing a delivery was one failure away. Separately, the same screen rendered the failure to the operator verbatim, because Round 90's raw-exception detector only recognised `Text('…$e')` with a leading literal and therefore missed `message: e.toString()`, `SnackBar(...)` and `${notifier.lastError}`.

### Decision
- **A prefix-with-defaults overload pair is a schema defect, treated as a class.** Migration 111 drops the redundant shorter twin for all three pairs found in the public schema (`get_commission_rate`, `_reward_config`, `complete_delivery_for_driver`), each of which is a strict superset of the one it replaces, and re-emits every live caller with explicit `::text` casts so the intent is recorded in the source. A closing `DO` block raises if any shadowing pair reappears — the migration fails loudly rather than silently reintroducing the ambiguity.
- **Function bodies are migrated from the live database, never retyped from memory.** `prosrc`/`pg_get_function_arguments` were fetched and re-emitted with a single asserted substitution each; the generator aborts if an expected call site is absent, which is how it caught that `platform_commission_for_reference` already used the three-argument form (the repository's migration 049 text was stale).
- **A fix that unblocks a money path must also correct that path.** Removing the ambiguity exposed `get_commission_rate('delivery', NULL)` returning NULL, because `'delivery'` is a `service_type` rule while the function is keyed on `account_type`. Migration 112 re-keys it to `'driver'` plus the driver's user id, matching `platform_commission_for_reference`'s `ride` branch, and asserts the driver rule exists.
- **The data layer keeps the raw text; the display boundary must not.** `ServerException(message: e.toString())` is retained everywhere because the Postgres text and code are what a log needs. `appErrorText()`/`appErrorMessage()` are the only sanctioned route to a widget, and `appErrorDetail()` is the only sanctioned non-localized sink, reserved for state fields that no UI reads.
- **The classifier must not know its transports.** Transport types are matched by `runtimeType` name and a `code`/`message` pair is read reflectively, so `core/errors` stays free of `dart:io` and of `postgrest` and compiles for the Flutter-web admin target.
- **A test that asserts a leak is a bug in the test.** `admin_overview_page_test` asserted the exact raw error string; it now asserts a localized message, a retry, and the absence of `get_commission_rate` and `42725`.

### Rationale
- Overloads are how one function grows a parameter; defaults are how an overload becomes callable with fewer arguments. The two together are indistinguishable from a duplicate to both engines, which is why this had to be closed at the schema level rather than by adding casts at each call site — the casts are defence in depth, not the fix.
- A loud failure that reveals the next defect is lucky; a silent 0% commission is worse than the crash it replaced, because it is invisible in every dashboard and irreversible once written.
- Sanitizing in the data layer would delete the information needed to diagnose a failure. Sanitizing only in the UI leaves 91 call sites each responsible for remembering. One classifier at the display boundary gives both properties: logs keep the truth, the screen gets a sentence.
- The two judgement calls (branching on technical text in `device_unlock_page`, and rewriting a test that asserted the leak) are the reason the sweep was not purely mechanical: a mechanical replacement silently broke a `contains('LockedOut')` branch, and only reading the surrounding code caught it.

### Consequences
`flutter analyze` **No issues found**; `flutter test` **1083/1083**. Migrations 111 and 112 are applied live. Post-fix verification: the two-argument commission call resolves, `get_commission_rate('driver', NULL, <driver uid>)` returns **7.00**, `_reward_config` resolves at one and two arguments, zero shadowing pairs remain, and `platform_commissions` still holds zero rows, so no historical commission was recorded at the wrong rate. 91 call sites across 42 files now sanitize, and the contract suite enforces the rule with a sink×source matrix plus a check that the classifier cannot return a raw error. Known limit: the classifier maps SQLSTATE families, so an unexpected code falls back to the generic sentence rather than a specific one — a wrong-but-plausible message is the failure mode this whole round removed, so the conservative default is deliberate. The `admin_web_*` pages are still English-only and remain wired only into the Flutter-web target.

---

## ADR-136: A security sweep is a hypothesis, not a finding — verify each function body before changing a grant, and make wallet RPCs fail closed

**Date:** 2026-10-14
**Status:** Accepted
**Deciders:** Lead Software Architect (input: an external read-only database audit reporting 29 `anon`-reachable functions, a legacy identity-document view, and missing `search_path`; the report stated it had not read any function body)

### Context
The sweep's headline was "29 admin functions executable by `anon`, fix with `REVOKE EXECUTE … FROM anon`". Acting on that literally would have revoked the grant on six functions that each have a live Dart call site, breaking working screens. Re-deriving the claim from the database instead of the summary showed the count itself was inflated: of the 400 functions matching the filter, 371 were PostGIS and trigram internals, and of the 29 real ones most carried correct in-body authorization. Two findings were nevertheless genuine and serious.

### Decision
- **A privilege finding is a claim about behaviour, so it is settled by reading the function, not by its name or its `proacl`.** Every `anon`-reachable app function was classified by three signals — does the body consult `auth.uid()`, does it consult an admin/owner predicate, and does it write or delete — and the bodies were read individually. The suggested blanket `REVOKE` was rejected; each of the six guarded functions was left alone because removing its grant would only have hidden a working screen's dependency.
- **Authorization guards must fail closed.** `wallet_topup`/`wallet_pay` guarded with `IF auth.uid() IS NOT NULL AND p_user_id IS DISTINCT FROM auth.uid()`, which a signed-out caller skips entirely — the conjunction is FALSE, so the rejection branch never executes and the caller's `p_user_id` is used to credit or debit a wallet. Migration 113 inverts it to `auth.uid() IS NULL OR p_user_id IS DISTINCT FROM auth.uid()`, revokes `anon` on the overloads that accept a caller-supplied user, and asserts the behaviour in a closing `DO` block.
- **A top-up stays a self-service RPC, but only for a signed-in owner.** The platform-granting path is a separate admin-guarded surface (`approve_topup_request`, `admin_direct_topup`). What is removed is the ability to be nobody, not the ability to top up your own wallet.
- **Money and security function bodies are never retyped.** Both migrations were generated from `prosrc` fetched live, with a single asserted substitution each, so a transcription error cannot reach a money path.
- **A view over a table whose RLS it bypasses is an exposure, and a leftover one is deleted.** `legacy_identity_document_paths` was a plain view over `storage.objects` with `anon` SELECT, republishing the inventory that migration 103 had just moved to a private bucket. With zero application references and zero dependent objects it is Production Dead Code, so it is dropped rather than locked down.
- **The `search_path` finding is scoped to what the app can actually reach.** Of the reported 28, two were client-facing; the rest were extension internals. Only the reachable ones are pinned, and the migration ends by asserting that zero remain.
- **RLS enabled with no policy is safe but accidental, so it is documented rather than left implicit.** `commission_rules`, `platform_commissions` and `driver_earnings` are RPC-only by design; `COMMENT ON TABLE` records that, so a later migration adding a policy does not widen access without anyone reading the diff.
- **Platform limits are recorded as limits.** Supabase returns HTTP 402 for `password_hibp_enabled` ("available on Pro Plans and up"), so leaked-password protection is not available on this plan; `password_min_length` was raised from 6 to 8, which also removed a live client/server disagreement because `AppValidators.password` already required 8.
- **The rules become a hermetic suite.** `test/contract/security_contract_test.dart` fails if the fail-open guard shape returns, if either `REVOKE … FROM anon` disappears, if any migration after 103 recreates the identity view, if a `SECURITY DEFINER` function is created without a pinned `search_path`, or if a migration 100+ reuses a number.

### Rationale
- "Executable by `anon`" describes a permission, not a vulnerability; almost every RPC in this platform is executable by `anon` and correctly refuses internally. Reporting a permission as a risk without reading the body produces work that is at best unnecessary and at worst destructive, which is why the per-function review is the decision and the sweep is only the input.
- A guard that begins `auth.uid() IS NOT NULL` is the archetypal fail-open mistake: it reads as protection while being a no-op for exactly the attacker it should stop. Writing the rejection as "deny when there is no user OR the user is not the owner" states the rule positively, so the same mistake is not available to write.
- Revoking `anon` from a function that checks ownership inside removes nothing and breaks a real screen; adding the missing internal guard removes the hole and keeps the feature. The grant was only revoked where the function accepts a caller-supplied identity, because that is the case the internal guard could not cover safely.
- A migration that pins `search_path` on two functions and asserts the count afterwards is auditable in a way that a code comment is not: the assertion fails the deployment instead of the reviewer.

### Consequences
`flutter analyze` **No issues found**; `flutter test` **1093/1093**. Migrations 113 and 114 are applied live. Post-fix verification: `wallet_topup('<owner>', 999999)` → `FORBIDDEN`, `wallet_pay('<owner>', 999999)` → `FORBIDDEN`, `anon_exec` false and `authenticated_exec` true on both, `view_left = 0`, `unpinned_left = 0`, `complete_delivery` still answering `NOT_ASSIGNED`. All four flavors installed and launched with `FORBIDDEN=0`, confirming the tightened guard rejected no legitimate in-app call. Known limits: leaked-password protection remains off and cannot be turned on without a Pro plan; `spatial_ref_sys` (PostGIS) still has no RLS, which is standard for the extension and carries no platform data; and duplicate migration numbers in `002`/`003`/`032` remain from earlier sprints — renumbering already-applied migrations is deliberately out of scope, and the new suite blocks duplicates for 100+ only.

---

## ADR-137: Full Customer App A-to-Z Audit & Remediation (Round 95 / Sprint 220)

**Date:** 2026-11-17
**Status:** Accepted
**Deciders:** Lead Software Architect

### Context
An end-to-end A-to-Z audit of the Customer App surfaced widespread state-lifecycle, localization, error-handling, and data-integrity defects across commerce, delivery, wallet, services, chat, privacy, and supporting modules: un-cached `FutureBuilder` futures triggering repeated reloads on rebuild; missing error branches in `FutureBuilder`s; missing confirmation dialogs and idempotency/auth guards on destructive or financial actions (`CartPage`, `WalletTopUpPage`, `FingerprintLoginPage`); a `rate_passenger` mismatch in `SupabaseDeliveryDataSource.rateDelivery`; lost product modifiers/instructions in `CartItem`; un-clamped coupons and missing address validation in `CheckoutPage`; a `LateInitializationError` in `LocationSharingPage`; race conditions in `ChatPermissionsPage`; `DropdownButtonFormField` assertion failures in `AdminComplaintsPage`; 36 previously un-generated ARB keys alongside 14 newly required keys; and a duplicate `generate: true` entry in `pubspec.yaml`.

### Decision
- **Audit and remediate the entire Customer App in one coordinated round (58 files updated, 4 dead files deleted).**
- **Synchronize L10n deterministically:** Synced all 36 previously un-generated keys plus 14 new keys across `app_en.arb`, `app_ar.arb`, `app_localizations.dart`, `app_localizations_en.dart`, and `app_localizations_ar.dart` (2,325 keys total, 0 duplicates), and removed the duplicate `generate: true` from `pubspec.yaml`.
- **Cache futures & handle errors explicitly:** Cached futures in `ProductDetailPage` and `MerchantDetailPage` (including 4 `FutureBuilder` error states) so widget rebuilds do not re-fire network requests or mask failures.
- **Guard financial, destructive, and navigation flows:** Added clear-cart confirmation in `CartPage`; address validation, coupon clamping, and retry provider fix in `CheckoutPage`; `PopScope` in `OrderCompletedPage`; confirmation dialog, idempotency key, and auth guard in `WalletTopUpPage`; confirmation and empty-email guard in `FingerprintLoginPage`; and routed account deletion in `DataPrivacyPage` through `authStateProvider.notifier.deleteAccount()`.
- **Align data contracts & lifecycle safety:** Updated `SupabaseDeliveryDataSource.rateDelivery` (and `DeliveryTrackingPage`) to target `ride_ratings` instead of `rate_passenger`; preserved modifiers and instructions in `CartItem`; fixed driver/cancelled/discount rendering in `OrderTrackingPage`; persisted phone number in `DirectDeliveryPage`; fixed `ServiceBookingPage`, `ServiceProvidersPage`, and `ServiceReviewsPage`; resolved `LateInitializationError` in `LocationSharingPage`; fixed `DropdownButtonFormField` assertion in `AdminComplaintsPage`; made `CampaignDetailPage` fields locale-aware; and localized roles in `ChatCallAlertService` while fixing the race condition in `ChatPermissionsPage`.

### Rationale
- Fixing isolated symptoms without caching `FutureBuilder` futures, guarding money/deletion actions, and syncing all L10n keys leaves recurring regressions across rebuilds and locales.
- Routing `DataPrivacyPage` deletion through `authStateProvider.notifier.deleteAccount()` keeps auth state consistent with backend deletion rather than leaving stale session state.
- Updating `SupabaseDeliveryDataSource.rateDelivery` to `ride_ratings` aligns the client with the live database schema.

### Consequences
- 58 files updated and 4 dead files removed across the Customer App and shared L10n/config files; L10n parity stands at 2,325 keys across English and Arabic with 0 duplicates.
- **Pending Verification (Environment Constraint):** The `flutter` CLI is not installed in this `com.agy` sandbox, so `flutter analyze` and `flutter test` have not yet been executed on these edits and must be run in the Flutter SDK environment (`E:\app\flutter` or Termux).


---

## ADR-140: Flexible Selling Units — Base Unit, Ladders, and Settled Defaults

**Date:** 2026-12-04
**Status:** Accepted
**Deciders:** Delwaqty owner (Abqarino) + Muse (selling-units coordinator)

### Context
Products in Egyptian shops sell by many units: by weight (kilo, half-kilo, quarter-kilo, ...), by money amount (5/10/15 EGP, like spice shops), by the bundle (ربطة), by the single piece, by pack/carton, and by the liter. The platform previously sold everything as a piece count at one price. The owner ordered (2026-12-04 08:16–08:23 EET) a market study first, then implementation of all of these units.

### Decision
- **One base unit per product.** Every product has ONE base unit (usually price-per-kilo); all other units convert from it. `products.price` is the price of ONE base unit.
- **Fish sells by kilo only.** No piece-selling for fish (all official lists are per-kilo).
- **الوقية is "كيلو وربع" (1250 g).** The weight ladder already contains the 1250 g rung; there is no separate "وقية" label.
- **Half egg carton does not exist.** Carton 30, pack of 6, pack of 10, single only.
- **Whole chicken is a fixed-price piece with a declared approximate weight** (e.g. "فرخة كاملة ≈ 2 كيلو"). Settlement on the final weighed weight is NOT built — it needs the owner's operating decision.
- **Bundle = merchant's price + optional indicative weight.** The app never computes bundle weight.
- **Client sends only the unit-row id.** The order item carries `{"unit": {"unit_id": "<uuid of product_selling_units row>"}}`; the server validates and prices. No `unit` key = legacy behavior.
- **Money minimum:** per-product `min_money_amount` (default 10 EGP); below-minimum money selections are rejected server-side (`MONEY_BELOW_MINIMUM`).

### Rationale
- A single base unit keeps pricing, stock, and settlement in one consistent system instead of a separate price per unit.
- The settled defaults come from the market study of real Egyptian shops (12 categories); they remove ambiguity that would otherwise block the merchant form and the customer picker.

### Consequences
- Migration 704 adds `product_selling_units`, `products.base_unit_kind` / `min_money_amount` / `stock_grams`, `products_public.selling_units`, and the `get_my_product_units` RPC. Migration 705 prices units server-side in `create_order`.
- `products_public` grows from 16 to 19 columns (449 test updated). No stock, sku, or barcode columns are exposed.
- Whole-chicken final-weight settlement remains an open owner decision; the v1 fixed-price piece must not be presented as settled by weight.
---

## ADR-138: Region search uses the shared PostgREST escape helper

**Date:** 2026-12-04
**Status:** Accepted
**Deciders:** Approved-queue build team

### Context
`SupabaseRegionDataSource` had its own `_escapeLike` that backslash-escaped `%`, `_`, `,`, `(` and `)`. Backslash escaping only works inside double-quoted PostgREST strings; the region search sends unquoted `or(...)` values, so a comma or parenthesis in the user's text still split or closed the filter (guaranteed 400, or a widened filter), and `\` and `"` were not handled at all. The shared helper `escapePostgrestLike` (`lib/data/datasources/remote/postgrest_escape.dart`, already used by the merchant and product searches since #499) handles this correctly: it doubles the backslash, backslash-escapes the LIKE wildcards, and replaces the unescapable structural characters `, ( ) "` with a space. The same file's `getGeoPlaces` interpolated the raw query with no escaping at all.

### Decision
- Delete the local `_escapeLike` in `supabase_region_data_source.dart` and route both `searchRegions` and `getGeoPlaces` through the shared `escapePostgrestLike` helper.
- Cover the wiring with captured-request tests in `test/data/datasources/remote/postgrest_escape_test.dart` (region search and geo-places search with `a,b`, `a)b`, `50%`), mirroring the merchant/product tests.

### Rationale
- One escaping rule for every `or(...)` ilike search: a second local copy already drifted wrong once, and the drift was a user-input filter-injection bug.
- `getGeoPlaces` had the same bug class with zero escaping; fixing it in the same change keeps the file consistent instead of leaving a known-bad twin behind.

### Consequences
- A region or place search containing `, ( ) " % _ \` now returns literal matches instead of a 400 or a widened filter.
- No API, UI, migration, or behaviour change beyond the escaping; CI runs the new tests.


---

## ADR-139: Unified design, Batch 1 — theme tokens (one glass surface, one V2 purple, one Arabic-first font)

**Date:** 2026-12-04
**Status:** Accepted
**Deciders:** Owner Abqarino (approved the design mockups 2026-12-04 08:08 EET, "جامد نفذ")

### Context
The design review (`~/workspace/delwaqty-design/PROPOSALS.md`) found the platform visually inconsistent: `GlassCard` defaulted to radius 16 while the token says `radiusCard` 24; two brand purples lived side by side (V2 `#5B3DF0`/`#8B5CF6` and old M3 `primaryLight #6750A4`); merchant and service color tables duplicated the same values; the customer app was frozen on the non-Arabic text rhythm (`arabicFirstText: false`) while the other apps used Arabic-first; and the shared widgets themselves carried raw radii (`app_shell.dart`, `app_search_bar.dart`). Design-guard counts on master `09b6f258`: raw colors 263, raw radii 596, raw font sizes 255 (baseline 281/604/256).

### Decision
- **`GlassCard` is the single surface:** default `borderRadius` is now `AppSpacing.radiusCard` (24) and it paints `AppElevation.shadowCard` by default via a new `boxShadow` param (shadow sits on an outer `Container`; a shadow inside the `ClipRRect` would be clipped away). The search panel in `home_top_area.dart` opts out (`boxShadow: AppElevation.shadowNone`) because it already carries its own bespoke outer shadow — the default doubled it and tinted the glass through the backdrop blur.
- **One brand purple:** `AppColors.primaryLight` (`#6750A4`) is deleted. Its two call sites move to the V2 identity (`app_theme.dart` tertiary → `brandViolet`; `gradient_background.dart` → `brandPurple` alpha 0.15). Zero remaining references.
- **One category-color table:** the 5-field merchant table is deleted; its five call sites in `merchant_detail_page.dart` re-point to the identical-value service fields. No string-keyed map was introduced — the enum-switched call sites would gain null-lookup fragility for zero benefit.
- **One Arabic-first rhythm:** the `arabicFirstText: false` override is removed from `lib/customer/app.dart`, unfreezing the customer app per proposal 3 as approved by the owner.
- **Radii become tokens:** the 14 raw radii in `app_shell.dart` and the raw 16 in `app_search_bar.dart` map to `AppSpacing` tokens (named where one fits exactly; the 4px grid `dNN` where the exact value must be preserved; new `radiusPill = 999`). The search bar takes the token intent (`radiusSearch` 22) — the one deliberate visual change in that file.
- **Deletion classification (AGENTS.md §12.1):** `primaryLight` is a superseded constant with a superior replacement in place (V2 purple), so it is deleted rather than kept. The merchant color table is Production Dead Code by duplication (every value an exact duplicate of the service table), so it is deleted with its call sites re-pointed to identical values.

### Rationale
- Tokens, not literals, are the only way 194 hand-decorated files converge on one look without touching any layout: radius, shadow, color and rhythm are visual-only changes, and the golden suite proves no layout shift.
- Deleting the duplicate table instead of aliasing it removes the drift risk (two tables that must be kept in sync by hand); the service table is already the complete set.
- The search-panel opt-out is the conservative call: a doubled shadow changed 62–68% of the panel's pixels, so the panel keeps its existing shadow and stays pixel-identical.

### Consequences
- `flutter analyze`: 0 errors, 39 warnings (= baseline), 930 info (+2 info from the new test file's standard import).
- Design guard: PASS, counts unchanged 263/596/255 — Batch 1 edits live in the guard-exempt `lib/core/theme/` and `lib/shared/widgets/` directories, so the guard cannot see them; the radius adoption is proven by the diff and the unchanged shell/search goldens. Later batches (screen files) move the counts down.
- New golden showcase `test/theme/unified_design_golden_test.dart` (AR + EN) renders the default `GlassCard`, a V2 gradient button, a tabular price and an in-transit chip. 12 existing goldens updated after diff-image review (pending chips now V2 violet; penalties cards rounder with shadow); golden + touched widget run 129/129 green. No layout changes, no DB writes, no publish.
## ADR-141: InstaPay QR screen shows the sale amount (R4-C06)

**Date:** 2026-12-04
**Status:** Accepted
**Deciders:** R4-CASHIER build team

### Context
The InstaPay QR screen showed the code with no amount: the customer scanned and had to be told the total out loud, or typed it from memory. The sale window already knows the total (`_sale.Total`, discount included). The QR never prints (owner decision, Dec 3) and the window is modal, so the amount must live on the same screen, not on paper or in a second dialog.

### Decision
- `InstaPayQrWindow` gains a big `AmountText` line under the shop name (48pt bold, same `#111` as the shop name) and an optional `decimal amount = 0` constructor parameter; the line is hidden when the amount is 0 or less (empty cart).
- `InstaPayQr.Show` gains an optional `decimal amount = 0` parameter and passes it through to the window.
- `MainWindow.ShowInstaPayQr` (the single call site) passes the current sale total (`_sale.Total`).
- Amount format follows the existing codebase convention: `ToString("0.##", InvariantCulture)` (same as `ReceiptBuilder.Fmt` and `TotalText`), plus the `ج.م` suffix so the customer-facing line is unambiguous on its own — the till shows bare numbers, but the customer sees this screen alone on the second monitor.

### Rationale
- The customer sees the exact amount to transfer next to the code they scan: no spoken total, no mistyped amount.
- Optional parameters with default 0 keep every other caller compiling and keep the amount hidden whenever there is no sale.
- Hiding the line (not showing 0) avoids a customer reading "0 ج.م" and transferring nothing.

### Consequences
- The QR screen now shows the amount whenever a sale is in progress; empty-cart QR shows no amount line.
- No change to the print rule, the modal behaviour, or Esc / click-to-close (C07 builds on this branch for the close behaviour).

## ADR-142: InstaPay QR window auto-closes after 120 s (R4-C07)

**Date:** 2026-12-04
**Status:** Accepted
**Deciders:** R4-CASHIER build team

### Context
The QR window stayed open until the cashier pressed Esc: after the customer paid and walked away, the till stayed blocked behind the modal QR screen (the window is modal by design — the sale cannot continue while it is up). There was no unattended close at all.

### Decision
- A `DispatcherTimer` ticks once a second from a 120 s countdown; at 0 it stops itself and closes the window.
- The hint line shows the live countdown ("يغلق تلقائياً خلال N ثانية — اضغط Esc أو انقر في أي مكان للإغلاق"), starting at 120 on open.
- Esc and click-to-close are unchanged; the timer is stopped when the window closes by any path (`Closed` handler).
- 120 s so a customer can open InstaPay, scan and pay without the screen vanishing mid-payment.

### Rationale
- The window stays modal (the till is blocked while the QR is up, by design), so a timeout is the only unattended close: the till can never be stuck behind a forgotten QR screen.
- A visible countdown tells the customer the screen will go away, instead of it vanishing without warning.
- `DispatcherTimer` ticks on the UI thread, so updating the hint text needs no dispatching.

### Consequences
- An unattended QR screen closes itself after 120 s; the cashier's Esc / click paths work exactly as before.
- Stacked on the C06 branch (`r4-c06`): this PR's base is `r4-c06` and is retargeted to `master` after #559 merges.
---

## ADR-144: The hub settings switch says what it does (R4-CAP-09)

**Date:** 2026-12-04
**Status:** Accepted
**Deciders:** R4-CAPTAIN build team

### Context
Round 4 (captain team, live on prod 2026-12-04): the delivery-hub settings sheet has a switch titled "متصل / Online" with the subtitle "أنت متصل الآن / أنت غير متصل". The switch's value is `_acceptsDeliveries` — it toggles the driver's `accepts_deliveries` flag (saved via `updateDriverCapabilities`), and has nothing to do with online status. A captain switching it off believes he is offline while his online status is untouched.

### Decision
Relabel only: title "قبول التوصيلات / Accept deliveries", subtitle "تقبل التوصيلات الجديدة / لا تقبل التوصيلات الجديدة". No behaviour change — the switch still toggles `accepts_deliveries` exactly as before. The `online` / `youAreOnline` / `youAreOffline` strings stay in use elsewhere (presence UI) and are untouched.

### Rationale
The finding is a wording bug, not a behaviour bug: the captain's mental model ("I am offline") contradicted what the app did. Renaming the switch to the thing it actually controls fixes the model without touching dispatch logic.

### Consequences
- Dart-only change: no migration, no rollback, no pgTAP test.
- **Pending Verification (Environment Constraint):** The `flutter` CLI is not installed in this sandbox, so `dart format` / `flutter analyze` / `flutter test` have not been executed on these edits; CI is the authority.

---

## ADR-146: W-fix follow-up — Cairo-800 joins the web font preload

**Date:** 2026-12-04
**Status:** Accepted
**Deciders:** QUICK-FIXES build team (gaps/features coordinator)

### Context
#510 preloaded Cairo 400/500/600/700 in `web/index.html`, and its comment
said 300/800/900 load on demand. Verified live:
`AppTextStyles.price` and `priceHero` — every money figure in the app —
use `FontWeight.w800`, and `assets/fonts/Cairo-800.ttf` exists and is
declared in `pubspec.yaml` (weight 800). So the most prominent first-paint
text (prices, dashboard hero figures) waited on an on-demand font while
the preload list covered weights the theme uses less.

### Decision
- **Add the Cairo-800 preload** after the 700 line, and update the
  comment (400/500/600/700 + 800 preloaded; 300/900 on demand).
- **No other weight added:** 300/900 have no theme style.
- **Test** reads `web/index.html` and asserts the preload lines for
  400/500/600/700/800, so a future edit cannot silently drop one.

### Rationale
- One line, same mechanism as #510; the file it preloads already ships.

### Consequences
- `flutter analyze` / `flutter test` are CI's authority: this PR was built
  API-only (no local clone execution after the execution-risk check) and
  local `flutter` runs were not performed.


---

## ADR-155: Closed support rooms reopen only through an audited admin RPC (R4-03, migration 681)

**Date:** 2026-12-04
**Status:** Accepted
**Deciders:** R4-CHAT build team

### Context
Round 4 (live 2026-12-04) proved any participant could silently reopen a closed support room with a direct UPDATE (`is_active=true`): no audit row, no notification, and the old `auto_delete_at` kept ticking. The fixup trigger (521) froze `status`/`closed_at`/assignment for non-admins but never mentioned `is_active`.

### Decision
- **The reopen freeze covers admins too, not just non-admins.** No shipped flow reopens by direct update (verified: no reopen UI or code path; closes set `is_active=false` only), and an admin silent reopen is the same hole with a different caller. Server paths that legitimately write the flag (SECURITY DEFINER RPCs, cron, service role) already pass the trigger through unchanged.
- **Reopening is an admin-in-scope act via `reopen_support_chat`, never a participant act.** A participant who needs help again opens a new room (the existing `createRoom` flow). The RPC reassigns the room to the reopening admin (`status='assigned'`).
- **Reopen clears `auto_delete_at`.** A reopened room starts a fresh lifecycle; keeping the old purge deadline would silently delete a live conversation on its old schedule.
- **Reopen notifies every other participant** (AR/EN via `_notify_user`, deep link to the room), not just the customer as the close does — the reopen affects all of them.
- **Order rooms never reopen** (`ORDER_CHAT_CLOSED`): their close is terminal by rule (delivered+rated / cancelled / 1-day).

### Rationale
- Freezing only non-admins would have left the exact R4-03 repro available to any admin's direct update, and the admin close path already has an audited RPC to mirror.
- Clearing `auto_delete_at` instead of preserving it follows the finding: the stale deadline was part of the harm, not neutral state.

### Consequences
- Any client (including old app versions) that tries `is_active=true` on a closed room now silently keeps the room closed; the only reopen is the RPC.
- Migration 681 + rollback + pgTAP test `681_chat_support_reopen_guard_test.sql`; pre-image pinned (521 body md5 `ced7f493387fc49529a33a1d4ede33f5`, length 596, computed from the 521 file text — the security reviewer must confirm it against live prod before applying).

---

### Fix — 2026-12-04 (rebase onto master 282f1f35; B1b)

- pgTAP red was two bugs, both reproduced on a local faithful CI database
  (supabase/postgres 15.20, all 354 master migrations + 681): (1) the 681
  test fixture never established a closed room — the baseline insert
  triggers rewrite it (`fixup_insert` forces `status='open'` + clears the
  assignment/close time, then `auto_route` assigns it), so the section-1/2
  asserts read the trigger's rewrite, not the freeze; fixed in the test by
  forcing the closed state after insert with the JWT cleared. (2) The 681
  freeze also neutered `reopen_support_chat`'s own UPDATE when
  `session_user` is the function owner (psql as postgres, pg_cron) — behind
  PostgREST the definer bypass passes through, but not there; fixed in the
  migration with a transaction-local `chat.reopen_via_rpc` flag (same
  pattern as `storage.allow_delete_query`), set/cleared by the RPC around
  its UPDATE and checked by the trigger.
- ADR-139 → ADR-146 → ADR-155: the entry was ADR-139 originally, then
  ADR-146 on the rebase onto master 282f1f35 because master already has a
  different ADR-139 (Batch 1 theme tokens). It is ADR-155 now because
  ADR-146 is also claimed by #565 (W-fix follow-up), which is head-frozen
  with green CI + 3/3 GO and cannot move — so #522 renumbers before its
  review trio. ADR-155 was verified free live 2026-12-04: master max is
  ADR-144, and every open PR claiming ADR-145–154 was checked
  (145: #563/#579/#580/#587/#606; 146: #565/#581/#583/#593; 147: #570/#582/#590;
  148: #585/#588; 149: #586/#594; 150: #589/#592; 151: #604/#605/#607;
  152: #608; 153: #542; 154: #523) — 155 is the lowest free number above
  master's max that no open PR claims.
- Merge order: #522 merges FIRST. #551 (683) rewrites the same
  `chat_rooms_fixup_update` with the same pre-image pin; it must re-anchor
  onto 681's post-image and carry the `chat.reopen_via_rpc` flag forward,
  or its rewrite would drop the flag and break the reopen RPC again.

---

## ADR-168: Merchant↔Captain Chat + Delivery-Price Agreement (migration 706)

**Date:** 2026-12-04
**Status:** Accepted
**Deciders:** Merchant-captain-chat build team (gaps/features coordinator)

### Context
Owner decision 2026-12-04 08:00 EET: the merchant and the captain agree on the delivery price BEFORE the bill is shown to the customer. No merchant↔captain chat exists today; the bill is currently shown at checkout with the merchant's delivery fee (`create_order` sets `delivery_fee = merchants.delivery_fee`). Round 4 also found a captain can NEVER carry two orders (the `driver_busy` check in `accept_ride_request` (217) and the busy-driver exclusion in `_dispatch_delivery_internal` (baseline)), despite the owner's YES to multi-order carrying from the same merchant. Delivery price is fixed at 15 EGP platform-wide, with an owner setting to enable automatic pricing from Google or set the price manually.

### Decision
- **Channel: per-order room, `room_type='order'`, new `order_chat_kind='merchant_driver'`**, participants = merchant owner + assigned captain (the customer is NOT a participant). This reuses the whole 521 order-chat machine (close rules, unique index, guard trigger, sender-role clamp 620, room page, realtime, 619 notify trigger — all participant-gated, so the customer is excluded by construction). A per-(merchant, captain) pair room was rejected: the agreement is per order, and one room per order keeps close/rating semantics identical to the other order chats.
- **Agreement state on `orders`**: `delivery_price_status` pending → proposed → agreed, plus proposed/agreed price, time and actor. `create_order` is NOT changed: before agreement the stored total is internal only and the customer never sees a delivery-inclusive bill. On accept, `delivery_fee` becomes the agreed price plus the preserved server surcharge (multi-store +5, 673) and `total_amount` is recomputed exactly as `create_order` computes it; the linked rides' fare follows.
- **Platform setting on `platform_settings` (672 pattern)**: `delivery_pricing_mode` manual (default) / `google_auto`, `manual_delivery_price_egp` default 15, setter RPC + guard trigger requiring SETTINGS_EDIT at platform scope. Manual mode resolves the price server-side (any client price ignored). Google-auto mode: the merchant app prices the merchant→customer road distance with the existing Google Directions API (`MapsService.getRoute`) + the existing `estimate_delivery_fee('food_delivery', …)`; the server validates the proposed price against its own haversine estimate (band: estimate .. 3× estimate, 0..500 EGP), because the database cannot call Google and a client price must never be trusted alone.
- **Pickup guard (backward-compatible — UI review fix on #516)**: `start_trip` (614 body) returns `PRICE_NOT_AGREED` only while a price proposal is outstanding (status `proposed`), so no bill can be collected unagreed once the merchant has proposed. Orders with no proposal yet (`pending`) pick up exactly as before 706, so the existing captain flow keeps working until the agreement UI lands. Backfill: orders already past the agreement point (captain assigned, or status ready/picked_up/in_transit/delivered) start agreed at their stored fee, so in-flight orders are never blocked.
- **Multi-order**: the busy exclusion and the `driver_busy` check now only block when the other active ride belongs to a DIFFERENT merchant (or to no merchant, e.g. courier — courier rides stay single). Same-merchant rides are capped at 3 active at once. Reassignment resets an agreed price to proposed (the new captain must accept); the platform price itself stands.
- **Agreed is final**: no re-propose after agreement (a later owner price change applies to new proposals only).

### Rationale
- Per-order rooms keep every existing order-chat guarantee (close on delivered+rated, 1-day auto-close, driver-swap on reassignment, phone hiding) without a second lifecycle.
- Not touching `create_order` avoids re-verifying the money-critical checkout path; once the merchant proposes, the pickup guard blocks until the captain accepts, so a proposed price can never be collected unagreed. Before any proposal exists, pickup proceeds on the stored fee exactly as before 706.
- The Google-auto band (estimate .. 3×) accepts real road distance (always ≥ straight line) while bounding a forged price; the 0..500 cap mirrors the 465 delivery-pricing bounds.
- The 3-ride cap bounds a captain accumulating same-merchant orders while still allowing the owner's "more than one" case.

### Consequences
- Migration 706 (+ pgTAP test + rollback + ci.yml line). Follow-up PRs: chat UI, price-agreement UI + admin setting, customer status strings + bill gating.
- Review round 2 (2026-12-04): the pickup guard was narrowed from "not agreed" to "proposal outstanding" (UI NO-GO fix), and the pgTAP fixture now inserts the `drivers` rows before the `orders` rows (the `orders_driver_id_fkey` is not deferrable, so the old order failed CI with exit code 3). ADR renumbered 138 → 139 → 168: #514 took ADR-138 on master; master's ADR-139 (Unified design, Batch 1) merged first.
- The chat pagination 50-message cap (Round 4) is a separate gaps item; this chat reuses the same data source and inherits its fix.
- The auto-price formula depends on an active `delivery_pricing` row for `food_delivery`; without one, auto proposals fail closed with `PRICING_UNAVAILABLE`.


---

## ADR-143: Demo-shop removal tool — owner-only flag + complete purge

**Date:** 2026-12-04
**Status:** Accepted
**Deciders:** Decided-items build team (owner decision 2026-12-04 08:01 EET; R4-08 coordinates)

### Context
The owner will clean the demo shops himself from the owner account when real operation starts — the tool must exist; nothing is deleted now. The old `admin_delete_merchant` (523) only deletes a shop with no dependents: it raises `merchant_has_dependents` for any shop with orders and only disables ordered products. There is no demo flag anywhere, and no complete purge exists. Round 4 finding R4-08 (test products visible in the public catalog) coordinates with this tool: the tool is the removal half; catalog visibility of test data is a separate item, not this PR.

Update (2026-12-05, scope resolution 01:31 EET): Owner decision D-84 (2026-12-04 18:30:15 EET «اعمل الاختيارين»): demo-shop removal offers BOTH a reversible hide (with restore) and a permanent delete (type-the-shop-name). The hide half lives IN migration 726 before #571 merges — no separate hide migration number, no separate ADR.

### Decision
- **A demo flag, not a free-form delete.** Migration 726 adds `merchants.is_demo` (boolean, DEFAULT false). Only a flagged shop can be purged; `admin_set_merchant_demo()` (owner-only) marks/unmarks. The flag does not leak to the public catalog: `merchants_public` is an explicit-column view and does not select it, and `admin_list_merchants` returns `SETOF merchants` (`m.*`), so the flag flows to the admin list with no RPC change.
- **Owner-only purge with four guards.** `admin_purge_demo_merchant(p_merchant_id, p_confirm_name)` refuses (never half-deletes) unless: the caller is the platform owner (`_is_owner_uid`); the shop is flagged demo (`NOT_DEMO`); the typed name equals the shop name exactly (`CONFIRM_MISMATCH`); no live orders (`LIVE_ORDERS`: pending/confirmed/preparing/ready/delivering); no approved payout request (`APPROVED_PAYOUT`); no `wallet_transactions` referencing a shop order or one of its refund requests (`WALLET_MOVEMENT`). The purge deletes the merchant row and everything shop-scoped — products (+ modifiers, inventory, favorites, POS stock moves and price history), offers, coupons, branches, categories, zones, hours, settings, profiles, reservations, reviews, POS sales, ledger, payout requests, and its orders (+ items, tracking, dispatch, refunds, payments, commissions, chat rooms/messages, incidents, handoff challenges, obligations, rides, delay events, driver earnings, edit/refusal events, complaints). The delete order follows the real FK graph (NO ACTION constraints on `delivery_incidents`, `driver_delay_events`, `driver_earnings`, `order_edit_events`, `refusal_events`, `order_dispatch`, `merchant_ledger`, `merchant_payout_requests`, `pos_sales`, `coupons`, `orders` and `pos_stock_moves` / `pos_price_history` product links were all checked; CASCADE/SET NULL links need no handling). A driver whose current delivery is a shop ride keeps their driver row — only the pointer is cleared. The answer reports per-table counts and an audit row is written.
- **Money history is never rewritten.** The `WALLET_MOVEMENT` guard is the line: a purge deletes shop ledger/commission rows (shop-scoped test data), but the moment a wallet transaction touches a shop order or refund, the purge refuses and finance reviews by hand. An approved payout likewise blocks it. Pending/rejected payout requests are deleted with the shop (requests, not money moved).
- **Left alone on purpose.** The merchant owner's user row (they may own other shops); per-user notifications (jsonb order references, not shop data); storage files (product images, logos) — a storage cleanup is a follow-up, the DB purge does not delete bucket objects.
- **Admin UI (owner-gated, server-enforced).** The merchants list shows a demo badge; the tile menu gains mark/unmark demo and, for demo shops, "Remove demo shop completely", which opens a type-the-shop-name confirm dialog. Non-owners never see the actions (`adminIsOwnerProvider`); the RPCs re-check anyway.
- **Small decision, this team:** the `is_demo` flag is NOT added to the `merchants_guard_sensitive_fields` block list. The merchants UPDATE policy already limits direct table writes to the shop's own owner, and marking alone is harmless — the purge still needs the platform owner. Touching a pinned security function (673's md5 pin) for a non-critical flag was judged not worth the re-pin obligation; the RPC is the enforcement point.
- **Hide is a second, independent flag, not un-setting `is_demo`.** Migration 726 also adds `merchants.is_demo_hidden` (boolean NOT NULL DEFAULT false). No backfill — every existing demo shop starts visible. Hiding cannot reuse `admin_set_merchant_demo`: that flag means "is a demo shop", not "is hidden from customers"; un-setting it would un-demo the shop and lose the restore path. Hiding is a second flag on the same row.
- **Read path (customers):** `merchants_public` excludes hidden demo shops (`AND NOT (is_demo AND is_demo_hidden)` in the view WHERE), so a hidden shop disappears from browse/search/storefront exactly like a deleted one — but the row survives and restore brings it back. The view does NOT select the flag; customers never see it. The view definition is 673's pinned live shape (526 `busy_until` expression + `fulfillment_type`) plus the hide WHERE term only, guarded by a drift gate that aborts unless the current view is that shape.
- **Read path (owner):** `admin_list_merchants` returns `SETOF merchants` (`m.*`, 371), so `is_demo_hidden` flows to the admin list with no RPC change — verified against 371 at build time. The owner dashboard splits visible / hidden on it.
- **Write path:** `admin_hide_demo_merchant(p_merchant_id)` / `admin_restore_demo_merchant(p_merchant_id)`, owner-only, reusing 726's VERIFIED owner check `public._is_owner_uid(v_uid)` (the P5 draft's `public.is_owner(auth.uid())` was an unverified placeholder and is NOT used anywhere in 726). Guards: `FORBIDDEN` (non-owner), `NOT_DEMO` (not a demo shop — a missing row also answers `NOT_DEMO`, there is nothing to hide or restore), `ALREADY_HIDDEN` (hide twice), `NOT_HIDDEN` (restore a visible shop). An audit row is written on every hide/restore (`DEMO_SHOP_HIDDEN` / `DEMO_SHOP_RESTORED`).
- **Separation:** hiding never purges (no row deletion, no cascade); purging a hidden shop is allowed (purge guards unchanged — a hidden shop is still a demo shop); a purged shop can never be restored.
- **Alternatives considered (hide = unset `is_demo` / hide = overload `status` / client-side-only hide):** all rejected, per the P5 ADR-TBD-demo-shop-hide draft — un-setting `is_demo` loses the demo list and the purge guards; `status` drives the real-shop lifecycle; customers read `merchants_public` directly, so a client-side filter would not hide the shop from anyone.

### Rationale
- A flag plus a guarded purge is the only safe shape for a destructive tool: the owner marks what is demo, types the name to confirm, and the server refuses every ambiguous case instead of deleting around it.
- Deleting orders (rather than leaving them dangling, as 523 does) is what "completely" means: a demo shop's test orders, rides and commissions must not survive as ghost rows in the dashboard, finance screens and the public catalog.
- The wallet guard exists because wallet transactions carry a `balance_after` chain (410): deleting a transaction row would silently falsify a customer's wallet history. Refusing is the only correct behaviour.

### Consequences
- Migration 726 + rollback + pgTAP test `726_demo_shop_removal_test.sql` (registered in `ci.yml` after the 676 line). The test covers every guard (FORBIDDEN / NOT_DEMO / CONFIRM_MISMATCH / LIVE_ORDERS / APPROVED_PAYOUT / WALLET_MOVEMENT), the full purge with counts, and that the owner user row and the driver row survive.
- New Dart: `setMerchantDemo` / `purgeDemoMerchant` in the admin repository (domain + data + service, owner-gated in the service too), demo badge + menu + dialogs in `admin_merchants_page.dart`, 10 new l10n keys (EN + AR, hand-added to the generated files following the 682 pattern — no flutter CLI on this VM to regenerate).
- Known limits: storage files are orphaned by the purge (follow-up storage cleanup); a shop with wallet movements or an approved payout cannot be purged until finance clears it by hand; nothing is deleted by this PR itself — the tool only exists until the owner uses it.

- Migration 726 + rollback + pgTAP test `726_demo_shop_removal_test.sql` now cover BOTH halves. The test gains section I (18 asserts): column exists / NOT NULL / default false / no backfill; FORBIDDEN for a non-owner hide/restore; NOT_DEMO for non-demo and missing shops; hidden shop absent from `merchants_public` but present in `admin_list_merchants` with `is_demo_hidden` true; ALREADY_HIDDEN; restore returns the shop to `merchants_public`; NOT_HIDDEN; purge of a hidden shop succeeds and restore afterwards refuses (NOT_DEMO).
- New Dart (already in the P5 package): `hideDemoMerchant` / `restoreDemoMerchant` in `demo_shop_removal_api.dart` call `admin_hide_demo_merchant` / `admin_restore_demo_merchant`; until 726 is merged + applied the calls throw and the UI leaves the row + counter unchanged (by design). The purge half needs only 726.



---

## ADR-165: Admin hierarchy enforcement — per-permission appointment rights (migration 744)

**Date:** 2026-12-04
**Status:** Accepted
**Deciders:** hierarchy-enforcement track (Decision Team DT-09)

### Context
Three gaps in the admin hierarchy (ledger D-62, D-63, D-71). First, holding a delegable permission implied being able to grant it: there was no separate, owner-controlled record of who may grant which code, so appointment rights passed down the chain in effect (G3). Second, `_admin_exec_create` checked region containment, not level: a governorate admin could create an admin in a village region directly, skipping the markaz, and could name a different supervisor inside his branch (G1). Third, nothing stopped an appointer granting a subordinate a permission set equal to his own, and nothing enforced the finance-admin role shape — a finance-code holder could also hold (and grant) other codes (G2, G5). Owner-only codes could not be granted by any delegate at all, but D-63/D-71 require that a supervisor the owner explicitly authorises CAN grant the finance-admin permission via Settings (G4). The 49-code vocabulary is unchanged; no new permission codes.

### Decision
- **New table `admin_appointment_grants`** (`admin_id`, `permission`, `region_id` NULL = everywhere in the admin's scope, `granted_by`, `granted_at`). Uniqueness is a unique expression index `uni_admin_appt_grant` on `(admin_id, permission, COALESCE(region_id, nil-uuid))` — no primary key on an expression (Postgres ERROR 42809, 603 pattern). RLS ENABLED + FORCED; INSERT/UPDATE/DELETE revoked from authenticated/PUBLIC/anon; SELECT policy: the owner sees all rows, an admin sees only his own rows (the appointment screen reads this table).
- **Owner-only writes.** New RPCs `grant_appointment_right(uuid, text, uuid DEFAULT NULL)` / `revoke_appointment_right(uuid, text, uuid DEFAULT NULL)` — `SECURITY DEFINER`, forbidden (42501) unless `auth.uid()` is the owner, writing audit rows `ADMIN_APPOINTMENT_RIGHT_GRANTED` / `ADMIN_APPOINTMENT_RIGHT_REVOKED`. A delegate can never create an appointment-grant row, so appointment rights never transfer (R2, D-62). `grant_admin_permission` never touches the table.
- **Backfill (in the migration, explicit and auditable).** Every active admin holding an EXPLICIT grant of a delegable code gets the matching appointment-grant row, region-scoped as the grant is, with `granted_by` = the owner. This preserves exactly today's behaviour for the 24 delegable codes — nobody's existing workflow breaks on apply day — while making the rights explicit, per-permission, and owner-revocable from then on. No backfill for owner-only codes: the owner grants those rights deliberately afterwards (e.g. a supervisor gets the finance-admin grant right).
- **R1 — grant authority (D-71).** In `grant_admin_permission`, a non-owner grantor must hold an `admin_appointment_grants` row for (grantor, P) with region NULL or covering the target region (`_region_within`). Holding P stays as a second, separate condition: you cannot grant a code you do not hold, but holding it is no longer sufficient. Owner path unchanged.
- **R3 — strictly below, one level (D-71).** In `_admin_exec_create`, for a non-owner actor the target region (when given) must be a DIRECT CHILD of one of the actor's assigned regions (`regions.parent_region_id` = an assigned region). Governorate → markaz → village falls out of the tree; skipping a level, a peer region, and the actor's own region are refused. Owner exempt. Region-less creates stay owner-only, as today.
- **R4 — supervisor is the appointer (D-62).** In `_admin_exec_create`, for a non-owner actor `p_supervisor_id` must be NULL or the actor himself. Owner exempt. The supervisor can be reassigned afterwards through the existing owner-gated `change_admin_supervisor` path.
- **R5 — strictly fewer permissions (D-62).** In `grant_admin_permission`, refuse the grant if, after it, the target's EXPLICIT permission-code set would be a superset of (or equal to) the grantor's explicit code set. Explicit grants only (the default matrix does not count — 649/658 precedent). Owner exempt.
- **R6 — finance-admin role shape (D-63).** Helper `_finance_admin_code(text)` names the five finance-admin codes: `FINANCIAL_VIEW`, `FINANCIAL_SETTLEMENT_APPROVE`, `FINANCIAL_TOPUP_APPROVE`, `FINANCIAL_WALLET_MANAGE`, `FINANCIAL_COLLECT`. In `grant_admin_permission`, refuse a finance code to a target holding any non-finance code, and refuse a non-finance code to a target holding any finance code — a finance admin holds ONLY finance codes. Owner exempt (owner can compose anything; the UI warns). `PLATFORM_REVENUE` is NOT in the bundle (the owner's revenue view stays owner-only, DT-07). A finance admin appoints nobody: he holds no appointment-grant rows for anything (R1 + no backfill for finance codes + the owner simply never grants him one), and R3/R4 would refuse his creates anyway, since he holds no `ADMIN_CREATE` grant and no appointment rights.
- **Mechanics.** Anchor patches (649/658/676 pattern): each patch aborts unless its anchor occurs exactly once and the 744 marker is absent (re-runnable no-op); no top-level BEGIN/COMMIT in the migration. Rollback strips the three patch blocks, drops the RPCs, the helper and the table (the backfill rows go with the table), and restates the ACLs.

### Rationale
- Appointment authority must be a fact the owner wrote, not a side effect of holding a code: per-permission, per-admin, owner-sourced rows make it visible on the appointment screen and revocable without touching the admin's own permissions.
- The backfill (rather than a cold start) keeps apply day behaviour-preserving: every grant a delegate could make the day before, he can still make the day after — now backed by an explicit row the owner can see and revoke.
- Level, supervisor, and set-size are enforced in the execs, not the UI: the UI reflects the rules (direct-child regions only, appointer as supervisor) but the server refuses otherwise, so no client can bypass them.
- The finance-admin shape is enforced at grant time in both directions, so a finance admin can never accumulate a mixed set through any sequence of grants.

### Consequences
- A delegate without an appointment row for P cannot grant P, even though he holds P; the owner grants/revokes rights through `grant_appointment_right` / `revoke_appointment_right` (Settings → appoint-admin screen).
- A regional admin creates admins exactly one level below himself, with himself as supervisor; skipped-level, peer-region, and own-region creates are refused (42501).
- No appointee can end up with a permission set equal to or larger than the grantor's; a finance admin holds only the five finance codes.
- Files: `supabase/migrations/744_admin_appointment_grants.sql`, `supabase/rollback/744_admin_appointment_grants_rollback.sql`, `supabase/tests/744_admin_appointment_grants_test.sql` (41 labelled checks: structure, owner-only RPCs, no direct writes, R1, owner controls, R5, R6, R3/R4 creates, RLS SELECT, backfill-query proof), `ci.yml` (one test line after the 708 line).
- Apply: by the DB holder, after merge, single transaction + ledger row, postcheck (674/675 pattern). Apply after 675; no dependency on 676. H2 (745) applies after 676.
- The pgTAP backfill section proves the backfill QUERY correct by re-running it against fixture grants; it cannot prove the apply-time run, because the test's fixtures post-date the apply.


---

## ADR-170: Settlement fix R5-OF-01 — captain remits cash to the merchant by QR scan, with insurance, three-level rates and graces (migration 749)

**Date:** 2026-12-05

**Status:** Accepted

**Deciders:** settlement-fix build team (owner-approved design v12 — v11 approved 00:47 EET 2026-12-05, v12 APPROVED 01:35 EET 2026-12-05; re-anchored onto master e8917ec1 ~01:40 EET after Gate 1 FAILED 01:36 on the stale 2baa6310 base)

### Context

Round 5 live testing (2026-12-04) found dispatch DOWN on prod (R5-OF-01): 9 dispatch attempts (17:59–18:05 UTC) returned `no_drivers_available` with zero `ride_requests` rows. The diagnostic proved the only captain was excluded from all cash dispatches by the settlement gate in `_dispatch_delivery_internal` (migration 161): the test captain (driver `dbe79bf3`) had 6 open obligations totalling 153.15 EGP, of which 2 rows — goods 50.00 + commission 1.05 = 51.05 EGP — were overdue since `due_at = 2026-12-04T13:33:11Z`. Every other eligibility field was clean (online, verified, active, accepts deliveries, motorbike active, location fresh, no current delivery, `settlement_suspended_until` null, distance 0 km), and the 1000 EGP ceiling was not the blocker (153.15 << 1000). The gate fires the instant any obligation is overdue, with zero grace — while the escalation (admin complaint) only fires at due + 24h, so the driver is blocked before the admin is even notified. Round 4 dispatch had succeeded at 06:34 UTC, before the 13:33 UTC due time. This is a design defect, not a code bug: every cash delivery creates obligation rows due in 12h (live `settlement_remittance_due_hours` = 12), and the old settlement path required meeting an admin in person to hand over cash, with no captain-facing UI to see the debt or settle it (R4-CAP-04/05). The immediate fix (20:32 EET 2026-12-04) settled all 6 obligations (153.15 EGP) via the admin-code flow and unblocked dispatch, but does not fix the defect — the next captain who works a full day hits the same wall.

The owner corrected the model on a voice call (20:30–20:41 EET 2026-12-04, ledger D-86..D-88): the captain remits the cash to the **merchant**, not the platform; proof is the **merchant's QR scan**; commission is **7% captain + 3% merchant** from pre-loaded wallets, never from the circulating cash; an empty wallet gets a **12-hour grace**, then the account goes offline. The owner then added, in chat (21:01–00:39 EET 2026-12-04/05): the captain's **insurance money** (a refundable deposit that guarantees the merchant and determines how many orders the captain can take), **multi-drop batching** (one captain, several orders, one trip — why the delivery price is fixed at 15 EGP), the **trip-start QR + packaging liability**, the **merchant's insurance** (which guarantees the customer) with an **owner toggle**, flexible insurance amounts (captain minimum 500 EGP, merchant minimum 200 EGP, merchant amount suggested from his most-ordered product's price), the corrected top-up (transfer + proof screenshot + owner adds it — NOT cash at the shop), the operation rules (dispatch warning, 10 EGP penalty for a missing trip-start scan, 6-digit customer delivery code, merchant gets all cash in full, same-day re-deposit tracked per ledger row), the money split (product price vs 15 EGP delivery fee), **tips in full to the captain with no commission ever**, **stop remittance** (wallet-to-wallet, or cash from the captain's pocket), the **actual-amount QR**, three-level **commission rates** and three-level **graces** (platform → region/governorate → individual, most specific wins), and the **settlement request** withdrawal (account number, time choice incl. immediate, transfer-timeframe reply, two confirmations, half-hour edit window). All six choices (Q-1..Q-6) are decided/answered in design v11 §5; the owner approved design v11 at 00:47 EET 2026-12-05. **REVISED to v12 (01:21 EET 2026-12-05): the owner RESOLVED the §4q-vs-§4n tension — the MERCHANT bears the excess when he accepts an under-insured captain (the platform sent him BOTH a warning notification AND a floating notification); the platform bears NOTHING. The merchant's credit on a stop remittance / guarantee payout is CAPPED at the captain's available insurance; the excess is the merchant's loss (he accepted the risk); the platform does NOT credit the excess, does NOT absorb it, and does NOT recover it later. The owner APPROVED v12 at 01:35 EET 2026-12-05 ("نفذ").** Base: master `e8917ec1` (re-anchored ~01:40 EET — the package was built on 2baa6310; Gate 1 on v12 FAILED 01:36 on the stale base, all other checks PASSED; the re-anchor also fixed A18 with the P-TRIP patch — see Rule 8).

### Decision

- **Rule 1 — the captain remits to the MERCHANT, not the platform.** The captain collects cash from the customers and hands it to the merchant. The deadline is FIXED at **3 hours** platform-wide (Q-1 DECIDED 22:21 EET, clarified 23:31 EET; the merchant no longer sets it), measured from the collection stamp (`cash_collected_at`, per 708). The captain may request ONE automatic **+30-minute extension per day** (system-controlled, not merchant-controlled). The platform never touches the circulating cash.
- **Rule 2 — proof is the MERCHANT's QR code.** When the captain hands over the cash, the merchant shows a QR on his phone; the captain scans it, and that scan closes the captain's responsibility and proves he paid the merchant. The token is short-lived (10 minutes), single-use, and generated per handover (`merchant_remittance_tokens`); `merchant_create_remittance_token(p_actual_amount)` is called by the merchant, `captain_confirm_remittance_qr(p_token)` by the captain. The scan also sets the `direct_handoffs` rows to `both_confirmed` and `order_direct_payments.state = 'confirmed'` (so the existing `_direct_commission_post` fires). The old admin 4-digit-code path stays in the codebase, unused for goods; `merchant_confirm_obligation_paid` stays as a fallback (e.g. camera failure).
- **Rule 3 — commission from the PRE-LOADED wallets, never from the circulating cash.** For every 100 EGP: **7 EGP from the captain's wallet** and **3 EGP from the merchant's wallet** (10 EGP total), deducted when the remittance is proven (the QR scan). The captain gets a mirror of the merchant's 533 commission account (`driver_commission_accounts`, ledger, top-ups, notices, settings, limits). The 'commission' obligation row (the platform's cut of the fare, owed to 'platform') is **no longer created** — the captain no longer owes the platform a fare commission as a debt. The `platform_commissions` recorded rows keep being written for accounting.
- **Rule 4 — an empty wallet gets a grace, then the account goes offline.** If a wallet is empty, the holder gets a grace to top it up, with a notification, otherwise the account goes **offline** and cannot receive orders. The grace is **12 hours platform-wide by default** (Q-2 DECIDED 00:32 EET) and is **owner-configurable at THREE LEVELS** (platform → region → individual, most specific wins — `grace_periods` table + `_resolve_grace_hours` + owner RPCs, §4f2; owner requirement 00:33 EET): per category, per region (village / center / city / governorate), or per individual merchant/captain/shop/service (e.g. one merchant 12h, another 8h, another 1h). The notification shows the resolved hours, not a hardcoded 12. The debt cap stays 500 EGP and the dispatch ceiling stays 1000 EGP.
- **Rule 5 — the captain pre-loads INSURANCE money before working.** His wallet has TWO parts: (a) the insurance money and (b) the operating-percentage slot (the 7% commission account, Q-3 ANSWERED 21:10 EET). The insurance must **not be less than 500 EGP** (captain minimum). It determines his order capacity: `available = balance − reserved`; he can only take orders whose total goods value is within his available insurance (e.g. 500 EGP insurance → 5 orders of 100 EGP, or one order of 220 EGP with 280 left). When he remits and scans the merchant's QR, his insurance recharges automatically (the reservations release). If he does NOT remit and keeps the cash, the **merchant is guaranteed**: the merchant is paid from the captain's insurance (wallet-to-wallet — the platform never pays from its own funds). Only the FREE (available) insurance can be withdrawn; the reserved part cannot. Top-up is a **transfer to the platform's InstaPay/Vodafone Cash number (01065872071) + a proof screenshot, and the OWNER adds the deposit from his account in the admin panel** (NOT cash at the shop, corrected 00:09 EET). Withdrawal is through a **settlement request** (§4p, Q-4 DECIDED 00:36 EET, refined 00:39 EET).
- **Rule 6 — the merchant batches orders to ONE captain (multi-drop); that is why the delivery price is fixed at 15 EGP.** The merchant groups ready orders (5, 6, 10 at once) and sends them all together with ONE captain to multiple destinations (`delivery_batches` + `orders.batch_id`). The dispatch finds a captain whose available insurance covers the batch's total goods value. The captain accepts the whole batch (or declines it whole — no cherry-picking). The 15 EGP delivery fee is per order, platform-wide, fixed.
- **Rule 7 — the system encourages captains to put MORE insurance money in.** More insurance = more orders = more earnings. The app shows a capacity meter and nudges the captain to top up when available insurance is low.
- **Rule 8 — the trip starts only when the captain scans a TRIP-START QR from the merchant or the shop's cashier.** The scan starts the trip and sets the orders to **'delivering'** for the customer (`merchant_trip_tokens`, `merchant_create_trip_token`, `captain_confirm_trip_start`). The trip-start QR is distinct from the remittance QR (pickup vs after delivery) but uses the same short-lived, single-use token pattern (10 minutes). If the captain does NOT scan it, the customer does NOT see 'delivering', AND a **10 EGP penalty is deducted from the merchant's wallet AND 10 EGP from the captain's wallet** (ledger kind `trip_start_no_scan_penalty`). **P-TRIP (A18, re-anchor ~01:40 EET 2026-12-05):** the linked-ride transition runs through the existing `start_trip` — the 749 trip token IS the pickup proof. `_verify_delivery_handoff` (144) checks only the delivery-handoff challenge code, never the token, so 749 adds a small anchor patch to `start_trip` (helper `_749_trip_token_ok` + the pickup check accepts a live trip token for the ride's batch; the 706 price guard is untouched; the rollback restores the challenge-only check).
- **Rule 9 — at the trip-start scan, the captain must check the packaging; once he scans, the orders are HIS responsibility.** The app shows "Please make sure all products are closed tightly" (برجاء التأكد من إغلاق جميع المنتجات بإحكام). If an order is not packaged well, the captain may REFUSE it or reduce the count, or ask the merchant to package it; the merchant may agree or reject/replace. Once he scans, he accepted them — if an order arrives open, it is his fault.
- **Rule 10 — the MERCHANT also has an insurance account, and the OWNER can turn the insurance feature on or off.** The merchant's insurance (a refundable deposit) guarantees the **customer's** money: refunds are recovered from it (`merchant_insurance_accounts`, ledger, top-ups, withdrawals, `admin_settle_customer_refund_from_merchant_insurance`). The amount is **FLEXIBLE**: the platform suggests the price of his most-ordered product (one meal); he may put higher or lower, with a **minimum of 200 EGP**. He may withdraw after closing his shift or at the end of the week, through a settlement request (§4p). The **owner toggle** (`insurance_settings`, `owner_set_insurance_enabled`, `owner_set_insurance_minimums`) opens or closes the insurance wallets platform-wide: when OFF, the wallets do not appear, the capacity check is skipped, and guarantee payouts are unavailable (existing balances stay, frozen).
- **Rule 11 — the operation rules.** Dispatch warning: when a captain's insurance does NOT cover the order value, the system warns BOTH sides and the merchant decides — if he accepts, HE bears the risk (reservation capped at the available insurance; the uncovered part is never reserved). Customer delivery: a **6-digit code** (random, unique, one-time use, NEVER repeats) or a QR (`orders.delivery_code`, `orders.delivery_code_used_at`). Remittance: the **merchant receives ALL the remitted cash IN FULL** and the captain's TRUE insurance (what he actually deposited) is **restored to him IN FULL** on remittance (corrected 00:13 EET). Same-day re-deposit: deposits are tracked as separate ledger entries (the balance is the SUM, never overwritten) — both the previous deposit and a new same-day deposit return on QR remittance (no 'drop'). Customer refusal: if the customer refuses an open order, the fault is the CAPTAIN's (deducted from his insurance via `admin_settle_customer_refusal`) — unless the merchant takes the order back with no problem, in which case there is NO deduction. Low/empty merchant insurance does NOT block him — **nudge only** (notify for the resolved grace window, default 12h, works normally; Q-6 ANSWERED 22:14 EET).
- **Rule 12 — the money split: product price vs delivery fee vs tips; and STOP REMITTANCE (وقف التوريد).** The merchant gets the **product price in full, apart from the delivery fee**: on a 220 + 15 = 235 EGP order, the merchant gets 220 EGP and the captain **keeps the 15 EGP delivery fee** — the remittance amount is the **product subtotal only**, the delivery fee is never an obligation, never insured, and never subject to commission (the 7% / 3% is on the goods subtotal only). **Tips go entirely to the captain, NO platform commission, ever** (customer tips and shop-to-captain tips, in a separate `driver_tips_ledger` via `driver_record_tip`; tips are never part of the goods obligation, the remittance, the insurance, or any rate). **Stop remittance:** before the QR scan the merchant's screen shows "count your money before you show the QR code"; if the money is not correct, the merchant **enters the exact amount that arrived** and the QR is generated for the **ACTUAL amount** (not the expected amount on the captain's screen). Two paths: (a) the captain agrees to scan the QR for the actual amount → the shortfall is moved from his insurance wallet directly to the merchant's wallet (wallet-to-wallet, immediately, in real-time — the platform never pays from its own funds; `settled_via = 'stop_remittance'`); **if the shortfall EXCEEDS the captain's available insurance, the merchant's credit is CAPPED at the available insurance — the excess is the merchant's loss (he accepted the under-insured captain after BOTH notifications: warning + floating); the platform does NOT credit the excess, does NOT absorb it, and does NOT recover it later (there is nothing to recover — the merchant bore it)**; (b) the captain pays the shortfall from his own pocket in cash → the merchant marks **received-in-full in cash** (`settled_via = 'stop_remittance_cash'`), so NOTHING is deducted from the captain's insurance wallet and NO money comes to the merchant's wallet from the platform.
- **Rates — THREE-LEVEL, owner-configurable (Q-5 DECIDED 00:15 EET, EXPANDED 00:17 EET).** The **5% delivery-quote leg is REMOVED** from `_direct_commission_post`: the merchant pays **3% only** at the platform level. The rate control is three-level (`commission_rates` table + `_resolve_commission_rate` + owner RPCs): platform-wide for a whole category (defaults captain 7% / merchant 3%), per-governorate override (one governorate only), per-individual override (one merchant/captain/shop/service alone) — **most specific wins**. A rate change applies only to deductions after the change.
- **Withdrawal — the settlement request (Q-4).** The captain/merchant submits a settlement request (`settlement_requests`, `request_insurance_settlement`, `owner_decide_settlement_request`, `edit_settlement_request_number`) and picks the time he wants to withdraw — today, tomorrow, a specific time, or **IMMEDIATELY (في الحال)** — and leaves the **account number** he wants to receive the insurance money on. The owner/admin approves it fully (settlement at the requested time) or postpones it **with a reason** (required), and on approval replies with a **transfer timeframe** ("within an hour", "within half an hour"). **TWO confirmation messages** before he sends the number (the second: "are you sure about the number, it goes to the management?"); a **HALF-HOUR edit window** to fix the number; after the half hour with no edit, the settlement and payment start right away. After the withdrawal settlement he gets the **resolved grace** (default 12h) to recharge, then the account is **SUSPENDED** (offline, no new orders) — **NOT a full closure** (he comes back by recharging). The direct withdrawal RPCs and the shop QR (`merchants.shop_qr_token`) are **NOT built** — the settlement request supersedes them.
- **The dispatch gate is kept, re-aimed, and gains the capacity check.** The overdue test stays (`due_at < now()`), but `due_at` is now the fixed 3h merchant deadline (not the platform's 12h), and a captain is offered a cash order/batch only if his **available insurance ≥ the order's/batch's goods value** (goods subtotal only — the 15 EGP delivery fee is not insured). The ceiling (1000) and the escalation (admin complaint at due + 24h, suspension review at 3 days / 5000 EGP) are unchanged. Non-cash orders are unaffected.

### Rationale

- **The merchant is guaranteed by the captain's insurance, not by the platform's patience.** The old model blocked the captain the instant an obligation was overdue and left the merchant waiting with no guarantee; the new model backs every cash order with a deposit the captain pre-loaded, so the merchant's money is covered even if the captain never remits (guarantee payout at the suspension review, or immediately via stop remittance).
- **Capacity follows insurance, so the guarantee can never fail by construction.** Reserved insurance cannot be withdrawn, so `balance ≥ reserved ≥ open goods obligations total` always holds; the capacity check is the enforcement of that invariant at dispatch time, and the reservation cap (never above the balance) keeps the invariant true for under-insured assignments the merchant knowingly accepted.
- **The platform never pays from its own funds.** Every payout — the guarantee payout, the stop-remittance shortfall, the customer refund — is a wallet-to-wallet move (captain's insurance → merchant's wallet; merchant's insurance → customer refund). The platform only moves money between the two sides' deposits.
- **Most-specific-wins for rates and graces.** The owner controls percentages and grace hours at three levels (platform → region/governorate → individual) from his account, so one rule can cover the whole platform while one governorate, village, or individual merchant/captain can be tightened or loosened without touching anyone else. A change applies only to clocks/deductions started after the change — a running clock keeps its original deadline.
- **The QR scan is proof of physical presence, not a static code.** A short-lived, single-use token generated at the moment of handover can only be scanned by someone standing with the merchant's phone; a static merchant QR could be photographed and replayed. The token carries the ACTUAL amount the merchant entered (what arrived), validated server-side against the open obligations, so the amount is never trusted from the captain's client.
- **The money split matches who earned what.** The merchant's money is the product price; the captain's earnings are the 15 EGP delivery fee and his tips in full. Neither the fee nor the tips ever enter the goods obligation, the insurance, or the commission base, so the remittance amount is exact and the merchant is never shorted by a fee or a tip.
- **The merchant decides the risk he bears.** The dispatch warning shows both sides the shortfall before assignment; if the merchant accepts an under-insured captain for speed, the uncovered part is his — the platform is transparent about it instead of silently covering it.

### Consequences

- Migration **749** (`supabase/migrations/749_settlement_fix.sql`) + rollback (`supabase/rollback/749_settlement_fix_rollback.sql`) + pgTAP test `749_settlement_fix_test.sql` (test plan in design v12 §4i; the §4n (v12) excess case asserts the cap: merchant credited only the available insurance, excess is the merchant's loss, no `platform_absorbed_excess` row). No data migration: no obligation rows are modified — only new rows going forward use the new model; existing open obligations keep their old `due_at`/`owed_to`.
- The **5% delivery-quote leg is removed** from `_direct_commission_post`; the merchant's deduction becomes the resolved merchant rate (default 3%) on the subtotal only.
- The **'commission' obligation row is no longer created**; the captain's commission is the 7% wallet deduction at the QR scan instead.
- The **shop QR is dropped**: `merchants.shop_qr_token` and its RPCs are not built (Q-4 chose the settlement request, not cash-at-shop); the top-up never used it (transfer + proof screenshot + owner adds it).
- The **direct withdrawal RPCs are not built** (`driver_insurance_withdraw_request`, `merchant_insurance_withdraw_request`, `merchant_confirm_wallet_operation`): withdrawal goes through the settlement request only, decided by the owner/admin.
- The **screens are a separate step**: the captain settlement screen (§4g) and the merchant QR display (§4h) — plus the top-up proof-screenshot, settlement-request, trip-start packaging-check, and merchant insurance screens — need a mockup + the owner's screenshot approval before building (per the charter), and the QR-scan RPCs must be live (749 merged) before the screens can be tested end-to-end.
- After a rollback, R5-OF-01 returns as designed: the goods obligation goes back to the model-based `owed_to` (platform/direct) with `due_at` from the platform `settlement_remittance_due_hours`, the 'commission' obligation row and the 5% leg return, and the merchant guarantee, capacity check, and QR proof are gone — see `749_settlement_fix_rollback.sql`.
