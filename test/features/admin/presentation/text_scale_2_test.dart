import 'dart:io';
import 'dart:typed_data';

import 'package:delwaqty/features/_shared/complaints/domain/entities/complaint.dart';
import 'package:delwaqty/features/_shared/complaints/presentation/complaints_providers.dart';
import 'package:delwaqty/features/_shared/complaints/presentation/pages/admin_complaints_page.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_orders_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/admin/admin_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget home, List<Override> overrides, String loc) => ProviderScope(
  overrides: overrides,
  child: MaterialApp(
    theme: ThemeData(
      fontFamily: 'Cairo',
      bottomSheetTheme: const BottomSheetThemeData(showDragHandle: true),
    ),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: Locale(loc),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: const TextScaler.linear(2)),
      child: child!,
    ),
    home: home,
  ),
);

Future<void> _fonts() async {
  final f = FontLoader('Cairo');
  for (final p in [
    'assets/fonts/Cairo-400.ttf',
    'assets/fonts/Cairo-700.ttf',
  ]) {
    f.addFont(Future.value(ByteData.sublistView(File(p).readAsBytesSync())));
  }
  await f.load();
}

void _drain(WidgetTester t) {
  while (t.takeException() != null) {}
}

void main() {
  const inset = 300.0;
  testWidgets(
    'complaint sheet at text scale 2 keeps Save above the keyboard (ar)',
    (t) async {
      await t.runAsync(_fonts);
      t.view.physicalSize = const Size(640, 1136);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        _app(const AdminComplaintsPage(), [
          complaintsProvider.overrideWith(
            (ref) async => [
              Complaint(
                id: 'c2',
                complainantId: 'u',
                complaintType: 'merchant',
                subject: 'Missing item',
                description: 'One item was missing.',
                status: 'rejected',
                priority: 'urgent',
                createdAt: DateTime(2026, 11, 30),
              ),
            ],
          ),
        ], 'ar'),
      );
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));
      await t.tap(find.text('Missing item'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 300));
      }
      _drain(t);
      t.view.viewInsets = const FakeViewPadding(bottom: inset * 2);
      await t.pump(const Duration(milliseconds: 300));
      final sheet = find.descendant(
        of: find.byType(DraggableScrollableSheet),
        matching: find.byType(Scrollable),
      );
      final field = find.byType(TextField);
      for (var i = 0; i < 12 && field.evaluate().isEmpty; i++) {
        await t.drag(sheet.first, const Offset(0, -120));
        await t.pump(const Duration(milliseconds: 300));
      }
      expect(field, findsOneWidget);
      await t.tap(field, warnIfMissed: false);
      await t.enterText(field, 'رجعنالك تمن الصنف الناقص.');
      final save = find.text('حفظ');
      final viewportH = t.view.physicalSize.height / t.view.devicePixelRatio;
      final limit = viewportH - inset;
      // Scroll in small steps: Save must come fully inside the window above
      // the keyboard (its bottom <= viewport - inset).
      var reachable = false;
      for (var i = 0; i < 40 && !reachable; i++) {
        if (save.evaluate().isNotEmpty) {
          final r = t.getRect(save);
          reachable = r.top > 0 && r.bottom <= limit;
        }
        if (!reachable) {
          await t.drag(sheet.first, const Offset(0, -40));
          await t.pump(const Duration(milliseconds: 100));
        }
      }
      expect(reachable, isTrue, reason: 'Save never fit above the keyboard');
      expect(t.getRect(save).bottom, lessThanOrEqualTo(limit));
      _drain(t);
    },
  );

  // A cap test, not an overflow test: this line is capped at two lines with
  // an ellipsis, and at 2x in Arabic a long customer-and-shop pair reaches
  // that cap. It truncates at 320, 360, 390 and 440 logical width, so an
  // admin running large text cannot read which shop an order belongs to.
  // That is a real defect and it is being fixed in the card's layout, not
  // here: this test encodes the current behaviour on purpose, and the layout
  // change is expected to change it. When it does, this assertion is the
  // thing that tells you the cap is no longer reached.
  testWidgets(
    'orders card customer/merchant line caps at two lines at text scale 2',
    (t) async {
      await t.runAsync(_fonts);
      // Tall enough to build both cards, so the long pair is the one asserted.
      // Width is the number that matters and it is unchanged.
      t.view.physicalSize = const Size(640, 2600);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      for (final loc in ['ar', 'en']) {
        await t.pumpWidget(
          _app(const AdminOrdersPage(), [
            adminOrdersProvider.overrideWith(
              (ref, q) async => [
                {
                  'id': 'bb210b95-a685-4e5d-ac2d-1879a8971c92',
                  'merchant_id': null,
                  'total_amount': 120,
                  'status': 'pending',
                  'created_at': '2026-11-20T13:01:10Z',
                  'users': {
                    'full_name': 'Deleted user',
                    'email': 'x@example.invalid',
                  },
                  'merchants': null,
                },
                {
                  'id': '76502621-6d4d-4864-8d77-a6f915868562',
                  'merchant_id': 'm',
                  'total_amount': 80,
                  'status': 'cancelled',
                  'created_at': '2026-11-22T23:00:19Z',
                  'users': {
                    'full_name': 'Test Customer With A Long Name',
                    'email': 'y@example.invalid',
                  },
                  'merchants': {
                    'id': 'm',
                    'name': 'Test Shop With A Long Name',
                  },
                },
              ],
            ),
            adminOrderCountsProvider.overrideWith(
              (ref) async => const AdminOrderCounts(
                total: 4,
                active: 1,
                cancelled: 3,
                today: 0,
              ),
            ),
            adminCanProvider.overrideWith((ref, p) async => false),
          ], loc),
        );
        for (var i = 0; i < 10; i++) {
          await t.pump(const Duration(milliseconds: 300));
        }
        // The line the card actually renders, then the cap it is designed to
        // hit. A paragraph cut at its line cap throws nothing, which is why
        // an exception filter could never prove anything about it.
        final line = find.text(
          'Test Customer With A Long Name • Test Shop With A Long Name',
        );
        expect(line, findsOneWidget);
        final paragraph = t.renderObject<RenderParagraph>(line);
        expect(
          paragraph.didExceedMaxLines,
          isTrue,
          reason:
              '$loc: the line no longer reaches its two-line cap. Either the '
              'names fit now (good, update this test) or the card changed',
        );
        expect(t.widget<Text>(line).overflow, TextOverflow.ellipsis);
        // The cap is the design; a throw would be the defect.
        expect(t.takeException(), isNull);
      }
    },
  );
}
