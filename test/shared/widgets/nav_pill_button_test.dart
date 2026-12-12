import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/shared/widgets/nav_pill_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Color?> _labelColor(
  WidgetTester tester,
  ThemeData theme, {
  required bool selected,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: Scaffold(
        body: Builder(
          builder: (context) => NavPillButton(
            label: 'Plumbing',
            isSelected: selected,
            onTap: () {},
            colorScheme: Theme.of(context).colorScheme,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return tester.widget<Text>(find.text('Plumbing')).style?.color;
}

void main() {
  testWidgets('selected pill uses onPrimaryContainer in dark mode', (
    tester,
  ) async {
    final theme = AppTheme.darkTheme();
    final color = await _labelColor(tester, theme, selected: true);
    expect(color, theme.colorScheme.onPrimaryContainer);
    expect(color, isNot(theme.colorScheme.primary));
  });

  testWidgets('selected pill keeps primary in light mode', (tester) async {
    final theme = AppTheme.lightTheme();
    final color = await _labelColor(tester, theme, selected: true);
    expect(color, theme.colorScheme.primary);
  });

  testWidgets('vertical pill puts the label under the icon', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => NavPillButton(
              label: 'الرئيسية',
              icon: Icons.home_rounded,
              isSelected: true,
              labelVisible: true,
              vertical: true,
              onTap: () {},
              colorScheme: Theme.of(context).colorScheme,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final icon = tester.getRect(find.byIcon(Icons.home_rounded));
    final label = tester.getRect(find.text('الرئيسية'));
    expect(label.top, greaterThanOrEqualTo(icon.bottom - 1));
  });

  testWidgets('unselected pill stays onSurfaceVariant in both modes', (
    tester,
  ) async {
    for (final theme in [AppTheme.lightTheme(), AppTheme.darkTheme()]) {
      final color = await _labelColor(tester, theme, selected: false);
      expect(color, theme.colorScheme.onSurfaceVariant);
    }
  });
}
