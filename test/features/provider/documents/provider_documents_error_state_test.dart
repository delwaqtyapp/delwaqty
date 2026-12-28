import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/provider/documents/presentation/pages/provider_documents_page.dart';
import 'package:delwaqty/features/provider/documents/presentation/providers/provider_documents_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';

/// A failed read on the merchant surface draws one shape: the genie, the
/// heading, the mapped sentence and a retry. This page used to draw its own
/// column - a sentence and a button, no genie, no heading - which is why the
/// same failure looked like a different kind of screen here.
void main() {
  testWidgets('a failed documents read draws the shared error state', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        // Riverpod 3 retries a failed provider by default, which would keep the
        // screen on its loader instead of letting the error state be inspected.
        retry: (retryCount, error) => null,
        overrides: [
          providerDocumentsProvider.overrideWith(
            (ref) async => throw Exception('offline'),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const ProviderDocumentsPage(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(GenieArt), findsOneWidget);
    expect(find.text('خطأ'), findsOneWidget);
    expect(find.text('جرّب تاني'), findsOneWidget);
  });
}
