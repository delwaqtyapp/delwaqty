import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/features/customer/home_services/domain/entities/service_directory_entry.dart';
import 'package:delwaqty/features/customer/home_services/presentation/widgets/service_card.dart';

const _arabicName = 'ورشة نجارة الأمل';
const _arabicAddress =
    'شارع التسعين الشمالي، التجمع الخامس، القاهرة الجديدة، محافظة القاهرة';
const _englishName = 'Al Amal Carpentry Workshop';
const _englishAddress =
    'North 90th Street, Fifth Settlement, New Cairo, Cairo Governorate';

Future<void> _loadCairoFont() async {
  final loader = FontLoader('Cairo');
  for (final weight in const [300, 400, 500, 600, 700, 800, 900]) {
    loader.addFont(rootBundle.load('fonts/Cairo-$weight.ttf'));
  }
  await loader.load();
}

ServiceDirectoryEntry _service({
  required String name,
  required String address,
  String? phone,
}) {
  return ServiceDirectoryEntry(
    kind: ServiceDirectoryKind.service,
    id: 'service-1',
    name: name,
    address: address,
    phone: phone,
    isOpen: true,
  );
}

Widget _host({
  required ServiceDirectoryEntry entry,
  required double width,
  required Locale locale,
  required double textScale,
}) {
  final isArabic = locale.languageCode == 'ar';
  return MaterialApp(
    locale: locale,
    theme: ThemeData(fontFamily: 'Cairo'),
    home: MediaQuery(
      data: MediaQueryData(
        size: Size(width, 900),
        textScaler: TextScaler.linear(textScale),
      ),
      child: Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: ServiceCard(
                entry: entry,
                openLabel: isArabic ? 'مفتوح الآن' : 'Open now',
                closedLabel: isArabic ? 'مغلق الآن' : 'Closed now',
                callLabel: isArabic ? 'اتصال' : 'Call',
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
  setUpAll(_loadCairoFont);

  for (final width in const [280.0, 296.0, 320.0]) {
    for (final locale in const [Locale('ar'), Locale('en')]) {
      for (final scale in const [1.0, 1.3]) {
        for (final hasPhone in const [false, true]) {
          testWidgets('name and address fit at ${width.round()}dp, '
              '${locale.languageCode}, scale $scale, '
              '${hasPhone ? 'with' : 'without'} phone', (tester) async {
            final isArabic = locale.languageCode == 'ar';
            final name = isArabic ? _arabicName : _englishName;
            final address = isArabic ? _arabicAddress : _englishAddress;
            final errors = await _pump(
              tester,
              _host(
                entry: _service(
                  name: name,
                  address: address,
                  phone: hasPhone ? '01001234567' : null,
                ),
                width: width,
                locale: locale,
                textScale: scale,
              ),
            );
            expect(errors, isEmpty, reason: errors.map((e) => '$e').join('\n'));

            final nameParagraph = tester.renderObject<RenderParagraph>(
              find.text(name),
            );
            final addressParagraph = tester.renderObject<RenderParagraph>(
              find.text(address),
            );
            final measurement =
                'card=${width.round()}dp, '
                'locale=${locale.languageCode}, scale=$scale, '
                'phone=$hasPhone; name width='
                '${nameParagraph.constraints.maxWidth.toStringAsFixed(1)}dp '
                'x ${nameParagraph.maxLines} lines, '
                'address width='
                '${addressParagraph.constraints.maxWidth.toStringAsFixed(1)}dp '
                'x ${addressParagraph.maxLines} lines';
            expect(
              nameParagraph.didExceedMaxLines,
              isFalse,
              reason: 'Name is ellipsized: $measurement',
            );
            expect(
              addressParagraph.didExceedMaxLines,
              isFalse,
              reason: 'Address is ellipsized: $measurement',
            );
          });
        }
      }
    }
  }

  testWidgets('the open pill has its own line after the address', (
    tester,
  ) async {
    await _pump(
      tester,
      _host(
        entry: _service(name: _arabicName, address: _arabicAddress),
        width: 280,
        locale: const Locale('ar'),
        textScale: 1.0,
      ),
    );
    final name = tester.renderObject<RenderParagraph>(find.text(_arabicName));
    final address = tester.renderObject<RenderParagraph>(
      find.text(_arabicAddress),
    );
    final pill = tester.renderObject<RenderBox>(find.text('مفتوح الآن'));
    final pillTop = tester.getTopLeft(find.text('مفتوح الآن')).dy;
    final addressBottom =
        tester.getTopLeft(find.text(_arabicAddress)).dy + address.size.height;
    expect(pillTop, greaterThanOrEqualTo(addressBottom - 1));
    expect(pill.size.width, greaterThan(0));
    expect(name.didExceedMaxLines, isFalse);
    expect(address.didExceedMaxLines, isFalse);
  });
}
