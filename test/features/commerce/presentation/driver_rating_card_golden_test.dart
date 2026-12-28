import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/order_tracking_page.dart';
import 'package:delwaqty/features/customer/delivery/domain/entities/cash_collection.dart';
import 'package:delwaqty/features/customer/delivery/presentation/providers/delivery_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700, 800, 900],
      materialIcons: true,
    );
  });

  testWidgets('rating control in the order tracking clipped card', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    const ride = OrderDeliveryRide(
      id: 'ride-1',
      driverId: 'driver-1',
      driverName: 'كابتن أحمد',
      status: 'completed',
      paymentMethod: 'card',
      paymentStatus: 'paid',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          orderDeliveryRideProvider.overrideWith(
            (ref, orderId) => Stream<OrderDeliveryRide?>.value(ride),
          ),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
          home: RepaintBoundary(
            key: const ValueKey('capture'),
            child: Scaffold(
              backgroundColor: AppTheme.lightTheme(fontFamily: 'Cairo')
                  .scaffoldBackgroundColor,
              // Match the order-tracking list's outer padding and spacing;
              // DriverRatingSection builds the real clipped Card itself.
              body: ListView(
                padding: const EdgeInsets.all(16),
                children: const [
                  SizedBox(height: 24),
                  DriverRatingSection(orderId: 'order-1'),
                  SizedBox(height: 12),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('driverRatingCard')), findsOneWidget);
    expect(find.text('كابتن أحمد'), findsOneWidget);
    expect(
      tester
          .widget<Card>(find.byKey(const ValueKey('driverRatingCard')))
          .clipBehavior,
      Clip.antiAlias,
    );
    expect(find.byIcon(Icons.star_outline_rounded), findsNWidgets(5));
    await tester.tap(find.byIcon(Icons.star_outline_rounded).at(3));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.star_rounded), findsNWidgets(4));
    expect(find.byKey(const ValueKey('driverRatingCard')), findsOneWidget);

    await expectGoldenMatches(
      tester,
      find.byKey(const ValueKey('capture')),
      'goldens/driver_rating_card_ar.png',
    );
    expect(tester.takeException(), isNull);
  });
}
