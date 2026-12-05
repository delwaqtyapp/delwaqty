import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/merchant_card.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// P5 (§3.4): the customer-facing discount badge — the same % the bill
/// applies, read from [Merchant.discountPercent]. No % set (or 0) means
/// no badge and no banner claim.
Widget wrapInApp(Widget child) => MaterialApp(
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  supportedLocales: const [Locale('ar')],
  locale: const Locale('ar'),
  home: Scaffold(body: child),
);

Merchant buildMerchant({double? discountPercent}) => Merchant(
  id: 'm-disc',
  name: 'مطعم البيك',
  type: MerchantType.restaurant,
  latitude: 30.0444,
  longitude: 31.2357,
  rating: 4.8,
  isOpenNow: true,
  deliveryAvailable: true,
  estimatedDeliveryMinutes: 30,
  deliveryFee: 10.0,
  discountPercent: discountPercent,
  createdAt: DateTime(2025),
);

void main() {
  testWidgets('card with a shop discount shows the % badge', (tester) async {
    await tester.pumpWidget(
      wrapInApp(
        SizedBox(
          width: 260,
          child: MerchantCard(
            merchant: buildMerchant(discountPercent: 15),
            onTap: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('خصم 15%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('card without a discount shows no badge', (tester) async {
    await tester.pumpWidget(
      wrapInApp(
        SizedBox(
          width: 260,
          child: MerchantCard(merchant: buildMerchant(), onTap: () {}),
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('خصم'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('card with a 0% discount shows no badge', (tester) async {
    await tester.pumpWidget(
      wrapInApp(
        SizedBox(
          width: 260,
          child: MerchantCard(
            merchant: buildMerchant(discountPercent: 0),
            onTap: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('خصم'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
