import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';
import 'package:delwaqty/shared/widgets/delwa_intro_cinematic.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('approved V2 logo assets exist and stay light', () {
    const assets = [
      'assets/branding/logo_horizontal.webp',
      'assets/branding/logo_horizontal_light.webp',
      'assets/branding/logo_icon.webp',
    ];
    for (final path in assets) {
      final file = File(path);
      expect(file.existsSync(), isTrue, reason: path);
      // The old duplicated mark was 425,194B; every V2 asset is far under
      // a tenth of that.
      expect(file.lengthSync(), lessThan(45000), reason: path);
    }
    // The stacked pair is derived from the approved ChatGPT scene art
    // (painterly gradients, WebP q82: ~64KB each at landing). The previous
    // flat stacked art was ~35KB but carried an alpha hole in the genie
    // face; the bound leaves headroom without letting PNG weight back in.
    const stacked = [
      'assets/branding/logo_splash_stacked.webp',
      'assets/branding/logo_splash_stacked_light.webp',
    ];
    for (final path in stacked) {
      final file = File(path);
      expect(file.existsSync(), isTrue, reason: path);
      expect(file.lengthSync(), lessThan(75000), reason: path);
    }
  });

  test(
    'intro uses the exact full-size skyline and pale lockup assets',
    () async {
      final skyline = File(IntroAssets.skyline);
      final lockup = File(IntroAssets.lockup);
      expect(skyline.existsSync(), isTrue, reason: IntroAssets.skyline);
      expect(lockup.existsSync(), isTrue, reason: IntroAssets.lockup);
      // Intentional byte-length pins: a re-encode must trigger an asset
      // review instead of silently changing the image or bundle weight.
      expect(skyline.lengthSync(), 20178);
      expect(lockup.lengthSync(), 64136);

      final skylineCodec = await ui.instantiateImageCodec(
        await skyline.readAsBytes(),
      );
      final skylineImage = (await skylineCodec.getNextFrame()).image;
      expect(skylineImage.width, 1080);
      expect(skylineImage.height, 265);
      skylineImage.dispose();
      skylineCodec.dispose();

      final lockupCodec = await ui.instantiateImageCodec(
        await lockup.readAsBytes(),
      );
      final lockupImage = (await lockupCodec.getNextFrame()).image;
      expect(lockupImage.width, 720);
      expect(lockupImage.height, 843);
      lockupImage.dispose();
      lockupCodec.dispose();
    },
  );

  test('intro and auth point at their approved artwork', () {
    expect(IntroAssets.skyline, 'assets/branding/splash_skyline_night.webp');
    expect(
      IntroAssets.lockup,
      'assets/branding/logo_splash_stacked_light.webp',
    );
    expect(AuthKit.logoAssetLight, 'assets/branding/logo_splash_stacked.webp');
    expect(
      AuthKit.logoAssetDark,
      'assets/branding/logo_splash_stacked_light.webp',
    );
    expect(AuthKit.fallbackLogoAsset, 'assets/branding/logo_icon.webp');
  });

  test('stacked logo face has no transparent hole', () async {
    // Regression guard for visual defect 2: the previous stacked art had
    // an alpha hole eating the genie's right eye/cheek (1,169 transparent
    // pixels inside the face ellipse, measured on the shipped asset).
    // The face is the largest near-white opaque blob in the upper half;
    // an ellipse shrunk to 0.82 of its bounding box must be fully opaque.
    for (final path in [AuthKit.logoAssetLight, AuthKit.logoAssetDark]) {
      final bytes = await File(path).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final data = await image.toByteData();
      expect(data, isNotNull, reason: path);
      final px = data!.buffer.asUint8List();
      final w = image.width;
      final h = image.height;
      bool isWhite(int i) =>
          px[i + 3] > 200 && px[i] > 240 && px[i + 1] > 240 && px[i + 2] > 240;
      final label = Int32List(w * h);
      var bestLabel = 0;
      var bestSize = 0;
      var bestBox = (0, 0, 0, 0);
      var current = 0;
      final stack = <int>[];
      for (var start = 0; start < w * h; start++) {
        if (label[start] != 0 || !isWhite(start * 4)) continue;
        current++;
        var size = 0;
        var minX = w, minY = h, maxX = 0, maxY = 0;
        var sumY = 0;
        stack.add(start);
        label[start] = current;
        while (stack.isNotEmpty) {
          final p = stack.removeLast();
          final x = p % w;
          final y = p ~/ w;
          size++;
          sumY += y;
          if (x < minX) minX = x;
          if (x > maxX) maxX = x;
          if (y < minY) minY = y;
          if (y > maxY) maxY = y;
          for (final q in [p - 1, p + 1, p - w, p + w]) {
            if (q < 0 || q >= w * h || label[q] != 0) continue;
            if ((q % w - x).abs() > 1) continue;
            if (!isWhite(q * 4)) continue;
            label[q] = current;
            stack.add(q);
          }
        }
        if (sumY / size < h / 2 && size > bestSize) {
          bestSize = size;
          bestLabel = current;
          bestBox = (minX, minY, maxX, maxY);
        }
      }
      expect(bestLabel, isNonZero, reason: '$path: no face blob found');
      final (minX, minY, maxX, maxY) = bestBox;
      final cx = (minX + maxX) / 2;
      final cy = (minY + maxY) / 2;
      final rx = (maxX - minX) / 2 * 0.82;
      final ry = (maxY - minY) / 2 * 0.82;
      var transparent = 0;
      var nonOpaque = 0;
      for (var y = minY; y <= maxY; y++) {
        for (var x = minX; x <= maxX; x++) {
          final dx = (x - cx) / rx;
          final dy = (y - cy) / ry;
          if (dx * dx + dy * dy > 1) continue;
          final a = px[(y * w + x) * 4 + 3];
          if (a == 0) transparent++;
          if (a < 255) nonOpaque++;
        }
      }
      expect(transparent, 0, reason: '$path: transparent pixels in face');
      expect(nonOpaque, 0, reason: '$path: non-opaque pixels in face');
    }
  });

  test('horizontal logo face has no transparent hole', () async {
    // Regression guard for visual defect 2 (home header): the previous
    // horizontal art had an alpha hole eating the genie's right eye/cheek
    // (131/136 transparent pixels inside the face ellipse, measured on
    // the shipped assets). The face is the largest near-white opaque blob
    // in the upper half; an ellipse shrunk to 0.75 of its bounding box
    // must be fully opaque. (At this 480px canvas a 0.82 ellipse grazes
    // the cheek contour's anti-aliasing; 0.75 stays inside the face
    // interior while still covering eyes, mustache and mouth.)
    for (final path in [
      'assets/branding/logo_horizontal.webp',
      'assets/branding/logo_horizontal_light.webp',
    ]) {
      final bytes = await File(path).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final data = await image.toByteData();
      expect(data, isNotNull, reason: path);
      final px = data!.buffer.asUint8List();
      final w = image.width;
      final h = image.height;
      bool isWhite(int i) =>
          px[i + 3] > 200 && px[i] > 240 && px[i + 1] > 240 && px[i + 2] > 240;
      final label = Int32List(w * h);
      var bestLabel = 0;
      var bestSize = 0;
      var bestBox = (0, 0, 0, 0);
      var current = 0;
      final stack = <int>[];
      for (var start = 0; start < w * h; start++) {
        if (label[start] != 0 || !isWhite(start * 4)) continue;
        current++;
        var size = 0;
        var minX = w, minY = h, maxX = 0, maxY = 0;
        var sumY = 0;
        stack.add(start);
        label[start] = current;
        while (stack.isNotEmpty) {
          final p = stack.removeLast();
          final x = p % w;
          final y = p ~/ w;
          size++;
          sumY += y;
          if (x < minX) minX = x;
          if (x > maxX) maxX = x;
          if (y < minY) minY = y;
          if (y > maxY) maxY = y;
          for (final q in [p - 1, p + 1, p - w, p + w]) {
            if (q < 0 || q >= w * h || label[q] != 0) continue;
            if ((q % w - x).abs() > 1) continue;
            if (!isWhite(q * 4)) continue;
            label[q] = current;
            stack.add(q);
          }
        }
        if (sumY / size < h / 2 && size > bestSize) {
          bestSize = size;
          bestLabel = current;
          bestBox = (minX, minY, maxX, maxY);
        }
      }
      expect(bestLabel, isNonZero, reason: '$path: no face blob found');
      final (minX, minY, maxX, maxY) = bestBox;
      final cx = (minX + maxX) / 2;
      final cy = (minY + maxY) / 2;
      final rx = (maxX - minX) / 2 * 0.75;
      final ry = (maxY - minY) / 2 * 0.75;
      var transparent = 0;
      var nonOpaque = 0;
      for (var y = minY; y <= maxY; y++) {
        for (var x = minX; x <= maxX; x++) {
          final dx = (x - cx) / rx;
          final dy = (y - cy) / ry;
          if (dx * dx + dy * dy > 1) continue;
          final a = px[(y * w + x) * 4 + 3];
          if (a == 0) transparent++;
          if (a < 255) nonOpaque++;
        }
      }
      expect(transparent, 0, reason: '$path: transparent pixels in face');
      expect(nonOpaque, 0, reason: '$path: non-opaque pixels in face');
    }
  });

  test('old duplicated mark and old auth wordmarks are gone', () {
    expect(File('assets/egypt/delwaqty_logo_mark.webp').existsSync(), isFalse);
    expect(File('assets/logo app/logo.webp').existsSync(), isFalse);
    expect(File('assets/auth/logo_genie_wordmark.webp').existsSync(), isFalse);
    expect(
      File('assets/auth/logo_genie_wordmark_white.webp').existsSync(),
      isFalse,
    );
  });
}
