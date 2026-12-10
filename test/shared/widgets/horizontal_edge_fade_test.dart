import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:delwaqty/shared/widgets/horizontal_edge_fade.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// The row's edge is the thing being fixed, so the assertion reads the edge
/// pixel, not the widget tree. A green background behind a black bar makes the
/// fade visible as green: where the mask is transparent the child disappears
/// and the background shows through, where it is opaque the bar stays black.
const _background = Color(0xFF00FF00);
const _ink = Color(0xFF000000);

const _viewportWidth = 360.0;

Widget _tree({
  required TextDirection direction,
  required double contentWidth,
  bool fade = true,
  ScrollController? controller,
}) {
  final content = SizedBox(
    width: contentWidth,
    height: 40,
    child: const ColoredBox(color: _ink),
  );
  final scroller = SingleChildScrollView(
    controller: controller,
    scrollDirection: Axis.horizontal,
    physics: const ClampingScrollPhysics(),
    child: content,
  );
  return Directionality(
    textDirection: direction,
    child: ColoredBox(
      color: _background,
      child: Center(
        child: SizedBox(
          width: _viewportWidth,
          height: 40,
          child: fade ? HorizontalEdgeFade(child: scroller) : scroller,
        ),
      ),
    ),
  );
}

class _Frame {
  _Frame(this.bytes, this.width, this.height);
  final Uint8List bytes;
  final int width;
  final int height;

  /// Green channel at [x] on the bar's centre line: 0 where the bar is drawn at
  /// full strength, ~255 where the fade has removed it entirely.
  int green(int x) {
    final y = height ~/ 2;
    final i = (y * width + x) * 4;
    return bytes[i + 1];
  }
}

Future<_Frame> _capture(WidgetTester tester, Widget tree) async {
  tester.view.physicalSize = const Size(_viewportWidth, 120);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    RepaintBoundary(key: const ValueKey('capture'), child: tree),
  );
  await tester.pump();
  await tester.pump();

  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('capture')),
  );
  late _Frame frame;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1.0);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    frame = _Frame(
      Uint8List.fromList(data!.buffer.asUint8List()),
      image.width,
      image.height,
    );
    image.dispose();
  });
  return frame;
}

void main() {
  testWidgets('a row that fits is pixel-identical to the same row with no '
      'fade at all', (tester) async {
    final plain = await _capture(
      tester,
      _tree(direction: TextDirection.rtl, contentWidth: 360, fade: false),
    );
    final faded = await _capture(
      tester,
      _tree(direction: TextDirection.rtl, contentWidth: 360),
    );

    expect(faded.green(2), lessThan(20), reason: 'start edge must be drawn');
    expect(faded.green(357), lessThan(20), reason: 'end edge must be drawn');
    expect(
      faded.bytes,
      equals(plain.bytes),
      reason:
          'nothing to continue means nothing to fade: the frame must be '
          'byte-identical to the same row without the fade widget',
    );
  });

  testWidgets('in Arabic a row that continues fades on the left, and only '
      'the left', (tester) async {
    final frame = await _capture(
      tester,
      _tree(direction: TextDirection.rtl, contentWidth: 800),
    );

    expect(
      frame.green(2),
      greaterThan(180),
      reason:
          'RTL trailing edge is the left edge: it is where the row '
          'continues, so it is where the fade belongs',
    );
    expect(frame.green(357), lessThan(20), reason: 'right edge is the start');
    expect(frame.green(180), lessThan(20), reason: 'the middle never fades');
  });

  testWidgets('in English the same row fades on the right, and only the '
      'right', (tester) async {
    final frame = await _capture(
      tester,
      _tree(direction: TextDirection.ltr, contentWidth: 800),
    );

    expect(frame.green(357), greaterThan(180));
    expect(frame.green(2), lessThan(20));
    expect(frame.green(180), lessThan(20));
  });

  testWidgets('scrolled into the middle, both edges fade because both sides '
      'continue', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final frame = await _capture(
      tester,
      _tree(
        direction: TextDirection.rtl,
        contentWidth: 800,
        controller: controller,
      ),
    );

    controller.jumpTo(200);
    await tester.pump();
    await tester.pump();

    final scrolled = await _capturePixels(tester);
    expect(frame.green(2), greaterThan(180));
    expect(scrolled.green(2), greaterThan(180));
    expect(scrolled.green(357), greaterThan(180));
    expect(scrolled.green(180), lessThan(20));
  });
}

Future<_Frame> _capturePixels(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('capture')),
  );
  late _Frame frame;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1.0);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    frame = _Frame(
      Uint8List.fromList(data!.buffer.asUint8List()),
      image.width,
      image.height,
    );
    image.dispose();
  });
  return frame;
}
