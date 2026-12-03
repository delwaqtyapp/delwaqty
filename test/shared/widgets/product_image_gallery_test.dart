import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/product_image_gallery.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(List<String> urls, {Locale locale = const Locale('en')}) {
  return MaterialApp(
    locale: locale,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: ProductImageGallery(
        urls: urls,
        height: 280,
        placeholder: (_) => const Text('placeholder'),
      ),
    ),
  );
}

void main() {
  testWidgets('no images shows the placeholder', (t) async {
    await t.pumpWidget(_app(const []));
    expect(find.text('placeholder'), findsOneWidget);
  });

  testWidgets('one image keeps the single-image layout', (t) async {
    await t.pumpWidget(_app(const ['https://x.test/a.jpg']));
    expect(find.byKey(const ValueKey('product-gallery-pager')), findsNothing);
    expect(find.byKey(const ValueKey('product-gallery-counter')), findsNothing);
    expect(find.byKey(const ValueKey('product-gallery-thumbs')), findsNothing);
  });

  testWidgets('several images show pager, counter and thumbnails', (t) async {
    await t.pumpWidget(
      _app(const [
        'https://x.test/a.jpg',
        'https://x.test/b.jpg',
        'https://x.test/c.jpg',
      ]),
    );
    expect(find.byKey(const ValueKey('product-gallery-pager')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('product-gallery-thumbs')),
      findsOneWidget,
    );
    expect(find.text('1 / 3'), findsOneWidget);
  });

  testWidgets('swiping moves to the next image and updates the counter', (
    t,
  ) async {
    await t.pumpWidget(
      _app(const ['https://x.test/a.jpg', 'https://x.test/b.jpg']),
    );
    // LTR: swipe left to go forward.
    await t.drag(
      find.byKey(const ValueKey('product-gallery-pager')),
      const Offset(-400, 0),
    );
    await t.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
  });

  testWidgets('Arabic (RTL) swipes the other way', (t) async {
    await t.pumpWidget(
      _app(const [
        'https://x.test/a.jpg',
        'https://x.test/b.jpg',
      ], locale: const Locale('ar')),
    );
    await t.drag(
      find.byKey(const ValueKey('product-gallery-pager')),
      const Offset(400, 0),
    );
    await t.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
  });

  testWidgets('tapping a thumbnail jumps to that image', (t) async {
    await t.pumpWidget(
      _app(const [
        'https://x.test/a.jpg',
        'https://x.test/b.jpg',
        'https://x.test/c.jpg',
      ]),
    );
    final thumbs = find.descendant(
      of: find.byKey(const ValueKey('product-gallery-thumbs')),
      matching: find.byType(GestureDetector),
    );
    await t.tap(thumbs.at(2));
    await t.pumpAndSettle();
    expect(find.text('3 / 3'), findsOneWidget);
  });

  testWidgets('fewer images after a refresh keeps counter and dots in range', (
    t,
  ) async {
    await t.pumpWidget(
      _app(const [
        'https://x.test/a.jpg',
        'https://x.test/b.jpg',
        'https://x.test/c.jpg',
      ]),
    );
    await t.drag(
      find.byKey(const ValueKey('product-gallery-pager')),
      const Offset(-400, 0),
    );
    await t.pumpAndSettle();
    await t.drag(
      find.byKey(const ValueKey('product-gallery-pager')),
      const Offset(-400, 0),
    );
    await t.pumpAndSettle();
    expect(find.text('3 / 3'), findsOneWidget);

    await t.pumpWidget(
      _app(const ['https://x.test/a.jpg', 'https://x.test/b.jpg']),
    );
    await t.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    expect(find.text('3 / 2'), findsNothing);
  });
}
