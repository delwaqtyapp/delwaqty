import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/_shared/notifications/notifications_module.dart';
import 'package:delwaqty/shared/widgets/support_unread_badge.dart';

Widget _app(int count) => ProviderScope(
  overrides: [
    unreadSupportCountProvider.overrideWith((ref) => Stream.value(count)),
  ],
  child: const MaterialApp(home: Scaffold(body: SupportUnreadBadge())),
);

void main() {
  testWidgets('shows the unread count', (t) async {
    await t.pumpWidget(_app(3));
    await t.pump();
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('caps at 99+', (t) async {
    await t.pumpWidget(_app(250));
    await t.pump();
    expect(find.text('99+'), findsOneWidget);
  });

  testWidgets('renders nothing at zero', (t) async {
    await t.pumpWidget(_app(0));
    await t.pump();
    expect(find.byType(Text), findsNothing);
  });
}
