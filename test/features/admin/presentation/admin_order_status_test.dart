import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_orders_page.dart';
import 'package:delwaqty/l10n/app_localizations_ar.dart';
import 'package:delwaqty/services/admin/admin_service.dart';
import 'package:delwaqty/l10n/app_localizations_en.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// orders_status_check allows exactly these values.
const _allowed = [
  'pending',
  'confirmed',
  'preparing',
  'ready',
  'delivering',
  'delivered',
  'cancelled',
];

void main() {
  final cs = ColorScheme.fromSeed(seedColor: Colors.blue);

  test('every allowed status has a localized label, never the raw value', () {
    final en = AppLocalizationsEn();
    final ar = AppLocalizationsAr();
    for (final s in _allowed) {
      expect(adminOrderStatusLabel(s, en), isNot(s), reason: s);
      expect(adminOrderStatusLabel(s, ar), isNot(s), reason: s);
    }
  });

  test('in_transit is not a DB status and gets no special color', () {
    expect(_allowed.contains('in_transit'), isFalse);
    expect(adminOrderStatusColor('delivering', cs), AppColors.infoLight);
    expect(adminOrderStatusColor('delivered', cs), AppColors.successLight);
    expect(adminOrderStatusColor('cancelled', cs), AppColors.errorLight);
    expect(adminOrderStatusColor('pending', cs), AppColors.warningLight);
    expect(adminOrderStatusColor('ready', cs), AppColors.infoLight);
  });

  List<String> acts(
    String st, {
    bool driver = true,
    bool manage = true,
    bool cancel = true,
  }) => adminOrderActions(
    st,
    hasDriver: driver,
    canManage: manage,
    canCancel: cancel,
  );

  test('terminal orders offer no status actions', () {
    for (final st in ['delivered', 'cancelled']) {
      expect(acts(st), isEmpty, reason: st);
      expect(acts(st, driver: false), isEmpty, reason: st);
    }
  });

  test('admin offers cancel, and delivering only from ready with a driver', () {
    expect(acts('ready', driver: false), ['cancelled']);
    expect(acts('ready'), ['delivering', 'cancelled']);
    for (final st in ['pending', 'confirmed', 'preparing', 'delivering']) {
      expect(acts(st), ['cancelled'], reason: st);
    }
  });

  test('actions are hidden without the permission the RPC would demand', () {
    // ORDER_CANCEL gates cancel; ORDER_MANAGE gates the forward step.
    expect(acts('ready', cancel: false), ['delivering']);
    expect(acts('ready', manage: false), ['cancelled']);
    expect(acts('ready', manage: false, cancel: false), isEmpty);
    expect(acts('pending', cancel: false), isEmpty);
    expect(acts('pending', manage: false), ['cancelled']);
  });

  test('admin can never mark an order delivered from the menu', () {
    for (final st in _allowed) {
      expect(acts(st), isNot(contains('delivered')));
    }
  });

  test('every RPC code maps to a localized message, never the raw code', () {
    const codes = [
      'UNAUTHENTICATED',
      'NOT_FOUND',
      'FORBIDDEN',
      'INVALID_STATUS',
      'TERMINAL_STATE',
      'USE_COMPLETION_FLOW',
      'INVALID_TRANSITION',
      'DRIVER_REQUIRED',
      'USE_ASSIGNED_DELIVERY_FLOW',
      'NOT_CANCELLABLE',
      'OUT_FOR_DELIVERY',
    ];
    final en = AppLocalizationsEn();
    final ar = AppLocalizationsAr();
    final seen = <String>{};
    for (final c in codes) {
      final e = adminOrderStatusMessage(c, en);
      expect(e, isNot(en.somethingWentWrong), reason: c);
      expect(e, isNot(c));
      expect(adminOrderStatusMessage(c, ar), isNot(ar.somethingWentWrong));
      expect(seen.add(e), isTrue, reason: 'distinct message for $c');
    }
    expect(adminOrderStatusMessage('WHATEVER', en), en.somethingWentWrong);
  });

  test('OrderStatusResult: ok only when the RPC says ok', () {
    expect(OrderStatusResult.fromRpc({'ok': true, 'code': 'OK'}).ok, isTrue);
    final f = OrderStatusResult.fromRpc({'ok': false, 'code': 'FORBIDDEN'});
    expect([f.ok, f.code], [false, 'FORBIDDEN']);
    expect(OrderStatusResult.fromRpc({'ok': 'yes'}).ok, isFalse);
    expect(OrderStatusResult.fromRpc(const {}).code, 'ERROR');
  });

  test('mark-delivering text matches the Delivering label', () {
    expect(AppLocalizationsEn().markDelivering, 'Mark Delivering');
    expect(AppLocalizationsAr().markDelivering, 'تعيين كجاري التوصيل');
  });
}
