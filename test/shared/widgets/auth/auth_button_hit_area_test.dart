import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('AuthGradientButton hit area matches the painted pill', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 260,
                child: AuthGradientButton(
                  label: 'إنشاء حساب',
                  onPressed: () => taps++,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    final pill = tester.getRect(find.byType(AuthGradientButton));
    final ink = tester.getRect(find.byType(InkWell));

    // The padding belongs inside the InkWell. On the decorated container it
    // leaves a ring that looks like part of the pill but swallows the tap: the
    // one control a new user has to hit then reads as broken.
    expect(
      ink,
      pill,
      reason: 'the tappable area must be the whole painted pill',
    );

    await tester.tapAt(Offset(pill.left + 6, pill.center.dy));
    await tester.pump();
    expect(taps, 1, reason: 'a tap on the painted left edge must register');

    await tester.tapAt(Offset(pill.center.dx, pill.top + 6));
    await tester.pump();
    expect(taps, 2, reason: 'a tap near the top edge must register');

    await tester.tapAt(pill.center);
    await tester.pump();
    expect(taps, 3);
  });
}
