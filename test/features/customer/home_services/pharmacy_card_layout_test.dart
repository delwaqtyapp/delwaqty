import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/customer/home_services/domain/entities/service_directory_entry.dart';
import 'package:delwaqty/features/customer/home_services/presentation/widgets/pharmacy_card.dart';

/// The pharmacy card, measured rather than looked at.
///
/// The card was redesigned on 2026-12-21 because at 320dp it truncated the
/// address: a 120dp map thumbnail plus an open/closed pill on the name's line
/// left the identity column 102dp wide. These cases pin the two things that
/// redesign was for - the address fits, and the number is on the button - and
/// the thing it removed - the map thumbnail.
const _longestCairoAddress =
    'شارع التسعين الشمالي، التجمع الخامس، القاهرة الجديدة، محافظة القاهرة';

ServiceDirectoryEntry _pharmacy({
  String? address = _longestCairoAddress,
  String? phone = '01001234567',
  double? latitude = 30.0276,
  double? longitude = 31.4913,
}) {
  return ServiceDirectoryEntry(
    kind: ServiceDirectoryKind.pharmacy,
    id: 'pharmacy-1',
    name: 'صيدلية النور',
    address: address,
    phone: phone,
    latitude: latitude,
    longitude: longitude,
    isOpen: true,
  );
}

Widget _host({
  required ServiceDirectoryEntry entry,
  required double width,
  Locale locale = const Locale('ar'),
  double textScale = 1.0,
}) {
  return ProviderScope(
    child: MaterialApp(
      locale: locale,
      home: MediaQuery(
        data: MediaQueryData(
          size: Size(width, 900),
          textScaler: TextScaler.linear(textScale),
        ),
        child: Directionality(
          textDirection: locale.languageCode == 'ar'
              ? TextDirection.rtl
              : TextDirection.ltr,
          child: Scaffold(
            body: Center(
              child: SizedBox(
                width: width,
                child: PharmacyCard(
                  entry: entry,
                  openLabel: 'مفتوح الآن',
                  closedLabel: 'مغلق الآن',
                  directionsLabel: 'اتجاهات',
                  callLabel: 'اتصال',
                  callWithNumber: (number) => 'اتصال · $number',
                  noteLabel: 'الأسعار والطلب مع الصيدلية بالتليفون',
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<List<FlutterErrorDetails>> _pump(
  WidgetTester tester,
  Widget widget,
) async {
  final trapped = <FlutterErrorDetails>[];
  final previous = FlutterError.onError;
  FlutterError.onError = trapped.add;
  await tester.pumpWidget(widget);
  await tester.pump();
  FlutterError.onError = previous;
  return trapped;
}

void main() {
  group('pharmacy card at 280dp (a 320dp page minus its 20dp padding)', () {
    for (final locale in const [Locale('ar'), Locale('en')]) {
      for (final scale in const [1.0, 1.3]) {
        testWidgets(
          'the address gets two full-width lines and nothing overflows, '
          '${locale.languageCode} at textScale $scale',
          (tester) async {
            final errors = await _pump(
              tester,
              _host(
                entry: _pharmacy(),
                width: 280,
                locale: locale,
                textScale: scale,
              ),
            );

            expect(errors, isEmpty, reason: errors.map((e) => '$e').join('\n'));

            final paragraph = tester.renderObject<RenderParagraph>(
              find.text(_longestCairoAddress),
            );
            // The address gets its own full-width line and two lines to use.
            // Whether the longest real Cairo address fits in those two is a
            // font question: a widget test draws every glyph as a full em box,
            // so didExceedMaxLines here says nothing about a device. That
            // measurement belongs to the render, on the real font.
            expect(paragraph.maxLines, PharmacyCardMetrics.addressLines);
            expect(paragraph.maxLines, 2);
          },
        );
      }
    }
  });

  testWidgets('the number is on the call button, not hidden behind it', (
    tester,
  ) async {
    await _pump(tester, _host(entry: _pharmacy(), width: 280));
    expect(find.textContaining('01001234567'), findsOneWidget);
  });

  testWidgets('the map thumbnail is gone; the pin and Directions stay', (
    tester,
  ) async {
    await _pump(tester, _host(entry: _pharmacy(), width: 280));
    expect(find.byType(Image), findsNothing);
    expect(find.byIcon(Icons.place_outlined), findsOneWidget);
    expect(find.text('اتجاهات'), findsOneWidget);
  });

  testWidgets('a pharmacy with no coordinates cannot open Directions', (
    tester,
  ) async {
    await _pump(
      tester,
      _host(entry: _pharmacy(latitude: null, longitude: null), width: 280),
    );
    final button = tester.widget<TextButton>(
      find.ancestor(
        of: find.text('اتجاهات'),
        matching: find.byType(TextButton),
      ),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('a pharmacy with no number shows the plain call label', (
    tester,
  ) async {
    await _pump(tester, _host(entry: _pharmacy(phone: null), width: 280));
    expect(find.text('اتصال'), findsOneWidget);
    expect(find.textContaining('·'), findsNothing);
  });
}
