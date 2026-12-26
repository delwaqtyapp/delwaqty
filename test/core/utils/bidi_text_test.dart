import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/utils/bidi_text.dart';

void main() {
  group('isolateLtr', () {
    test('a signed percent is isolated so the minus stays in front', () {
      // The shop discount badge: bare '-23%' paints as '23%-' inside an RTL
      // paragraph, which reads as a malformed number, not a discount.
      expect(isolateLtr('-23%'), '\u2066-23%\u2069');
      expect(isolateLtr('+5%'), '\u2066+5%\u2069');
    });

    test('a bare percent is isolated against the Arabic around it', () {
      // The invitation download progress: 'جارٍ التنزيل 45%' must not paint
      // the percent sign on the other side of the number.
      expect(isolateLtr('45%'), '\u206645%\u2069');
    });

    test('Arabic and empty text pass through untouched', () {
      expect(isolateLtr('لبن جهينة'), 'لبن جهينة');
      expect(isolateLtr(''), '');
    });

    test('a sign that does not lead a number is not an LTR run', () {
      expect(isolateLtr('-abc'), '-abc');
      expect(isolateLtr('-'), '-');
    });
  });

  group('quantityItemLine', () {
    test('uses the multiplication sign, isolated, never the Latin x', () {
      final line = quantityItemLine(2, 'لبن جهينة كامل الدسم');
      expect(line, '\u20662 ×\u2069 لبن جهينة كامل الدسم');
      expect(line.contains('x'), isFalse);
    });
  });
}
