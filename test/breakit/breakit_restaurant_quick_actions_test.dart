// Measure the real restaurant page's five quick-action labels at the narrow
// and large-text sizes that exposed truncation. A clear maxLines flag alone
// is not enough: the one-word labels must also stay on one rendered line.
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/merchant_repository.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/branch.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/delivery_zone.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/offer.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/restaurant_settings.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/working_hours.dart';
import 'package:delwaqty/features/customer/restaurant/domain/repositories/branch_repository.dart';
import 'package:delwaqty/features/customer/restaurant/domain/repositories/offer_repository.dart';
import 'package:delwaqty/features/customer/restaurant/domain/repositories/restaurant_settings_repository.dart';
import 'package:delwaqty/features/customer/restaurant/domain/repositories/working_hours_repository.dart';
import 'package:delwaqty/features/customer/restaurant/presentation/pages/restaurant_detail_page.dart';
import 'package:delwaqty/features/customer/restaurant/presentation/widgets/delivery_zone_card.dart';
import 'package:delwaqty/features/customer/restaurant/restaurant_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/golden_harness.dart';

final _merchant = Merchant(
  id: 'merchant-quick-actions',
  name: 'مطعم البركة للمشويات والمأكولات البحرية والطواجن',
  type: MerchantType.restaurant,
  latitude: 30.04,
  longitude: 31.24,
  address: 'شارع الجمهورية، حلوان',
  rating: 4.3,
  ratingCount: 128,
  description: 'مشويات وكشري وطواجن على الأصول',
  isOpenNow: true,
  isVerified: true,
  estimatedDeliveryMinutes: 35,
  deliveryFee: 15,
  minimumOrder: 50,
  createdAt: DateTime.utc(2026, 1, 1),
);

final _actionSectionKey = const ValueKey('restaurant-quick-actions-layout');

void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700, 800],
      materialIcons: true,
    );
  });

  Future<void> pumpPage(
    WidgetTester tester, {
    required double width,
    required double textScale,
  }) async {
    tester.view.physicalSize = Size(width, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final appTheme = AppTheme.lightTheme(fontFamily: 'Cairo');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          merchantRepositoryProvider.overrideWithValue(
            _FixedMerchantRepository(),
          ),
          branchRepositoryProvider.overrideWithValue(_EmptyBranchRepository()),
          workingHoursRepositoryProvider.overrideWithValue(
            _EmptyHoursRepository(),
          ),
          restaurantSettingsRepositoryProvider.overrideWithValue(
            _NoSettingsRepository(),
          ),
          offerRepositoryProvider.overrideWithValue(_NoOffersRepository()),
          deliveryZonesProvider.overrideWith(
            (ref, id) async => const <DeliveryZone>[],
          ),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: appTheme.copyWith(
            appBarTheme: appTheme.appBarTheme.copyWith(
              titleTextStyle:
                  (appTheme.appBarTheme.titleTextStyle ??
                          appTheme.textTheme.titleLarge)
                      ?.copyWith(fontFamily: 'Cairo'),
            ),
          ),
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale)),
              child: const RepaintBoundary(
                key: ValueKey('restaurant-page-capture'),
                child: RestaurantDetailPage(
                  merchantId: 'merchant-quick-actions',
                ),
              ),
            ),
          ),
        ),
      ),
    );

    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> expectQuickActions(
    WidgetTester tester, {
    required double width,
    required double textScale,
  }) async {
    await pumpPage(tester, width: width, textScale: textScale);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(RestaurantDetailPage)),
    );
    final labels = <String>{
      l10n.fullMenu,
      l10n.offers,
      l10n.rateUs,
      l10n.reserveATable,
      l10n.gallery,
    };
    final row = find.byKey(_actionSectionKey);
    expect(row, findsOneWidget);
    final richTexts = find.descendant(of: row, matching: find.byType(RichText));

    final paragraphs = <String, RenderParagraph>{};
    for (final element in richTexts.evaluate()) {
      final paragraph = tester.renderObject<RenderParagraph>(
        find.byWidget(element.widget),
      );
      final label = paragraph.text.toPlainText();
      if (labels.contains(label)) paragraphs[label] = paragraph;
    }
    expect(paragraphs.keys, containsAll(labels));

    final rects = <String, Rect>{};
    final lineCounts = <String, int>{};
    final oneWordLabels = [l10n.offers, l10n.rateUs, l10n.gallery];
    for (final label in labels) {
      final paragraph = paragraphs[label]!;
      final rect = paragraph.localToGlobal(Offset.zero) & paragraph.size;
      rects[label] = rect;
      expect(
        paragraph.didExceedMaxLines,
        isFalse,
        reason: '"$label" must fit maxLines at $width dp / ${textScale}x',
      );
      expect(
        rect.left,
        greaterThanOrEqualTo(0),
        reason: '"$label" starts outside the viewport at $width dp',
      );
      expect(
        rect.right,
        lessThanOrEqualTo(width),
        reason: '"$label" ends outside the viewport at $width dp',
      );

      final painter = TextPainter(
        text: paragraph.text,
        textDirection: TextDirection.rtl,
        textScaler: TextScaler.linear(textScale),
      )..layout(maxWidth: paragraph.size.width);
      final lineCount = painter.computeLineMetrics().length;
      painter.dispose();
      lineCounts[label] = lineCount;
      expect(
        lineCount,
        lessThanOrEqualTo(2),
        reason: '"$label" should not wrap into a hidden third line',
      );
    }

    for (final label in oneWordLabels) {
      expect(
        lineCounts[label],
        1,
        reason: '"$label" should not split across lines',
      );
    }

    if (textScale >= 1.5) {
      expect(
        find.descendant(of: row, matching: find.byType(Wrap)),
        findsOneWidget,
        reason: 'quick actions should reflow at large text',
      );
    } else {
      expect(
        find.descendant(of: row, matching: find.byType(Row)),
        findsOneWidget,
        reason: 'the existing row should stay unchanged below 1.5x',
      );
    }

    expect(
      tester.takeException(),
      isNull,
      reason: 'restaurant page threw at $width dp / ${textScale}x',
    );
    print(
      'QUICK_ACTIONS width=$width textScale=$textScale '
      'rects=${rects.map((label, rect) => MapEntry(label, rect.toString()))} '
      'lines=$lineCounts',
    );
  }

  testWidgets('360dp at 1x keeps quick actions complete in one row', (
    tester,
  ) async {
    await expectQuickActions(tester, width: 360, textScale: 1);
  });

  testWidgets('320dp at 1.49x keeps the current row and whole words', (
    tester,
  ) async {
    await expectQuickActions(tester, width: 320, textScale: 1.49);
  });

  testWidgets('320dp at 1.5x reflows before labels split', (tester) async {
    await expectQuickActions(tester, width: 320, textScale: 1.5);
  });

  testWidgets('320dp at 2x keeps all quick action labels whole', (
    tester,
  ) async {
    await expectQuickActions(tester, width: 320, textScale: 2);
  });

  testWidgets('360dp at 2x keeps all quick action labels whole', (
    tester,
  ) async {
    await expectQuickActions(tester, width: 360, textScale: 2);
  });
}

class _FixedMerchantRepository implements MerchantRepository {
  @override
  Future<Merchant?> getMerchantById(String id) async => _merchant;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

class _EmptyBranchRepository implements BranchRepository {
  @override
  Future<List<Branch>> getBranches(String merchantId) async => const <Branch>[];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

class _EmptyHoursRepository implements WorkingHoursRepository {
  @override
  Future<List<WorkingHours>> getHours(
    String merchantId, {
    String? branchId,
  }) async => const <WorkingHours>[];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

class _NoSettingsRepository implements RestaurantSettingsRepository {
  @override
  Future<RestaurantSettings?> getSettings(String merchantId) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

class _NoOffersRepository implements OfferRepository {
  @override
  Future<List<Offer>> getActiveOffers(String merchantId) async =>
      const <Offer>[];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}
