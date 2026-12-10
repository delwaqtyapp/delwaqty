import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/_shared/auth/presentation/pages/email_confirmation_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import '../../../../../helpers/golden_harness.dart';

/// Branch head for the deliverable renders, injected at test time:
/// flutter test --dart-define=RENDER_HEAD=`<short sha>`.
/// The render tests are skipped without it; the golden and line-box tests
/// never use it.
const _renderHead = String.fromEnvironment('RENDER_HEAD');

/// Where the deliverable 2x renders go (outside the repo; the office sends
/// them to the owner). The golden files are the 1x regression capture
/// [matchesGoldenFile] writes; they are not the deliverable.
const _renderDir = '/home/hatch/workspace/email-confirmation-page-2026-12-10';

final _boundaryKey = GlobalKey();

/// Blocks the auth scene photos so [AuthBackdrop] renders its own fallback
/// gradient — the gradient the approved design (062626/062628) shows.
/// The logo is drawn as text here, so no other asset load is involved.
class _SceneBlockingBundle extends AssetBundle {
  bool _isScene(String key) =>
      key.startsWith('assets/auth/') && key.endsWith('.webp');

  @override
  Future<ByteData> load(String key) {
    if (_isScene(key)) {
      throw FlutterError('auth scene blocked in render test');
    }
    return rootBundle.load(key);
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) {
    if (_isScene(key)) {
      throw FlutterError('auth scene blocked in render test');
    }
    return rootBundle.loadString(key, cache: cache);
  }

  @override
  Future<T> loadStructuredData<T>(
    String key,
    Future<T> Function(String value) parser,
  ) {
    if (_isScene(key)) {
      throw FlutterError('auth scene blocked in render test');
    }
    return rootBundle.loadStructuredData(key, parser);
  }

  @override
  void evict(String key) => rootBundle.evict(key);
}

Future<void> _pumpConfirmation(
  WidgetTester tester,
  Locale locale, {
  String email = 'ahmed.mohamed@gmail.com',
  String? renderStamp,
}) async {
  await loadGoldenFonts(cairoWeights: [400, 800, 900], materialIcons: true);
  tester.view.physicalSize = const Size(640, 1360);
  tester.view.devicePixelRatio = 2.0;
  tester.view.viewPadding = const FakeViewPadding(top: 40);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetViewPadding);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: locale,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        theme: ThemeData(fontFamily: 'Cairo', brightness: Brightness.light),
        home: DefaultAssetBundle(
          bundle: _SceneBlockingBundle(),
          child: RepaintBoundary(
            key: _boundaryKey,
            child: EmailConfirmationPage(
              email: email,
              onConfirm: () {},
              onBack: () {},
              renderStamp: renderStamp,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  // The blocked scene image is expected to report an asset error; drain it
  // so it does not surface as an unhandled error at teardown.
  tester.takeException();
}

/// Writes the 320dp page at 2x (640px wide). [matchesGoldenFile] captures at
/// pixelRatio 1.0 by design, so the deliverable render is captured here.
/// The capture runs in [WidgetTester.runAsync]: the test zone is fake async,
/// and the rasterizer plus file IO only complete in real async.
Future<void> _writeRender2x(WidgetTester tester, String name) async {
  await tester.runAsync(() async {
    final boundary =
        _boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2.0);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory(_renderDir)..createSync(recursive: true);
    await File('${dir.path}/$name').writeAsBytes(bytes!.buffer.asUint8List());
  });
}

/// The drawn line boxes of one email part: one [ui.TextBox] per line the
/// part spans. This is about the drawn box, not the text: a semantics label
/// can read right while the pixels are reordered.
List<ui.TextBox> _lineBoxes(WidgetTester tester, String text) {
  final paragraph = tester.renderObject<RenderParagraph>(find.text(text));
  return paragraph.getBoxesForSelection(
    TextSelection(baseOffset: 0, extentOffset: text.length),
  );
}

/// The drawn rect of one email part on the screen. The line boxes above
/// are in each paragraph's own coordinates, so positions across parts are
/// only comparable here, in global coordinates.
Rect _partRect(WidgetTester tester, String text) =>
    tester.getRect(find.text(text));

/// Lets the font-change notification the font load sends reach the test
/// binding and drains the frame callback it schedules. A plain
/// [WidgetTester.pumpAndSettle] does not catch it: the platform message
/// arrives after the settle check, so the callback is still pending when
/// the tree is disposed and the test fails on teardown, not on the
/// assertion.
Future<void> _drainFontCallback(WidgetTester tester) async {
  await tester.runAsync(
    () async => await Future<void>.delayed(const Duration(milliseconds: 100)),
  );
  await tester.pumpAndSettle();
}

/// The email is one line, in LTR order: each part is exactly one drawn
/// line box, both parts share the line, and the local part sits left of
/// the domain. Fails without the LTR isolate: in an RTL page the Wrap lays
/// the domain out left of the local part, and the order assertion goes red.
void _expectEmailOneLine(WidgetTester tester, String local, String domain) {
  expect(_lineBoxes(tester, local), hasLength(1));
  expect(_lineBoxes(tester, domain), hasLength(1));
  final localRect = _partRect(tester, local);
  final domainRect = _partRect(tester, domain);
  expect(localRect.top, moreOrLessEquals(domainRect.top, epsilon: 0.5));
  expect(localRect.left, lessThan(domainRect.left));
}

void main() {
  testWidgets('registration confirmation render, ar, 320dp at 2x', (
    tester,
  ) async {
    await _pumpConfirmation(
      tester,
      const Locale('ar'),
      renderStamp: '$_renderHead · 2026-12-10',
    );
    await _writeRender2x(tester, 'email_confirmation_ar_320_2x.png');
  }, skip: _renderHead.isEmpty);

  testWidgets('registration confirmation render, en, 320dp at 2x', (
    tester,
  ) async {
    await _pumpConfirmation(
      tester,
      const Locale('en'),
      renderStamp: '$_renderHead · 2026-12-10',
    );
    await _writeRender2x(tester, 'email_confirmation_en_320_2x.png');
  }, skip: _renderHead.isEmpty);

  testWidgets('registration confirmation golden, ar', (tester) async {
    await _pumpConfirmation(tester, const Locale('ar'));
    await expectLater(
      find.byType(EmailConfirmationPage),
      matchesGoldenFile('goldens/email_confirmation_ar_320_2x.png'),
    );
  });

  testWidgets('registration confirmation golden, en', (tester) async {
    await _pumpConfirmation(tester, const Locale('en'));
    await expectLater(
      find.byType(EmailConfirmationPage),
      matchesGoldenFile('goldens/email_confirmation_en_320_2x.png'),
    );
  });

  testWidgets('email is one line in LTR order, ar, 320dp', (tester) async {
    await _pumpConfirmation(tester, const Locale('ar'));
    _expectEmailOneLine(tester, 'ahmed.mohamed@', 'gmail.com');
    await _drainFontCallback(tester);
  });

  testWidgets('email is one line in LTR order, en, 320dp', (tester) async {
    await _pumpConfirmation(tester, const Locale('en'));
    _expectEmailOneLine(tester, 'ahmed.mohamed@', 'gmail.com');
    await _drainFontCallback(tester);
  });

  testWidgets('long email breaks at @, never mid-word, ar, 320dp', (
    tester,
  ) async {
    await _pumpConfirmation(
      tester,
      const Locale('ar'),
      email: 'mohamed.abdulrahman@example.com',
    );
    expect(_lineBoxes(tester, 'mohamed.abdulrahman@'), hasLength(1));
    expect(_lineBoxes(tester, 'example.com'), hasLength(1));
    expect(
      _partRect(tester, 'mohamed.abdulrahman@').top,
      lessThan(_partRect(tester, 'example.com').top),
    );
    await _drainFontCallback(tester);
  });
}
