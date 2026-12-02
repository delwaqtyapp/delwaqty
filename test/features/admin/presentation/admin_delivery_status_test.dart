import 'package:delwaqty/features/admin/presentation/pages/admin_deliveries_page.dart';
import 'package:delwaqty/l10n/app_localizations_ar.dart';
import 'package:delwaqty/l10n/app_localizations_en.dart';
import 'package:delwaqty/services/admin/admin_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// rides.status allows exactly these values; the old menu offered
// 'delivered', 'picked_up' and 'confirmed', none of which is a rides
// status — the write failed in the DB while the UI reported success.
const _allowed = [
  'searching',
  'matched',
  'arrived',
  'inTrip',
  'completed',
  'cancelled',
];

void main() {
  final cs = ColorScheme.fromSeed(seedColor: Colors.blue);

  test('every rides status has a localized label, never the raw value', () {
    final en = AppLocalizationsEn();
    final ar = AppLocalizationsAr();
    for (final s in _allowed) {
      expect(adminDeliveryStatusLabel(s, en), isNot(s), reason: s);
      expect(adminDeliveryStatusLabel(s, ar), isNot(s), reason: s);
    }
    // The old menu values are not rides statuses and get no label.
    expect(adminDeliveryStatusLabel('delivered', en), 'delivered');
    expect(adminDeliveryStatusLabel('picked_up', en), 'picked_up');
    expect(adminDeliveryStatusLabel('confirmed', en), 'confirmed');
  });

  test('only the legal next states are offered (migration 602)', () {
    expect(adminDeliveryActions('searching'), ['matched', 'cancelled']);
    expect(adminDeliveryActions('matched'), ['arrived', 'cancelled']);
    expect(adminDeliveryActions('arrived'), ['inTrip', 'cancelled']);
    expect(adminDeliveryActions('inTrip'), ['completed']);
    expect(adminDeliveryActions('completed'), isEmpty);
    expect(adminDeliveryActions('cancelled'), isEmpty);
    expect(adminDeliveryActions('delivered'), isEmpty);
    expect(adminDeliveryActions('whatever'), isEmpty);
    for (final s in _allowed) {
      for (final target in adminDeliveryActions(s)) {
        expect(_allowed, contains(target), reason: '$s -> $target');
      }
    }
  });

  test('terminal deliveries offer no status actions', () {
    for (final st in ['completed', 'cancelled']) {
      expect(adminDeliveryActions(st), isEmpty, reason: st);
    }
  });

  test('every RPC code maps to a localized message, never the raw code', () {
    const codes = [
      'UNAUTHENTICATED',
      'NOT_FOUND',
      'FORBIDDEN',
      'INVALID_STATUS',
      'TERMINAL_STATE',
      'INVALID_TRANSITION',
      'DRIVER_REQUIRED',
      'MISSING_REASON',
      'LINKED_TO_ORDER',
      'NOT_A_DELIVERY',
      'PROOF_REQUIRED',
      'PAYMENT_SETTLED',
      'IN_CUSTODY',
    ];
    final en = AppLocalizationsEn();
    final ar = AppLocalizationsAr();
    final seen = <String>{};
    for (final c in codes) {
      final e = adminDeliveryStatusMessage(c, en);
      expect(e, isNot(en.somethingWentWrong), reason: c);
      expect(e, isNot(c));
      expect(adminDeliveryStatusMessage(c, ar), isNot(ar.somethingWentWrong));
      expect(seen.add(e), isTrue, reason: 'distinct message for $c');
    }
    expect(adminDeliveryStatusMessage('WHATEVER', en), en.somethingWentWrong);
  });

  test('DeliveryStatusResult: ok only when the RPC says ok', () {
    expect(DeliveryStatusResult.fromRpc({'ok': true, 'code': 'OK'}).ok, isTrue);
    final f = DeliveryStatusResult.fromRpc({
      'ok': false,
      'code': 'INVALID_TRANSITION',
    });
    expect([f.ok, f.code], [false, 'INVALID_TRANSITION']);
    expect(DeliveryStatusResult.fromRpc(const {}).code, 'ERROR');
  });
}
