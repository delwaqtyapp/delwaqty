import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/shared/widgets/app_bar_title.dart';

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

  for (final Locale locale in <Locale>[
    const Locale('ar'),
    const Locale('en'),
  ]) {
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

  // The step, and the reason it is a step: at 320dp the cart title needs
  // 152.4dp at 22px and the bar leaves it far less. titleMedium is 99.5dp for
  // the same words, which fits the 124.0dp the bar has once the clear-cart
  // action is an icon, and does not fit the 81.2dp it has while that action is
  // still two words.
  for (final List<Object> cell in <List<Object>>[
    <Object>[320.0, 16.0, 'titleMedium'],
    <Object>[360.0, 22.0, 'titleLarge'],
    <Object>[390.0, 22.0, 'titleLarge'],
  ]) {
    final double width = cell[0] as double;
    final double expectedSize = cell[1] as double;
    final String expectedStyle = cell[2] as String;
    testWidgets('app bar title steps down below 360dp ($width dp)', (
      WidgetTester tester,
    ) async {
      setGoldenViewport(tester, size: Size(width, 800));
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar'),
          theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
          home: Scaffold(
            appBar: AppBar(
              automaticallyImplyLeading: false,
              leadingWidth: 64,
              leading: const SizedBox.shrink(),
              title: const AppBarTitle('سلة المشتريات'),
              actions: <Widget>[
                IconButton(
                  onPressed: () {},
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final RenderParagraph rp = tester.renderObject<RenderParagraph>(
        find.text('سلة المشتريات'),
      );
      debugPrint(
        '[$width dp] family=${rp.text.style?.fontFamily} '
        'size=${rp.text.style?.fontSize} box=${rp.size.width.toStringAsFixed(1)} '
        'natural=${rp.getMaxIntrinsicWidth(double.infinity).toStringAsFixed(1)}',
      );
      expect(rp.text.style?.fontFamily, 'Cairo');
      expect(
        rp.text.style?.fontSize,
        expectedSize,
        reason: 'expected $expectedStyle',
      );
      expect(
        rp.size.width + 0.5,
        greaterThanOrEqualTo(rp.getMaxIntrinsicWidth(double.infinity)),
        reason: 'the title is still truncated at $width dp',
      );
    });
  }
}
