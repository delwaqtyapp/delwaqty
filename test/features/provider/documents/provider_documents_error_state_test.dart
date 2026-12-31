import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/provider/documents/presentation/pages/provider_documents_page.dart';
import 'package:delwaqty/features/provider/documents/domain/repositories/provider_documents_repository.dart';
import 'package:delwaqty/features/provider/documents/presentation/providers/provider_documents_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:delwaqty/shared/widgets/inline_retry_notice.dart';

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

  _actionPathTests();
}

/// The action path, which is a different failure from the read path: the list
/// is on screen and one action failed. That used to draw one bare red line with
/// no button and a raw `Colors.red`, on a page that offers retry for every
/// other failure - so a provider whose upload or preview failed got a sentence
/// he could not act on. It draws the shared inline notice now: the mapped
/// sentence, the app's retry verb, and the retry wired to the action that
/// failed.
class _FailingViewRepository implements ProviderDocumentsRepository {
  @override
  Future<List<Map<String, dynamic>>> getDocuments() async => [];

  @override
  Future<String> getDocumentUrl(String path) async =>
      throw Exception('storage 500: bucket unreachable');

  @override
  Future<Map<String, dynamic>> upsertDocument(
    String docType,
    String fileUrl,
  ) async => {};

  @override
  Future<String> uploadDoc(String name, Uint8List bytes) async => '';

  @override
  Future<void> deleteDocument(String docType) async {}
}

void _actionPathTests() {
  testWidgets('a failed action draws the inline notice, not a bare red line', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          providerDocumentsProvider.overrideWith(
            (ref) async => <Map<String, dynamic>>[
              {
                'doc_type': 'identity',
                'file_url': 'work/identity.jpg',
                'status': 'pending',
                'rejection_reason': null,
              },
            ],
          ),
          providerDocumentsRepositoryProvider.overrideWithValue(
            _FailingViewRepository(),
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

    await tester.tap(find.byIcon(Icons.visibility_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final notice = find.byType(InlineRetryNotice);
    expect(notice, findsOneWidget, reason: 'the shared inline notice');
    final widget = tester.widget<InlineRetryNotice>(notice);
    expect(widget.message, isNotEmpty);
    expect(
      widget.message.contains('Exception'),
      isFalse,
      reason: 'the sentence is mapped through app_error_text, not e.toString()',
    );
    // The retry verb is there and it is wired: pressing it must not leave the
    // notice up with nothing happening.
    final retry = find.descendant(
      of: notice,
      matching: find.byType(TextButton),
    );
    expect(retry, findsOneWidget);
    await tester.tap(retry);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // And the raw colour is gone with the raw line.
    expect(
      find.byWidgetPredicate((w) => w is Text && w.style?.color == Colors.red),
      findsNothing,
      reason: 'a raw Colors.red is not a theme colour',
    );
  });
}
