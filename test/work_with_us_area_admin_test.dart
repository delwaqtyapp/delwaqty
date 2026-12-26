import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/features/_shared/regions/domain/entities/region.dart';
import 'package:delwaqty/features/customer/work_with_us/data/work_request_repository.dart';
import 'package:delwaqty/features/customer/work_with_us/presentation/work_with_us_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The fourth «اعمل معنا» option: area admin, last, with a region, the owner's
/// terms and the applicant's reason.
///
/// Three properties the owner asked for and one refusal that will be hit by a
/// real applicant on the first day:
///   * the option is drawn LAST, after merchant and captain;
///   * when the owner has published no terms the form says so in its own
///     sentence instead of failing quietly (area_admin_terms_active returns
///     zero rows until terms exist);
///   * submitting sends the region, the accepted terms version and the reason
///     through submit_area_admin_request - not submit_work_request.
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    // Unreachable on purpose: the page is driven entirely through overrides.
    await Supabase.initialize(url: 'http://127.0.0.1:1', anonKey: 'anon');
  });

  final region = Region(
    id: 'region-1',
    code: 'cairo-city',
    type: RegionType.city,
    nameAr: 'مدينة',
    createdAt: DateTime(2026),
  );

  Future<void> pumpPage(
    WidgetTester tester, {
    required _FakeWorkRequestRepository repo,
    required AreaAdminTerms? terms,
    Locale locale = const Locale('ar'),
  }) async {
    // The form is taller than the default 800x600 surface; a tall surface keeps
    // every control hittable without depending on a scroll position.
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workRequestRepositoryProvider.overrideWithValue(repo),
          latestWorkRequestProvider.overrideWith((ref) async => null),
          areaAdminTermsProvider.overrideWith((ref) async => terms),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: locale,
          home: WorkWithUsPage(
            pickRegion: () async => region,
            pickImage: () async =>
                (bytes: Uint8List.fromList(const [1, 2, 3]), name: 'id.jpg'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> chooseAreaAdmin(WidgetTester tester) async {
    final l = AppLocalizations.of(tester.element(find.byType(WorkWithUsPage)));
    await tester.tap(find.text(l.workRequestTypeAreaAdmin));
    await tester.pumpAndSettle();
  }

  testWidgets('the area-admin option is drawn after merchant and captain', (
    tester,
  ) async {
    await pumpPage(
      tester,
      repo: _FakeWorkRequestRepository(),
      terms: const AreaAdminTerms(
        version: 3,
        baseSharePct: 33.33,
        maxSharePct: 50,
      ),
    );
    final l = AppLocalizations.of(tester.element(find.byType(WorkWithUsPage)));

    final driverY = tester.getTopLeft(find.text(l.workRequestTypeDriver)).dy;
    final merchantY = tester
        .getTopLeft(find.text(l.workRequestTypeMerchant))
        .dy;
    final areaY = tester.getTopLeft(find.text(l.workRequestTypeAreaAdmin)).dy;

    expect(driverY, lessThan(merchantY));
    expect(
      areaY,
      greaterThan(merchantY),
      reason:
          'the owner asked for admin to come last, after merchant and captain',
    );
  });

  testWidgets('no active terms is said in words, and nothing is sent', (
    tester,
  ) async {
    final repo = _FakeWorkRequestRepository();
    await pumpPage(tester, repo: repo, terms: null);
    await chooseAreaAdmin(tester);

    final l = AppLocalizations.of(tester.element(find.byType(WorkWithUsPage)));
    expect(
      find.text(l.workWithUsAreaAdminTermsClosed),
      findsOneWidget,
      reason:
          'zero rows from area_admin_terms_active is a refusal, not a failure',
    );
    expect(find.byKey(const ValueKey('area_admin_terms')), findsNothing);
    expect(repo.submitted, isEmpty);
  });

  testWidgets('submit sends region, accepted terms version and the reason', (
    tester,
  ) async {
    final repo = _FakeWorkRequestRepository();
    await pumpPage(
      tester,
      repo: repo,
      terms: const AreaAdminTerms(
        version: 7,
        baseSharePct: 33.33,
        maxSharePct: 50,
        notesAr: 'شروط الدور',
      ),
    );
    await chooseAreaAdmin(tester);
    final l = AppLocalizations.of(tester.element(find.byType(WorkWithUsPage)));

    await tester.tap(find.byKey(const ValueKey('region_tile')));
    await tester.pumpAndSettle();
    expect(find.text('مدينة'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('why_field')),
      'عشان أخدم منطقتي وأكبر المنصة',
    );
    await tester.enterText(find.byType(TextField).first, 'أحمد علي');

    await tester.tap(find.byKey(const ValueKey('doc_id_card')));
    await tester.pumpAndSettle();

    await tester.tap(find.text(l.workWithUsAreaAdminTermsAccept));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('work_submit')));
    await tester.pumpAndSettle();

    expect(repo.submitted, hasLength(1));
    final sent = repo.submitted.single;
    expect(sent['displayName'], 'أحمد علي');
    expect(sent['regionId'], 'region-1');
    expect(sent['termsVersion'], '7');
    expect(sent['why'], 'عشان أخدم منطقتي وأكبر المنصة');
    expect(sent['idCardPath'], isNotEmpty);
  });
}

class _FakeWorkRequestRepository extends WorkRequestRepository {
  _FakeWorkRequestRepository() : super(Supabase.instance.client);

  final List<Map<String, Object?>> submitted = [];

  @override
  Future<WorkRequest?> latest() async => null;

  @override
  Future<String> uploadDocument({
    required String kind,
    required Uint8List bytes,
    required String fileName,
  }) async => 'uid-1/work_request/1_$kind.jpg';

  @override
  Future<void> removeDocuments(List<String> paths) async {}

  @override
  Future<void> submitAreaAdmin({
    required String displayName,
    required String idCardPath,
    required String regionId,
    required String termsVersion,
    required String why,
    String? contactPhone,
  }) async {
    submitted.add({
      'displayName': displayName,
      'idCardPath': idCardPath,
      'regionId': regionId,
      'termsVersion': termsVersion,
      'why': why,
    });
  }
}
