import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/theme/app_theme.dart';

/// #1764: a disabled button's label must take the disabled token, not the
/// enabled violet.
///
/// `AppTheme._buildTheme` passes `foregroundColor:
/// colorScheme.primaryForeground` to the elevated/outlined/text
/// `styleFrom` calls and sets no `disabledForegroundColor`. Whether that
/// leaves a disabled label violet is a question about how `styleFrom`
/// resolves the disabled state, so this test reads the disabled label
/// colour off the rendered label — the ambient `DefaultTextStyle` the
/// button's `Material` provides carries the resolved foreground colour —
/// and compares it with the disabled token (`onSurface` at 38%, the
/// framework's own disabled foreground), for all three button types in
/// both themes. It asserts the token instead of printing a colour, so it
/// keeps guarding the behaviour after any fix.
///
/// Measured 2026-12-11 on CI (Flutter 3.50.1): the disabled label is the
/// framework default (`onSurface` at 38%), not the enabled violet — the
/// theme style's foreground resolves to null for the disabled state and
/// falls through to the button default. So no `disabledForegroundColor`
/// fix is owed; this test stays as the guard that it stays that way.
void main() {
  group('disabled button label colour (#1764)', () {
    final themes = <String, ThemeData>{
      'light': AppTheme.lightTheme(),
      'dark': AppTheme.darkTheme(),
    };
    final builders = <String, Widget Function(Widget)>{
      'ElevatedButton': (child) =>
          ElevatedButton(onPressed: null, child: child),
      'OutlinedButton': (child) =>
          OutlinedButton(onPressed: null, child: child),
      'TextButton': (child) => TextButton(onPressed: null, child: child),
    };

    for (final themeEntry in themes.entries) {
      for (final buttonEntry in builders.entries) {
        testWidgets('${buttonEntry.key} disabled label is the disabled token '
            '(${themeEntry.key})', (tester) async {
          final theme = themeEntry.value;
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: Center(child: buttonEntry.value(const Text('Disabled'))),
              ),
            ),
          );

          final labelColor = DefaultTextStyle.of(
            tester.element(find.text('Disabled')),
          ).style.color;
          final expectedDisabled = theme.colorScheme.onSurface.withValues(
            alpha: 0.38,
          );
          // The framework's disabled foreground is `onSurface` with
          // `withOpacity(0.38)`, whose alpha rounds to 8-bit 97 (0.3804),
          // while `withValues(alpha: 0.38)` keeps the exact double 0.3800.
          // Same rendered colour, different float representation, so exact
          // `Color` equality fails on the alpha alone. Assert what was
          // measured instead: the RGB equals `onSurface` exactly, and the
          // alpha is within one 8-bit step of 0.38. One step is the
          // engine's resolution, not a loosening of the test.
          // (`.a` is the 0.0-1.0 float alpha; `.alpha` is the 0-255 int,
          // so `closeTo(0.38, 1/255)` needs `.a`.)
          expect(labelColor?.red, expectedDisabled.red);
          expect(labelColor?.green, expectedDisabled.green);
          expect(labelColor?.blue, expectedDisabled.blue);
          expect(labelColor?.a, closeTo(0.38, 1 / 255));
        });
      }
    }
  });
}
