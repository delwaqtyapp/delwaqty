import 'package:delwaqty/features/_shared/regions/domain/entities/region.dart';
import 'package:delwaqty/features/_shared/regions/domain/repositories/region_repository.dart';
import 'package:delwaqty/features/_shared/regions/presentation/providers/region_providers.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_role_assignment_flow.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/l10n/app_localizations_ar.dart';
import 'package:delwaqty/l10n/app_localizations_en.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/render_fonts.dart';

/// 1303 makes a promotion carry the branch the new admin will run, and refuses
/// one that names none with REGION_REQUIRED. The server's own text for that is
/// written for the database; this pins the sentence the person reads, and the
/// two steps of the flow that produce it, at 2x in both languages.
final _picked = Region(
  id: 'region-picked',
  code: 'picked',
  type: RegionType.markaz,
  nameAr: 'فرع مدينة نصر',
  nameEn: 'Nasr City branch',
  createdAt: DateTime(2026),
);

class _Regions implements RegionRepository {
  @override
  Future<Region> getRegion(String regionId) async => _picked;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _app({
  required Locale locale,
  required double scale,
  required Future<void> Function(String role, String? regionId) assignRole,
}) => ProviderScope(
  overrides: [regionRepositoryProvider.overrideWithValue(_Regions())],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: ThemeData(
      useMaterial3: true,
      fontFamily: 'Roboto',
      fontFamilyFallback: const ['NotoArabic'],
    ),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(scale)),
      child: child ?? const SizedBox.shrink(),
    ),
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: Consumer(
            builder: (context, ref, _) => FilledButton(
              key: const Key('open-flow'),
              onPressed: () => showAdminRoleAssignmentFlow(
                context,
                ref: ref,
                memberLabel: 'Ali Hassan',
                roleDb: 'admin',
                isPromotion: true,
                currentRegionId: null,
                assignRole: assignRole,
                assignRegion: null,
                // The picker's own scope is asserted in the flow's own test;
                // here it returns the branch the person chose.
                pickRegion: (context) async => _picked,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  ),
);

Future<void> _openConfirmStep(WidgetTester t, String nextLabel) async {
  await t.tap(find.byKey(const Key('open-flow')));
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
  // The branch the promotion will save. At 2x text the row sits below the
  // fold inside the dialog, so bring it into view first.
  await t.scrollUntilVisible(
    find.byKey(const Key('admin-role-flow-branch')),
    200,
    scrollable: find.byType(Scrollable).last,
  );
  await t.tap(find.byKey(const Key('admin-role-flow-branch')));
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
  await t.tap(find.text(nextLabel));
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
}

void main() {
  setUpAll(loadRenderFonts);

  test('the REGION_REQUIRED refusal becomes a sentence, not "something went wrong"', () {
    final en = AppLocalizationsEn();
    final ar = AppLocalizationsAr();
    final error = Exception(
      'REGION_REQUIRED: promoting a member to admin needs the branch the admin '
      'will run',
    );
    expect(adminActionErrorMessage(en, error), en.adminRegionRequiredSentence);
    expect(adminActionErrorMessage(en, error), isNot(en.somethingWentWrong));
    expect(adminActionErrorMessage(ar, error), ar.adminRegionRequiredSentence);
    expect(adminActionErrorMessage(ar, error), isNot(ar.somethingWentWrong));
  });

  for (final locale in const [Locale('ar'), Locale('en')]) {
    for (final scale in const [1.0, 2.0]) {
      testWidgets(
        'the promotion confirm step, ${locale.languageCode}, text ${scale}x',
        (t) async {
          // A 390x844 logical frame rendered at 2x: the frames are pixels.
          t.view.physicalSize = const Size(780, 1688);
          t.view.devicePixelRatio = 2;
          addTearDown(t.view.resetPhysicalSize);
          addTearDown(t.view.resetDevicePixelRatio);

          await t.pumpWidget(
            _app(
              locale: locale,
              scale: scale,
              assignRole: (role, regionId) async {},
            ),
          );
          await _openConfirmStep(
            t,
            locale.languageCode == 'ar'
                ? AppLocalizationsAr().next
                : AppLocalizationsEn().next,
          );
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile(
              'goldens/admin_role_promotion_confirm_${locale.languageCode}_${scale == 1.0 ? '1x' : '2x'}.png',
            ),
          );
        },
      );
    }
  }

  testWidgets('the server refusing REGION_REQUIRED, ar, text 1x', (t) async {
    t.view.physicalSize = const Size(780, 1688);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);

    await t.pumpWidget(
      _app(
        locale: const Locale('ar'),
        scale: 1,
        assignRole: (role, regionId) async => throw Exception(
          'REGION_REQUIRED: promoting a member to admin needs the branch the '
          'admin will run',
        ),
      ),
    );
    await _openConfirmStep(t, AppLocalizationsAr().next);
    await t.tap(find.text(AppLocalizationsAr().confirm));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));

    final ar = AppLocalizationsAr();
    expect(find.text(ar.adminRegionRequiredSentence), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile(
        'goldens/admin_role_promotion_region_required_ar_1x.png',
      ),
    );
  });
}
