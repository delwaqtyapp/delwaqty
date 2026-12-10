import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';

/// AuthLink is the only teal line control on the auth screens, so its role
/// and its keyboard path are tested here once instead of per screen.
void main() {
  Widget app(void Function() onTap, {double? minTargetHeight}) => MaterialApp(
    home: Scaffold(
      body: Center(
        child: AuthLink(
          'Open the terms',
          onTap: onTap,
          minTargetHeight: minTargetHeight,
        ),
      ),
    ),
  );

  testWidgets('speaks as a button with its own tap action', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(app(() {}));
    await tester.pumpAndSettle();

    final data = tester
        .getSemantics(find.bySemanticsLabel('Open the terms'))
        .getSemanticsData();
    expect(data.flagsCollection.isButton, isTrue);
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    semantics.dispose();
  });

  testWidgets('a pointer tap fires it', (tester) async {
    var taps = 0;
    await tester.pumpWidget(app(() => taps++));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open the terms'));
    await tester.pumpAndSettle();
    expect(taps, 1);
  });

  testWidgets('Enter fires it once it holds focus', (tester) async {
    var taps = 0;
    await tester.pumpWidget(app(() => taps++));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(
      Focus.of(tester.element(find.text('Open the terms'))).hasFocus,
      isTrue,
      reason: 'the link has to take focus on Tab',
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(taps, 1);
  });

  testWidgets('Space fires it too, not just Enter', (tester) async {
    var taps = 0;
    await tester.pumpWidget(app(() => taps++));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(taps, 1);
  });

  testWidgets('a standalone line can ask for a 48dp target', (tester) async {
    await tester.pumpWidget(app(() {}, minTargetHeight: 48));
    await tester.pumpAndSettle();

    final size = tester.getSize(find.bySemanticsLabel('Open the terms'));
    expect(size.height, greaterThanOrEqualTo(48));
  });
}
