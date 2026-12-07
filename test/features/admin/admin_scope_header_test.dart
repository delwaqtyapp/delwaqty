import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/_shared/regions/domain/entities/region.dart';
import 'package:delwaqty/features/admin/presentation/providers/platform_intelligence_providers.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_scope_header.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/l10n/app_localizations_ar.dart';
import 'package:delwaqty/l10n/app_localizations_en.dart';

/// The header exists because the server narrows a list by region without
/// saying so. An admin scoped to one governorate who sees an empty list cannot
/// tell "there are no merchants here" from "I am not allowed to see these",
/// and the two admins looking at the same screen draw opposite conclusions.
///
/// The "Region unknown" path is the one normal use never exercises, so it is
/// the one that would rot silently. It is asserted here, including the case
/// where the scope call itself fails.
void main() {
  final en = AppLocalizationsEn();
  final ar = AppLocalizationsAr();

  final cairo = Region(
    id: 'r-cairo',
    code: 'CAI',
    type: RegionType.governorate,
    nameAr: 'القاهرة',
    nameEn: 'Cairo',
    createdAt: DateTime.utc(2026, 1, 1),
  );
  final giza = Region(
    id: 'r-giza',
    code: 'GIZ',
    type: RegionType.governorate,
    nameAr: 'الجيزة',
    nameEn: 'Giza',
    createdAt: DateTime.utc(2026, 1, 1),
  );

  group('adminScopeRegionLabel', () {
    test('an unrestricted admin is told every region is in view', () {
      const scope = AdminRegionScope(
        unrestricted: true,
        rootIds: [],
        regionIds: {},
      );
      expect(
        adminScopeRegionLabel(
          en,
          scope: scope,
          roots: const [],
          loading: false,
          language: 'en',
        ),
        en.adminScopeAllRegions,
      );
      expect(
        adminScopeRegionLabel(
          ar,
          scope: scope,
          roots: const [],
          loading: false,
          language: 'ar',
        ),
        ar.adminScopeAllRegions,
      );
    });

    test('a scoped admin is told the regions by name, in their language', () {
      const scope = AdminRegionScope(
        unrestricted: false,
        rootIds: ['r-cairo', 'r-giza'],
        regionIds: {'r-cairo', 'r-giza'},
      );
      expect(
        adminScopeRegionLabel(
          en,
          scope: scope,
          roots: [cairo, giza],
          loading: false,
          language: 'en',
        ),
        'Cairo · Giza',
      );
      expect(
        adminScopeRegionLabel(
          ar,
          scope: scope,
          roots: [cairo, giza],
          loading: false,
          language: 'ar',
        ),
        'القاهرة · الجيزة',
      );
    });

    test('a restricted scope with no resolvable root is unknown, not all', () {
      const scope = AdminRegionScope(
        unrestricted: false,
        rootIds: [],
        regionIds: {},
      );
      expect(
        adminScopeRegionLabel(
          en,
          scope: scope,
          roots: const [],
          loading: false,
          language: 'en',
        ),
        en.adminScopeUnknown,
      );
    });

    test('loading and failure are different words', () {
      expect(
        adminScopeRegionLabel(
          en,
          scope: null,
          roots: null,
          loading: true,
          language: 'en',
        ),
        en.adminScopeLoading,
      );
      expect(
        adminScopeRegionLabel(
          en,
          scope: null,
          roots: null,
          loading: false,
          language: 'en',
        ),
        en.adminScopeUnknown,
      );
    });
  });

  group('AdminScopeHeader', () {
    Widget app(Widget child, Locale locale) => MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: child),
    );

    Widget everyRegion(Widget child, Locale locale) => ProviderScope(
      overrides: [
        adminRegionScopeProvider.overrideWith(
          (ref) async => const AdminRegionScope(
            unrestricted: true,
            rootIds: [],
            regionIds: {},
          ),
        ),
      ],
      child: app(child, locale),
    );

    Widget failingScope(Widget child, Locale locale) => ProviderScope(
      overrides: [
        adminRegionScopeProvider.overrideWith(
          (ref) async => throw StateError('scope call failed'),
        ),
      ],
      child: app(child, locale),
    );

    testWidgets('says the region it is showing', (tester) async {
      await tester.pumpWidget(
        everyRegion(const AdminScopeHeader(), const Locale('en')),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(en.adminScopeShowing(en.adminScopeAllRegions)),
        findsOneWidget,
      );
    });

    testWidgets('when the scope call fails it says region unknown', (
      tester,
    ) async {
      await tester.pumpWidget(
        failingScope(const AdminScopeHeader(), const Locale('en')),
      );
      await tester.pumpAndSettle();
      // The words, not merely "it did not crash": an admin reading an empty
      // list under a blank header is exactly the confusion this removes.
      expect(
        find.text(en.adminScopeShowing(en.adminScopeUnknown)),
        findsOneWidget,
      );
    });

    testWidgets('Arabic says the same thing in Arabic', (tester) async {
      await tester.pumpWidget(
        failingScope(const AdminScopeHeader(), const Locale('ar')),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(ar.adminScopeShowing(ar.adminScopeUnknown)),
        findsOneWidget,
      );
    });
  });
}
