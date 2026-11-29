import 'package:delwaqty/features/_shared/regions/domain/entities/region.dart';
import 'package:delwaqty/features/_shared/regions/presentation/providers/region_providers.dart';
import 'package:delwaqty/features/_shared/regions/presentation/widgets/region_browser.dart';
import 'package:delwaqty/features/_shared/regions/presentation/widgets/region_states.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pump(
    WidgetTester tester,
    Locale locale,
    Widget child, {
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = const Size(960, 1920); // 320dp at 3x
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, c) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.5)),
            child: c!,
          ),
          home: Scaffold(body: child),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }

  for (final locale in [const Locale('en'), const Locale('ar')]) {
    final lang = locale.languageCode;

    testWidgets('error view: genie, message, retry works ($lang)', (
      tester,
    ) async {
      var retried = 0;
      await pump(tester, locale, RegionErrorView(onRetry: () => retried++));
      final l10n = AppLocalizations.of(tester.element(find.byType(Scaffold)));
      expect(find.byType(GenieArt), findsOneWidget);
      expect(find.text(l10n.somethingWentWrong), findsOneWidget);
      await tester.tap(find.text(l10n.retry));
      expect(retried, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('empty view: genie and both texts, no overflow ($lang)', (
      tester,
    ) async {
      await pump(
        tester,
        locale,
        const RegionEmptyView(title: 'T-title', message: 'T-message'),
      );
      expect(find.byType(GenieArt), findsOneWidget);
      expect(find.text('T-title'), findsOneWidget);
      expect(find.text('T-message'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('loading view shows the loader genie, not a spinner ($lang)', (
      tester,
    ) async {
      await pump(tester, locale, const RegionLoadingView());
      expect(find.byType(GenieLoader), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('browser: a failed load shows the retry state ($lang)', (
      tester,
    ) async {
      await pump(
        tester,
        locale,
        RegionBrowser(onSelected: (_) {}),
        overrides: [
          governoratesProvider.overrideWith(
            (ref) async => throw StateError('x'),
          ),
        ],
      );
      await tester.pump(const Duration(milliseconds: 100));
      final l10n = AppLocalizations.of(tester.element(find.byType(Scaffold)));
      expect(find.byType(RegionErrorView), findsOneWidget);
      expect(find.text(l10n.retry), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('every region level has a localized label, never the raw code', () {
      final l10n = lookupAppLocalizations(locale);
      final labels = <String>{};
      for (final t in RegionType.values) {
        final label = regionTypeLabel(t, l10n);
        expect(label.trim(), isNotEmpty);
        expect(label, isNot(t.code), reason: '${t.code} ($lang)');
        labels.add(label);
      }
      expect(labels.length, RegionType.values.length);
    });
  }
}
