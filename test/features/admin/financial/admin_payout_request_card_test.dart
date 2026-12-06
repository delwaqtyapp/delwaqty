import 'package:delwaqty/features/admin/financial/presentation/widgets/admin_payout_request_card.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The no-region notice on a payout row is a statement, not a control, and it
/// has to say what it costs the reader. admin_review_payout (968) refuses every
/// reviewer but the owner with MERCHANT_NO_FINANCE_REGION when the shop has no
/// finance region, so "No region set" alone left an admin to discover that by
/// being refused.
Widget _app(Map<String, dynamic> row, Locale locale) => MaterialApp(
  locale: locale,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: AdminPayoutRequestCard(row: row)),
);

const _base = <String, dynamic>{
  'merchant_name': 'Nour Market',
  'amount': 1250.0,
  'currency': 'EGP',
  'status': 'pending',
  'merchant_balance': 3000.0,
};

void main() {
  testWidgets('an unassigned shop states the consequence, not just the fact', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app({..._base, 'region_unassigned': true}, const Locale('en')),
    );
    await tester.pump();

    expect(find.text('No finance region'), findsOneWidget);
    expect(
      find.text(
        'The shop has no pin, so only the owner can approve this until its '
        'coordinates are set.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('the notice is not a chip and nothing about it is tappable', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app({..._base, 'region_unassigned': true}, const Locale('ar')),
    );
    await tester.pump();

    expect(find.byType(Chip), findsNothing);
    expect(find.byType(ActionChip), findsNothing);

    // The only tappable things on the row are the two action buttons.
    expect(find.byType(InkWell), findsNWidgets(2));
  });

  testWidgets('a shop with a region shows no notice', (tester) async {
    await tester.pumpWidget(
      _app({..._base, 'region_unassigned': false}, const Locale('en')),
    );
    await tester.pump();

    expect(find.text('No finance region'), findsNothing);
  });

  testWidgets('a settled row shows no notice even with no region', (
    tester,
  ) async {
    for (final status in ['paid', 'reversed', 'approved']) {
      await tester.pumpWidget(
        _app({
          ..._base,
          'region_unassigned': true,
          'status': status,
        }, const Locale('en')),
      );
      await tester.pump();
      expect(
        find.text('No finance region'),
        findsNothing,
        reason: 'status $status no longer has an approve action to explain',
      );
    }
  });
}
