import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/driver_rating_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // The stars are Material icons, not text glyphs; loading them avoids a
    // passing golden that silently pictures five empty boxes.
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700, 800, 900],
      materialIcons: true,
    );
  });

  Widget app({
    int rating = 0,
    ValueChanged<int>? onRatingChanged,
    VoidCallback? onSubmit,
  }) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
      home: Scaffold(
        body: DriverRatingBar(
          rating: rating,
          onRatingChanged: onRatingChanged ?? (_) {},
          controller: TextEditingController(),
          onSubmit: onSubmit ?? () {},
        ),
      ),
    );
  }

  testWidgets('submit stays disabled until a star is picked', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    final submit = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(submit.onPressed, isNull);
  });

  testWidgets('Arabic stars+comment submit fires after picking stars', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    var rating = 0;
    var submitted = 0;
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
        home: StatefulBuilder(
          // Capture the whole Scaffold so its opaque themed surface is part of
          // the frame, just as it is behind the bottomNavigationBar in the app.
          builder: (context, setState) => RepaintBoundary(
            key: const ValueKey('capture'),
            child: Scaffold(
              backgroundColor: Theme.of(context).colorScheme.surface,
              body: const SizedBox.expand(),
              bottomNavigationBar: DriverRatingBar(
                rating: rating,
                onRatingChanged: (r) => setState(() => rating = r),
                controller: controller,
                onSubmit: () => submitted++,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Five stars render; tapping the fourth selects 4.
    expect(find.byIcon(Icons.star_outline_rounded), findsNWidgets(5));
    await tester.tap(find.byIcon(Icons.star_outline_rounded).at(3));
    await tester.pumpAndSettle();
    expect(rating, 4);
    expect(find.byIcon(Icons.star_rounded), findsNWidgets(4));

    final submit = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(submit.onPressed, isNotNull);
    await tester.tap(find.byType(FilledButton));
    expect(submitted, 1);
    await tester.pumpAndSettle();

    await expectGoldenMatches(
      tester,
      find.byKey(const ValueKey('capture')),
      'goldens/driver_rating_ar.png',
    );
    expect(tester.takeException(), isNull);
  });
}
