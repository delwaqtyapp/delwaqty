import 'dart:io';

import 'package:delwaqty/features/admin/presentation/widgets/driver_document_review_dialog.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/golden_harness.dart';

void main() {
  setUpAll(() async {
    await loadGoldenFonts(cairoWeights: [400], materialIcons: true);
  });

  final docs = [
    {'doc_type': 'identity', 'status': 'pending', 'file_url': 'private/id.jpg'},
    {
      'doc_type': 'driving_license',
      'status': 'pending',
      'file_url': 'private/license.jpg',
    },
    {
      'doc_type': 'vehicle_registration',
      'status': 'pending',
      'file_url': 'private/registration.jpg',
    },
  ];

  Future<void> openReview(
    WidgetTester tester,
    List<Map<String, dynamic>> documents, {
    bool? vehicleDocumentsRequired = false,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final imageBytes = File('test/fixtures/private_document.png')
        .readAsBytesSync();
    await tester.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('capture'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: ThemeData(fontFamily: 'Cairo'),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return TextButton(
                  onPressed: () => showDialog<bool>(
                    context: context,
                    builder: (_) => DriverDocumentReviewDialog(
                      documents: documents,
                      loadDocument: (_) async => imageBytes,
                      vehicleDocumentsRequired: vehicleDocumentsRequired,
                    ),
                  ),
                  child: const Text('Open'),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => precacheImage(
        MemoryImage(imageBytes),
        tester.element(find.byType(Scaffold).first),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
  }

  testWidgets(
    'approval requires the required documents and review acknowledgement',
    (tester) async {
      await openReview(tester, docs);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await tester.ensureVisible(find.byType(CheckboxListTile));
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNotNull,
      );
      await expectLater(
        find.byKey(const ValueKey('capture')),
        matchesGoldenFile('goldens/driver_document_review_ar.png'),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('missing document blocks approval and stays readable', (
    tester,
  ) async {
    await openReview(tester, [
      docs[0],
      docs[1],
    ], vehicleDocumentsRequired: true);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).onChanged,
      isNull,
    );
    await expectLater(
      find.byKey(const ValueKey('capture')),
      matchesGoldenFile('goldens/driver_document_review_missing_ar.png'),
    );
    expect(tester.takeException(), isNull);
  });
  // The bug this change exists for: a captain who has his national ID and
  // nothing else could not be reviewed, because the dialog demanded the two
  // vehicle documents that the platform had just made optional.
  testWidgets('an identity-only captain is approvable while the vehicle '
      'documents are optional', (tester) async {
    await openReview(tester, [docs[0]]);
    await tester.ensureVisible(find.byType(CheckboxListTile));
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).onChanged,
      isNotNull,
    );
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNotNull,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('an identity-only captain is refused while the vehicle '
      'documents are required', (tester) async {
    await openReview(tester, [docs[0]], vehicleDocumentsRequired: true);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).onChanged,
      isNull,
    );
  });

  testWidgets('an unknown switch is treated as the vehicle documents being '
      'required', (tester) async {
    await openReview(tester, [docs[0]], vehicleDocumentsRequired: null);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
  });

  testWidgets('missing private document paths cannot be approved', (
    tester,
  ) async {
    await openReview(
      tester,
      docs.map((doc) => {...doc, 'file_url': ''}).toList(),
    );
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).onChanged,
      isNull,
    );
  });
}
