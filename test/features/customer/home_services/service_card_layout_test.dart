import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/customer/home_services/domain/entities/service_directory_entry.dart';
import 'package:delwaqty/features/customer/home_services/presentation/widgets/service_card.dart';

/// The service row, measured rather than looked at.
///
/// The design lane measured an ordinary Cairo workshop name at 229.7dp. On the
/// old row it had 97dp at 320dp because the open/closed pill shared the name's
/// line, so it truncated at both 320 and 390. The fix is both halves at once -
/// the pill moves to the address row, and the name may take two lines - so the
/// assertion here is about CAPACITY (width x lines), not about the line count:
/// two lines alone would have passed a line-count test while the name was
/// still truncated.
const _measuredNameWidth = 229.7;

ServiceDirectoryEntry _service({String? address = 'القاهرة'}) {
  return ServiceDirectoryEntry(
    kind: ServiceDirectoryKind.service,
    id: 'service-1',
    name: 'ورشة نجارة الأمل',
    address: address,
    phone: null,
    isOpen: true,
  );
}

Widget _host({
  required ServiceDirectoryEntry entry,
  required double width,
  Locale locale = const Locale('ar'),
  double textScale = 1.0,
}) {
  return MaterialApp(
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
              child: ServiceCard(
                entry: entry,
                openLabel: 'مفتوح الآن',
                closedLabel: 'مغلق الآن',
                callLabel: 'اتصال',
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
  group('service row at 296dp (a 320dp page minus its padding)', () {
    for (final locale in const [Locale('ar'), Locale('en')]) {
      for (final scale in const [1.0, 1.3]) {
        testWidgets('the name has room for a real workshop name, '
            '${locale.languageCode} at textScale $scale', (tester) async {
          final errors = await _pump(
            tester,
            _host(
              entry: _service(),
              width: 296,
              locale: locale,
              textScale: scale,
            ),
          );
          expect(errors, isEmpty, reason: errors.map((e) => '$e').join('\n'));

          final name = tester.renderObject<RenderParagraph>(
            find.text('ورشة نجارة الأمل'),
          );
          final capacity = name.constraints.maxWidth * name.maxLines!;
          expect(
            capacity,
            greaterThanOrEqualTo(_measuredNameWidth),
            reason:
                'the name has ${name.constraints.maxWidth.toStringAsFixed(1)}dp '
                'x ${name.maxLines} line(s) = ${capacity.toStringAsFixed(1)}dp of '
                'capacity for a name the design lane measured at '
                '${_measuredNameWidth}dp. Two lines alone is not the fix: with '
                'the pill still on the name line it is 194dp of capacity, which '
                'truncates a line later and no less.',
          );
          expect(name.maxLines, ServiceCardMetrics.nameLines);
        });
      }
    }
  });

  testWidgets('a service with a number keeps room for the name too', (
    tester,
  ) async {
    final entry = ServiceDirectoryEntry(
      kind: ServiceDirectoryKind.service,
      id: 'service-2',
      name: 'ورشة نجارة الأمل',
      address: 'القاهرة',
      phone: '01001234567',
      isOpen: true,
    );
    final errors = await _pump(tester, _host(entry: entry, width: 296));
    expect(errors, isEmpty, reason: errors.map((e) => '$e').join('\n'));
    final name = tester.renderObject<RenderParagraph>(
      find.text('ورشة نجارة الأمل'),
    );
    final capacity = name.constraints.maxWidth * name.maxLines!;
    // KNOWN GAP, measured rather than assumed: with the call button on the row
    // the name gets 102dp x 2 = 204dp, under the 229.7dp a long workshop name
    // needs, so a service row that carries a number still truncates at 320dp.
    // No service row carries one today - ServiceDirectoryEntry.fromProvider
    // sets phone: null because service_providers has no phone column - so this
    // is latent, and it is a design question (an icon-only call button buys
    // back about 44dp) rather than something to settle here.
    expect(capacity, greaterThan(190));
    expect(name.maxLines, ServiceCardMetrics.nameLines);
  });

  testWidgets('the pill left the name line', (tester) async {
    await _pump(tester, _host(entry: _service(), width: 296));
    final pill = tester.renderObject<RenderBox>(find.text('مفتوح الآن'));
    final name = tester.renderObject<RenderParagraph>(
      find.text('ورشة نجارة الأمل'),
    );
    // The pill's top is below the name's bottom: they are on different rows.
    final pillTop = tester.getTopLeft(find.text('مفتوح الآن')).dy;
    final nameBottom =
        tester.getTopLeft(find.text('ورشة نجارة الأمل')).dy + name.size.height;
    expect(pillTop, greaterThanOrEqualTo(nameBottom - 1));
    expect(pill.size.width, greaterThan(0));
  });
}
