import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/provider/financial/presentation/pages/topup_request_page.dart';
import 'package:delwaqty/features/provider/financial/presentation/providers/financial_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

Widget _app(Map<String, dynamic> receiverData) => ProviderScope(
  overrides: [
    receiverProvider.overrideWith((_) async => receiverData),
  ],
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: const TopupRequestPage(),
  ),
);

String _shownNumber(WidgetTester t) =>
    t.widget<SelectableText>(find.byType(SelectableText)).data ?? '';

void main() {
  testWidgets('regional receiver shape shows the wallet number and name', (
    t,
  ) async {
    await t.pumpWidget(
      _app(const {
        'source': 'regional_admin',
        'receiver': {
          'wallet_number': '01000000001',
          'account_name': 'Test Receiver',
          'provider': 'Vodafone Cash',
        },
      }),
    );
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.account_balance_rounded), findsOneWidget);
    expect(find.text('Test Receiver'), findsOneWidget);
    expect(find.text('Vodafone Cash'), findsOneWidget);
    expect(_shownNumber(t), '01000000001');
  });

  testWidgets('platform receivers shape shows the first receiver', (
    t,
  ) async {
    await t.pumpWidget(
      _app(const {
        'source': 'platform',
        'receivers': [
          {
            'display_name': 'InstaPay',
            'account_name': 'Delwaqty',
            'wallet_number': 'test@instapay',
            'instructions': 'Send the exact amount.',
          },
          {
            'display_name': 'Vodafone Cash',
            'account_name': 'Delwaqty',
            'wallet_number': '01000000002',
          },
        ],
      }),
    );
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.account_balance_rounded), findsOneWidget);
    expect(find.text('Delwaqty'), findsOneWidget);
    expect(find.text('Send the exact amount.'), findsOneWidget);
    expect(_shownNumber(t), 'test@instapay');
  });

  testWidgets('empty platform receivers list hides the card', (t) async {
    await t.pumpWidget(
      _app(const {
        'source': 'platform',
        'receivers': [],
      }),
    );
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.account_balance_rounded), findsNothing);
    expect(find.byType(SelectableText), findsNothing);
  });
}
