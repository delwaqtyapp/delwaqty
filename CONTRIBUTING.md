# Contributing to Delwaqty

## Branch Naming

Use descriptive names with prefixes:

| Prefix | Usage |
|--------|-------|
| `feature/` | New features |
| `fix/` | Bug fixes |
| `refactor/` | Code refactoring |
| `docs/` | Documentation |
| `test/` | Test additions |
| `chore/` | Maintenance |

Examples:
- `feature/expense-export`
- `fix/login-redirect`
- `docs/api-setup`

## Commit Messages

Follow sprint-based format:

```
sprint N: <description>
```

- Use imperative mood ("add" not "added")
- Keep description under 72 characters
- Reference issues: `sprint 5: add login (#42)`

## Pull Request Process

1. **Create branch** from `master`:
   ```
   git checkout -b feature/my-feature master
   ```

2. **Make changes** and run tests:
   ```
   flutter test
   flutter analyze
   ```

3. **Commit** with standard message:
   ```
   sprint N: <description>
   ```

4. **Push** and open PR:
   ```
   git push -u origin feature/my-feature
   ```

5. **Fill PR template** completely

6. **Wait for CI** to pass (analyze + test)

7. **Request review** from maintainer

8. **Merge** after approval

## Code Standards

- Follow `analysis_options.yaml` rules
- No `// ignore:` comments without justification
- Max line length: 120 characters
- Document public APIs

### Riverpod 3.x (this repo is on flutter_riverpod 3.4.3)

- `StateNotifier` is legacy in 3.x and is no longer exported from
  `package:flutter_riverpod/flutter_riverpod.dart`. Use `Notifier` +
  `NotifierProvider` for mutable state. If a legacy notifier is genuinely
  needed, import `package:flutter_riverpod/legacy.dart` on purpose.
- `AsyncValue.valueOrNull` does not exist any more. Use `asData?.value`, or
  `.value` which is nullable.
- The `Override` type lives in `package:flutter_riverpod/misc.dart`; a test that
  passes `List<Override>` to `ProviderScope` needs that import.

### Widget tests

- Scroll before you assert. A widget below the fold is not built, so
  `find.text(...)` fails on a button that exists and works. `tester.drag` the
  scrollable, `pumpAndSettle`, then assert - an action an admin cannot reach is
  the same as a missing action.
- Always cover the failure path. A screen that renders nothing when its RPC
  fails is the failure that actually reaches users, so assert the visible error
  and the retry control, not just the happy path.

## Environment Setup

```bash
cp .env.example .env
# Fill in credentials
flutter pub get
flutter run
```

## Reporting Issues

Use GitHub Issues with:
- Clear title
- Steps to reproduce
- Expected vs actual behavior
- Screenshots if applicable
