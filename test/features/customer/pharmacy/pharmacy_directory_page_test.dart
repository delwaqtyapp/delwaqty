import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/customer/pharmacy/domain/pharmacy_placement.dart';
import 'package:delwaqty/features/customer/pharmacy/presentation/pages/pharmacy_directory_page.dart';
import 'package:delwaqty/features/customer/pharmacy/presentation/providers/pharmacy_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

Widget _app({required PharmacyPlacement placement}) {
  return ProviderScope(
    overrides: [
      pharmacyPlacementProvider.overrideWith((ref) async => placement),
    ],
    child: MaterialApp(
      locale: const Locale('ar'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const PharmacyDirectoryPage(),
    ),
  );
}

void main() {
  testWidgets('an empty directory says nothing is listed yet, not that there '
      'are none nearby, and offers no retry that cannot help', (tester) async {
    await tester.pumpWidget(
      _app(
        placement: const PharmacyPlacement(
          pharmacies: [],
          distanceKm: {},
          widened: false,
        ),
      ),
    );
    // The empty state animates forever, so settle is not an option here.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('مفيش صيدليات مسجّلة لسه'), findsOneWidget);
    expect(
      find.textContaining('الصيدليات بتظهر هنا لما تنضم لدلوقتي في منطقتك'),
      findsOneWidget,
    );
    // The old copy claimed we searched around the customer and found none,
    // which is false when the platform lists no pharmacy at all.
    expect(find.textContaining('ما لقيناش صيدليات حواليك'), findsNothing);

    // Nothing the customer can press fills an empty list.
    expect(find.byType(FilledButton), findsNothing);
    expect(find.byType(ElevatedButton), findsNothing);
    expect(find.byType(TextButton), findsNothing);
  });
}
