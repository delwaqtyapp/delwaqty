import 'dart:io';

import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';
import 'package:delwaqty/shared/widgets/delwa_intro_cinematic.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('approved V2 logo assets exist and stay light', () {
    const assets = [
      'assets/branding/logo_horizontal.webp',
      'assets/branding/logo_horizontal_light.webp',
      'assets/branding/logo_splash_stacked.webp',
      'assets/branding/logo_splash_stacked_light.webp',
      'assets/branding/logo_icon.webp',
    ];
    for (final path in assets) {
      final file = File(path);
      expect(file.existsSync(), isTrue, reason: path);
      // The old duplicated mark was 425,194B; every V2 asset is far under
      // a tenth of that.
      expect(file.lengthSync(), lessThan(45000), reason: path);
    }
  });

  test('intro scene asset exists and stays light', () {
    final scene = File(IntroAssets.scene);
    expect(scene.existsSync(), isTrue, reason: IntroAssets.scene);
    // Full opaque scene (1086x1448) as WebP q82: 73,430B at landing;
    // bound leaves headroom without letting a PNG-weight asset back in.
    expect(scene.lengthSync(), lessThan(160000), reason: IntroAssets.scene);
  });

  test('intro and auth point at their approved artwork', () {
    expect(IntroAssets.scene, 'assets/branding/logo_splash_scene_chatgpt.webp');
    expect(AuthKit.logoAssetLight, 'assets/branding/logo_splash_stacked.webp');
    expect(
      AuthKit.logoAssetDark,
      'assets/branding/logo_splash_stacked_light.webp',
    );
    expect(AuthKit.fallbackLogoAsset, 'assets/branding/logo_icon.webp');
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
