import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/golden_harness.dart';

/// A golden taken over text the test never loaded a font for pins a frame
/// full of boxes as if it were the screen, and passes for as long as nothing
/// else in the process happens to supply the family. The assertion exists to
/// make that a red instead of a note in a PR body, so it needs its own test:
/// one case that must fail and one that must pass, or a broken assertion
/// would itself be silent.
void main() {
  testWidgets('a run with no font family fails the assertion', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Text('الدفع', style: TextStyle(fontSize: 20))),
      ),
    );
    expect(
      () => expectEveryGlyphHasALoadedFont(
        tester,
        loadedFamilies: const {'Cairo'},
      ),
      throwsA(isA<TestFailure>()),
      reason: 'a style with no family resolves to the box font in a test',
    );
  });

  testWidgets('a run in a family the test loaded passes', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Text(
            'الدفع',
            style: TextStyle(fontSize: 20, fontFamily: 'Cairo'),
          ),
        ),
      ),
    );
    expectEveryGlyphHasALoadedFont(tester, loadedFamilies: const {'Cairo'});
  });
}
