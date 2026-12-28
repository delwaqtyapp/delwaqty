import 'package:delwaqty/features/_shared/admin_registered_value_labels.dart';
import 'package:delwaqty/features/_shared/complaints/domain/entities/complaint.dart';
import 'package:delwaqty/features/_shared/complaints/presentation/complaints_providers.dart';
import 'package:delwaqty/features/_shared/complaints/presentation/pages/admin_complaints_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';

String _widestLabel(Map<String, String> labels, TextStyle style) {
  double width(String value) {
    final painter = TextPainter(
      text: TextSpan(text: value, style: style),
      textDirection: TextDirection.rtl,
    )..layout();
    final result = painter.width;
    painter.dispose();
    return result;
  }

  return labels.entries
      .reduce((a, b) => width(a.value) >= width(b.value) ? a : b)
      .key;
}

List<Object> _drainKnownListTileDecoratorAssertion(WidgetTester tester) {
  final errors = <Object>[];
  Object? error;
  while ((error = tester.takeException()) != null) {
    errors.add(error!);
  }
  expect(
    errors.every(
      (error) => error.toString().contains(
        'ListTile background color or ink splashes may be invisible',
      ),
    ),
    isTrue,
    reason: 'Unexpected complaint tile framework exception: $errors',
  );
  return errors;
}

void main() {
  setUpAll(() async {
    await loadGoldenFonts(cairoWeights: const [400, 700], materialIcons: true);
  });

  testWidgets('Arabic complaint labels wrap at 320/1x, 320/2x and 390/1x', (
    tester,
  ) async {
    await drainSystemFontsChange(tester);
    final l10n = lookupAppLocalizations(const Locale('ar'));
    final typeLabels = <String, String>{
      'delivery': l10n.delivery,
      'driver': l10n.driver,
      'merchant': l10n.merchant,
      'customer': l10n.customer,
      'provider': l10n.providerAdminLabel,
      'other': l10n.other,
    };
    final textStyle = ThemeData(fontFamily: 'Cairo').textTheme.bodyMedium!;
    final longestType = _widestLabel(typeLabels, textStyle);
    final statusLabels = AdminRegisteredValueLabels.complaintStatuses(l10n);
    final longestStatus = _widestLabel(statusLabels, textStyle);
    final subject =
        'شكوى بخصوص طلب مطعم الفراعنة للمأكولات الشرقية وتأخر وصوله للعميل';
    final complaint = Complaint(
      id: 'reflow-stress-case',
      complainantId: 'customer-1',
      complaintType: longestType,
      subject: subject,
      description: 'وصف الشكوى',
      status: longestStatus,
      priority: 'urgent',
      createdAt: DateTime(2026, 12, 22),
    );
    final typeLabel = typeLabels[longestType]!;
    final statusLabel = statusLabels[longestStatus]!;

    for (final viewport in [
      (width: 320.0, height: 800.0, dpr: 1.0, scale: 1.0, compact: false),
      (width: 320.0, height: 800.0, dpr: 2.0, scale: 2.0, compact: true),
      (width: 390.0, height: 844.0, dpr: 1.0, scale: 1.0, compact: false),
    ]) {
      tester.view.physicalSize = Size(
        viewport.width * viewport.dpr,
        viewport.height * viewport.dpr,
      );
      tester.view.devicePixelRatio = viewport.dpr;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            complaintsProvider.overrideWith((ref) async => [complaint]),
          ],
          child: MaterialApp(
            locale: const Locale('ar'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            theme: ThemeData(fontFamily: 'Cairo'),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(viewport.scale)),
              child: child!,
            ),
            home: const AdminComplaintsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final subjectFinder = find.byKey(
        const ValueKey('complaint-tile-subject'),
      );
      final typeFinder = find.byKey(const ValueKey('complaint-tile-type'));
      final statusFinder = find.byKey(const ValueKey('complaint-tile-status'));
      final metadataFinder = find.byKey(
        const ValueKey('complaint-tile-metadata'),
      );
      final chipFinder = find.byKey(const ValueKey('complaint-tile-priority'));
      expect(subjectFinder, findsOneWidget);
      expect(typeFinder, findsOneWidget);
      expect(statusFinder, findsOneWidget);
      expect(metadataFinder, findsOneWidget);
      expect(chipFinder, findsOneWidget);
      final subjectText = tester.widget<Text>(subjectFinder);
      final typeText = tester.widget<Text>(typeFinder);
      final statusText = tester.widget<Text>(statusFinder);
      expect(subjectText.data, subject);
      expect(subjectText.maxLines, isNull);
      expect(subjectText.overflow, isNull);
      expect(typeText.data, typeLabel);
      expect(typeText.maxLines, isNull);
      expect(typeText.overflow, isNull);
      expect(statusText.data, statusLabel);
      expect(statusText.maxLines, isNull);
      expect(statusText.overflow, isNull);
      for (final finder in [subjectFinder, typeFinder, statusFinder]) {
        final paragraph = tester.renderObject<RenderParagraph>(finder);
        expect(paragraph.textDirection, TextDirection.rtl);
        expect(paragraph.textAlign, TextAlign.start);
      }

      final subjectRect = tester.getRect(subjectFinder);
      final metadataRect = tester.getRect(metadataFinder);
      final typeRect = tester.getRect(typeFinder);
      final statusRect = tester.getRect(statusFinder);
      final chipRect = tester.getRect(chipFinder);
      expect(subjectRect.overlaps(typeRect), isFalse);
      expect(typeRect.overlaps(statusRect), isFalse);
      if (viewport.compact) {
        expect(
          chipRect.top,
          greaterThanOrEqualTo(metadataRect.bottom),
          reason: 'Urgency should reflow below the text at 320dp/2x.',
        );
      } else {
        expect(chipRect.overlaps(metadataRect), isFalse);
      }

      // The separate ListTile/GlassCard ink assertion is a known ripple
      // finding, reported separately; it is not part of this layout test.
      _drainKnownListTileDecoratorAssertion(tester);
    }
    addTearDown(tester.view.reset);
  });
}
