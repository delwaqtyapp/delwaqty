import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/customer/commerce/presentation/widgets/phone_share_prompt.dart';
import 'package:delwaqty/features/customer/settings/data/phone_sharing_repository.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

Widget _app({bool standing = false, bool granted = false}) {
  return ProviderScope(
    overrides: [
      sharePhoneDuringOrdersProvider.overrideWith((ref) async => standing),
      orderNumberGrantProvider.overrideWith((ref, id) async => granted),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const Scaffold(body: PhoneSharePrompt(orderId: 'order-1')),
    ),
  );
}

void main() {
  testWidgets('offers to share while nothing is shared', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pump();

    expect(find.text('Share your number with the captain?'), findsOneWidget);
    expect(find.text('Share my number'), findsOneWidget);
  });

  testWidgets('stays hidden when the standing preference is on',
      (tester) async {
    await tester.pumpWidget(_app(standing: true));
    await tester.pump();

    expect(find.text('Share your number with the captain?'), findsNothing);
  });

  testWidgets('stays hidden when this order already has a grant',
      (tester) async {
    await tester.pumpWidget(_app(granted: true));
    await tester.pump();

    expect(find.text('Share your number with the captain?'), findsNothing);
  });

  testWidgets('"Not now" hides the prompt without sharing', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pump();

    await tester.tap(find.text('Not now'));
    await tester.pump();

    expect(find.text('Share your number with the captain?'), findsNothing);
  });
}
