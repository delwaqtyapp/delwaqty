import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_work_requests_page.dart';
import 'package:delwaqty/features/admin/presentation/providers/work_request_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/design/premium_card.dart';
import 'package:delwaqty/shared/widgets/work_requests_pending_badge.dart';

/// The cancelled status pill inked its label with the same colour it tints at
/// 12%, and `cs.outline` on that tint measures 3.69:1 in light and 3.85:1 in
/// dark - both under the 4.5 line for text, so the word "cancelled" was the
/// least legible word on the card. The tint is the pill's identity and stays;
/// the ink moved to tokens that are strong enough on it.
///
/// This pins the ratio rather than the token name, because the point is the
/// reader's ability to read the word: any colour that clears 4.5 on the pill's
/// own tint passes, and the two that were here before do not. Both modes,
/// because the light fix alone would have left dark at 3.85.
class _Fixture {
  static final rows = <Map<String, dynamic>>[
    <String, dynamic>{
      'id': '33333333-3333-3333-3333-333333333333',
      'display_name': 'Old Request',
      'account_type': 'provider',
      'service': 'ac_maintenance',
      'status': 'cancelled',
      'created_at': '2026-11-28T10:00:00Z',
    },
  ];
}

double _linear(double v) =>
    v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();

double _luminance(Color c) =>
    0.2126 * _linear(c.r) + 0.7152 * _linear(c.g) + 0.0722 * _linear(c.b);

double contrastRatio(Color a, Color b) {
  final la = _luminance(a);
  final lb = _luminance(b);
  return la > lb ? (la + 0.05) / (lb + 0.05) : (lb + 0.05) / (la + 0.05);
}

Future<void> _pump(WidgetTester tester, {required bool dark}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        adminIsOwnerProvider.overrideWith((ref) async => true),
        workRequestsProvider.overrideWith((ref, status) async => _Fixture.rows),
        workRequestDetailProvider.overrideWith((ref, id) async => null),
        pendingWorkRequestCountsProvider.overrideWith(
          (ref) => Stream.value(const <String, int>{}),
        ),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: dark
            ? AppTheme.darkTheme(fontFamily: 'Cairo')
            : AppTheme.lightTheme(fontFamily: 'Cairo'),
        home: const AdminWorkRequestsPage(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  for (final dark in [false, true]) {
    testWidgets('the cancelled pill reads at AA on its own tint, dark=$dark', (
      tester,
    ) async {
      await _pump(tester, dark: dark);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(AdminWorkRequestsPage)),
      );
      // The pill, not the filter chips: the chips are outside the card.
      final label = find.descendant(
        of: find.byType(PremiumCard),
        matching: find.text(l10n.cancelled),
      );
      expect(label, findsOneWidget, reason: 'the cancelled status pill');

      final ink = tester.widget<Text>(label).style?.color;
      expect(ink, isNotNull, reason: 'the pill must state its ink explicitly');

      Color? tint;
      for (final element
          in find
              .ancestor(of: label, matching: find.byType(Container))
              .evaluate()) {
        final decoration = (element.widget as Container).decoration;
        if (decoration is BoxDecoration && decoration.color != null) {
          tint = decoration.color;
          break;
        }
      }
      expect(tint, isNotNull, reason: 'the pill tints its own background');

      final theme = Theme.of(
        tester.element(find.byType(AdminWorkRequestsPage)),
      );
      final backdrop = theme.cardTheme.color ?? theme.colorScheme.surface;
      final painted = Color.alphaBlend(tint!, backdrop);
      final ratio = contrastRatio(ink!, painted);

      expect(
        ratio,
        greaterThanOrEqualTo(4.5),
        reason:
            'the cancelled label measures ${ratio.toStringAsFixed(3)}:1 on '
            'its own tint in ${dark ? 'dark' : 'light'} - AA for text is 4.5',
      );
      expect(tester.takeException(), isNull);
    });
  }
}
