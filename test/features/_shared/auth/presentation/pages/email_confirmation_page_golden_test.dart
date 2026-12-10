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

/// Where the deliverable 2x renders go (outside the repo; the UI keeper
/// receives them, not the owner). The golden files are the 1x regression
/// capture [matchesGoldenFile] writes; they are not the deliverable.
/// This directory is the GLASS set; the flat set lives in
/// email-confirmation-page-2026-12-10 and must not be confused with it.
const _renderDir = '/home/hatch/workspace/email-confirmation-glass-2026-12-10';

/// Pinned long address: the acceptance case, in both languages. The short
/// fixture `ahmed.mohamed@gmail.com` is a sanity case only. The 19:56
/// defect was a long address breaking mid-word across four lines; a
/// 23-char address fits almost anything, so the short golden does not
/// prove the fix at the breaking length.
const _longEmail = 'elsayed.mohamed.abdulrahman@example-.company.com';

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
  Brightness brightness = Brightness.light,
  bool glass = true,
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
        theme: ThemeData(fontFamily: 'Cairo', brightness: brightness),
        home: DefaultAssetBundle(
          bundle: _SceneBlockingBundle(),
          child: RepaintBoundary(
            key: _boundaryKey,
            child: EmailConfirmationPage(
              email: email,
              onConfirm: () {},
              onBack: () {},
              renderStamp: renderStamp,
              glass: glass,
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

/// The visible gap between the title's lowest ink and the gradient bar,
/// in 2x pixels, measured from the drawn pixels — not the layout boxes.
/// The bar sits at a fixed offset from the title's line box, and Arabic
/// descenders (the tail of ي in «الإلكتروني») paint below the line box
/// the Latin font metrics report, so the same offset leaves the bar
/// touching the ink in Arabic (0px) while English has 31px. A layout
/// assertion would pass with the bug, because the boxes are identical.
Future<double> _titleBarGapPx(WidgetTester tester) async {
  late ui.Image image;
  late ByteData? bytes;
  await tester.runAsync(() async {
    final boundary =
        _boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    image = await boundary.toImage(pixelRatio: 2.0);
    bytes = await image.toByteData();
  });
  final w = image.width;
  final h = image.height;
  final data = bytes!.buffer.asUint8List();
  bool isInk(int i) {
    final r = data[i], g = data[i + 1], b = data[i + 2];
    return r < 90 && g < 90 && b < 140;
  }

  bool isBar(int i) {
    // The title ink itself is a saturated dark indigo, so bar pixels
    // must not be ink: without the exclusion the title rows read as bar.
    if (isInk(i)) return false;
    final r = data[i], g = data[i + 1], b = data[i + 2];
    final mx = r > g ? (r > b ? r : b) : (g > b ? g : b);
    final mn = r < g ? (r < b ? r : b) : (g < b ? g : b);
    return mx - mn > 70 && mx > 90;
  }

  // First row with a long run of saturated pixels is the bar top: the
  // wordmark and title above it are dark ink, the backdrop is pale.
  var barTop = -1;
  for (var y = 0; y < h && barTop < 0; y++) {
    var n = 0;
    for (var x = 0; x < w; x++) {
      if (isBar((y * w + x) * 4)) n++;
    }
    if (n > 80) barTop = y;
  }
  if (barTop < 0) return -1;
  // Lowest ink pixel above the bar is the title's deepest descender:
  // the wordmark and title are the only dark texts above the bar.
  var lowestInk = -1;
  for (var y = barTop - 1; y >= 0; y--) {
    var found = false;
    for (var x = 0; x < w; x++) {
      if (isInk((y * w + x) * 4)) {
        found = true;
        break;
      }
    }
    if (found) {
      lowestInk = y;
      break;
    }
  }
  if (lowestInk < 0) return -1;
  return (barTop - lowestInk - 1).toDouble();
}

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

/// Every dot-separated segment of the address is drawn whole (exactly
/// one line box), and the segments read left-to-right, top-to-bottom.
/// Fails if any segment is split mid-word, or if the order is wrong
/// (which is what the LTR isolate prevents in an RTL page). The address
/// may break between segments — at a dot, or at the @ — when it does not
/// fit on one line; that is the correct behaviour, not a defect. (Dec 10:
/// the glass card narrows the content to 240dp, the short address is
/// 254dp at 20sp, so even the short address breaks at @ inside the
/// card; the pinned long local is 290dp, so it breaks at its dots.)
void _expectEmailSegmentsInOrder(
  WidgetTester tester,
  List<String> segments,
) {
  Rect? previous;
  for (final segment in segments) {
    expect(
      _lineBoxes(tester, segment),
      hasLength(1),
      reason: 'segment $segment is split mid-word',
    );
    final rect = _partRect(tester, segment);
    if (previous != null) {
      // Same line: the next segment sits to the right. Next line: its
      // top is strictly below the previous segment's top.
      if ((rect.top - previous.top).abs() < 0.5) {
        expect(rect.left, greaterThan(previous.left));
      } else {
        expect(rect.top, greaterThan(previous.top));
      }
    }
    previous = rect;
  }
}

void main() {
  // Acceptance renders: the glass set, all 2x (640x1360), all with the
  // PINNED long address. Light pair and dark pair; for each, a frame
  // WITH the card and the same frame WITHOUT it (the blur proof: the
  // keeper measures edge energy inside the card region vs the same region
  // without it). Renders go to the UI keeper, not to Elsayed.
  testWidgets('glass render, ar, long, light, with card, 320dp at 2x', (
    tester,
  ) async {
    await _pumpConfirmation(
      tester,
      const Locale('ar'),
      email: _longEmail,
      renderStamp: '$_renderHead · 2026-12-10',
    );
    await _writeRender2x(
      tester,
      'email_confirmation_ar_long_light_320_2x.png',
    );
  }, skip: _renderHead.isEmpty);

  testWidgets('glass render, ar, long, light, without card, 320dp at 2x', (
    tester,
  ) async {
    await _pumpConfirmation(
      tester,
      const Locale('ar'),
      email: _longEmail,
      renderStamp: '$_renderHead · 2026-12-10',
      glass: false,
    );
    await _writeRender2x(
      tester,
      'email_confirmation_ar_long_light_nocard_320_2x.png',
    );
  }, skip: _renderHead.isEmpty);

  testWidgets('glass render, ar, long, dark, with card, 320dp at 2x', (
    tester,
  ) async {
    await _pumpConfirmation(
      tester,
      const Locale('ar'),
      email: _longEmail,
      renderStamp: '$_renderHead · 2026-12-10',
      brightness: Brightness.dark,
    );
    await _writeRender2x(
      tester,
      'email_confirmation_ar_long_dark_320_2x.png',
    );
  }, skip: _renderHead.isEmpty);

  testWidgets('glass render, ar, long, dark, without card, 320dp at 2x', (
    tester,
  ) async {
    await _pumpConfirmation(
      tester,
      const Locale('ar'),
      email: _longEmail,
      renderStamp: '$_renderHead · 2026-12-10',
      brightness: Brightness.dark,
      glass: false,
    );
    await _writeRender2x(
      tester,
      'email_confirmation_ar_long_dark_nocard_320_2x.png',
    );
  }, skip: _renderHead.isEmpty);

  testWidgets('glass render, en, long, light, with card, 320dp at 2x', (
    tester,
  ) async {
    await _pumpConfirmation(
      tester,
      const Locale('en'),
      email: _longEmail,
      renderStamp: '$_renderHead · 2026-12-10',
    );
    await _writeRender2x(
      tester,
      'email_confirmation_en_long_light_320_2x.png',
    );
  }, skip: _renderHead.isEmpty);

  testWidgets('glass render, en, long, light, without card, 320dp at 2x', (
    tester,
  ) async {
    await _pumpConfirmation(
      tester,
      const Locale('en'),
      email: _longEmail,
      renderStamp: '$_renderHead · 2026-12-10',
      glass: false,
    );
    await _writeRender2x(
      tester,
      'email_confirmation_en_long_light_nocard_320_2x.png',
    );
  }, skip: _renderHead.isEmpty);

  testWidgets('glass render, en, long, dark, with card, 320dp at 2x', (
    tester,
  ) async {
    await _pumpConfirmation(
      tester,
      const Locale('en'),
      email: _longEmail,
      renderStamp: '$_renderHead · 2026-12-10',
      brightness: Brightness.dark,
    );
    await _writeRender2x(
      tester,
      'email_confirmation_en_long_dark_320_2x.png',
    );
  }, skip: _renderHead.isEmpty);

  testWidgets('glass render, en, long, dark, without card, 320dp at 2x', (
    tester,
  ) async {
    await _pumpConfirmation(
      tester,
      const Locale('en'),
      email: _longEmail,
      renderStamp: '$_renderHead · 2026-12-10',
      brightness: Brightness.dark,
      glass: false,
    );
    await _writeRender2x(
      tester,
      'email_confirmation_en_long_dark_nocard_320_2x.png',
    );
  }, skip: _renderHead.isEmpty);

  testWidgets('registration confirmation golden, ar', (tester) async {
    await _pumpConfirmation(tester, const Locale('ar'));
    await expectLater(
      find.byType(EmailConfirmationPage),
      matchesGoldenFile('goldens/email_confirmation_ar_320.png'),
    );
  });

  testWidgets('registration confirmation golden, en', (tester) async {
    await _pumpConfirmation(tester, const Locale('en'));
    await expectLater(
      find.byType(EmailConfirmationPage),
      matchesGoldenFile('goldens/email_confirmation_en_320.png'),
    );
  });

  testWidgets('email never breaks mid-word, ar, 320dp', (tester) async {
    await _pumpConfirmation(tester, const Locale('ar'));
    // The short address is 254dp at 20sp and the card content is 240dp,
    // so it breaks at @ inside the card — each segment whole, in order.
    _expectEmailSegmentsInOrder(tester, [
      'ahmed.',
      'mohamed@',
      'gmail.',
      'com',
    ]);
    await _drainFontCallback(tester);
  });

  testWidgets('email never breaks mid-word, en, 320dp', (tester) async {
    await _pumpConfirmation(tester, const Locale('en'));
    _expectEmailSegmentsInOrder(tester, [
      'ahmed.',
      'mohamed@',
      'gmail.',
      'com',
    ]);
    await _drainFontCallback(tester);
  });

  testWidgets('long email breaks at segments, never mid-word, ar, 320dp', (
    tester,
  ) async {
    await _pumpConfirmation(
      tester,
      const Locale('ar'),
      email: 'mohamed.abdulrahman@example.com',
    );
    _expectEmailSegmentsInOrder(tester, [
      'mohamed.',
      'abdulrahman@',
      'example.',
      'com',
    ]);
    await _drainFontCallback(tester);
  });

  testWidgets('pinned long email breaks at segments, never mid-word, ar, 320dp', (
    tester,
  ) async {
    await _pumpConfirmation(
      tester,
      const Locale('ar'),
      email: _longEmail,
    );
    // The pinned long local is 290dp at 20sp and the card content is
    // 240dp, so it breaks at its dots; the domain (201dp) fits one line.
    // No segment is ever split mid-word.
    _expectEmailSegmentsInOrder(tester, [
      'elsayed.',
      'mohamed.',
      'abdulrahman@',
      'example-.',
      'company.',
      'com',
    ]);
    await _drainFontCallback(tester);
  });

  testWidgets('pinned long email breaks at segments, never mid-word, en, 320dp', (
    tester,
  ) async {
    await _pumpConfirmation(
      tester,
      const Locale('en'),
      email: _longEmail,
    );
    _expectEmailSegmentsInOrder(tester, [
      'elsayed.',
      'mohamed.',
      'abdulrahman@',
      'example-.',
      'company.',
      'com',
    ]);
    await _drainFontCallback(tester);
  });

  testWidgets('title gradient bar clears the Arabic descenders, ar, 320dp', (
    tester,
  ) async {
    await _pumpConfirmation(tester, const Locale('ar'));
    // Measured 0px before the fix: the bar touched the tail of ي in
    // «الإلكتروني». English has 31px; Arabic must have the same air.
    expect(await _titleBarGapPx(tester), greaterThanOrEqualTo(24));
    await _drainFontCallback(tester);
  });

  testWidgets('title gradient bar clears the title, en, 320dp', (tester) async {
    await _pumpConfirmation(tester, const Locale('en'));
    expect(await _titleBarGapPx(tester), greaterThanOrEqualTo(24));
    await _drainFontCallback(tester);
  });
}
