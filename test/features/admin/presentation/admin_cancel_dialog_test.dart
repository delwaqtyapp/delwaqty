import 'package:delwaqty/features/admin/presentation/pages/admin_orders_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pumpHost(
    WidgetTester tester,
    Locale locale,
    List<bool?> results,
  ) async {
    tester.view.physicalSize = const Size(960, 1920); // 320dp at 3x
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async => results.add(
                  await showAdminCancelOrderDialog(
                    context,
                    AppLocalizations.of(context),
                  ),
                ),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
  }

  for (final locale in [const Locale('en'), const Locale('ar')]) {
    testWidgets('cancel confirm: logo, no overflow, keep returns false '
        '(${locale.languageCode})', (tester) async {
      final results = <bool?>[];
      await pumpHost(tester, locale, results);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(AlertDialog)),
      );
      expect(find.text(l10n.adminOrderCancelConfirmTitle), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(Image),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.text(l10n.adminOrderKeepOrder));
      await tester.pumpAndSettle();
      expect(results, [false]);
    });

    testWidgets('cancel confirm: confirm returns true '
        '(${locale.languageCode})', (tester) async {
      final results = <bool?>[];
      await pumpHost(tester, locale, results);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(AlertDialog)),
      );
      await tester.tap(find.text(l10n.cancelOrder));
      await tester.pumpAndSettle();
      expect(results, [true]);
    });

    testWidgets('cancel confirm: tapping outside is not a confirm '
        '(${locale.languageCode})', (tester) async {
      final results = <bool?>[];
      await pumpHost(tester, locale, results);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(results, [false]);
    });
  }
}
