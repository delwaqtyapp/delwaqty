import 'package:delwaqty/features/admin/presentation/pages/admin_commission_management_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/admin/admin_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

String _d(int offsetDays) {
  final n = DateTime.now().add(Duration(days: offsetDays));
  return '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
}

Map<String, dynamic> _rule(
  String type,
  String key,
  num rate, {
  bool active = true,
  int from = -30,
  int? to,
}) => {
  'id': '$type/$key/$rate/$from',
  'entity_type': type,
  'entity_key': key,
  'rate': rate,
  'is_active': active,
  'effective_from': _d(from),
  'effective_to': to == null ? null : _d(to),
};

void main() {
  testWidgets('commission page shows only live boxes and a scheduled change', (
    tester,
  ) async {
    final rules = [
      _rule('account_type', 'merchant', 3),
      _rule('account_type', 'merchant', 4, from: 5),
      _rule('account_type', 'driver', 7),
      _rule('account_type', 'provider', 7),
      _rule('account_type', 'customer', 0),
      _rule('account_type', 'admin', 0),
      _rule('service_type', 'ride', 7),
      _rule('service_category', 'plumbing', 7),
      _rule('service_category', 'restaurant', 3),
      _rule('account_type', 'driver', 9, active: false, from: -90, to: -31),
      _rule('account_type', 'provider', 11, from: -90, to: -31),
    ];
    tester.view.physicalSize = const Size(900, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          commissionRulesProvider.overrideWith((ref) async => {'rules': rules}),
        ],
        child: const MaterialApp(
          localizationsDelegates: [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: [Locale('en')],
          home: AdminCommissionManagementPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // merchant, driver, provider account boxes + plumbing category = 4 edit buttons
    expect(find.text('Change rate'), findsNWidgets(4));
    expect(find.textContaining('3.00%'), findsOneWidget);
    expect(find.textContaining('9.00%'), findsNothing);
    expect(find.textContaining('11.00%'), findsNothing);
    expect(
      find.textContaining('Scheduled: 4.00% from ${_d(5)}'),
      findsOneWidget,
    );
  });

  testWidgets('change dialog rejects an out-of-range rate with a message', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          commissionRulesProvider.overrideWith(
            (ref) async => {
              'rules': [_rule('account_type', 'merchant', 3)],
            },
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: [Locale('en')],
          home: AdminCommissionManagementPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Change rate'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '60');
    await tester.tap(find.text('Save rate'));
    await tester.pumpAndSettle();
    expect(find.text('Rate between 0 and 50'), findsWidgets);
    expect(find.byType(AlertDialog), findsOneWidget);
  });
}
