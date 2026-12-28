import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/shared/widgets/app_empty_state.dart';
import 'package:delwaqty/shared/widgets/empty_state.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';

import '../../helpers/golden_harness.dart';

void main() {
  setUpAll(() async {
    await loadGoldenFonts(cairoWeights: const [400, 700], materialIcons: true);
  });

  group('EmptyState', () {
    testWidgets('art is opt-in and replaces the icon in the same slot', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: EmptyState(
              title: 'a',
              message: 'b',
              icon: Icons.receipt_long,
              art: GenieKind.scooter,
            ),
          ),
        ),
      );
      expect(find.byType(GenieArt), findsOneWidget);
      expect(find.byIcon(Icons.receipt_long), findsNothing);
    });

    testWidgets('no-art state uses the icon-disc size', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppEmptyState(
              title: 'No expenses',
              message: 'Start tracking your spending',
              icon: Icons.receipt_long,
            ),
          ),
        ),
      );

      final icon = find.byIcon(Icons.receipt_long);
      final disc = find.ancestor(
        of: icon,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Container &&
              widget.decoration is BoxDecoration &&
              (widget.decoration! as BoxDecoration).shape == BoxShape.circle,
        ),
      );
      expect(disc, findsOneWidget);
      expect(tester.getSize(disc), const Size(64, 64));
      expect(tester.widget<Icon>(icon).size, 32);
    });

    testWidgets('displays title and message', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: EmptyState(
              title: 'No expenses',
              message: 'Start tracking your spending',
              icon: Icons.receipt_long,
            ),
          ),
        ),
      );

      expect(find.text('No expenses'), findsOneWidget);
      expect(find.text('Start tracking your spending'), findsOneWidget);
      expect(find.byIcon(Icons.receipt_long), findsOneWidget);
      expect(find.byType(GenieArt), findsNothing);
    });

    testWidgets('default disc dark golden uses foreground icon', (
      tester,
    ) async {
      setGoldenViewport(tester, size: const Size(320, 480));
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.darkTheme(fontFamily: 'Cairo'),
          home: const RepaintBoundary(
            key: ValueKey('capture'),
            child: Scaffold(
              body: AppEmptyState(
                title: 'No expenses',
                message: 'Start tracking your spending',
                icon: Icons.receipt_long,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final icon = tester.widget<Icon>(find.byIcon(Icons.receipt_long));
      expect(icon.color, AppColors.brandVioletForeground);
      await expectGoldenMatches(
        tester,
        find.byKey(const ValueKey('capture')),
        'goldens/app_empty_state_default_dark.png',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('displays action button', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EmptyState(
              title: 'No data',
              message: 'Add some items',
              icon: Icons.inbox,
              actionLabel: 'Add Item',
              onAction: () => tapped = true,
            ),
          ),
        ),
      );

      expect(find.text('Add Item'), findsOneWidget);
      await tester.tap(find.text('Add Item'));
      expect(tapped, true);
    });
  });
}
