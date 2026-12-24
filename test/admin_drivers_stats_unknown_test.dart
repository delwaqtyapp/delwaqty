import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_drivers_page.dart';
import 'package:delwaqty/services/admin/admin_providers.dart';

/// A failed load is not a fleet of zero drivers.
///
/// The failure this guards: the stat cards printed 0 while the page below them
/// said the load failed, so an admin read "no drivers" where the truth was
/// "we could not ask".
void main() {
  Future<void> pump(WidgetTester tester, List<Override> overrides) async {
    tester.view.physicalSize = const Size(430, 950);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, __) => null,
        overrides: overrides,
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: ThemeData(fontFamilyFallback: const ['NotoArabic']),
          home: const AdminDriversPage(),
        ),
      ),
    );
    // Never pumpAndSettle on a page with an indeterminate loader: it spins
    // forever and the test fails on a timeout rather than on its assertion.
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('a failed load leaves the counts blank, not zero', (
    tester,
  ) async {
    await pump(tester, [
      allDriversProvider.overrideWith(
        (ref, q) async => throw Exception('down'),
      ),
    ]);

    expect(
      find.text('0'),
      findsNothing,
      reason: 'zero would claim there are no drivers',
    );
    expect(
      find.text('--'),
      findsNothing,
      reason: 'the rating dash belongs to a loaded page with no ratings',
    );
    final dimmed = tester.widgetList<Opacity>(find.byType(Opacity));
    expect(
      dimmed.any((o) => o.opacity == 0.45),
      isTrue,
      reason: 'the cards must read as unavailable, not as loading',
    );
  });
}
