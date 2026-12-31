import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/checkout_page.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:delwaqty/features/customer/location/presentation/widgets/smart_map_picker_sheet.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/adaptive_tile_wrap.dart';

Future<void> _loadCairo() async {
  // Load exactly the same Cairo weights every other golden test in this
  // repo loads (400/700): fonts registered through FontLoader live in the
  // shared engine font collection, so extra weights here would change font
  // resolution in unrelated golden tests running in the same process.
  final loader = FontLoader('Cairo');
  for (final w in [400, 700]) {
    loader.addFont(
      File('fonts/Cairo-$w.ttf')
          .readAsBytes()
          .then((b) => ByteData.view(b.buffer)),
    );
  }
  await loader.load();
}

// Widget tests don't register Geolocator. `_determinePosition` catches its
// MissingPluginException and returns null; the map-picker layout tests below use
// the debug map placeholder and assert UI geometry, not native GPS behavior.
class _NoLocation extends UserLocationNotifier {
  @override
  Future<UserLocation?> build() async => null;
}

class _FixedLocation extends UserLocationNotifier {
  @override
  Future<UserLocation?> build() async => UserLocation(
    latitude: 30.0444,
    longitude: 31.2357,
    detailedAddress: 'وسط البلد، القاهرة',
    accuracyMeters: 12.4,
  );
}

Widget _app(
  Widget child, {
  double textScale = 1.0,
  List<Override> overrides = const [],
}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ar'),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child,
        ),
      ),
    ),
  );
}

void _smallScreen(WidgetTester tester, {Size size = const Size(320, 568)}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

Widget _tile(String label) => Container(
  key: Key('tile-$label'),
  padding: const EdgeInsets.all(10),
  decoration: BoxDecoration(
    color: const Color(0xFFEDE7FA),
    borderRadius: BorderRadius.circular(14),
  ),
  child: Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      const Icon(Icons.star_rounded, size: 21),
      const SizedBox(height: 8),
      Text(
        label,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
      ),
    ],
  ),
);

const _mapKey = Key('debug-map-placeholder');

void _useMapPlaceholder() {
  SmartMapPickerSheet.debugMapOverride = (context) =>
      Container(key: _mapKey, color: Colors.green);
  SmartMapPickerSheet.debugSearchHits = null;
  SmartMapPickerSheet.debugLockingGps = null;
  SmartMapPickerSheet.debugResolvedAddress = null;
  SmartMapPickerSheet.debugAccuracyMeters = null;
}

void _forceResolvedGps() {
  SmartMapPickerSheet.debugLockingGps = false;
  SmartMapPickerSheet.debugAccuracyMeters = 12.4;
  SmartMapPickerSheet.debugResolvedAddress = 'وسط البلد، القاهرة';
}

void _expectMapPickerScrollCue(WidgetTester tester) {
  final scrollbarFinder = find.byType(Scrollbar).first;
  final scrollableFinder = find
      .descendant(of: scrollbarFinder, matching: find.byType(Scrollable))
      .first;
  final position = tester.state<ScrollableState>(scrollableFinder).position;
  final hasOverflow = position.maxScrollExtent > 0;
  final scrollbar = tester.widget<Scrollbar>(scrollbarFinder);
  expect(scrollbar.thumbVisibility, hasOverflow);
  expect(scrollbar.trackVisibility, hasOverflow);
  expect(scrollbar.thickness, 8);
}

void _expectMapPickerMapUsable(WidgetTester tester) {
  final mapRect = tester.getRect(find.byKey(_mapKey));
  final scrollableFinder = find.byType(Scrollable).first;
  final scrollViewport = tester.getRect(scrollableFinder);
  expect(mapRect.height, greaterThanOrEqualTo(568 * 0.47));
  expect(mapRect.top, greaterThanOrEqualTo(scrollViewport.top - 1));
  expect(mapRect.bottom, lessThanOrEqualTo(scrollViewport.bottom + 1));
  final statusRect = tester.getRect(
    find.byKey(const Key('map-picker-compact-status')),
  );
  expect(statusRect.top, greaterThanOrEqualTo(mapRect.top));
  expect(statusRect.bottom, lessThanOrEqualTo(mapRect.bottom));
  expect(mapRect.height - statusRect.height, greaterThanOrEqualTo(568 * 0.4));
}

void _expectMapPickerVisibleMapFloor(
  WidgetTester tester, {
  double availableHeight = 568,
}) {
  final mapRect = tester.getRect(find.byKey(_mapKey));
  final scrollableFinder = find.byType(Scrollable).first;
  final viewport = tester.getRect(scrollableFinder);
  final visibleTop = mapRect.top > viewport.top ? mapRect.top : viewport.top;
  final visibleBottom = mapRect.bottom < viewport.bottom
      ? mapRect.bottom
      : viewport.bottom;
  final statusRect = tester.getRect(
    find.byKey(const Key('map-picker-compact-status')),
  );
  final visibleStatusTop = statusRect.top > visibleTop
      ? statusRect.top
      : visibleTop;
  final visibleStatusBottom = statusRect.bottom < visibleBottom
      ? statusRect.bottom
      : visibleBottom;
  final visibleStatusHeight = visibleStatusBottom > visibleStatusTop
      ? visibleStatusBottom - visibleStatusTop
      : 0.0;
  expect(
    visibleBottom - visibleTop - visibleStatusHeight,
    greaterThanOrEqualTo(availableHeight * 0.4),
  );
}

void _expectMapPickerEssentialCopyVisible(WidgetTester tester) {
  final context = tester.element(find.byType(SmartMapPickerSheet));
  final l10n = AppLocalizations.of(context);
  final title = find.text(l10n.pickLocationOnMapCompact);
  final instruction = find.text(l10n.dragMapToRefineLocationCompact);
  expect(title, findsOneWidget);
  expect(instruction, findsOneWidget);
  final titleRect = tester.getRect(title);
  final instructionRect = tester.getRect(instruction);
  final mapRect = tester.getRect(find.byKey(_mapKey));
  expect(titleRect.top, greaterThanOrEqualTo(0));
  expect(titleRect.bottom, lessThanOrEqualTo(instructionRect.top));
  expect(instructionRect.bottom, lessThan(mapRect.top));
  expect(tester.widget<Text>(instruction).maxLines, isNull);
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await _loadCairo();
  });
  tearDown(() {
    SmartMapPickerSheet.debugMapOverride = null;
    SmartMapPickerSheet.debugSearchHits = null;
  });

  testWidgets('AdaptiveTileWrap: 3 tiles, 320px, scale 1.0', (tester) async {
    _smallScreen(tester);
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(24),
            child: AdaptiveTileWrap(
              children: [_tile('المحفظة'), _tile('المكافآت'), _tile('الطلبات')],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(AdaptiveTileWrap),
      matchesGoldenFile('goldens/tiles_320_scale10.png'),
    );
  });

  testWidgets('AdaptiveTileWrap: 3 tiles, 320px, scale 2.0 -> no orphan', (
    tester,
  ) async {
    _smallScreen(tester);
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(24),
            child: AdaptiveTileWrap(
              children: [_tile('المحفظة'), _tile('المكافآت'), _tile('الطلبات')],
            ),
          ),
        ),
        textScale: 2.0,
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    final third = tester.getRect(find.byKey(const Key('tile-الطلبات')));
    final wrap = tester.getRect(find.byType(AdaptiveTileWrap));
    expect(third.width, greaterThan(wrap.width * 0.6));
    await expectLater(
      find.byType(AdaptiveTileWrap),
      matchesGoldenFile('goldens/tiles_320_scale20.png'),
    );
  });

  testWidgets('map picker at 2.0: acquiring state, overlays keep pin clear', (
    tester,
  ) async {
    _smallScreen(tester);
    _useMapPlaceholder();
    await tester.pumpWidget(
      _app(
        const Scaffold(
          resizeToAvoidBottomInset: false,
          body: SmartMapPickerSheet(),
        ),
        textScale: 2.0,
        overrides: [userLocationProvider.overrideWith(_NoLocation.new)],
      ),
    );
    // First frames: GPS detection kicks in (acquiring state).
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);

    final mapRect = tester.getRect(find.byKey(_mapKey));
    expect(mapRect.height, greaterThanOrEqualTo(568 * 0.47));
    _expectMapPickerMapUsable(tester);
    _expectMapPickerEssentialCopyVisible(tester);
    _expectMapPickerScrollCue(tester);

    // GPS action stays inside the map's horizontal bounds...
    final fab = tester.getRect(find.byType(FloatingActionButton));
    expect(fab.left, greaterThanOrEqualTo(mapRect.left - 1));
    expect(fab.right, lessThanOrEqualTo(mapRect.right + 1));
    // ...and never covers the center pin area.
    final pinZone = Rect.fromCenter(
      center: mapRect.center,
      width: 120,
      height: 120,
    );
    expect(fab.overlaps(pinZone), isFalse);
    final pin = tester.getRect(find.byIcon(Icons.location_on_rounded));
    expect(pinZone.contains(pin.center), isTrue);

    // The compact GPS status lives at the map's top edge, leaving the center
    // pin and the remaining 40% viewport floor unobscured.
    final status = tester.getRect(
      find.byKey(const Key('map-picker-compact-status')),
    );
    expect(status.bottom, lessThanOrEqualTo(mapRect.top + 48));

    await expectLater(
      find.byType(SmartMapPickerSheet),
      matchesGoldenFile('goldens/map_picker_acquiring_320_scale20.png'),
    );

    // Search field is reachable by scrolling the top region.
    await tester.ensureVisible(find.byType(TextField));
    await tester.pump();
    final field = tester.getRect(find.byType(TextField));
    expect(field.top, greaterThanOrEqualTo(0));
    expect(field.bottom, lessThanOrEqualTo(568));
  });

  testWidgets('map picker at 2.0: resolved state + keyboard open', (
    tester,
  ) async {
    _smallScreen(tester);
    _useMapPlaceholder();
    _forceResolvedGps();
    await tester.pumpWidget(
      _app(
        const Scaffold(
          resizeToAvoidBottomInset: false,
          body: SmartMapPickerSheet(),
        ),
        textScale: 2.0,
        overrides: [userLocationProvider.overrideWith(_FixedLocation.new)],
      ),
    );
    await _settle(tester);
    final settleError = tester.takeException();
    if (settleError != null) {
      // ignore: avoid_print
      print('SETTLE-ERROR: $settleError');
    }
    expect(settleError, isNull);

    final mapRect = tester.getRect(find.byKey(_mapKey));
    expect(mapRect.height, greaterThanOrEqualTo(568 * 0.47));
    _expectMapPickerMapUsable(tester);
    _expectMapPickerEssentialCopyVisible(tester);
    _expectMapPickerScrollCue(tester);
    final confirm = find.text(
      AppLocalizations.of(tester.element(find.byType(SmartMapPickerSheet)))
          .confirmSelectedLocation,
    );
    expect(confirm, findsOneWidget);
    expect(
      tester.getRect(confirm).bottom,
      lessThanOrEqualTo(tester.view.physicalSize.height),
    );
    final confirmButton = find.ancestor(
      of: confirm,
      matching: find.byType(FilledButton),
    );
    final confirmTextRect = tester.getRect(confirm);
    final confirmButtonRect = tester.getRect(confirmButton);
    expect(confirmTextRect.top, greaterThanOrEqualTo(confirmButtonRect.top));
    expect(confirmTextRect.bottom, lessThanOrEqualTo(confirmButtonRect.bottom));
    expect(confirmButtonRect.height, 56);
    expect(tester.widget<Text>(confirm).maxLines, isNull);
    final fab = tester.getRect(find.byType(FloatingActionButton));
    final pinZone = Rect.fromCenter(
      center: mapRect.center,
      width: 120,
      height: 120,
    );
    expect(fab.overlaps(pinZone), isFalse);

    await expectLater(
      find.byType(SmartMapPickerSheet),
      matchesGoldenFile('goldens/map_picker_resolved_320_scale20.png'),
    );

    // Keyboard open: sheet shrinks into the space above the keyboard.
    tester.view.viewInsets = const FakeViewPadding(bottom: 240);
    addTearDown(tester.view.resetViewInsets);
    await tester.ensureVisible(find.byType(TextField));
    await tester.showKeyboard(find.byType(TextField));
    await tester.pump();
    final kbError = tester.takeException();
    if (kbError != null) {
      // ignore: avoid_print
      FlutterError.dumpErrorToConsole(
        FlutterErrorDetails(exception: kbError),
        forceReport: true,
      );
    }
    expect(kbError, isNull);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final sheet = tester.getRect(find.byType(SmartMapPickerSheet));
    expect(sheet.bottom, lessThanOrEqualTo(568 - 240 + 1));
    _expectMapPickerVisibleMapFloor(tester, availableHeight: 328);
    final tightScrollbar = tester.widget<RawScrollbar>(
      find.byKey(const Key('map-picker-tight-scrollbar')),
    );
    expect(tightScrollbar.thumbVisibility, isTrue);
    expect(tightScrollbar.thumbColor, const Color(0xFF5B3DF0));
    final tightScroll = find.byKey(const Key('map-picker-tight-scroll'));
    final tightViewportRect = tester.getRect(tightScroll);
    expect(
      tester.getRect(confirmButton).bottom,
      greaterThan(tightViewportRect.bottom),
    );
    await expectLater(
      find.byType(SmartMapPickerSheet),
      matchesGoldenFile('goldens/map_picker_keyboard_320_scale20.png'),
    );
    await tester.ensureVisible(confirmButton);
    await tester.pump();
    expect(
      tester.getRect(confirmButton).bottom,
      lessThanOrEqualTo(tightViewportRect.bottom),
    );
  });

  testWidgets('map picker at 2.0: search results dropdown fits', (
    tester,
  ) async {
    _smallScreen(tester);
    _useMapPlaceholder();
    _forceResolvedGps();
    SmartMapPickerSheet.debugSearchHits = const [
      (title: 'ميدان التحرير', subtitle: 'وسط البلد، القاهرة'),
      (title: 'برج القاهرة', subtitle: 'الزمالك، القاهرة'),
      (title: 'قلعة صلاح الدين', subtitle: 'القلعة، القاهرة'),
    ];
    await tester.pumpWidget(
      _app(
        const Scaffold(
          resizeToAvoidBottomInset: false,
          body: SmartMapPickerSheet(),
        ),
        textScale: 2.0,
        overrides: [userLocationProvider.overrideWith(_FixedLocation.new)],
      ),
    );
    await _settle(tester);
    final settleError = tester.takeException();
    if (settleError != null) {
      // ignore: avoid_print
      print('SETTLE-ERROR: $settleError');
    }
    expect(settleError, isNull);
    final mapRect = tester.getRect(find.byKey(_mapKey));
    expect(mapRect.height, greaterThanOrEqualTo(568 * 0.47));
    final resultsPage = find.byType(PageView).first;
    expect(tester.getSize(resultsPage).height, 97);
    expect(find.text('ميدان التحرير'), findsOneWidget);
    await tester.drag(resultsPage, const Offset(0, -97));
    await tester.pumpAndSettle();
    final secondTitle = find.text('برج القاهرة');
    final secondSubtitle = find.text('الزمالك، القاهرة');
    expect(secondTitle, findsOneWidget);
    expect(secondSubtitle, findsOneWidget);
    final resultViewport = tester.getRect(resultsPage);
    for (final label in [secondTitle, secondSubtitle]) {
      final labelRect = tester.getRect(label);
      expect(labelRect.top, greaterThanOrEqualTo(resultViewport.top));
      expect(labelRect.bottom, lessThanOrEqualTo(resultViewport.bottom));
    }
    _expectMapPickerVisibleMapFloor(tester);
    await expectLater(
      find.byType(SmartMapPickerSheet),
      matchesGoldenFile('goldens/map_picker_hits_320_scale20.png'),
    );
  });

  testWidgets('map picker hides scroll cue when compact content fits', (
    tester,
  ) async {
    _smallScreen(tester, size: const Size(320, 1000));
    _useMapPlaceholder();
    await tester.pumpWidget(
      _app(
        const Scaffold(
          resizeToAvoidBottomInset: false,
          body: SmartMapPickerSheet(),
        ),
        textScale: 2.0,
        overrides: [userLocationProvider.overrideWith(_NoLocation.new)],
      ),
    );
    await _settle(tester);
    await tester.pump(const Duration(seconds: 21));
    expect(tester.takeException(), isNull);
    _expectMapPickerScrollCue(tester);
    expect(
      tester.widget<Scrollbar>(find.byType(Scrollbar).first).thumbVisibility,
      isFalse,
    );
  });

  testWidgets('checkout saved-address chips at 2.0 narrow: no clipping', (
    tester,
  ) async {
    _smallScreen(tester);
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: SavedAddressChipStrip(
            addresses: const [
              {
                'label': 'المنزل',
                'address': 'شارع رمسيس',
                'latitude': 30.05,
                'longitude': 31.24,
              },
              {
                'label': 'العمل',
                'address': 'مدينة نصر',
                'latitude': 30.06,
                'longitude': 31.25,
              },
            ],
            isSelected: (a) => a['label'] == 'المنزل',
            onSelect: (_) {},
          ),
        ),
        textScale: 2.0,
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    // Chips render inside the strip bounds (no vertical clipping).
    final strip = tester.getRect(find.byType(SavedAddressChipStrip));
    final chip = tester.getRect(find.byType(ChoiceChip).first);
    expect(chip.top, greaterThanOrEqualTo(strip.top - 1));
    expect(chip.bottom, lessThanOrEqualTo(strip.bottom + 1));
    await expectLater(
      find.byType(SavedAddressChipStrip),
      matchesGoldenFile('goldens/checkout_chips_320_scale20.png'),
    );
  });
}
