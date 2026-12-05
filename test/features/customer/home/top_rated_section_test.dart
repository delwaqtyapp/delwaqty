// Widget test for TopRatedSection («الأعلى تقييماً في منطقتك»).
// Follows test/features/customer/home/home_page_responsive_test.dart:
// ProviderScope overrides, MaterialApp with AppLocalizations delegates,
// pump + flush AnimatedFadeIn timers, trap FlutterError.onError.
// NOTE: l10n.topRatedInYourArea resolves via flutter gen-l10n from the ARB
// at test time (CI regenerates); do NOT commit generated l10n files.
import 'package:delwaqty/features/customer/home/domain/home_domain.dart';
import 'package:delwaqty/features/customer/home/presentation/widgets/top_rated_section.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const fixtures = <TopRatedMerchant>[
    TopRatedMerchant(
      id: 'm10',
      name: 'Five Star Many',
      type: 'restaurant',
      imageUrl: null,
      rating: 5.0,
      reviewCount: 5,
      deliveredOrders: 3,
      distanceKm: 0.56,
      isOpen: true,
      deliveryFee: 15,
    ),
    TopRatedMerchant(
      id: 'm2',
      name: 'Five Star Few',
      type: 'grocery',
      imageUrl: null,
      rating: 5.0,
      reviewCount: 3,
      deliveredOrders: 3,
      distanceKm: 1.11,
      isOpen: true,
      deliveryFee: 15,
    ),
    TopRatedMerchant(
      id: 'm1',
      name: 'Top Shop',
      type: 'restaurant',
      imageUrl: null,
      rating: 4.8,
      reviewCount: 5,
      deliveredOrders: 5,
      distanceKm: 0.0,
      isOpen: false,
      deliveryFee: 15,
    ),
  ];

  Future<void> pumpSection(
    WidgetTester tester, {
    required List<TopRatedMerchant> merchants,
  }) async {
    final errors = <FlutterErrorDetails>[];
    final oldOnError = FlutterError.onError;
    FlutterError.onError = errors.add;
    addTearDown(() => FlutterError.onError = oldOnError);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          topRatedMerchantsProvider.overrideWith(
            (ref) async => merchants,
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ar'),
          home: const Scaffold(
            body: SingleChildScrollView(child: TopRatedSection()),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(errors, isEmpty);
  }

  testWidgets('shows the title, ranks, real ratings and counts',
      (tester) async {
    await pumpSection(tester, merchants: fixtures);
    // Section title.
    expect(find.text('الأعلى تقييماً في منطقتك'), findsOneWidget);
    // Rank badges 1–3.
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    // Real ratings + counts (not a fake 5.0 with no count).
    expect(find.text('5.0'), findsNWidgets(2));
    expect(find.text('4.8'), findsOneWidget);
    expect(find.text('(5)'), findsNWidgets(2));
    expect(find.text('(3)'), findsOneWidget);
    // Merchant names.
    expect(find.text('Five Star Many'), findsOneWidget);
    expect(find.text('Top Shop'), findsOneWidget);
    // Closed shop shows the closed badge.
    expect(find.text('مغلق'), findsOneWidget);
    expect(find.text('مفتوح'), findsNWidgets(2));
  });

  testWidgets('empty list renders nothing', (tester) async {
    await pumpSection(tester, merchants: const <TopRatedMerchant>[]);
    expect(find.text('الأعلى تقييماً في منطقتك'), findsNothing);
    expect(find.byType(TopRatedSection), findsOneWidget);
  });
}
