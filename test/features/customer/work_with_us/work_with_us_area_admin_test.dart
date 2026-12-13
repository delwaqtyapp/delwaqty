import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/_shared/regions/domain/entities/region.dart';
import 'package:delwaqty/features/customer/work_with_us/data/work_request_repository.dart';
import 'package:delwaqty/features/customer/work_with_us/presentation/work_with_us_options.dart';
import 'package:delwaqty/features/customer/work_with_us/presentation/work_with_us_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The fourth door: area admin (525) plus the applicant's own words (1360).
/// The first three doors are covered by work_with_us_page_test.dart; this file
/// is about what the fourth one asks for and what it sends.
class _FakeRepo implements WorkRequestRepository {
  _FakeRepo({this.termsVersion = '1'});

  final String? termsVersion;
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
    required String? termsVersion,
    String? contactPhone,
    String? why,
  }) async {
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

Future<void> _tapAreaAdmin(WidgetTester t) async {
  await t.tap(find.text('مسؤول منطقة'));
  await t.pumpAndSettle();
}

Future<void> _fillName(WidgetTester t, [String name = 'أحمد علي']) async {
  await t.enterText(find.byType(TextFormField).first, name);
  await t.pumpAndSettle();
}

void main() {
  setUp(() {});

  test('the fourth option carries the area-admin code and asks for an ID', () {
    expect(WorkAccountType.values.last, WorkAccountType.areaAdmin);
    expect(WorkAccountType.areaAdmin.code, 'area_admin');
    expect(WorkAccountType.areaAdmin.needsIdCard, isTrue);
    // No service list: the server fixes service = 'area_admin' (525:213).
    expect(workServicesFor(WorkAccountType.areaAdmin), isEmpty);
    // The other three keep the behaviour they had before the fourth existed.
    expect(WorkAccountType.provider.needsIdCard, isFalse);
    expect(workServicesFor(WorkAccountType.merchant), contains('restaurant'));
  });

  testWidgets('the fourth door is drawn last', (t) async {
    t.view.physicalSize = const Size(1100, 3200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(_app(_FakeRepo()));
    await t.pumpAndSettle();

    final driver = t.getTopLeft(find.text('كابتن توصيل')).dy;
    final merchant = t.getTopLeft(find.text('تاجر')).dy;
    final provider = t.getTopLeft(find.text('تاجر (خدمات)')).dy;
    final admin = t.getTopLeft(find.text('مسؤول منطقة')).dy;
    expect(driver, lessThan(merchant));
    expect(merchant, lessThan(provider));
    expect(provider, lessThan(admin));
  });

  testWidgets('the fourth door asks for a region, the terms and a why', (
    t,
  ) async {
    t.view.physicalSize = const Size(1100, 3600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(_app(_FakeRepo()));
    await t.pumpAndSettle();
    await _tapAreaAdmin(t);

    // The role is explained before anything is asked.
    expect(find.textContaining('مدير تشغيل منطقة'), findsWidgets);
    // A region picker replaces the service dropdown.
    expect(find.byType(DropdownButton<String>), findsNothing);
    expect(find.byKey(const ValueKey('area_admin_region')), findsOneWidget);
    expect(find.text('اختر المنطقة'), findsOneWidget);
    // The terms version the server will be sent.
    expect(find.textContaining('النسخة 1'), findsOneWidget);
    // The applicant's own words, with the hint the founder asked for.
    expect(find.byKey(const ValueKey('area_admin_why')), findsOneWidget);
    expect(find.text('اكتب بكلامك العادي. مفيش إجابة غلط.'), findsOneWidget);
  });

  testWidgets('a region is required before the request goes', (t) async {
    t.view.physicalSize = const Size(1100, 3600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final repo = _FakeRepo();
    await t.pumpWidget(_app(repo));
    await t.pumpAndSettle();
    await _tapAreaAdmin(t);
    await _fillName(t);
    await t.tap(find.byKey(const ValueKey('doc_id_card')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('work_submit')));
    await t.pumpAndSettle();

    expect(find.text('اختر المنطقة اللي هتشتغل فيها.'), findsOneWidget);
    expect(repo.areaSubmitted, isNull);
  });

  testWidgets('a governorate is refused at the picker', (t) async {
    t.view.physicalSize = const Size(1100, 3600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final repo = _FakeRepo();
    await t.pumpWidget(
      _app(repo, picked: _region(RegionType.governorate, 'g1', 'القاهرة')),
    );
    await t.pumpAndSettle();
    await _tapAreaAdmin(t);
    await t.tap(find.byKey(const ValueKey('area_admin_region')));
    await t.pumpAndSettle();

    expect(find.text('اختار مدينة أو مركز أو حي، مش محافظة.'), findsOneWidget);
    // Nothing was selected, so the tile still shows the empty state.
    expect(find.text('اختر المنطقة'), findsOneWidget);
  });

  testWidgets('the terms must be accepted when a version is published', (
    t,
  ) async {
    t.view.physicalSize = const Size(1100, 3600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final repo = _FakeRepo();
    await t.pumpWidget(
      _app(repo, picked: _region(RegionType.city, 'r1', 'مدينة الاختبار')),
    );
    await t.pumpAndSettle();
    await _tapAreaAdmin(t);
    await _fillName(t);
    await t.tap(find.byKey(const ValueKey('doc_id_card')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('area_admin_region')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('work_submit')));
    await t.pumpAndSettle();

    expect(find.text('لازم توافق على شروط الدور الأول.'), findsOneWidget);
    expect(repo.areaSubmitted, isNull);
  });

  testWidgets(
    'the whole fourth door sends the region, the version and the why',
    (t) async {
      t.view.physicalSize = const Size(1100, 3600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final repo = _FakeRepo();
      await t.pumpWidget(
        _app(repo, picked: _region(RegionType.village, 'r1', 'قرية الاختبار')),
      );
      await t.pumpAndSettle();
      await _tapAreaAdmin(t);
      await _fillName(t);
      await t.tap(find.byKey(const ValueKey('doc_id_card')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('area_admin_region')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('area_admin_terms')));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('area_admin_why')),
        '  عايز أظبط منطقتي  ',
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('work_submit')));
      await t.pumpAndSettle();

      expect(repo.uploads, ['id_card']);
      expect(repo.areaSubmitted, {
        'name': 'أحمد علي',
        'id': 'uid/work_request/1_id_card.jpg',
        'region': 'r1',
        'terms': '1',
        'why': 'عايز أظبط منطقتي',
      });
      // The pending card reads as the role, not as a service called "other".
      expect(find.text('مسؤول منطقة'), findsWidgets);
    },
  );

  testWidgets('an empty why is sent as NULL, not as an empty string', (
    t,
  ) async {
    t.view.physicalSize = const Size(1100, 3600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final repo = _FakeRepo();
    await t.pumpWidget(
      _app(repo, picked: _region(RegionType.city, 'r1', 'مدينة الاختبار')),
    );
    await t.pumpAndSettle();
    await _tapAreaAdmin(t);
    await _fillName(t);
    await t.tap(find.byKey(const ValueKey('doc_id_card')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('area_admin_region')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('area_admin_terms')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('area_admin_why')), '   ');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('work_submit')));
    await t.pumpAndSettle();

    expect(repo.areaSubmitted?['why'], isNull);
  });

  testWidgets('with no terms published the door stays open and records NULL', (
    t,
  ) async {
    t.view.physicalSize = const Size(1100, 3600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final repo = _FakeRepo(termsVersion: null);
    await t.pumpWidget(
      _app(repo, picked: _region(RegionType.city, 'r1', 'مدينة الاختبار')),
    );
    await t.pumpAndSettle();
    await _tapAreaAdmin(t);
    expect(
      find.text('شروط الدور لسه مش منشورة. هنبعتلك نسخة الشروط قبل التفعيل.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('area_admin_terms')), findsNothing);
    await _fillName(t);
    await t.tap(find.byKey(const ValueKey('doc_id_card')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('area_admin_region')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('work_submit')));
    await t.pumpAndSettle();

    expect(repo.areaSubmitted, isNotNull);
    expect(repo.areaSubmitted!.containsKey('terms'), isTrue);
    expect(repo.areaSubmitted?['terms'], isNull);
  });
}
