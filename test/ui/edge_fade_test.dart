import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/shared/widgets/edge_fade.dart';

Widget _host({
  required int items,
  TextDirection direction = TextDirection.ltr,
}) {
  return MaterialApp(
    home: Directionality(
      textDirection: direction,
      child: Scaffold(
        body: Center(
          child: SizedBox(
            width: 300,
            height: 60,
            child: EdgeFade(
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: items,
                itemBuilder: (_, int i) =>
                    SizedBox(width: 100, height: 60, child: Text('item $i')),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('a row that fits gets no shader at all', (tester) async {
    await tester.pumpWidget(_host(items: 2));
    await tester.pumpAndSettle();
    expect(
      find.byType(ShaderMask),
      findsNothing,
      reason:
          'an edge that fades when there is nothing beyond it is a lie '
          'about the content',
    );
  });

  testWidgets('a row that overflows gets the fade', (tester) async {
    await tester.pumpWidget(_host(items: 10));
    await tester.pumpAndSettle();
    expect(find.byType(ShaderMask), findsOneWidget);
  });

  testWidgets('the wrapper changes no layout', (tester) async {
    await tester.pumpWidget(_host(items: 2));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(ListView)), const Size(300, 60));
    await tester.pumpWidget(_host(items: 10));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(ListView)), const Size(300, 60));
  });

  testWidgets('scrolling to the end keeps a fade, on the other side', (
    tester,
  ) async {
    await tester.pumpWidget(_host(items: 10));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(-5000, 0));
    await tester.pumpAndSettle();
    expect(
      find.byType(ShaderMask),
      findsOneWidget,
      reason:
          'scrolled to the end the row still has content behind it, so '
          'the fade belongs on the start edge',
    );
  });

  testWidgets('right to left works the same', (tester) async {
    await tester.pumpWidget(_host(items: 10, direction: TextDirection.rtl));
    await tester.pumpAndSettle();
    expect(find.byType(ShaderMask), findsOneWidget);
    expect(tester.getSize(find.byType(ListView)), const Size(300, 60));
  });
}
