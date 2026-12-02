import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/financial/presentation/widgets/admin_reason_dialog.dart';

/// The reject/reverse reason dialog (605): confirm stays disabled until a
/// reason is typed, confirm returns the trimmed reason, cancel returns
/// null, and the controller survives the exit animation (disposed by the
/// dialog's own State, not by the caller after `showDialog` returns).
void main() {
  Future<String?> openAndInteract(
    WidgetTester tester, {
    required Future<void> Function(WidgetTester tester) interact,
  }) {
    String? result;
    return tester
        .pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme(),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    result = await showDialog<String>(
                      context: context,
                      builder: (ctx) => const AdminReasonDialog(
                        title: 'Reject',
                        hint: 'Reason shown to the driver',
                        confirmLabel: 'Reject',
                        cancelLabel: 'Cancel',
                      ),
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        )
        .then((_) async {
          await tester.tap(find.text('open'));
          await tester.pumpAndSettle();
          await interact(tester);
          return result;
        });
  }

  testWidgets('confirm is disabled until a reason is typed', (tester) async {
    await openAndInteract(
      tester,
      interact: (tester) async {
        final confirm = find.widgetWithText(FilledButton, 'Reject');
        expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
        await tester.enterText(find.byType(TextField), '   ');
        await tester.pump();
        expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
        await tester.enterText(find.byType(TextField), 'Wrong account');
        await tester.pump();
        expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
        await tester.tap(confirm);
        await tester.pumpAndSettle();
      },
    ).then((result) {
      expect(result, 'Wrong account');
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('cancel returns null and exit animation is clean', (
    tester,
  ) async {
    await openAndInteract(
      tester,
      interact: (tester) async {
        await tester.enterText(find.byType(TextField), 'draft reason');
        await tester.pump();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
      },
    ).then((result) {
      expect(result, isNull);
      expect(tester.takeException(), isNull);
    });
  });
}
