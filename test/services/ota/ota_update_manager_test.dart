import 'package:delwaqty/services/ota/ota_update_manager.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('otaManifestUriForTag', () {
    test(
      'native reads the manifest from the release asset, pinned to the tag',
      () {
        expect(
          otaManifestUriForTag('development', isWeb: false).toString(),
          'https://github.com/delwaqtyapp/delwaqty-builds/releases/download/development/versions.json',
        );
      },
    );

    test(
      'web reads the manifest directly from the repo, never the release asset',
      () {
        final uri = otaManifestUriForTag('development', isWeb: true);
        expect(
          uri.toString(),
          'https://raw.githubusercontent.com/delwaqtyapp/delwaqty-builds/master/versions.json',
        );
        expect(uri.host, 'raw.githubusercontent.com');
      },
    );
  });
}
