import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/theme/app_theme.dart';

import '../../helpers/golden_harness.dart';

/// Every label on every screen is Cairo. The app bar title was the one that
/// was not: appBarTheme built its titleTextStyle from AppTextStyles.titleLarge,
/// which carries no font family, so the title fell through to the engine's
/// default - the placeholder font in a test, the platform font on a phone -
/// while every other string on the same screen resolved to Cairo.
///
/// Red before the fix: the title's resolved family is null.
void main() {
  setUpAll(() async {
    await loadGoldenFonts(cairoWeights: <int>[400, 600, 800]);
  });

  for (final Locale locale in <Locale>[const Locale('ar'), const Locale('en')]) {
    testWidgets('app bar title resolves to Cairo ${locale.languageCode}', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
          home: Scaffold(
            appBar: AppBar(title: const Text('سلة المشتريات')),
            body: const SizedBox.shrink(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final RenderParagraph rp = tester.renderObject<RenderParagraph>(
        find.text('سلة المشتريات'),
      );
      debugPrint(
        'app bar title family=${rp.text.style?.fontFamily} '
        'weight=${rp.text.style?.fontWeight}',
      );
      expect(rp.text.style?.fontFamily, 'Cairo');
    });
  }
}
