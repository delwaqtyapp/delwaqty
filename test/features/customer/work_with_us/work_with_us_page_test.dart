import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/_shared/regions/domain/entities/region.dart';
import 'package:delwaqty/features/customer/work_with_us/data/work_request_repository.dart';
import 'package:delwaqty/features/customer/work_with_us/presentation/work_approval_popup.dart';
import 'package:delwaqty/features/customer/work_with_us/presentation/work_with_us_options.dart';
import 'package:delwaqty/features/customer/work_with_us/presentation/work_with_us_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

class _FakeRepo implements WorkRequestRepository {
  _FakeRepo(this.latestRequest);
  WorkRequest? latestRequest;
  final uploads = <String>[];
  Map<String, Object?>? submitted;
  Map<String, Object?>? areaAdminSubmitted;
  String? cancelled;
  bool failSubmit = false;
  final removed = <String>[];

  @override
  Future<WorkRequest?> latest() async => latestRequest;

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
  Future<void> submit({
    required String accountType,
    required String service,
    required String displayName,
    String? idCardPath,
    String? drivingLicensePath,
    String? tradeLicensePath,
    String? commercialRegisterPath,
  }) async {
    if (failSubmit) {
      throw const WorkRequestException(WorkRequestFailure.rateLimited);
    }
    submitted = {
      'type': accountType,
      'service': service,
      'name': displayName,
      'id': idCardPath,
      'dl': drivingLicensePath,
    };
    latestRequest = WorkRequest(
      id: 'r1',
      accountType: accountType,
      service: service,
      displayName: displayName,
      status: 'pending',
    );
  }

  @override
  Future<String?> activeAreaAdminTermsVersion() async => '3';

  @override
  Future<void> submitAreaAdmin({
    required String displayName,
    required String idCardPath,
    required String regionId,
    required String termsVersion,
    String? why,
    String? contactPhone,
  }) async {
    areaAdminSubmitted = {
      'name': displayName,
      'id': idCardPath,
      'region': regionId,
      'terms': termsVersion,
      'why': why,
    };
    latestRequest = WorkRequest(
      id: 'r2',
      accountType: 'area_admin',
      service: 'area_admin',
      displayName: displayName,
      status: 'pending',
    );
  }

  @override
  Future<void> cancel(String id) async {
    cancelled = id;
    latestRequest = null;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Widget _app(
  _FakeRepo repo, {
  Brightness b = Brightness.light,
  Future<Region?> Function()? pickRegion,
}) => ProviderScope(
  overrides: [workRequestRepositoryProvider.overrideWithValue(repo)],
  child: MaterialApp(
    theme: ThemeData(brightness: b),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('ar'),
    home: WorkWithUsPage(
      pickImage: () async =>
          (bytes: Uint8List.fromList([1, 2, 3]), name: 'a.jpg'),
      pickRegion: pickRegion,
    ),
  ),
);

void main() {
  test('option tables match migration 474', () {
    expect(workServicesFor(WorkAccountType.driver), [
      'motorcycle',
      'tuk_tuk',
      'tricycle',
      'car',
    ]);
    expect(WorkAccountType.provider.needsIdCard, isFalse);
    expect(WorkAccountType.driver.needsIdCard, isTrue);
    expect(WorkAccountType.merchant.needsIdCard, isTrue);
    expect(workServicesFor(WorkAccountType.merchant), contains('restaurant'));
    expect(workServicesFor(WorkAccountType.provider), contains('plumbing'));
    expect(WorkAccountType.areaAdmin.code, 'area_admin');
    expect(WorkAccountType.areaAdmin.needsIdCard, isTrue);
    expect(workServicesFor(WorkAccountType.areaAdmin), ['area_admin']);
  });

  testWidgets('captain: ID photo is mandatory, then the request is sent', (
    t,
  ) async {
    t.view.physicalSize = const Size(900, 3000);
    addTearDown(t.view.resetPhysicalSize);
    final repo = _FakeRepo(null);
    await t.pumpWidget(_app(repo));
    await t.pumpAndSettle();
    expect(find.text('اعمل معنا'), findsOneWidget);
    await t.tap(find.text('كابتن توصيل'));
    await t.pumpAndSettle();
    await t.tap(find.byType(DropdownButton<String>));
    await t.pumpAndSettle();
    await t.tap(find.text('موتوسيكل').last);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Ahmed');
    await t.ensureVisible(find.byKey(const ValueKey('work_submit')));
    await t.tap(find.byKey(const ValueKey('work_submit')));
    await t.pumpAndSettle();
    expect(find.text('صورة البطاقة مطلوبة.'), findsOneWidget);
    expect(repo.submitted, isNull);

    await t.tap(find.byKey(const ValueKey('doc_id_card')));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const ValueKey('work_submit')));
    await t.tap(find.byKey(const ValueKey('work_submit')));
    await t.pumpAndSettle();
    expect(repo.uploads, ['id_card']);
    expect(repo.submitted!['type'], 'driver');
    expect(repo.submitted!['service'], 'motorcycle');
    expect(repo.submitted!['id'], isNotNull);
    expect(find.text('طلبك قيد المراجعة'), findsOneWidget);
  });

  testWidgets('merchant list offers advertising and it is submitted', (
    t,
  ) async {
    t.view.physicalSize = const Size(900, 3000);
    addTearDown(t.view.resetPhysicalSize);
    final repo = _FakeRepo(null);
    await t.pumpWidget(_app(repo));
    await t.pumpAndSettle();
    await t.tap(find.text('تاجر'));
    await t.pumpAndSettle();
    await t.tap(find.byType(DropdownButton<String>));
    await t.pumpAndSettle();
    expect(find.text('إعلان وترويج'), findsWidgets);
    await t.tap(find.text('إعلان وترويج').last);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Ads Co');
    await t.tap(find.byKey(const ValueKey('doc_id_card')));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const ValueKey('work_submit')));
    await t.tap(find.byKey(const ValueKey('work_submit')));
    await t.pumpAndSettle();
    expect(repo.submitted!['type'], 'merchant');
    expect(repo.submitted!['service'], 'advertising');
  });

  testWidgets('provider needs no documents and sees no ID tile', (t) async {
    t.view.physicalSize = const Size(900, 3000);
    addTearDown(t.view.resetPhysicalSize);
    final repo = _FakeRepo(null);
    await t.pumpWidget(_app(repo));
    await t.pumpAndSettle();
    await t.tap(find.text('تاجر (خدمات)'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('doc_id_card')), findsNothing);
    await t.tap(find.byType(DropdownButton<String>));
    await t.pumpAndSettle();
    await t.tap(find.text('سباكة').last);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Sabaka');
    await t.ensureVisible(find.byKey(const ValueKey('work_submit')));
    await t.tap(find.byKey(const ValueKey('work_submit')));
    await t.pumpAndSettle();
    expect(repo.submitted!['type'], 'provider');
    expect(repo.submitted!['id'], isNull);
  });

  testWidgets('pending request shows status and can be cancelled', (t) async {
    final repo = _FakeRepo(
      const WorkRequest(
        id: 'r9',
        accountType: 'merchant',
        service: 'cafe',
        displayName: 'X',
        status: 'pending',
      ),
    );
    await t.pumpWidget(_app(repo));
    await t.pumpAndSettle();
    expect(find.text('طلبك قيد المراجعة'), findsOneWidget);
    await t.tap(find.text('إلغاء الطلب'));
    await t.pumpAndSettle();
    expect(repo.cancelled, 'r9');
    expect(find.text('إرسال الطلب'), findsOneWidget);
  });

  for (final b in Brightness.values) {
    testWidgets('rejection reason is legible in ${b.name} theme', (t) async {
      final repo = _FakeRepo(
        const WorkRequest(
          id: 'r8',
          accountType: 'driver',
          service: 'car',
          displayName: 'X',
          status: 'rejected',
          rejectionReason: 'سبب',
        ),
      );
      await t.pumpWidget(_app(repo, b: b));
      await t.pumpAndSettle();
      final w = t.widget<Text>(find.textContaining('سبب'));
      final c = w.style!.color!;
      expect(
        c,
        b == Brightness.dark
            ? const Color(0xFFFFDAD6)
            : const Color(0xFF7A1812),
      );
    });
  }

  for (final c in const [
    ('driver', 'تحميل تطبيق الكابتن', 'كابتن توصيل'),
    ('merchant', 'تحميل تطبيق التاجر', 'تاجر'),
    ('provider', 'تحميل تطبيق مقدّم الخدمة', 'مقدّم خدمة'),
  ]) {
    testWidgets('approval celebration for ${c.$1}', (t) async {
      await t.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ar'),
          home: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => showWorkApprovedDialog(
                ctx,
                WorkRequest(
                  id: 'a',
                  accountType: c.$1,
                  service: 'x',
                  displayName: 'x',
                  status: 'approved',
                ),
              ),
              child: const Text('go'),
            ),
          ),
        ),
      );
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      expect(find.textContaining('مبروك!'), findsOneWidget);
      expect(find.text('تمت الموافقة على طلبك.'), findsOneWidget);
      expect(
        find.text('أصبح بإمكانك الآن العمل معنا بصفتك ${c.$3}.'),
        findsOneWidget,
      );
      expect(find.text(c.$2), findsOneWidget);
      expect(
        find.byKey(const ValueKey('work_approved_download')),
        findsOneWidget,
      );
      await t.tap(find.byKey(const ValueKey('work_approved_close')));
      await t.pumpAndSettle();
      expect(find.textContaining('مبروك!'), findsNothing);
    });
  }

  testWidgets('approval celebration fits a small phone with large text (EN)', (
    t,
  ) async {
    t.view.physicalSize = const Size(640, 900);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        builder: (c, w) => MediaQuery(
          data: MediaQuery.of(c)
              .copyWith(textScaler: const TextScaler.linear(1.6)),
          child: w!,
        ),
        home: Builder(
          builder: (ctx) => TextButton(
            onPressed: () => showWorkApprovedDialog(
              ctx,
              const WorkRequest(
                id: 'a',
                accountType: 'driver',
                service: 'x',
                displayName: 'x',
                status: 'approved',
              ),
            ),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.textContaining('Congratulations!'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('approval celebration later link closes it', (t) async {
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('ar'),
        home: Builder(
          builder: (ctx) => TextButton(
            onPressed: () => showWorkApprovedDialog(
              ctx,
              const WorkRequest(
                id: 'a',
                accountType: 'driver',
                service: 'x',
                displayName: 'x',
                status: 'approved',
              ),
            ),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await t.tap(find.text('لاحقًا'));
    await t.pumpAndSettle();
    expect(find.textContaining('مبروك!'), findsNothing);
  });

  testWidgets('files of a request that failed to save are removed (#408)', (
    t,
  ) async {
    t.view.physicalSize = const Size(900, 3000);
    addTearDown(t.view.resetPhysicalSize);
    final repo = _FakeRepo(null)..failSubmit = true;
    await t.pumpWidget(_app(repo));
    await t.pumpAndSettle();
    await t.tap(find.text('كابتن توصيل'));
    await t.pumpAndSettle();
    await t.tap(find.byType(DropdownButton<String>));
    await t.pumpAndSettle();
    await t.tap(find.text('موتوسيكل').last);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Ahmed');
    await t.tap(find.byKey(const ValueKey('doc_id_card')));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const ValueKey('work_submit')));
    await t.tap(find.byKey(const ValueKey('work_submit')));
    await t.pumpAndSettle();
    expect(repo.uploads, ['id_card']);
    expect(repo.submitted, isNull);
    expect(repo.removed, ['uid/work_request/1_id_card.jpg']);
  });

  testWidgets('area admin: no service dropdown, why is sent', (t) async {
    t.view.physicalSize = const Size(900, 3000);
    addTearDown(t.view.resetPhysicalSize);
    final repo = _FakeRepo(null);
    await t.pumpWidget(
      _app(
        repo,
        pickRegion: () async => Region(
          id: 'reg1',
          code: 'city1',
          type: RegionType.city,
          nameAr: 'المنصورة',
          createdAt: DateTime(2026),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('مدير تشغيل منطقة'));
    await t.pumpAndSettle();
    expect(find.text('الخيار الرابع والأخير'), findsOneWidget);
    expect(find.byType(DropdownButton<String>), findsNothing);
    expect(find.text('إيه الشغل؟'), findsOneWidget);
    expect(find.text('محتاج إيه؟'), findsOneWidget);
    expect(find.byKey(const ValueKey('area_admin_why')), findsOneWidget);
    await t.ensureVisible(find.byKey(const ValueKey('work_submit')));
    await t.tap(find.byKey(const ValueKey('work_submit')));
    await t.pumpAndSettle();
    expect(find.text('اكتب اسمك الكامل.'), findsOneWidget);
    expect(repo.areaAdminSubmitted, isNull);
    await t.enterText(find.byType(TextField).first, 'Ahmed');
    await t.tap(find.byKey(const ValueKey('area_admin_region')));
    await t.pumpAndSettle();
    expect(find.text('المنصورة'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('doc_id_card')));
    await t.pumpAndSettle();
    await t.enterText(
      find.byKey(const ValueKey('area_admin_why')),
      'بحب منطقتي',
    );
    await t.tap(find.byKey(const ValueKey('area_admin_terms')));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const ValueKey('work_submit')));
    await t.tap(find.byKey(const ValueKey('work_submit')));
    await t.pumpAndSettle();
    expect(repo.areaAdminSubmitted!['region'], 'reg1');
    expect(repo.areaAdminSubmitted!['why'], 'بحب منطقتي');
    expect(repo.areaAdminSubmitted!['terms'], '3');
    expect(find.text('طلبك قيد المراجعة'), findsOneWidget);
  });
}
