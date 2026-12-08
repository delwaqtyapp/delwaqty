import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/customer/pharmacy/domain/entities/pharmacy.dart';
import 'package:delwaqty/features/customer/pharmacy/presentation/widgets/pharmacy_card.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_button.dart';

Widget _app(Widget child) {
  return MaterialApp(
    locale: const Locale('ar'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );
}

void main() {
  testWidgets('a pharmacy with a number shows it and calls it', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      _app(
        PharmacyCard(
          pharmacy: const Pharmacy(
            id: 'p1',
            name: 'صيدلية النور',
            phone: '0100 123 4567',
          ),
          onCall: () => calls++,
        ),
      ),
    );
    await tester.pump();

    expect(find.text('+201001234567'), findsOneWidget);
    expect(find.text('صيدلية النور'), findsOneWidget);

    await tester.tap(find.byType(AppButton));
    await tester.pump();
    expect(calls, 1);
  });

  testWidgets('a pharmacy with no usable number cannot be called', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      _app(
        PharmacyCard(
          pharmacy: const Pharmacy(
            id: 'p2',
            name: 'صيدلية بلا رقم',
            phone: 'غير متوفر',
          ),
          onCall: () => calls++,
        ),
      ),
    );
    await tester.pump();

    final button = tester.widget<AppButton>(find.byType(AppButton));
    expect(button.onPressed, isNull);
    expect(calls, 0);
  });
}
