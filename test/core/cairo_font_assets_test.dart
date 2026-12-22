import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// Walk defect D1 (2026-12-12, build 854120a8): every web load 404'd the
// Cairo fonts. The app requested `assets/fonts/Cairo-<w>.ttf` while the
// files shipped under `assets/assets/fonts/`, so Cairo never loaded on
// web and a fallback font rendered instead.
//
// The web engine resolves a FontManifest asset under the served `assets/`
// directory (that is how `fonts/MaterialIcons-Regular.otf` reaches
// `assets/fonts/MaterialIcons-Regular.otf`). A manifest asset that itself
// starts with `assets/` therefore resolves to a doubled prefix on the
// request side while the build copies the file under `assets/` + key -
// the two sides disagree and the font 404s. This test pins the manifest
// shape that keeps both sides in agreement, and proves every Cairo asset
// the manifest names actually loads.

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Cairo font assets resolve without a doubled assets/ prefix and '
      'every named asset loads', () async {
    final manifest =
        jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
    final cairo = manifest.cast<Map<String, dynamic>>().firstWhere(
      (f) => f['family'] == 'Cairo',
      orElse: () => throw StateError('Cairo family missing from manifest'),
    );
    final fonts = (cairo['fonts'] as List).cast<Map<String, dynamic>>();
    expect(fonts, isNotEmpty);

    final weights = <int>{};
    for (final font in fonts) {
      final asset = font['asset'] as String;
      weights.add(font['weight'] as int);
      expect(
        asset.startsWith('assets/'),
        isFalse,
        reason:
            'Cairo asset "$asset" starts with assets/: on web it is '
            'requested at assets/fonts/... while the file ships under '
            'assets/assets/fonts/... and 404s (walk defect D1). Declare '
            'fonts outside assets/ (fonts/Cairo-<w>.ttf).',
      );
      final data = await rootBundle.load(asset);
      expect(data.lengthInBytes, greaterThan(0), reason: asset);
    }

    // The weights the walk saw 404 on every load.
    expect(weights, containsAll(<int>[400, 500, 600, 700, 800]));
  });

  test('NotoSansCyrillic fallback assets resolve and every named asset '
      'loads', () async {
    final manifest =
        jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
    final noto = manifest.cast<Map<String, dynamic>>().firstWhere(
      (f) => f['family'] == 'NotoSansCyrillic',
      orElse: () => throw StateError('NotoSansCyrillic family missing'),
    );
    final fonts = (noto['fonts'] as List).cast<Map<String, dynamic>>();
    final weights = <int>{};
    for (final font in fonts) {
      final asset = font['asset'] as String;
      weights.add(font['weight'] as int);
      expect(asset.startsWith('assets/'), isFalse, reason: asset);
      final data = await rootBundle.load(asset);
      expect(data.lengthInBytes, greaterThan(0), reason: asset);
    }
    expect(weights, containsAll(<int>[400, 500, 600, 700, 800, 900]));
  });
}
