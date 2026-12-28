import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/core/theme/home_glass.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/premium_merchant_card.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';

Widget _app(
  Widget child, {
  bool dark = false,
  double textScale = 1,
  EdgeInsetsGeometry padding = const EdgeInsets.all(16),
}) {
  return ProviderScope(
    child: MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: dark ? AppTheme.darkTheme() : AppTheme.lightTheme(),
      home: Builder(
        builder: (context) => Scaffold(
          body: MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    ),
  );
}

PremiumMerchantCard _card({
  double rating = 4.8,
  String? ribbonLabel,
  bool vertical = false,
}) {
  return PremiumMerchantCard(
    name: 'مطعم حلة مصريو',
    typeLabel: 'أكلات مصرية',
    emoji: '🍲',
    color: Colors.deepPurple,
    open: true,
    openLabel: 'مفتوح',
    rating: rating,
    ratingCount: 120,
    ribbonLabel: ribbonLabel,
    deliveryLabel: '15 دقيقة',
    feeLabel: '20 ج.م',
    vertical: vertical,
    onTap: () {},
  );
}

void main() {
  testWidgets('premium card shows rating chip and delivery bar', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_card()));
    await tester.pump();
    expect(find.text('مطعم حلة مصريو'), findsOneWidget);
    expect(find.text('أكلات مصرية'), findsOneWidget);
    expect(find.text('4.8 (120)'), findsOneWidget);
    expect(find.text('15 دقيقة'), findsOneWidget);
    expect(find.text('20 ج.م'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no rating or ribbon data renders no chip or ribbon', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_card(rating: 0)));
    await tester.pump();
    expect(find.byIcon(Icons.star_rounded), findsNothing);
    expect(find.textContaining('خصم'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ribbon renders only when a real label is supplied', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_card(ribbonLabel: 'مميزة')));
    await tester.pump();
    expect(find.text('مميزة'), findsOneWidget);
  });

  testWidgets('vertical card renders in dark mode without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(SizedBox(width: 160, child: _card(vertical: true)), dark: true),
    );
    await tester.pump();
    expect(find.text('مطعم حلة مصريو'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('discovery tabs report the tapped tab', (tester) async {
    int? tapped;
    await tester.pumpWidget(
      _app(
        PremiumDiscoveryTabs(
          labels: const ['الأعلى تقييماً', 'الأكثر طلباً', 'المفضلة'],
          icons: const [
            Icons.star_rounded,
            Icons.local_fire_department_rounded,
            Icons.favorite_rounded,
          ],
          selectedIndex: 0,
          onSelected: (i) => tapped = i,
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('المفضلة'));
    await tester.pump();
    expect(tapped, 2);
    expect(tester.takeException(), isNull);
  });

  // UI HOLD 7630343532: dark home idle tabs sit over the light hero
  // melt, so overLightMelt takes the light lavender pill + dark ink;
  // the default (restaurants) dark tabs keep the night ink/surface.
  testWidgets('dark idle tabs over the home melt use dark ink', (tester) async {
    PremiumDiscoveryTabs tabs({required bool overLightMelt}) {
      return PremiumDiscoveryTabs(
        labels: const ['الأعلى تقييماً', 'الأكثر طلباً', 'المفضلة'],
        icons: const [
          Icons.star_rounded,
          Icons.local_fire_department_rounded,
          Icons.favorite_rounded,
        ],
        selectedIndex: 0,
        onSelected: (_) {},
        overLightMelt: overLightMelt,
      );
    }

    Color idleLabelColor() {
      final text = tester.widget<Text>(find.text('المفضلة'));
      return text.style!.color!;
    }

    await tester.pumpWidget(_app(tabs(overLightMelt: true), dark: true));
    await tester.pump();
    expect(idleLabelColor(), HomeGlass.tabIdleMeltText);
    final meltPill = tester
        .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
        .map((c) => (c.decoration! as BoxDecoration).color)
        .whereType<Color>();
    expect(meltPill, contains(HomeGlass.tabIdleMeltTint));

    await tester.pumpWidget(_app(tabs(overLightMelt: false), dark: true));
    await tester.pump();
    expect(idleLabelColor(), HomeGlass.tabInactiveText(true));
    expect(tester.takeException(), isNull);
  });

  // Visual defect 3 (2026-12-16): a photo-less card must read as
  // filled, not as dead space -- the fallback gradient is a full
  // three-stop wash in the merchant colour with a glass highlight.
  // The golden pins that fill so it cannot silently fade back.
  testWidgets('photo-less vertical card fallback golden (ar light)', (
    tester,
  ) async {
    await loadGoldenFonts(cairoWeights: const [400, 700, 800]);
    await drainSystemFontsChange(tester);
    setGoldenViewport(tester, size: const Size(390, 420));
    await tester.pumpWidget(
      _app(
        RepaintBoundary(
          key: const ValueKey('fallback-capture'),
          child: SizedBox(
            width: 175,
            height: 252,
            child: _card(vertical: true),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('🍲'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectGoldenMatches(
      tester,
      find.byKey(const ValueKey('fallback-capture')),
      'goldens/premium_card_fallback_ar_light.png',
    );
  });
  testWidgets('discovery tabs stack at 2x without shrinking or shadows', (
    tester,
  ) async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700, 800],
      materialIcons: true,
    );
    await drainSystemFontsChange(tester);
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const labels = ['الأعلى تقييماً', 'الأكثر طلباً', 'المفضلة'];
    await tester.pumpWidget(
      _app(
        PremiumDiscoveryTabs(
          labels: labels,
          icons: const [
            Icons.star_rounded,
            Icons.local_fire_department_rounded,
            Icons.favorite_rounded,
          ],
          selectedIndex: 0,
          onSelected: (_) {},
        ),
        textScale: 2,
        padding: const EdgeInsets.symmetric(horizontal: 20),
      ),
    );
    await tester.pump();
    final tabs = find.byType(PremiumDiscoveryTabs);
    expect(
      find.descendant(of: tabs, matching: find.byType(FittedBox)),
      findsNothing,
    );
    final selectedTextFinder = find.text(labels.first);
    final selectedText = tester.renderObject<RenderParagraph>(
      selectedTextFinder,
    );
    for (final label in labels) {
      final labelFinder = find.text(label);
      final paragraph = tester.renderObject<RenderParagraph>(labelFinder);
      expect(paragraph.didExceedMaxLines, isFalse, reason: label);
      expect(paragraph.maxLines, isNull, reason: label);
      final style = tester.widget<Text>(labelFinder).style!;
      final fontSize = style.fontSize!;
      expect(
        paragraph.textScaler.scale(fontSize),
        closeTo(fontSize * 2, 0.1),
        reason: label,
      );
      expect(paragraph.text.toPlainText(), label, reason: label);
    }
    expect(selectedText.didExceedMaxLines, isFalse);
    expect(selectedText.maxLines, isNull);
    expect(selectedText.text.toPlainText(), labels.first);
    expect(
      selectedText.textScaler.scale(
        tester.widget<Text>(selectedTextFinder).style!.fontSize!,
      ),
      closeTo(
        tester.widget<Text>(selectedTextFinder).style!.fontSize! * 2,
        0.1,
      ),
    );

    final pills = tester
        .widgetList<AnimatedContainer>(
          find.descendant(of: tabs, matching: find.byType(AnimatedContainer)),
        )
        .toList();
    final pillRects = [
      for (final pill in pills) tester.getRect(find.byWidget(pill)),
    ];
    expect(pillRects, hasLength(3));
    for (var i = 0; i < pillRects.length; i++) {
      expect(pillRects[i].width, closeTo(280, 1));
      expect(pillRects[i].left, closeTo(20, 1));
      expect(pillRects[i].height, closeTo(pillRects.first.height, 1));
      if (i > 0) {
        expect(pillRects[i].top, greaterThan(pillRects[i - 1].top));
      }
    }
    final selectedDecoration = pills.first.decoration! as BoxDecoration;
    expect(selectedDecoration.boxShadow, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('discovery labels fit at home widths below 1.5x', (tester) async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700, 800],
      materialIcons: true,
    );
    await drainSystemFontsChange(tester);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final cases = [
      (width: 320.0, textScale: 1.0),
      (width: 320.0, textScale: 1.15),
      (width: 320.0, textScale: 1.3),
      (width: 320.0, textScale: 1.45),
      (width: 390.0, textScale: 1.0),
      (width: 390.0, textScale: 1.3),
    ];
    for (final testCase in cases) {
      tester.view.physicalSize = Size(testCase.width, 800);
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) {
              final l10n = AppLocalizations.of(context);
              return PremiumDiscoveryTabs(
                labels: [l10n.topRated, l10n.mostRequested, l10n.favorites],
                icons: const [
                  Icons.star_rounded,
                  Icons.local_fire_department_rounded,
                  Icons.favorite_rounded,
                ],
                selectedIndex: 0,
                onSelected: (_) {},
              );
            },
          ),
          textScale: testCase.textScale,
          padding: const EdgeInsets.symmetric(horizontal: 20),
        ),
      );
      await tester.pump();

      final tabs = find.byType(PremiumDiscoveryTabs);
      final l10n = AppLocalizations.of(tester.element(tabs));
      for (final label in [l10n.topRated, l10n.mostRequested, l10n.favorites]) {
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(of: tabs, matching: find.text(label)),
        );
        expect(
          paragraph.didExceedMaxLines,
          isFalse,
          reason: '$label at ${testCase.width - 40}dp, ${testCase.textScale}x',
        );
        expect(paragraph.text.toPlainText(), label);
      }
      expect(
        find.descendant(of: tabs, matching: find.byType(FittedBox)),
        findsNWidgets(3),
        reason: '${testCase.width - 40}dp at ${testCase.textScale}x',
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('stacked discovery pill grows for a long label', (tester) async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700, 800],
      materialIcons: true,
    );
    await drainSystemFontsChange(tester);
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const labels = ['الأكثر طلباً بمطاعم القاهرة', 'الأعلى تقييماً', 'المفضلة'];
    await tester.pumpWidget(
      _app(
        PremiumDiscoveryTabs(
          labels: labels,
          icons: const [
            Icons.local_fire_department_rounded,
            Icons.star_rounded,
            Icons.favorite_rounded,
          ],
          selectedIndex: 0,
          onSelected: (_) {},
        ),
        textScale: 2,
        padding: const EdgeInsets.symmetric(horizontal: 20),
      ),
    );
    await tester.pump();

    final longLabelFinder = find.text(labels.first);
    final longLabelParagraph = tester.renderObject<RenderParagraph>(
      longLabelFinder,
    );
    final longLabelWidget = tester.widget<Text>(longLabelFinder);
    expect(longLabelWidget.maxLines, isNull);
    expect(longLabelWidget.overflow, isNull);
    expect(longLabelParagraph.didExceedMaxLines, isFalse);
    expect(longLabelParagraph.text.toPlainText(), labels.first);

    final pills = tester
        .widgetList<AnimatedContainer>(
          find.descendant(
            of: find.byType(PremiumDiscoveryTabs),
            matching: find.byType(AnimatedContainer),
          ),
        )
        .toList();
    final rects = [
      for (final pill in pills) tester.getRect(find.byWidget(pill)),
    ];
    expect(rects, hasLength(3));
    expect(rects.first.width, closeTo(280, 1));
    expect(rects.first.height, greaterThan(rects[1].height));
    expect(
      longLabelParagraph.size.height,
      greaterThan(
        tester.renderObject<RenderParagraph>(find.text(labels[1])).size.height,
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
