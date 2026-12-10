import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/financial/presentation/pages/admin_payout_requests_page.dart';
import 'package:delwaqty/features/admin/financial/presentation/pages/admin_withdrawal_requests_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Page-level coverage for the 605 money-review dialogs: tapping Reject on
/// either page must open the REJECT dialog (title رفض, refund-reject hint),
/// and tapping عكس السحب on the payout page must open the REVERSE dialog.
/// Guards the wiring of AdminReasonDialog strings per action.
void main() {
  final payoutRows = <Map<String, dynamic>>[
    {
      'id': 'pr-1',
      'merchant_name': 'Test Store',
      'amount': 100.0,
      'merchant_balance': 500.0,
      'status': 'pending',
      'rejection_reason': null,
    },
    {
      'id': 'pr-2',
      'merchant_name': 'Other Store',
      'amount': 200.0,
      'merchant_balance': 900.0,
      'status': 'approved',
      'rejection_reason': null,
    },
  ];
  final withdrawalRows = <Map<String, dynamic>>[
    {
      'id': 'wr-1',
      'driver_id': 'dr-1',
      'driver_name': 'Test Driver',
      'amount': 150.0,
      'method': 'vodafone_cash',
      'status': 'pending',
      'created_at': '2026-12-01T10:00:00.000Z',
      'rejection_reason': null,
    },
  ];

  HttpServer? server;

  // The exact sentence the approve dialog shows when the limits call fails.
  const unknownCapsLine =
      'تعذر قراءة حد السحب، لذا فإن حد هذه الموافقة غير معروف.';

  /// What /rpc/admin_payout_limits answers. Null means the call fails with 404,
  /// which is what a target without 1023 does, and is the state the approve
  /// dialog has to name instead of rendering no cap line at all.
  Object? limitsPayload;

  List<Map<String, dynamic>> filterRows(
    List<Map<String, dynamic>> rows,
    String status,
  ) {
    if (status.isEmpty || status == 'all') return rows;
    return rows.where((r) => r['status'] == status).toList();
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty &&
          find.byType(Card).evaluate().isNotEmpty) {
        break;
      }
    }
    await tester.pump();
  }

  Future<void> pumpPage(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('ar'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.lightTheme(),
        home: page,
      ),
    );
    await settle(tester);
  }

  Future<void> tapButton(WidgetTester tester, String label) async {
    final target = find.widgetWithText(OutlinedButton, label).first;
    await tester.ensureVisible(target);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(target, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 400));
  }

  Finder inDialog(String text) =>
      find.descendant(of: find.byType(AlertDialog), matching: find.text(text));

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(
          const EventChannel('com.llfbandit.app_links/events'),
          MockStreamHandler.inline(onListen: (_, __) {}),
        );
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server!.listen((req) async {
      final body = await utf8.decoder.bind(req).join();
      final m = RegExp(r'"p_status"\s*:\s*"([a-z]+)"').firstMatch(body);
      final status = m == null ? '' : m.group(1)!;
      Object? payload;
      if (req.uri.path.endsWith('/rpc/admin_list_payout_requests')) {
        payload = {'ok': true, 'requests': filterRows(payoutRows, status)};
      } else if (req.uri.path.endsWith('/rpc/admin_list_withdrawal_requests')) {
        payload = {'ok': true, 'requests': filterRows(withdrawalRows, status)};
      } else if (req.uri.path.endsWith('/rpc/admin_payout_limits')) {
        payload = limitsPayload;
      }
      if (payload == null) {
        req.response
          ..statusCode = 404
          ..persistentConnection = false;
        await req.response.close();
        return;
      }
      req.response
        ..statusCode = 200
        ..persistentConnection = false
        ..headers.contentType = ContentType.json
        ..headers.set('connection', 'close')
        ..write(jsonEncode(payload));
      await req.response.close();
    });
    await Supabase.initialize(
      url: 'http://127.0.0.1:${server!.port}',
      anonKey: 'anon',
    );
  });

  tearDownAll(() async {
    await server?.close(force: true);
  });

  testWidgets('payout page: Reject opens the reject dialog', (tester) async {
    await pumpPage(tester, const AdminPayoutRequestsPage());
    await tapButton(tester, 'رفض');
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(inDialog('رفض'), findsNWidgets(2)); // title + confirm
    expect(inDialog('السبب الذي سيراه العميل'), findsOneWidget);
    expect(inDialog('عكس السحب'), findsNothing);
    await tester.tap(inDialog('إلغاء'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('payout page: reverse opens the reverse dialog', (tester) async {
    await pumpPage(tester, const AdminPayoutRequestsPage());
    // approved filter is the second chip
    await tester.tap(find.byType(ChoiceChip).at(1));
    await tester.pump(const Duration(milliseconds: 600));
    await settle(tester);
    await tapButton(tester, 'عكس السحب');
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(inDialog('عكس السحب'), findsNWidgets(2)); // title + confirm
    expect(inDialog('السبب الذي يظهر للتاجر'), findsOneWidget);
    expect(inDialog('إلغاء'), findsOneWidget);
    await tester.tap(inDialog('إلغاء'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('payout page: an unreadable limit is named, not dropped', (
    tester,
  ) async {
    limitsPayload = null;
    await pumpPage(tester, const AdminPayoutRequestsPage());
    await tapButton(tester, 'موافقة');
    expect(find.byType(AlertDialog), findsOneWidget);
    // The control that fails without the fix: before it, this dialog carried no
    // cap line at all and read as "there is no cap".
    expect(inDialog(unknownCapsLine), findsOneWidget);
    expect(inDialog('إعادة المحاولة'), findsOneWidget);
    await tester.tap(inDialog('إلغاء'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('payout page: a readable limit is shown in the approve dialog', (
    tester,
  ) async {
    limitsPayload = {'ok': true, 'per_request': 5000, 'per_day': 10000};
    await pumpPage(tester, const AdminPayoutRequestsPage());
    await tapButton(tester, 'موافقة');
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.textContaining('للطلب الواحد'), findsOneWidget);
    expect(inDialog(unknownCapsLine), findsNothing);
    await tester.tap(inDialog('إلغاء'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'payout page: the row and the dialog carry the cap the door enforces',
    (tester) async {
      limitsPayload = {'ok': true, 'per_request': 5000, 'per_day': 10000};
      // The queue row carries the number the door applies (1055). Everything else
      // in the row is unchanged, so what the assertions below see is the cap.
      for (final r in payoutRows) {
        r['enforced_cap'] = 200;
      }
      addTearDown(() {
        for (final r in payoutRows) {
          r.remove('enforced_cap');
        }
      });
      await pumpPage(tester, const AdminPayoutRequestsPage());
      // The row names it beside the balance, and the balance is not it.
      expect(find.textContaining('الحد 200'), findsWidgets);
      await tapButton(tester, 'موافقة');
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(
        find.textContaining('أقصى ما يمكن صرفه لهذا التاجر'),
        findsOneWidget,
      );
      // The flat pair is platform policy and now says so, rather than reading as
      // this merchant's cap.
      expect(find.textContaining('سياسة المنصة'), findsOneWidget);
      await tester.tap(inDialog('إلغاء'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(AlertDialog), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('withdrawals page: Reject opens the reject dialog', (
    tester,
  ) async {
    await pumpPage(tester, const AdminWithdrawalRequestsPage());
    await tapButton(tester, 'رفض');
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(inDialog('رفض'), findsNWidgets(2)); // title + confirm
    expect(inDialog('عكس السحب'), findsNothing);
    await tester.tap(inDialog('إلغاء'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
