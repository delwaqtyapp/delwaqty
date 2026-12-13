// The guard that keeps a harness from measuring a fallback face.
//
// A harness that loads fonts by name and a theme that asks for a family by
// name can silently disagree, and the failure is not an error: the text falls
// back to another face, the metrics change, and every width measured comes
// back plausible and wrong. This test holds the guard that turns that into a
// red test.

import 'package:flutter_test/flutter_test.dart';

import 'render_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a family the harness never loaded fails loudly', () {
    expect(
      () => requireLoadedFamily('Cairo'),
      throwsA(
        isA<StateError>().having(
          (StateError e) => e.message,
          'message',
          contains('Cairo'),
        ),
      ),
    );
  });

  test('a family the harness loaded passes the guard', () async {
    await loadCairoFonts();
    expect(() => requireLoadedFamily('Cairo'), returnsNormally);
  });

  test('a family neither loaded nor shipped still fails after a load', () async {
    expect(() => requireLoadedFamily('NoSuchFace'), throwsStateError);
  });
}
