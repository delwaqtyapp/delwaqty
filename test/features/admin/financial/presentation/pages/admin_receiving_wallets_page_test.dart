import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/financial/presentation/pages/admin_receiving_wallets_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../../helpers/golden_harness.dart';

PlatformReceivingAccountDraft? _captured;

Widget _buildHost({Locale locale = const Locale('ar')}) {
  return MaterialApp(
    theme: AppTheme.lightTheme(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () async {
              _captured = await PlatformReceivingAccountSheet.show(context);
            },
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
}

Future<void> _openSheet(
  WidgetTester tester, {
  Locale locale = const Locale('ar'),
}) async {
  await tester.pumpWidget(_buildHost(locale: locale));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await loadGoldenFonts(cairoWeights: const [400, 700], materialIcons: true);
  });

  setUp(() {
    _captured = null;
  });

  testWidgets('platform sheet shows Arabic methods and field hints', (
    tester,
  ) async {
    await _openSheet(tester);

    // The closed dropdown shows only the selected method; open it to see
    // both methods, then re-select InstaPay to close it again.
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    expect(find.text('انستا باي'), findsWidgets);
    expect(find.text('فودافون كاش'), findsOneWidget);
    await tester.tap(find.text('انستا باي').last);
    await tester.pumpAndSettle();

    expect(find.text('مثال: انستا باي'), findsOneWidget);
    expect(find.text('مثال: 01xxxxxxxxx'), findsOneWidget);
    expect(find.text('رقم الحساب'), findsOneWidget);
    expect(find.text('رقم المحفظة'), findsNothing);
  });

  testWidgets('switching to Vodafone Cash shows the wallet field instead', (
    tester,
  ) async {
    await _openSheet(tester);

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('فودافون كاش').last);
    await tester.pumpAndSettle();

    expect(find.text('رقم المحفظة'), findsOneWidget);
    expect(find.text('رقم الحساب'), findsNothing);
  });

  testWidgets('save without a display name shows a message and stays open', (
    tester,
  ) async {
    await _openSheet(tester);

    await tester.tap(find.text('إضافة'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('الاسم المعروض مطلوب'), findsOneWidget);
    expect(_captured, isNull);
    expect(find.text('إضافة حساب استلام للمنصة'), findsOneWidget);
  });

  testWidgets('InstaPay without an account number shows a message', (
    tester,
  ) async {
    await _openSheet(tester);

    await tester.enterText(find.byType(TextField).at(0), 'انستا باي');
    await tester.tap(find.text('إضافة'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('اكتب الرقم اللي هيستقبل عليه'), findsOneWidget);
    expect(_captured, isNull);
  });

  testWidgets('save returns the entered values', (tester) async {
    await _openSheet(tester);

    await tester.enterText(find.byType(TextField).at(0), 'انستا باي');
    await tester.enterText(find.byType(TextField).at(2), '01000000000');
    await tester.tap(find.text('إضافة'));
    await tester.pumpAndSettle();

    expect(_captured, isNotNull);
    expect(_captured?.methodType, 'instapay');
    expect(_captured?.displayName, 'انستا باي');
    expect(_captured?.accountNumber, '01000000000');
    expect(_captured?.walletNumber, '');
  });

  testWidgets('platform sheet golden (Arabic)', (tester) async {
    setGoldenViewport(tester, size: const Size(390, 844));
    await _openSheet(tester);

    await expectLater(
      find.byType(PlatformReceivingAccountSheet),
      matchesGoldenFile('goldens/admin_receiving_wallets_add_platform_ar.png'),
    );
  });
}
