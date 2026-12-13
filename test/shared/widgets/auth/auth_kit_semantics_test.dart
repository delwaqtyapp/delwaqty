import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child) => MaterialApp(
  locale: const Locale('en'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: Center(child: child)),
);

void main() {
  testWidgets('password toggle is labeled for both states', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    Widget field(bool obscure) => _host(
      AuthField(
        controller: controller,
        hint: 'Password',
        icon: Icons.lock,
        obscure: obscure,
        onToggleObscure: () {},
      ),
    );

    await tester.pumpWidget(field(true));
    expect(find.byTooltip('Show password'), findsOneWidget);

    await tester.pumpWidget(field(false));
    expect(find.byTooltip('Hide password'), findsOneWidget);
  });

  testWidgets('back button is announced as a back button', (tester) async {
    final handle = tester.ensureSemantics();
    var tapped = 0;
    await tester.pumpWidget(_host(AuthBackButton(onTap: () => tapped++)));
    expect(
      tester.getSemantics(find.byType(AuthBackButton)),
      matchesSemantics(label: 'Back', isButton: true),
    );
    await tester.tap(find.byType(AuthBackButton));
    expect(tapped, 1);
    handle.dispose();
  });
}
