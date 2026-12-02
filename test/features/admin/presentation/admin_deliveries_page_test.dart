import 'package:delwaqty/features/admin/domain/entities/admin_models.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_deliveries_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/l10n/app_localizations_ar.dart';
import 'package:delwaqty/services/admin/admin_providers.dart';
import 'package:delwaqty/services/admin/admin_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart' show setGoldenViewport;

class _FakeAdminService implements AdminService {
  _FakeAdminService(this.refusal);
  final String refusal;
  final calls = <List<String?>>[];

  @override
  Future<List<DeliveryModel>> getRecentDeliveries({
    String? serviceType,
  }) async => [
    for (final s in ['searching', 'matched', 'inTrip', 'completed'])
      DeliveryModel(
        id: 'id-$s',
        serviceType: 'courier',
        status: s,
        senderName: 'مطعم الأمل',
        receiverName: 'أحمد',
        itemDescription: 'طلب $s',
        pickupLatitude: 30,
        pickupLongitude: 31,
        dropoffLatitude: 30.1,
        dropoffLongitude: 31.1,
        createdAt: DateTime(2026, 12, 2, 12),
      ),
  ];

  @override
  Future<DeliveryStatusResult> updateDeliveryStatus(
    String deliveryId,
    String status, {
    String? reason,
  }) async {
    calls.add([deliveryId, status, reason]);
    return DeliveryStatusResult(ok: false, code: refusal);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<_FakeAdminService> _pump(
  WidgetTester tester, {
  required bool dark,
  String refusal = 'DRIVER_REQUIRED',
}) async {
  setGoldenViewport(tester, size: const Size(640, 1280), devicePixelRatio: 2);
  final fake = _FakeAdminService(refusal);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [adminServiceProvider.overrideWithValue(fake)],
      child: MaterialApp(
        locale: const Locale('ar'),
        theme: ThemeData(
          brightness: dark ? Brightness.dark : Brightness.light,
          fontFamily: 'Cairo',
        ),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (c, ch) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(1.0)),
          child: ch!,
        ),
        home: const AdminDeliveriesPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return fake;
}

void main() {
  final ar = AppLocalizationsAr();

  testWidgets('a coded refusal shows its localized message, not a raw code', (
    tester,
  ) async {
    final fake = await _pump(tester, dark: false);
    // first row (searching): menu offers matched (labelled confirm)
    await tester.tap(find.text(ar.updateStatus).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(ar.confirm).last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'سبب');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(fake.calls.single[2], 'سبب');
    expect(find.text(ar.adminOrderMsgDriverRequired), findsOneWidget);
    expect(find.text('DRIVER_REQUIRED'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
