// Overflow attribution for layout probes.
//
// Why this exists: `tester.takeException()` hands back only the FlutterError
// object, which for an overflow is the one-line summary ("A RenderFlex
// overflowed by N pixels on the bottom"). The widget that owns the RenderFlex,
// and the file:line:col it was created at, live in FlutterErrorDetails, which
// takeException() discards. A probe that reads only the summary can say a
// screen overflows but not which Column does, so every follow-up is a guess.
//
// Two answers, deliberately independent:
//   * `captureFlutterErrors` keeps the FlutterErrorDetails the framework
//     reported, including `details.toString()`, which carries the engine's own
//     "The relevant error-causing widget was: ... file:line:col" line.
//   * `flexReport` walks every Flex in the tree and measures its main-axis
//     content against the space it was actually given, so a second method can
//     confirm or contradict the first. It also reports unbounded flexes, which
//     cannot overflow themselves: their content lands on their nearest
//     bounded ancestor, and knowing that is usually the whole diagnosis.
//
// Use it in a probe, not in a test that must pass: while a capture is active
// the framework's own handler is bypassed, so an overflow no longer fails the
// test on its own.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs [body] with every reported [FlutterErrorDetails] collected instead of
/// handed to the test framework, then restores the previous handler.
///
/// The returned list is in report order, which is layout order.
Future<List<FlutterErrorDetails>> captureFlutterErrors(
  Future<void> Function() body,
) async {
  final captured = <FlutterErrorDetails>[];
  final previous = FlutterError.onError;
  FlutterError.onError = captured.add;
  try {
    await body();
  } finally {
    FlutterError.onError = previous;
  }
  return captured;
}

/// The first line of each captured error, which is the summary the test would
/// otherwise have failed on.
List<String> errorHeadlines(List<FlutterErrorDetails> captured) {
  return [
    for (final details in captured)
      details.exception is FlutterError
          ? (details.exception as FlutterError).message.split('\n').first
          : details.exception.toString(),
  ];
}

/// The full diagnostic text of one captured error, including the creator
/// location of the widget that caused it.
///
/// This is the string a developer would have seen on the console, and it is
/// what `tester.takeException()` cannot give back.
String describeError(FlutterErrorDetails details) => details.toString();

/// Every line of the framework's dump that names where the error came from.
///
/// Prints the "relevant error-causing widget" block when the framework set one,
/// so a report can quote the location rather than describe it.
String errorOrigin(FlutterErrorDetails details) {
  final lines = details.toString().split('\n');
  final start = lines.indexWhere(
    (line) => line.contains('relevant error-causing widget'),
  );
  if (start < 0) return '(no creator location in this error)';
  return lines.skip(start).take(3).join('\n').trim();
}

/// Main-axis extent of a Flex's children as laid out.
double _contentExtent(RenderFlex flex) {
  var total = 0.0;
  RenderBox? child = flex.firstChild;
  while (child != null) {
    total += flex.direction == Axis.vertical
        ? child.size.height
        : child.size.width;
    child = flex.childAfter(child);
  }
  return total;
}

/// One entry per Flex in the tree: what it was given, what its children need,
/// and the difference. Overflowing flexes also carry their creator chain.
///
/// A Flex reported as `unbounded` was laid out with no limit on its main axis
/// (a Column inside a ListView, for instance). It cannot overflow itself; its
/// content is what shows up as an overflow on the nearest bounded ancestor.
List<String> flexReport(WidgetTester tester, {int chainLimit = 14}) {
  final lines = <String>[];
  for (final element in find.byWidgetPredicate((w) => w is Flex).evaluate()) {
    final render = element.renderObject;
    if (render is! RenderFlex) continue;
    final vertical = render.direction == Axis.vertical;
    final available = vertical
        ? render.constraints.maxHeight
        : render.constraints.maxWidth;
    final content = _contentExtent(render);
    final bounded = available.isFinite;
    final overflow = bounded ? content - available : double.nan;
    lines.add(
      'FLEX ${element.widget.runtimeType} ${vertical ? 'v' : 'h'} '
      'available=${bounded ? available.toStringAsFixed(1) : 'unbounded'} '
      'content=${content.toStringAsFixed(1)} '
      'overflow=${bounded ? overflow.toStringAsFixed(1) : 'n/a'} '
      'size=${render.size} children=${render.childCount}',
    );
    if (bounded && overflow > 0.5) {
      String chain;
      try {
        chain = element.debugGetCreatorChain(chainLimit);
      } catch (e) {
        chain = 'chain unavailable: $e';
      }
      lines.add('  OVERFLOW chain: $chain');
    }
  }
  return lines;
}

/// Fails unless every text run in the tree is laid out in one of
/// [loadedFamilies], which the caller must actually have loaded.
///
/// An overflow measured over the test's fallback font is not a measurement: the
/// engine's fallback draws every glyph as a box, which changes how many lines a
/// label wraps to and can multiply the reported overflow. Any probe that prints
/// pixel geometry calls this first, or states which runs it could not vouch for.
void expectOnlyLoadedFonts(
  WidgetTester tester, {
  required Set<String> loadedFamilies,
  Set<String> allowUnbackedIn = const {},
}) {
  final unbacked = <String>[];
  for (final element in find.byType(RichText).evaluate()) {
    final rich = element.widget as RichText;
    final family = rich.text.style?.fontFamily;
    if (family != null && loadedFamilies.contains(family)) continue;
    final allowed = allowUnbackedIn.any(
      (type) => _hasAncestorNamed(element, type),
    );
    unbacked.add(
      '${family ?? '<no family>'} :: ${rich.text.toPlainText()} '
      '(allowed=$allowed)',
    );
  }
  expect(
    unbacked.where((entry) => !entry.endsWith('(allowed=true)')),
    isEmpty,
    reason:
        'these runs are laid out in a font this test never loaded, so any '
        'geometry measured here is a picture of a box font: $unbacked',
  );
}

bool _hasAncestorNamed(Element element, String typeName) {
  var found = false;
  element.visitAncestorElements((ancestor) {
    if (ancestor.widget.runtimeType.toString() == typeName) {
      found = true;
      return false;
    }
    return true;
  });
  return found;
}
