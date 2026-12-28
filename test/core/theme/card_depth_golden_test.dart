import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/theme/app_theme.dart';

import '../../helpers/golden_harness.dart';

Widget _cardSurface({required bool dark}) {
  final theme = dark ? AppTheme.darkTheme() : AppTheme.lightTheme();
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: theme,
    home: RepaintBoundary(
      key: const ValueKey('capture'),
      child: Scaffold(
        body: Center(
          child: SizedBox(
            width: 280,
            height: 120,
            child: Card(
              child: Center(
                child: Text('Card surface', style: theme.textTheme.titleMedium),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(() => loadGoldenFonts(cairoWeights: const [400]));

  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';
    testWidgets('card uses a raised surface in $mode theme', (tester) async {
      setGoldenViewport(tester, size: const Size(360, 240));
      final theme = dark ? AppTheme.darkTheme() : AppTheme.lightTheme();
      await tester.pumpWidget(_cardSurface(dark: dark));
      await tester.pumpAndSettle();

      expect(theme.cardTheme.color, theme.colorScheme.surfaceContainerLowest);
      expect(
        theme.cardTheme.color,
        dark ? const Color(0xFF2A2830) : const Color(0xFFFAF8FF),
      );
      await expectGoldenMatches(
        tester,
        find.byKey(const ValueKey('capture')),
        'goldens/card_surface_$mode.png',
      );
    });
  }
}
