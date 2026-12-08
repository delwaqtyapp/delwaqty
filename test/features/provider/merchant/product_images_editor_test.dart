import 'package:delwaqty/features/provider/merchant/presentation/widgets/product_images_editor.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';

Widget _app(Widget child, {Locale locale = const Locale('en')}) {
  return MaterialApp(
    locale: locale,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );
}

void main() {
  final urls = [
    'https://x.test/a.jpg',
    'https://x.test/b.jpg',
    'https://x.test/c.jpg',
  ];

  testWidgets('shows a tile per image, the count and the add tile', (t) async {
    await t.pumpWidget(
      _app(
        ProductImagesEditor(
          urls: urls,
          onAdd: () {},
          onRemove: (_) {},
          onReorder: (_, _) {},
        ),
      ),
    );
    expect(find.byKey(const ValueKey('product-image-tile-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('product-image-tile-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('product-images-add')), findsOneWidget);
    expect(find.text('3 of 8'), findsOneWidget);
    expect(find.text('Main'), findsOneWidget);
  });

  testWidgets('remove button reports the tapped index', (t) async {
    int? removed;
    await t.pumpWidget(
      _app(
        ProductImagesEditor(
          urls: urls,
          onAdd: () {},
          onRemove: (i) => removed = i,
          onReorder: (_, _) {},
        ),
      ),
    );
    await t.tap(find.byKey(const ValueKey('product-image-remove-1')));
    expect(removed, 1);
  });

  testWidgets('add tile calls onAdd and disappears at the limit', (t) async {
    var adds = 0;
    await t.pumpWidget(
      _app(
        ProductImagesEditor(
          urls: urls,
          onAdd: () => adds++,
          onRemove: (_) {},
          onReorder: (_, _) {},
        ),
      ),
    );
    await t.tap(find.byKey(const ValueKey('product-images-add')));
    expect(adds, 1);

    await t.pumpWidget(
      _app(
        ProductImagesEditor(
          urls: urls,
          max: 3,
          onAdd: () => adds++,
          onRemove: (_) {},
          onReorder: (_, _) {},
        ),
      ),
    );
    expect(find.byKey(const ValueKey('product-images-add')), findsNothing);
  });

  testWidgets('long-press drag of tile 0 onto tile 2 reorders', (t) async {
    (int, int)? moved;
    await t.pumpWidget(
      _app(
        ProductImagesEditor(
          urls: urls,
          onAdd: () {},
          onRemove: (_) {},
          onReorder: (a, b) => moved = (a, b),
        ),
      ),
    );
    final from = t.getCenter(
      find.byKey(const ValueKey('product-image-tile-0')),
    );
    final to = t.getCenter(find.byKey(const ValueKey('product-image-tile-2')));
    final g = await t.startGesture(from);
    await t.pump(const Duration(milliseconds: 700));
    await g.moveTo(to, timeStamp: const Duration(milliseconds: 800));
    await t.pump();
    await g.up();
    await t.pumpAndSettle();
    expect(moved, (0, 2));
  });

  testWidgets('renders in Arabic (RTL) without overflow', (t) async {
    // At 2x, because at 1x this test passed on a clipped add-photo tile: the
    // scale is where the label and the cell disagree, so it is the scale the
    // proof has to run at.
    t.view.physicalSize = const Size(320, 900);
    t.view.devicePixelRatio = 1.0;
    t.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpWidget(
      _app(
        ProductImagesEditor(
          urls: urls,
          onAdd: () {},
          onRemove: (_) {},
          onReorder: (_, _) {},
        ),
        locale: const Locale('ar'),
      ),
    );
    expect(find.text('3 من 8'), findsOneWidget);
    expect(find.text('رئيسية'), findsOneWidget);
    // takeException used to stand here. It catches a RenderFlex and nothing
    // else: a label clamped by its own box throws nothing at all.
    expectTextNotClipped(t, find.text('إضافة صور'));
  });

  testWidgets(
    'null callbacks lock the editor: no add tile, no remove, no drag',
    (t) async {
      await t.pumpWidget(_app(const ProductImagesEditor(urls: ['a', 'b'])));
      expect(
        find.byKey(const ValueKey('product-image-remove-0')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('product-images-add')), findsNothing);
      expect(find.byType(LongPressDraggable<int>), findsNothing);
    },
  );

  testWidgets('at 2x the add tile grows to its label instead of clipping it', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 900);
    t.view.devicePixelRatio = 1.0;
    t.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpWidget(
      _app(
        Padding(
          padding: const EdgeInsets.all(16),
          child: ProductImagesEditor(urls: const [], onAdd: () {}),
        ),
        locale: const Locale('ar'),
      ),
    );
    final tile = t.getRect(find.byKey(const ValueKey('product-images-add')));
    final label = t.getRect(find.text('إضافة صور'));
    // Nothing of the label sits outside the tile it belongs to.
    expect(label.left, greaterThanOrEqualTo(tile.left));
    expect(label.right, lessThanOrEqualTo(tile.right));
    expect(label.top, greaterThanOrEqualTo(tile.top));
    expect(label.bottom, lessThanOrEqualTo(tile.bottom));
    // The box checks above are sanity, not proof: a Text with softWrap:false
    // reports a box clamped to its constraint while it paints past it, which
    // is how the clipped tile once passed for fine. The proof is this.
    expectTextNotClipped(
      t,
      find.text('إضافة صور'),
      reason: 'the tile must not clamp the label it is sized from',
    );
    // And it is one line, not a wrapped one.
    final text = t.widget<Text>(find.text('إضافة صور'));
    expect(text.maxLines, 1);
    expect(text.softWrap, isFalse);
  });

  testWidgets('at 1x the add tile is still a square cell', (t) async {
    await t.pumpWidget(
      _app(
        Padding(
          padding: const EdgeInsets.all(16),
          child: ProductImagesEditor(urls: const [], onAdd: () {}),
        ),
        locale: const Locale('ar'),
      ),
    );
    final tile = t.getRect(find.byKey(const ValueKey('product-images-add')));
    expect(tile.width, closeTo(tile.height, 0.5));
  });
}
