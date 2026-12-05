// Responsive test for the weekly-market page + home section (migration 754).
// Mirrors home_page_responsive_test.dart: ProviderScope overrides, a
// MaterialApp with the real localizations, a size loop, and FlutterError
// trapping. The weeklyMarketOffersProvider is overridden with fixture data
// (one live offer, one preview offer) so no Supabase is touched.
//
// Target path: test/features/customer/home/weekly_market_responsive_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/features/customer/home/domain/entities/weekly_market_offer.dart';
import 'package:delwaqty/features/customer/home/presentation/pages/weekly_market_page.dart';
import 'package:delwaqty/features/customer/home/presentation/providers/weekly_market_providers.dart';
import 'package:delwaqty/features/customer/home/presentation/widgets/weekly_market_section.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/offer.dart';

List<WeeklyMarketOffer> _fixtureOffers() {
  final now = DateTime.now();
  return [
    WeeklyMarketOffer(
      offer: Offer(
        id: 'wm-offer-live',
        merchantId: 'wm-merchant-1',
        title: 'خصم الجمعة',
        discountType: 'percentage',
        discountValue: 20,
        minimumOrder: 50,
        maximumDiscount: null,
        productIds: const [],
        isActive: true,
        isAutomatic: true,
        weeklyMarket: true,
        createdAt: now,
      ),
      merchantName: 'مطعم الجمعة',
      marketDate: now,
      isLive: true,
    ),
    WeeklyMarketOffer(
      offer: Offer(
        id: 'wm-offer-preview',
        merchantId: 'wm-merchant-2',
        title: 'عرض ثابت',
        discountType: 'fixed',
        discountValue: 15,
        minimumOrder: 0,
        maximumDiscount: null,
        productIds: const [],
        isActive: true,
        isAutomatic: true,
        weeklyMarket: true,
        createdAt: now,
      ),
      merchantName: 'مخبز الجمعة',
      marketDate: now.add(const Duration(days: 7)),
      isLive: false,
    ),
  ];
}

Widget _buildTestApp(Widget child) {
  return ProviderScope(
    overrides: [
      weeklyMarketOffersProvider.overrideWith((_) async => _fixtureOffers()),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ar'),
      home: child,
    ),
  );
}

void main() {
  const sizes = <(double, double)>[
    (360, 640),
    (360, 800),
    (412, 915),
    (430, 932),
    (800, 1280),
  ];

  for (final (width, height) in sizes) {
    testWidgets(
      'WeeklyMarketPage renders without overflow or exceptions at '
      '${width.round()}x${height.round()}',
      (tester) async {
        tester.view.physicalSize = Size(width, height);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final trapped = <FlutterErrorDetails>[];
        final prevHandler = FlutterError.onError;
        FlutterError.onError = (details) => trapped.add(details);

        await tester.pumpWidget(_buildTestApp(const WeeklyMarketPage()));
        await tester.pump(const Duration(milliseconds: 500));

        FlutterError.onError = prevHandler;

        expect(
          trapped.where((e) => e.exception is FlutterError).toList(),
          isEmpty,
        );
        expect(find.text('سوق الأسبوع'), findsOneWidget);
        expect(find.text('خصم الجمعة'), findsOneWidget);
        expect(find.text('مطعم الجمعة'), findsOneWidget);
      },
    );

    testWidgets(
      'WeeklyMarketSection renders without overflow or exceptions at '
      '${width.round()}x${height.round()}',
      (tester) async {
        tester.view.physicalSize = Size(width, height);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final trapped = <FlutterErrorDetails>[];
        final prevHandler = FlutterError.onError;
        FlutterError.onError = (details) => trapped.add(details);

        await tester.pumpWidget(
          _buildTestApp(
            const Scaffold(body: WeeklyMarketSection()),
          ),
        );
        await tester.pump(const Duration(milliseconds: 500));

        FlutterError.onError = prevHandler;

        expect(
          trapped.where((e) => e.exception is FlutterError).toList(),
          isEmpty,
        );
        expect(find.text('سوق الأسبوع'), findsOneWidget);
        expect(find.text('مباشر الآن'), findsOneWidget);
      },
    );
  }
}
