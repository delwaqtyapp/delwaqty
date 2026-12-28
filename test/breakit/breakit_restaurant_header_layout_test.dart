import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/merchant_repository.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/branch.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/offer.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/restaurant_settings.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/working_hours.dart';
import 'package:delwaqty/features/customer/restaurant/domain/repositories/branch_repository.dart';
import 'package:delwaqty/features/customer/restaurant/domain/repositories/offer_repository.dart';
import 'package:delwaqty/features/customer/restaurant/domain/repositories/restaurant_settings_repository.dart';
import 'package:delwaqty/features/customer/restaurant/domain/repositories/working_hours_repository.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/rating_stars.dart';
import 'package:delwaqty/features/customer/restaurant/presentation/pages/restaurant_detail_page.dart';
import 'package:delwaqty/features/customer/restaurant/presentation/widgets/delivery_zone_card.dart';
import 'package:delwaqty/features/customer/restaurant/restaurant_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/l10n/app_localizations_ar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/golden_harness.dart';

final _longMerchantName = List.filled(12, '\u0645\u0637\u0639\u0645').join(' ');

final _merchant = Merchant(
  id: 'restaurant-header-layout',
  name: _longMerchantName,
  type: MerchantType.restaurant,
  latitude: 30.04,
  longitude: 31.24,
  address: 'Maadi',
  rating: 4.3,
  ratingCount: 128,
  isOpenNow: true,
  isVerified: true,
  createdAt: DateTime.utc(2026, 1, 1),
);

final _merchantAtThreeX = Merchant(
  id: 'restaurant-header-layout',
  name: 'مطعم البركة للمشويات والمأكولات البحرية والطواجن',
  type: MerchantType.restaurant,
  latitude: 30.04,
  longitude: 31.24,
  address: 'Maadi',
  rating: 4.6,
  ratingCount: 214,
  isOpenNow: true,
  isVerified: true,
  createdAt: DateTime.utc(2026, 1, 1),
);

final _branch = Branch(
  id: 'restaurant-header-layout-branch',
  merchantId: 'restaurant-header-layout',
  name: 'Branch',
  createdAt: DateTime.utc(2026, 1, 1),
);

void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700, 800],
      materialIcons: true,
    );
  });

  for (final scenario in [
    (
      width: 320.0,
      locale: const Locale('ar'),
      scale: 2.0,
      golden: 'goldens/restaurant_header_320_2x_ar.png',
    ),
    (
      width: 360.0,
      locale: const Locale('ar'),
      scale: 2.0,
      golden: 'goldens/restaurant_header_360_2x_ar.png',
    ),
    (width: 320.0, locale: const Locale('en'), scale: 2.0, golden: null),
  ]) {
    testWidgets(
      'bounds the restaurant title at ${scenario.width}dp, ${scenario.locale.languageCode}, ${scenario.scale}x',
      (tester) async {
        await _pumpPage(
          tester,
          width: scenario.width,
          locale: scenario.locale,
          textScale: scenario.scale,
        );

        final titleFinder = find.text(_longMerchantName);
        expect(titleFinder, findsOneWidget);
        final title = tester.widget<Text>(titleFinder);

        final titleParagraph = tester.renderObject<RenderParagraph>(
          titleFinder,
        );
        final titleRect =
            titleParagraph.localToGlobal(Offset.zero) & titleParagraph.size;
        expect(titleRect.top, greaterThanOrEqualTo(0));
        expect(titleRect.left, greaterThanOrEqualTo(0));
        expect(titleRect.right, lessThanOrEqualTo(scenario.width));
        expect(titleRect.bottom, lessThanOrEqualTo(240));
        expect(title.maxLines, 2);
        expect(title.overflow, TextOverflow.ellipsis);

        final context = tester.element(find.byType(RestaurantDetailPage));
        final l10n = AppLocalizations.of(context);
        for (final tooltip in [
          l10n.back,
          l10n.reviews,
          l10n.share,
          l10n.viewCart,
        ]) {
          final action = find.byTooltip(tooltip);
          expect(action, findsOneWidget);
          expect(
            tester.getRect(action).overlaps(titleRect),
            isFalse,
            reason: 'the title must not cover the "$tooltip" header action',
          );
        }

        if (scenario.golden case final golden?) {
          await expectGoldenMatches(
            tester,
            find.byKey(const ValueKey('restaurant-page-capture')),
            golden,
          );
        }

        if (scenario.width == 320 && scenario.locale.languageCode == 'ar') {
          await tester.drag(
            find.byType(CustomScrollView).first,
            const Offset(0, -500),
          );
          await tester.pumpAndSettle();
          final collapsedRect =
              tester
                  .renderObject<RenderParagraph>(titleFinder)
                  .localToGlobal(Offset.zero) &
              tester.renderObject<RenderParagraph>(titleFinder).size;
          expect(collapsedRect.top, greaterThanOrEqualTo(0));
          for (final tooltip in [
            l10n.back,
            l10n.reviews,
            l10n.share,
            l10n.viewCart,
          ]) {
            expect(
              tester.getRect(find.byTooltip(tooltip)).overlaps(collapsedRect),
              isFalse,
            );
          }
        }
      },
    );
  }

  testWidgets('360dp at 3x rejects taps 40dp outside an action chip', (
    tester,
  ) async {
    await _pumpPage(
      tester,
      width: 360,
      locale: const Locale('ar'),
      textScale: 3,
      showBranchHeader: true,
      merchant: _merchantAtThreeX,
    );
    expect(tester.takeException(), isNull);
    final section = find.byKey(
      const ValueKey('restaurant-quick-actions-layout'),
    );
    final chipFinder = find.descendant(
      of: section,
      matching: find.byIcon(Icons.local_offer_outlined),
    );
    expect(chipFinder, findsOneWidget);
    final chipRect = tester.getRect(chipFinder);
    final gestureFinder = find
        .ancestor(of: chipFinder, matching: find.byType(GestureDetector))
        .first;
    final gestureRect = tester.getRect(gestureFinder);
    final outsidePoint = Offset(chipRect.left - 40, chipRect.center.dy);
    expect(
      gestureRect.contains(outsidePoint),
      isFalse,
      reason: 'blank space 40dp beyond the visible chip is not a tap target',
    );

    await tester.tapAt(outsidePoint);
    await tester.pump();
    expect(
      tester.takeException(),
      isNull,
      reason: 'blank space 40dp beyond the visible chip must not activate it',
    );
  });

  testWidgets('360dp quick actions follow the 5/3/2 column rule', (
    tester,
  ) async {
    final expectedRows = <double, List<int>>{
      1: [5],
      2: [3, 2],
      3: [2, 2, 1],
    };
    for (final entry in expectedRows.entries) {
      await _pumpPage(
        tester,
        width: 360,
        locale: const Locale('ar'),
        textScale: entry.key,
        showBranchHeader: true,
        merchant: _merchantAtThreeX,
      );
      expect(tester.takeException(), isNull);
      final section = find.byKey(
        const ValueKey('restaurant-quick-actions-layout'),
      );
      final icons = [
        Icons.restaurant_menu_rounded,
        Icons.local_offer_outlined,
        Icons.star_rounded,
        Icons.calendar_today_outlined,
        Icons.photo_library_outlined,
      ];
      final rowCenters = <double>[];
      for (final icon in icons) {
        final finder = find.descendant(
          of: section,
          matching: find.byIcon(icon),
        );
        expect(finder, findsOneWidget);
        rowCenters.add(tester.getRect(finder).center.dy);
      }
      rowCenters.sort();
      final rowCounts = <int>[];
      var rowCenter = rowCenters.first;
      var currentCount = 1;
      for (final center in rowCenters.skip(1)) {
        if ((center - rowCenter).abs() <= 1) {
          currentCount++;
        } else {
          rowCounts.add(currentCount);
          rowCenter = center;
          currentCount = 1;
        }
      }
      rowCounts.add(currentCount);
      expect(
        rowCounts,
        entry.value,
        reason:
            '360dp at ${entry.key}x should use ${entry.value} tiles per row',
      );
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('320dp at 1.2x quick actions use four columns', (tester) async {
    await _pumpPage(
      tester,
      width: 320,
      locale: const Locale('ar'),
      textScale: 1.2,
      showBranchHeader: true,
      merchant: _merchantAtThreeX,
    );
    expect(tester.takeException(), isNull);
    final section = find.byKey(
      const ValueKey('restaurant-quick-actions-layout'),
    );
    final icons = [
      Icons.restaurant_menu_rounded,
      Icons.local_offer_outlined,
      Icons.star_rounded,
      Icons.calendar_today_outlined,
      Icons.photo_library_outlined,
    ];
    final rowCenters = <double>[];
    for (final icon in icons) {
      final finder = find.descendant(of: section, matching: find.byIcon(icon));
      expect(finder, findsOneWidget);
      rowCenters.add(tester.getRect(finder).center.dy);
    }
    rowCenters.sort();
    final rowCounts = <int>[];
    var rowCenter = rowCenters.first;
    var currentCount = 1;
    for (final center in rowCenters.skip(1)) {
      if ((center - rowCenter).abs() <= 1) {
        currentCount++;
      } else {
        rowCounts.add(currentCount);
        rowCenter = center;
        currentCount = 1;
      }
    }
    rowCounts.add(currentCount);
    expect(rowCounts, [4, 1]);

    final l10n = AppLocalizations.of(
      tester.element(find.byType(RestaurantDetailPage)),
    );
    final galleryIcon = find.descendant(
      of: section,
      matching: find.byIcon(Icons.photo_library_outlined),
    );
    final galleryRect = tester.getRect(galleryIcon);
    final galleryHitFinder = find
        .ancestor(of: galleryIcon, matching: find.byType(GestureDetector))
        .first;
    final galleryHitRect = tester.getRect(galleryHitFinder);
    expect(galleryHitRect.width, closeTo(tester.getRect(section).width, 1));
    expect(galleryRect.right, closeTo(galleryHitRect.right - 12, 1));
    final galleryLabelFinder = find.descendant(
      of: section,
      matching: find.text(l10n.gallery),
    );
    final galleryLabel = tester.renderObject<RenderParagraph>(
      galleryLabelFinder,
    );
    expect(galleryLabel.didExceedMaxLines, isFalse);
    final galleryTextPainter = TextPainter(
      text: galleryLabel.text,
      textDirection: TextDirection.rtl,
      textScaler: TextScaler.linear(1.2),
    )..layout(maxWidth: galleryLabel.size.width);
    expect(galleryTextPainter.computeLineMetrics(), hasLength(1));
    galleryTextPainter.dispose();

    await expectGoldenMatches(
      tester,
      find.byKey(const ValueKey('restaurant-page-capture')),
      'goldens/restaurant_header_320_1_2x_ar.png',
    );
  });

  testWidgets('360dp at 3x keeps every quick-action label whole', (
    tester,
  ) async {
    await _pumpPage(
      tester,
      width: 360,
      locale: const Locale('ar'),
      textScale: 3,
      showBranchHeader: true,
      merchant: _merchantAtThreeX,
    );
    expect(tester.takeException(), isNull);

    final l10n = AppLocalizations.of(
      tester.element(find.byType(RestaurantDetailPage)),
    );
    final actions = <String, IconData>{
      l10n.fullMenu: Icons.restaurant_menu_rounded,
      l10n.offers: Icons.local_offer_outlined,
      l10n.rateUs: Icons.star_rounded,
      l10n.reserveATable: Icons.calendar_today_outlined,
      l10n.gallery: Icons.photo_library_outlined,
    };
    final section = find.byKey(
      const ValueKey('restaurant-quick-actions-layout'),
    );
    expect(section, findsOneWidget);

    final paragraphs = <String, RenderParagraph>{};
    for (final element
        in find
            .descendant(of: section, matching: find.byType(RichText))
            .evaluate()) {
      final paragraph = tester.renderObject<RenderParagraph>(
        find.byWidget(element.widget),
      );
      final label = paragraph.text.toPlainText();
      if (actions.containsKey(label)) paragraphs[label] = paragraph;
    }
    expect(paragraphs.keys, containsAll(actions.keys));

    final labelRects = <String, Rect>{};
    final lineCounts = <String, int>{};
    for (final label in actions.keys) {
      final paragraph = paragraphs[label]!;
      final rect = paragraph.localToGlobal(Offset.zero) & paragraph.size;
      labelRects[label] = rect;
      expect(
        paragraph.didExceedMaxLines,
        isFalse,
        reason: '"$label" must not be ellipsized at 360dp/3x',
      );
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(360));
      final painter = TextPainter(
        text: paragraph.text,
        textDirection: TextDirection.rtl,
        textScaler: TextScaler.linear(3),
      )..layout(maxWidth: paragraph.size.width);
      lineCounts[label] = painter.computeLineMetrics().length;
      painter.dispose();
      expect(
        lineCounts[label],
        lessThanOrEqualTo(2),
        reason: '"$label" must fit within two whole-word lines at 360dp/3x',
      );
    }

    for (final label in [l10n.offers, l10n.rateUs, l10n.gallery]) {
      expect(
        lineCounts[label],
        1,
        reason: 'the one-word label "$label" must not split mid-word',
      );
    }

    final actionIconRects = <String, Rect>{};
    final actionHitRects = <String, Rect>{};
    final actionCellRects = <String, Rect>{};
    for (final entry in actions.entries) {
      final iconFinder = find.descendant(
        of: section,
        matching: find.byIcon(entry.value),
      );
      expect(iconFinder, findsOneWidget);
      actionIconRects[entry.key] = tester.getRect(iconFinder);
      final hitFinder = find
          .ancestor(of: iconFinder, matching: find.byType(GestureDetector))
          .first;
      actionHitRects[entry.key] = tester.getRect(hitFinder);
      final cellFinder = find
          .ancestor(of: iconFinder, matching: find.byType(SizedBox))
          .first;
      actionCellRects[entry.key] = tester.getRect(cellFinder);
    }
    final fullMenuIcon = actionIconRects[l10n.fullMenu]!;
    final offersIcon = actionIconRects[l10n.offers]!;
    final ratingIcon = actionIconRects[l10n.rateUs]!;
    final reserveIcon = actionIconRects[l10n.reserveATable]!;
    final galleryIcon = actionIconRects[l10n.gallery]!;
    expect(fullMenuIcon.center.dy, closeTo(offersIcon.center.dy, 1));
    expect(ratingIcon.center.dy, closeTo(reserveIcon.center.dy, 1));
    expect(ratingIcon.center.dy, greaterThan(fullMenuIcon.center.dy));
    expect(galleryIcon.center.dy, greaterThan(ratingIcon.center.dy));
    final wrapRect = tester.getRect(section);
    final wrapWidth = wrapRect.width;
    expect(
      galleryIcon.right,
      closeTo(actionCellRects[l10n.gallery]!.right - 12, 1),
    );
    expect(actionHitRects[l10n.gallery]!.width, closeTo(wrapWidth, 1));
    expect(
      labelRects[l10n.gallery]!.center.dy,
      closeTo(galleryIcon.center.dy, 2),
      reason: 'the solo-row label sits beside its icon',
    );
    for (final label in [
      l10n.fullMenu,
      l10n.offers,
      l10n.rateUs,
      l10n.reserveATable,
    ]) {
      expect(actionCellRects[label]!.width, closeTo((wrapWidth - 8) / 2, 1));
      expect(actionHitRects[label]!.width, closeTo(52, 1));
    }
    for (final label in [l10n.fullMenu, l10n.reserveATable]) {
      expect(
        paragraphs[label]!.didExceedMaxLines,
        isFalse,
        reason: 'the selected multiword label must stay whole at 360dp/3x',
      );
    }
    expect(
      (fullMenuIcon.center.dx - offersIcon.center.dx).abs(),
      greaterThan(100),
      reason: 'القائمة الكاملة and العروض must occupy separate columns',
    );
    expect(
      (ratingIcon.center.dx - reserveIcon.center.dx).abs(),
      greaterThan(100),
      reason: 'قيمنا and احجز طاولة must occupy separate columns',
    );
  });

  testWidgets('360dp at 3x keeps a long solo-row label whole', (tester) async {
    const longGalleryLabel = 'معرض الصور والفيديوهات';
    await _pumpPage(
      tester,
      width: 360,
      locale: const Locale('ar'),
      textScale: 3,
      showBranchHeader: true,
      merchant: _merchantAtThreeX,
      longGalleryLabel: true,
    );
    expect(tester.takeException(), isNull);
    final section = find.byKey(
      const ValueKey('restaurant-quick-actions-layout'),
    );
    final labelFinder = find.descendant(
      of: section,
      matching: find.text(longGalleryLabel),
    );
    expect(labelFinder, findsOneWidget);
    final paragraph = tester.renderObject<RenderParagraph>(labelFinder);
    expect(paragraph.maxLines, 2);
    expect(paragraph.didExceedMaxLines, isFalse);
    final textPainter = TextPainter(
      text: paragraph.text,
      textDirection: TextDirection.rtl,
      textScaler: TextScaler.linear(3),
    )..layout(maxWidth: paragraph.size.width);
    expect(textPainter.computeLineMetrics(), hasLength(2));
    textPainter.dispose();
  });

  testWidgets('360dp at 1x keeps all quick actions in one row', (tester) async {
    await _pumpPage(
      tester,
      width: 360,
      locale: const Locale('ar'),
      textScale: 1,
      showBranchHeader: true,
      merchant: _merchantAtThreeX,
    );
    expect(tester.takeException(), isNull);

    final l10n = AppLocalizations.of(
      tester.element(find.byType(RestaurantDetailPage)),
    );
    final actions = <String, IconData>{
      l10n.fullMenu: Icons.restaurant_menu_rounded,
      l10n.offers: Icons.local_offer_outlined,
      l10n.rateUs: Icons.star_rounded,
      l10n.reserveATable: Icons.calendar_today_outlined,
      l10n.gallery: Icons.photo_library_outlined,
    };
    final section = find.byKey(
      const ValueKey('restaurant-quick-actions-layout'),
    );
    expect(section, findsOneWidget);
    final iconRects = <String, Rect>{};
    for (final entry in actions.entries) {
      final iconFinder = find.descendant(
        of: section,
        matching: find.byIcon(entry.value),
      );
      expect(iconFinder, findsOneWidget);
      iconRects[entry.key] = tester.getRect(iconFinder);
    }
    final rowTops = iconRects.values.map((rect) => rect.top);
    expect(
      rowTops.reduce((a, b) => a > b ? a : b) -
          rowTops.reduce((a, b) => a < b ? a : b),
      lessThanOrEqualTo(10),
    );
    expect(
      iconRects.values.map((rect) => rect.center.dx).toSet(),
      hasLength(5),
      reason: 'all five actions should have their own position in one row',
    );

    await expectGoldenMatches(
      tester,
      find.byKey(const ValueKey('restaurant-page-capture')),
      'goldens/restaurant_header_360_1x_ar.png',
    );
  });

  testWidgets('360dp at 3x keeps the title, rating and view-all in bounds', (
    tester,
  ) async {
    await _pumpPage(
      tester,
      width: 360,
      locale: const Locale('ar'),
      textScale: 3,
      showBranchHeader: true,
      merchant: _merchantAtThreeX,
    );
    final layoutException = tester.takeException();

    final titleFinder = find.text(_merchantAtThreeX.name);
    expect(titleFinder, findsOneWidget);
    final titleWidget = tester.widget<Text>(titleFinder);
    expect(titleWidget.maxLines, 2);
    expect(titleWidget.overflow, TextOverflow.ellipsis);
    final titleParagraph = tester.renderObject<RenderParagraph>(titleFinder);
    final titleRect =
        titleParagraph.localToGlobal(Offset.zero) & titleParagraph.size;

    final context = tester.element(find.byType(RestaurantDetailPage));
    final l10n = AppLocalizations.of(context);

    final ratingRect = tester.getRect(find.byType(RatingStars));

    final viewAllFinder = find.text(l10n.viewAll);
    expect(viewAllFinder, findsOneWidget);
    final viewAllParagraph = tester.renderObject<RenderParagraph>(
      viewAllFinder,
    );
    final viewAllRect =
        viewAllParagraph.localToGlobal(Offset.zero) & viewAllParagraph.size;
    final branchTitleFinder = find.text(l10n.branches);
    expect(branchTitleFinder, findsOneWidget);
    final branchTitleParagraph = tester.renderObject<RenderParagraph>(
      branchTitleFinder,
    );
    final branchTitleRect =
        branchTitleParagraph.localToGlobal(Offset.zero) &
        branchTitleParagraph.size;
    final actionRects = [
      l10n.back,
      l10n.reviews,
      l10n.share,
      l10n.viewCart,
    ].map((tooltip) => tester.getRect(find.byTooltip(tooltip))).toList();

    expect(
      layoutException,
      isNull,
      reason: 'the 3x restaurant page must not overflow a RenderFlex',
    );
    expect(titleRect.left, greaterThanOrEqualTo(0));
    expect(titleRect.right, lessThanOrEqualTo(360));
    expect(titleRect.top, greaterThanOrEqualTo(56));
    for (final actionRect in actionRects) {
      expect(actionRect.overlaps(titleRect), isFalse);
    }
    expect(ratingRect.left, greaterThanOrEqualTo(0));
    expect(ratingRect.right, lessThanOrEqualTo(360));
    expect(viewAllRect.left, greaterThanOrEqualTo(0));
    expect(viewAllRect.right, lessThanOrEqualTo(360));
    expect(viewAllParagraph.didExceedMaxLines, isFalse);
    expect(branchTitleRect.left, greaterThanOrEqualTo(0));
    expect(branchTitleRect.right, lessThanOrEqualTo(360));
    expect(branchTitleParagraph.didExceedMaxLines, isFalse);
    final branchTitlePainter = TextPainter(
      text: branchTitleParagraph.text,
      textDirection: TextDirection.rtl,
      textScaler: TextScaler.linear(3),
    )..layout(maxWidth: branchTitleParagraph.size.width);
    expect(branchTitlePainter.computeLineMetrics(), hasLength(1));
    branchTitlePainter.dispose();

    await expectGoldenMatches(
      tester,
      find.byKey(const ValueKey('restaurant-page-capture')),
      'goldens/restaurant_header_360_3x_ar.png',
    );
  });
}

Future<void> _pumpPage(
  WidgetTester tester, {
  required double width,
  required Locale locale,
  required double textScale,
  bool showBranchHeader = false,
  Merchant? merchant,
  bool longGalleryLabel = false,
}) async {
  tester.view.physicalSize = Size(width, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final theme = AppTheme.lightTheme(fontFamily: 'Cairo');
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        merchantRepositoryProvider.overrideWithValue(
          _FixedMerchantRepository(merchant ?? _merchant),
        ),
        branchRepositoryProvider.overrideWithValue(
          showBranchHeader
              ? _SingleBranchRepository()
              : _EmptyBranchRepository(),
        ),
        workingHoursRepositoryProvider.overrideWithValue(
          _EmptyHoursRepository(),
        ),
        restaurantSettingsRepositoryProvider.overrideWithValue(
          _NoSettingsRepository(),
        ),
        offerRepositoryProvider.overrideWithValue(_NoOffersRepository()),
        deliveryZonesProvider.overrideWith((ref, id) async => const []),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: longGalleryLabel
            ? [
                const _LongGalleryLocalizationsDelegate(),
                ...AppLocalizations.localizationsDelegates,
              ]
            : AppLocalizations.localizationsDelegates,
        theme: theme,
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: const RepaintBoundary(
              key: ValueKey('restaurant-page-capture'),
              child: RestaurantDetailPage(
                merchantId: 'restaurant-header-layout',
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

class _FixedMerchantRepository implements MerchantRepository {
  const _FixedMerchantRepository(this.merchant);

  final Merchant merchant;

  @override
  Future<Merchant?> getMerchantById(String id) async => merchant;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

class _SingleBranchRepository implements BranchRepository {
  @override
  Future<List<Branch>> getBranches(String merchantId) async => [_branch];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

class _EmptyBranchRepository implements BranchRepository {
  @override
  Future<List<Branch>> getBranches(String merchantId) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

class _EmptyHoursRepository implements WorkingHoursRepository {
  @override
  Future<List<WorkingHours>> getHours(
    String merchantId, {
    String? branchId,
  }) async => const [];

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
  Future<List<Offer>> getActiveOffers(String merchantId) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

class _LongGalleryLocalizations extends AppLocalizationsAr {
  @override
  String get gallery => 'معرض الصور والفيديوهات';
}

class _LongGalleryLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _LongGalleryLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => locale.languageCode == 'ar';

  @override
  Future<AppLocalizations> load(Locale locale) async =>
      _LongGalleryLocalizations();

  @override
  bool shouldReload(_LongGalleryLocalizationsDelegate old) => false;
}
