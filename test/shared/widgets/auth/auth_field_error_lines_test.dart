import 'dart:io';
import 'dart:typed_data';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The signup field's validation message has to be READ, not just present.
///
/// The strings were always in the tree; at text scale 2 on a 320dp phone the
/// paint cut them to "Enter a valid phone …" and the customer was told there
/// was a problem without being told what it was. This test asserts the painted
/// paragraph holds the whole message, so it fails if the line limit comes back
/// even though the string is still there.
Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final p in paths) {
    final bytes = File(p).readAsBytesSync();
    loader.addFont(
      Future.value(ByteData.view(Uint8List.fromList(bytes).buffer)),
    );
  }
  await loader.load();
}

const _message = 'Enter a valid phone number';

/// The icon font lives inside whichever Flutter SDK is running this test, not
/// at a path on the machine it was written on. A hardcoded /tmp path makes
/// setUpAll fail before an assertion runs, which is a test that proves the
/// machine rather than the code. Resolve it from the SDK, and if the SDK does
/// not hand it over, skip it: the assertion is about the line the message is
/// painted on, and a missing glyph font cannot change that.
String? _materialIconsPath() {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null && root.isNotEmpty) {
    final direct = File(
      '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
    if (direct.existsSync()) return direct.path;
  }
  var dir = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 8; i++) {
    for (final candidate in [
      '${dir.path}/artifacts/material_fonts/MaterialIcons-Regular.otf',
      '${dir.path}/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
      '${dir.path}/bin/cache/artifacts/material_fonts/'
          'MaterialIcons-Regular.otf',
    ]) {
      final file = File(candidate);
      if (file.existsSync()) return file.path;
    }
    dir = dir.parent;
  }
  return null;
}

void main() {
  setUpAll(() async {
    await _loadFont('Cairo', [
      'assets/fonts/Cairo-400.ttf',
      'assets/fonts/Cairo-600.ttf',
      'assets/fonts/Cairo-700.ttf',
    ]);
    final icons = _materialIconsPath();
    if (icons != null) await _loadFont('MaterialIcons', [icons]);
  });

  testWidgets('the validation message is painted whole at text scale 2 on '
      '320dp', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final formKey = GlobalKey<FormState>();
    final controller = TextEditingController();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 296,
              child: Form(
                key: formKey,
                child: AuthField(
                  controller: controller,
                  hint: 'Mobile number',
                  icon: Icons.phone_iphone,
                  validator: (_) => _message,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    formKey.currentState!.validate();
    await tester.pump();

    RenderParagraph? painted;
    for (final element in find.byType(RichText).evaluate()) {
      final render = element.renderObject;
      if (render is RenderParagraph && render.text.toPlainText() == _message) {
        painted = render;
        break;
      }
    }

    expect(
      painted,
      isNotNull,
      reason: 'the validation message is not in the painted tree at all',
    );
    expect(
      painted!.didExceedMaxLines,
      isFalse,
      reason:
          'the message is cut at text scale 2 on a 320dp phone: the '
          'customer is told there is a problem and not what it is',
    );
  });
}
