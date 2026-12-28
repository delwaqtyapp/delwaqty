import 'golden_harness.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('EditableText guard rejects a missing family', (tester) async {
    final controller = TextEditingController();
    final focusNode = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focusNode.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EditableText(
            controller: controller,
            focusNode: focusNode,
            style: const TextStyle(fontSize: 16),
            cursorColor: Colors.black,
            backgroundCursorColor: Colors.black,
          ),
        ),
      ),
    );

    expect(find.byType(EditableText), findsOneWidget);
    expect(
      () => expectEditableTextHasFontFamily(tester),
      throwsA(isA<TestFailure>()),
    );
  });

  testWidgets('EditableText guard accepts any non-null family', (tester) async {
    final controller = TextEditingController();
    final focusNode = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focusNode.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EditableText(
            controller: controller,
            focusNode: focusNode,
            style: const TextStyle(
              fontSize: 16,
              fontFamily: 'UnfamiliarTestFamily',
            ),
            cursorColor: Colors.black,
            backgroundCursorColor: Colors.black,
          ),
        ),
      ),
    );

    expectEditableTextHasFontFamily(tester, requireEditableText: true);
  });
}
