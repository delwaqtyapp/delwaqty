import 'package:delwaqty/features/provider/merchant/presentation/pages/pos_sales_history_sheet.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget buildApp(Widget home) {
    return MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(body: home),
    );
  }

  test('time label pads single-digit minutes', () {
    expect(posSaleHistoryTimeLabel(DateTime(2026, 12, 4, 15, 5)), '15:05');
    expect(posSaleHistoryTimeLabel(DateTime(2026, 12, 4, 9, 30)), '9:30');
  });

  testWidgets('empty sales show the empty state', (tester) async {
    await tester.pumpWidget(
      buildApp(
        PosSalesHistorySheet(
          merchantId: 'm1',
          loadSales: () async => <Map<String, dynamic>>[],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('لا توجد مبيعات اليوم بعد'), findsOneWidget);
  });

  testWidgets('rows show total, method, status and time', (tester) async {
    await tester.pumpWidget(
      buildApp(
        PosSalesHistorySheet(
          merchantId: 'm1',
          loadSales: () async => <Map<String, dynamic>>[
            {
              'id': 's1',
              'total_amount': 118.5,
              'payment_method': 'cash',
              'status': 'completed',
              'created_at': '2026-12-04T13:30:00.000Z',
            },
            {
              'id': 's2',
              'total_amount': 50,
              'payment_method': 'instapay',
              'status': 'voided',
              'created_at': '2026-12-04T12:05:00.000Z',
            },
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('مبيعات اليوم'), findsOneWidget);
    expect(find.textContaining('118.50'), findsOneWidget);
    expect(find.textContaining('نقداً'), findsOneWidget);
    expect(find.textContaining('إنستا باي'), findsOneWidget);
    expect(find.textContaining('تم البيع بنجاح'), findsOneWidget);
    expect(find.textContaining('تم إلغاء البيع'), findsOneWidget);
  });

  testWidgets('a failed load shows the error state', (tester) async {
    await tester.pumpWidget(
      buildApp(
        PosSalesHistorySheet(
          merchantId: 'm1',
          loadSales: () async => throw Exception('boom'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('حدث خطأ ما. يرجى المحاولة مرة أخرى.'), findsOneWidget);
  });
}
