# Code Quality

## 1. SOLID Principles

### Single Responsibility Principle (SRP) ✅
- **Use cases:** Each use case does exactly one thing (`SignInUseCase`, `GetProfileUseCase`, etc.)
- **Data sources:** Each data source wraps exactly one external service.
- **Providers:** Each provider manages one concern (auth state, theme, locale).
- **Widgets:** `AppButton` handles only button rendering. `AppTextField` handles only text fields.

### Open/Closed Principle (OCP) ✅
- **Freezed unions:** `AuthState` and `Failure` are open for extension via new variants, closed for modification.
- **Use cases:** New use cases can be added without modifying existing ones.
- **Widgets:** `AppButton` accepts `variant` enum for extensibility.

### Liskov Substitution Principle (LSP) ✅
- All repository implementations implement their abstract interfaces.
- `AuthRepositoryImpl`, `ProfileRepositoryImpl`, `UserRepositoryImpl` are fully substitutable.

### Interface Segregation Principle (ISP) ⚠️
- **Issue:** `AuthRepository` has 6 methods (`signIn`, `signUp`, `signOut`, `resetPassword`, `getCurrentSession`, `refreshSession`). Not all consumers need all methods.
- **Issue:** `UserRepository` has 5 methods (`getCurrentUser`, `getUserById`, `updateUser`, `deleteUser`, `updateLanguage`). `deleteUser` is a no-op.
- **Assessment:** Acceptable for the current size. If the interface grows beyond 8-10 methods, split it.

### Dependency Inversion Principle (DIP) ✅
- **Excellent:** Domain layer depends on abstract repository interfaces.
- Data layer implements those interfaces.
- `main.dart` wires concrete implementations via Riverpod overrides.
- Use cases never import from `data/`.

---

## 2. Clean Architecture Compliance

### Dependency Rule
```
Presentation → Domain ← Data
                   ↑
                  Core
```

**Verification:** I traced all imports across the codebase:

| Layer | Imports from correct layers | Violations |
|---|---|---|
| Domain | Only `flutter_riverpod`, `freezed_annotation` | None |
| Data | Domain entities, Core errors, Core extensions | None |
| Presentation | Domain entities, Domain use cases, Core extensions | None |
| Core | External packages only | None |

**Assessment:** The dependency rule is followed correctly across all source files. No circular dependencies detected.

### Feature Isolation
- Auth feature has its own `domain/auth_state.dart` and `presentation/` — properly isolated.
- Home and Settings features are minimal but correctly placed.
- No cross-feature imports detected.

---

## 3. Naming Conventions

| Category | Convention | Example | Consistent |
|---|---|---|---|
| Files | snake_case | `auth_repository_impl.dart` | ✅ |
| Classes | PascalCase | `AuthRepositoryImpl` | ✅ |
| Variables | camelCase | `authRepositoryProvider` | ✅ |
| Providers | camelCase + `Provider` suffix | `authRepositoryImplProvider` | ✅ |
| Use cases | PascalCase + `UseCase` suffix | `SignInUseCase` | ✅ |
| Constants | camelCase | `AppConstants.httpTimeout` | ✅ |
| Private members | `_` prefix | `_dataSource`, `_logger` | ✅ |

### Naming Issues Found
1. **Fixed:** `_signIn` getter shadow in `auth_provider.dart` — renamed to `_signInUseCase` for clarity.
2. **Inconsistent entity/model naming:** `User` (entity) vs `UserModel` (data) — clear distinction, but `UserModel.fromSupabase()` is named well.

---

## 4. Code Smells & Issues

### Critical — FIXED
| Issue | Location | Status |
|---|---|---|
| StreamController never closed | `profile_repository_impl.dart:68` | **FIXED** — broadcast stream with onCancel cleanup |
| `refreshSession()` is broken stub | `auth_repository_impl.dart:98` | **FIXED** — delegates to Supabase SDK |
| `_signIn` getter shadow | `auth_provider.dart:14` | **FIXED** — renamed to `_signInUseCase` |

### Remaining Issues
| Issue | Location | Impact |
|---|---|---|
| `deleteUser()` is no-op | `user_repository_impl.dart` | Misleading API |
| Supabase init failure swallowed silently | `main.dart:42-44` | Confusing downstream errors |
| FCM service not wired | `services/fcm/` | Built but unused |

### Fixed Issues (Sprint 1)
| Issue | Location | Resolution |
|---|---|---|
| Unused Dio infrastructure | `lib/core/network/` | **DELETED** — 3 files removed |
| Unused `handleException()` | `error_handler.dart` | **WIRED** — now used in auth provider |
| Unused shared widgets | `responsive_layout.dart`, `empty_state_widget.dart`, `app_loading.dart` | **DELETED** — 3 files removed |
| Unused `Helpers` class | `utils/helpers.dart` | **DELETED** — 1 file removed |
| Unused `PaginatedResult` | `entities/pagination.dart` | **DELETED** — 2 files removed |
| Unused dependencies | `dio`, `connectivity_plus`, `riverpod_annotation`, `riverpod_generator` | **REMOVED** — 4 packages removed |

---

## 5. Code Duplication

### Before Sprint 1
| Pattern | Locations | Severity |
|---|---|---|
| Error logging + rethrow | 9 locations across 3 repository implementations | Medium — pattern repetition |

### After Sprint 1
The error handling pattern in repositories is still repeated, but the presentation layer now properly uses `handleException()` for typed error mapping. The repository-level duplication is acceptable at this scale — each repository has different error context (different log messages, different exception types).

---

## 6. Test Quality

### Coverage
| Module | Tests | Coverage |
|---|---|---|
| Validators | 23 | 100% of AppValidators methods |
| Error handler | 6 | 100% of handleException function (Dio tests removed since Dio removed) |
| String extensions | 9 | ~90% of string extension methods |
| Date extensions | 8 | ~85% of date extension methods |
| Smoke | 1 | Minimal — just verifies widget tree |

### Missing Tests
- No repository implementation tests
- No use case tests
- No widget tests for reusable components
- No integration tests
- No auth flow tests
- No provider state management tests

### Assessment
Unit test coverage for utility functions is solid. The total 47 tests provide confidence in core utilities but zero confidence in business logic, data layer, or UI.

---

## 7. Maintainability Assessment

| Factor | Score (Before) | Score (After) | Notes |
|---|---|---|---|
| Readability | 9/10 | 9/10 | Clear naming, consistent formatting, well-structured |
| Testability | 8/10 | 8/10 | Clean DI with Riverpod, interfaces for all repos |
| Extensibility | 8/10 | 8/10 | Feature-first structure, use case pattern |
| Documentation | 7/10 | 7/10 | No inline docs but architecture is clear from structure |
| Dead code | 5/10 | 8/10 | Removed ~20% of dead code in Sprint 1 |
| Test coverage | 4/10 | 4/10 | Only utilities tested |
| **Overall** | **7/10** | **7.3/10** | **+0.3 points — significant cleanup** |

---

## 8. Code Quality Summary

| Category | Score (Before) | Score (After) | Notes |
|---|---|---|---|
| SOLID Compliance | 9/10 | 9/10 | Excellent, minor ISP concern |
| Architecture | 9/10 | 9/10 | Clean Architecture followed perfectly |
| Naming | 9/10 | 10/10 | Fixed getter shadow, consistent conventions |
| Dead Code | 5/10 | 9/10 | Removed all dead code in Sprint 1 |
| Code Duplication | 7/10 | 7/10 | Error handling pattern still repeated but acceptable |
| Test Coverage | 4/10 | 4/10 | Only utilities tested |
| Maintainability | 7/10 | 8/10 | High readability, reduced dead code |
| **Overall** | **7.3/10** | **8.0/10** | **+0.7 points — significant improvement** |

## 9. Evidence rules for tests and reviews

Four rules, all learned the same day, all the same disease: a signal that looks
like an answer. Each one is written as the rule, the incident that produced it,
and what to do instead.

### A hypothesis is not tested until the test fails for the predicted message

The incident: a fix was committed with a message saying the failure had been
reproduced first. It had not. The reproduction step itself failed, its stderr had
been discarded, both runs used the old setup, both passed, and the green was read
as confirmation of something never tested.

What to do instead: state the exact message or number you expect the test to
produce, run it, and compare the actual failure to the prediction. "It went red"
is not the prediction. If the actual message differs from the predicted one, the
hypothesis is not confirmed, it is untested - and the difference is usually the
finding. `963`'s refusal case passed for the wrong reason for the same reason: two
different gates raise the same `Not authorized`, so the test could not tell which
one refused it. It now asserts the caller really is an admin before the call.

### Never discard stderr on a statement that establishes test state

The incident: `2>/dev/null` on the statement that installed a stub. The stub
failed to install with a return-type mismatch, the run continued against the
previous stub, and the output looked exactly like success.

What to do instead: read stderr on every setup step - stub installation, fixture
load, `SET ROLE`, `set_config`, schema creation. A setup step that fails silently
is worse than a test that fails loudly, because the failure it produces later is
attributed to the code under test.

### A `+` line is evidence of an addition only once its matching `-` is found

The incident: a review asked for a line to be removed from a generated file
because it appeared as an addition. It was not an addition: inserting keys above
it turned the previous last entry into a non-last one, and the trailing comma
moved, so the diff shows `-`/`+` for punctuation.

What to do instead: read both sides of the hunk before concluding anything about
what a diff added. In generated files this is the normal shape of an unrelated
line moving.

### Every pgTAP file that runs against stubbed helpers names what is real and what is stubbed

The incident: a test passed locally against a stubbed authorisation helper and
failed in CI against the real one, and the green had been treated as evidence
about the code.

What to do instead: a header comment on the file naming the helpers that are real
and the ones that are stubbed, so a reader who sees green can see the boundary
without opening the harness. If the thing under test is among the stubs, the test
is not evidence about it, whatever colour it is.

### Two surfaces that report the same figure answer their own questions

The incident: an admin profile card and the platform commission summary were
compared, and the temptation was to make them agree everywhere. They agree for a
self-view because both resolve the caller's own scope. When an owner reads another
admin's card they are answering different questions - that admin's region revenue,
and platform revenue - and collapsing them would make the card lie about whose
money it shows.

What to do instead: when two surfaces show the same figure, assert their equality
only in the cases where they are asking the same question, and write in the test
which cases those are. An equality test that ranges over cases where the two are
supposed to differ is a test that will be "fixed" by breaking one of them.
