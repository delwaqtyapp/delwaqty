import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/_shared/regions/domain/entities/region.dart';
import 'package:delwaqty/features/customer/work_with_us/data/work_request_repository.dart';
import 'package:delwaqty/features/customer/work_with_us/presentation/work_with_us_options.dart';
import 'package:delwaqty/features/customer/work_with_us/presentation/work_with_us_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The fourth door: area admin plus the applicant's own words. The first
/// three doors are covered by work_with_us_page_test.dart; this file is
/// about what the fourth one asks for and what it sends. Adapted from the
/// wider widget coverage in PR #1790 to this PR's strings and terms
/// contract ('unpublished' when no terms are published yet).
class _FakeRepo implements WorkRequestRepository {
  _FakeRepo({this.termsVersion = '1', this.failWith});

  final String? termsVersion;
  final WorkRequestFailure? failWith;
  WorkRequest? latestRequest;
  Map<String, Object?>? areaSubmitted;
  final uploads = <String>[];
  final removed = <String>[];

  @override
  Future<WorkRequest?> latest() async => latestRequest;

  @override
  Future<String?> activeAreaAdminTermsVersion() async => termsVersion;

  @override
  Future<String> uploadDocument({
    required String kind,
    required Uint8List bytes,
    required String fileName,
  }) async {
    uploads.add(kind);
    return 'uid/work_request/1_$kind.jpg';
  }

  @override
  Future<void> removeDocuments(List<String> paths) async {
    removed.addAll(paths);
  }

  @override
  Future<void> submitAreaAdmin({
    required String displayName,
    required String idCardPath,
    required String regionId,
    required String termsVersion,
    String? why,
    String? contactPhone,
  }) async {
    final failure = failWith;
    if (failure != null) throw WorkRequestException(failure);
    areaSubmitted = {
      'name': displayName,
      'id': idCardPath,
      'region': regionId,
      'terms': termsVersion,
      'why': why,
    };
    latestRequest = WorkRequest(
      id: 'r1',
      accountType: 'area_admin',
      service: 'area_admin',
      displayName: displayName,
      status: 'pending',
    );
  }

  @override
  Future<void> submit({
    required String accountType,
    required String service,
    required String displayName,
    String? idCardPath,
    String? drivingLicensePath,
    String? tradeLicensePath,
    String? commercialRegisterPath,
  }) async {
    throw StateError('the fourth door must not call submit_work_request');
  }

  @override
  Future<void> cancel(String id) async {}

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Region _region(RegionType type, String id, String name) => Region(
  id: id,
  code: id.toUpperCase(),
  type: type,
  nameAr: name,
  nameEn: name,
  createdAt: DateTime(2026, 1, 1),
);

Widget _app(
  _FakeRepo repo, {
  Region? picked,
  Locale locale = const Locale('ar'),
}) => ProviderScope(
  overrides: [workRequestRepositoryProvider.overrideWithValue(repo)],
  child: MaterialApp(
    theme: ThemeData(brightness: Brightness.light),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    home: WorkWithUsPage(
      pickImage: () async =>
          (bytes: Uint8List.fromList([1, 2, 3]), name: 'a.jpg'),
      pickRegion: () async => picked,
    ),
  ),
);

void _tall(WidgetTester t) {
  t.view.physicalSize = const Size(1100, 3600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
}

Future<void> _tapKey(WidgetTester t, String key) async {
  final finder = find.byKey(ValueKey(key));
  await t.ensureVisible(finder);
  await t.pumpAndSettle();
  await t.tap(finder);
  await t.pumpAndSettle();
}

Future<void> _tapAreaAdmin(WidgetTester t) async {
  await t.tap(find.text('مدير تشغيل منطقة'));
  await t.pumpAndSettle();
}

Future<void> _fillName(WidgetTester t, [String name = 'أحمد علي']) async {
  await t.enterText(find.byType(TextField).first, name);
  await t.pumpAndSettle();
}

/// Name, ID photo, region and terms: everything the fourth door requires
/// before a submit can reach the repository.
Future<void> _fillRequired(WidgetTester t) async {
  await _tapAreaAdmin(t);
  await _fillName(t);
  await _tapKey(t, 'doc_id_card');
  await _tapKey(t, 'area_admin_region');
  await _tapKey(t, 'area_admin_terms');
}

void main() {
  test('the fourth option carries the area-admin code and asks for an ID', () {
    expect(WorkAccountType.values.last, WorkAccountType.areaAdmin);
    expect(WorkAccountType.areaAdmin.code, 'area_admin');
    expect(WorkAccountType.areaAdmin.needsIdCard, isTrue);
    expect(workServicesFor(WorkAccountType.areaAdmin), ['area_admin']);
    // The other three keep the behaviour they had before the fourth existed.
    expect(WorkAccountType.provider.needsIdCard, isFalse);
    expect(workServicesFor(WorkAccountType.merchant), contains('restaurant'));
  });

  testWidgets('the fourth door is drawn last', (t) async {
    _tall(t);
    await t.pumpWidget(_app(_FakeRepo()));
    await t.pumpAndSettle();

    final driver = t.getTopLeft(find.text('كابتن توصيل')).dy;
    final merchant = t.getTopLeft(find.text('تاجر')).dy;
    final provider = t.getTopLeft(find.text('تاجر (خدمات)')).dy;
    final admin = t.getTopLeft(find.text('مدير تشغيل منطقة')).dy;
    expect(driver, lessThan(merchant));
    expect(merchant, lessThan(provider));
    expect(provider, lessThan(admin));
    expect(find.text('الخيار الرابع والأخير'), findsOneWidget);
  });

  testWidgets('the fourth door asks for a region, the terms and a why', (
    t,
  ) async {
    _tall(t);
    await t.pumpWidget(_app(_FakeRepo()));
    await t.pumpAndSettle();
    await _tapAreaAdmin(t);

    // The role is explained before anything is asked.
    expect(find.text('إيه الشغل؟'), findsOneWidget);
    expect(find.text('محتاج إيه؟'), findsOneWidget);
    // A region picker replaces the service dropdown.
    expect(find.byType(DropdownButton<String>), findsNothing);
    expect(find.byKey(const ValueKey('area_admin_region')), findsOneWidget);
    expect(find.text('اختر المنطقة'), findsOneWidget);
    expect(find.text('أوافق على شروط مدير تشغيل المنطقة.'), findsOneWidget);
    // The applicant's own words, with the hint the founder asked for.
    expect(find.byKey(const ValueKey('area_admin_why')), findsOneWidget);
    expect(find.text('ليه عايز تشتغل معانا؟'), findsOneWidget);
    expect(find.text('اكتب بكلامك العادي. مفيش إجابة غلط.'), findsOneWidget);
    expect(find.text('هنراجع طلبك ونكلمك على نفس الرقم.'), findsOneWidget);
  });

  testWidgets('the fourth door renders in English', (t) async {
    _tall(t);
    await t.pumpWidget(_app(_FakeRepo(), locale: const Locale('en')));
    await t.pumpAndSettle();
    await t.tap(find.text('Area operations manager'));
    await t.pumpAndSettle();

    expect(find.text('The fourth and last option'), findsOneWidget);
    expect(find.text('What is the job?'), findsOneWidget);
    expect(find.text('What do you need?'), findsOneWidget);
    expect(find.text('Why do you want to work with us?'), findsOneWidget);
  });

  testWidgets('a region is required before the request goes', (t) async {
    _tall(t);
    final repo = _FakeRepo();
    await t.pumpWidget(_app(repo));
    await t.pumpAndSettle();
    await _tapAreaAdmin(t);
    await _fillName(t);
    await _tapKey(t, 'doc_id_card');
    await _tapKey(t, 'work_submit');

    expect(find.text('اختر المنطقة أولًا.'), findsOneWidget);
    expect(repo.areaSubmitted, isNull);
  });

  testWidgets('a governorate is refused at the picker', (t) async {
    _tall(t);
    final repo = _FakeRepo();
    await t.pumpWidget(
      _app(repo, picked: _region(RegionType.governorate, 'g1', 'القاهرة')),
    );
    await t.pumpAndSettle();
    await _tapAreaAdmin(t);
    await _tapKey(t, 'area_admin_region');

    expect(find.text('اختر مدينة أو مركز أو منطقة.'), findsOneWidget);
    // Nothing was selected, so the tile still shows the empty state.
    expect(find.text('اختر المنطقة'), findsOneWidget);
  });

  testWidgets('the terms must be accepted before the request goes', (t) async {
    _tall(t);
    final repo = _FakeRepo();
    await t.pumpWidget(
      _app(repo, picked: _region(RegionType.city, 'r1', 'مدينة الاختبار')),
    );
    await t.pumpAndSettle();
    await _tapAreaAdmin(t);
    await _fillName(t);
    await _tapKey(t, 'doc_id_card');
    await _tapKey(t, 'area_admin_region');
    await _tapKey(t, 'work_submit');

    expect(find.text('وافق على الشروط أولًا.'), findsOneWidget);
    expect(repo.areaSubmitted, isNull);
  });

  testWidgets(
    'the whole fourth door sends the region, the version and the why',
    (t) async {
      _tall(t);
      final repo = _FakeRepo();
      await t.pumpWidget(
        _app(repo, picked: _region(RegionType.village, 'r1', 'قرية الاختبار')),
      );
      await t.pumpAndSettle();
      await _fillRequired(t);
      await t.enterText(
        find.byKey(const ValueKey('area_admin_why')),
        '  عايز أظبط منطقتي  ',
      );
      await t.pumpAndSettle();
      await _tapKey(t, 'work_submit');

      expect(repo.uploads, ['id_card']);
      expect(repo.areaSubmitted, {
        'name': 'أحمد علي',
        'id': 'uid/work_request/1_id_card.jpg',
        'region': 'r1',
        'terms': '1',
        'why': 'عايز أظبط منطقتي',
      });
      // The pending card reads as the role alone, not the role twice: the
      // pinned 'area_admin' service is not a service the applicant picked.
      expect(find.text('طلبك قيد المراجعة'), findsOneWidget);
      expect(find.text('مدير تشغيل منطقة'), findsOneWidget);
      expect(find.text('مدير تشغيل منطقة - مدير تشغيل منطقة'), findsNothing);
    },
  );

  testWidgets('an empty why is sent as NULL, not as an empty string', (
    t,
  ) async {
    _tall(t);
    final repo = _FakeRepo();
    await t.pumpWidget(
      _app(repo, picked: _region(RegionType.city, 'r1', 'مدينة الاختبار')),
    );
    await t.pumpAndSettle();
    await _fillRequired(t);
    await t.enterText(find.byKey(const ValueKey('area_admin_why')), '   ');
    await t.pumpAndSettle();
    await _tapKey(t, 'work_submit');

    expect(repo.areaSubmitted?['why'], isNull);
  });

  testWidgets(
    'with no terms published the door stays open and records unpublished',
    (t) async {
      _tall(t);
      final repo = _FakeRepo(termsVersion: null);
      await t.pumpWidget(
        _app(repo, picked: _region(RegionType.city, 'r1', 'مدينة الاختبار')),
      );
      await t.pumpAndSettle();
      await _fillRequired(t);
      await _tapKey(t, 'work_submit');

      expect(repo.areaSubmitted, isNotNull);
      expect(repo.areaSubmitted?['terms'], 'unpublished');
    },
  );

  for (final (failure, text) in [
    (WorkRequestFailure.alreadyAreaAdmin, 'انت مسؤول منطقة بالفعل.'),
    (WorkRequestFailure.invalidRegion, 'اختر مدينة أو مركز أو منطقة.'),
    (WorkRequestFailure.termsRequired, 'وافق على الشروط أولًا.'),
  ]) {
    testWidgets('a server refusal reads as its reason: $failure', (t) async {
      _tall(t);
      final repo = _FakeRepo(failWith: failure);
      await t.pumpWidget(
        _app(repo, picked: _region(RegionType.city, 'r1', 'مدينة الاختبار')),
      );
      await t.pumpAndSettle();
      await _fillRequired(t);
      await _tapKey(t, 'work_submit');

      expect(find.text(text), findsOneWidget);
      expect(repo.areaSubmitted, isNull);
      // The uploaded ID photo does not stay behind a refused request.
      expect(repo.removed, ['uid/work_request/1_id_card.jpg']);
    });
  }
}
