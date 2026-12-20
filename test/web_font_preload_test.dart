import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('web/index.html preloads every Cairo weight the theme uses', () {
    final html = File('web/index.html').readAsStringSync();
    // AppTextStyles uses 400/500/600 (body/label) and 800 (price/priceHero
    // — every money figure); 700 is preloaded alongside. 300/900 have no
    // theme style and load on demand. A missing preload paints the first
    // frame with tofu boxes while the webfont arrives.
    for (final weight in ['400', '500', '600', '700', '800']) {
      expect(
        html,
        contains(
          '<link rel="preload" href="assets/fonts/Cairo-$weight.ttf" as="font" type="font/ttf" crossorigin>',
        ),
        reason: 'Cairo-$weight must be preloaded in web/index.html',
      );
    }
  });

  test('web/index.html preloads the Cyrillic fallback weights', () {
    final html = File('web/index.html').readAsStringSync();
    for (final weight in ['400', '700']) {
      expect(
        html,
        contains(
          '<link rel="preload" href="assets/fonts/NotoSansCyrillic-$weight.ttf" as="font" type="font/ttf" crossorigin>',
        ),
        reason:
            'NotoSansCyrillic-$weight must be preloaded so Russian '
            'and Ukrainian text does not paint as tofu on web',
      );
    }
  });
}
