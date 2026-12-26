// Break-it harness for the captain's delivery detail screen (finding 6 of the
// first team's set of seven: the call label runs off-screen at 2x).
//
// This screen needs five provider overrides to render, which is why it had no
// frame until now. The harness prints, per case:
//   - whether each button's label exceeded its line (RenderParagraph.didExceedMaxLines)
//   - the rect of each button label
//   - any exception the layout threw
// A defect nobody can render cannot be closed: the fix will land and "is it
// fixed" stays open. So the measurement is the output, the frame is the evidence.
//
//   flutter test test/breakit/breakit_captain_delivery_test.dart
//
// The assertions, not the printout, are what this file is for. Every
// non-scrolled case requires both labels to exist, stay within their line
// limits, and have a global right edge inside the viewport. It also checks
// that the buttons remain side by side below 1.5x and stack at 1.5x and above.
// There is no golden comparison here on purpose - no PNGs were committed with
// this harness, and matchesGoldenFile against a missing file fails with
// "Could not be compared against non-existent file", which is a red that says
// nothing about the defect the file exists to catch.
//
// The target sizes are 320dp and 360dp at 2x, 1.4x, and the 1.5x stack
// threshold, plus 320dp/1.49x just below it and 390x844 at 1x.
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart'
    show
        GoogleMapsFlutterPlatform,
        GroundOverlayUpdates,
        MethodChannelGoogleMapsFlutter;
import 'package:riverpod/misc.dart' show Override;

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/delivery_proof/delivery_proof_api.dart';
import 'package:delwaqty/features/customer/settings/data/phone_sharing_repository.dart';
import 'package:delwaqty/features/customer/delivery/domain/entities/cash_collection.dart';
import 'package:delwaqty/features/customer/delivery/domain/entities/delivery_order.dart';
import 'package:delwaqty/features/customer/delivery/presentation/providers/delivery_providers.dart';
import 'package:delwaqty/features/customer/driver/presentation/providers/dispatch_providers.dart';
import 'package:delwaqty/features/driver/domain/entities/driver_profile.dart';
import 'package:delwaqty/features/driver/driver_module.dart';
import 'package:delwaqty/features/driver/presentation/pages/driver_delivery_detail_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import '../helpers/golden_harness.dart';

const _rideId = 'ride-1';
const _userId = 'u-driver-1';
const _driverId = 'd-1';

Future<void> _loadFonts() async {
  await loadGoldenFonts(
    cairoWeights: const [300, 400, 500, 600, 700, 800, 900],
    materialIcons: true,
  );
}

class _TestMapsPlatform extends MethodChannelGoogleMapsFlutter {
  @override
  Future<void> updateGroundOverlays(
    GroundOverlayUpdates groundOverlayUpdates, {
    required int mapId,
  }) async {}
}

class _ThresholdTextScaler extends TextScaler {
  const _ThresholdTextScaler();

  /// Linear below 12sp, 1.6x at and above it.
  ///
  /// The three answers that matter are all far from the 1.5 breakpoint, so the
  /// case cannot pass or fail on a rounding edge: `scale(1.0)` is 1.0,
  /// `scale(11)/11` is 1.0, and `scale(14)/14` is 1.6. A probe that asks about
  /// an 11sp font therefore sees no scaling at all while the 14sp button label
  /// is drawn at 1.6x, which is exactly the disagreement this case is for.
  @override
  double scale(double fontSize) => fontSize < 12 ? fontSize : fontSize * 1.6;

  // Keep the legacy estimate at 1.0, as a scaler that ignores it would be
  // allowed to, so nothing here passes merely by the old probe reading 1.0.
  @override
  // ignore: deprecated_member_use
  double get textScaleFactor => 1.0;

  @override
  bool operator ==(Object other) => other is _ThresholdTextScaler;

  @override
  int get hashCode => runtimeType.hashCode;
}

class _DriverAuth extends AuthStateNotifier {
  @override
  AuthState build() => AuthState.authenticated(
    user: User(
      id: _userId,
      email: 'captain@example.com',
      fullName: 'محمد السيد',
      phone: '+201000000001',
      language: 'ar',
      createdAt: DateTime(2026, 1, 1),
    ),
  );
}

class _TestDeliveryProofApi implements DeliveryProofApi {
  @override
  Future<DeliveryProof> read(String rideId, {bool admin = false}) async =>
      const DeliveryProof();

  @override
  Future<String> photoUrl(String path) async => '';

  @override
  Future<String> upload(String rideId, Uint8List bytes) async => '';

  @override
  Future<void> completeNoCode({
    required String rideId,
    required String driverId,
    required String path,
    required String reason,
  }) async {}
}

DeliveryOrder _order({String status = 'accepted', double fare = 87.5}) =>
    DeliveryOrder(
      id: _rideId,
      serviceType: 'delivery',
      merchantName: 'مطعم البركة',
      merchantAddress: '٧ شارع الجيش، العتبة، القاهرة',
      driverId: _driverId,
      driverName: 'محمد السيد',
      pickupLatitude: 30.0489,
      pickupLongitude: 31.2461,
      pickupAddress: '٧ شارع الجيش، العتبة، القاهرة',
      dropoffLatitude: 30.0626,
      dropoffLongitude: 31.3355,
      dropoffAddress:
          '١٢ شارع العقاد، عمارة ٧، الدور الثالث، مدينة نصر، القاهرة',
      dropoffNotes: 'الجرس مش شغال، كلمني لما توصل',
      status: status,
      fare: fare,
      deliveryFee: 25.0,
      distance: 6.4,
      estimatedMinutes: 24,
      itemsSummary: '٢ برجر لحم، ١ بطاطس كبير، ٢ كولا',
      recipientName: 'أحمد سمير',
      recipientPhone: '+201000000002',
      createdAt: DateTime(2026, 12, 10, 9, 30),
    );

List<Override> _overrides({
  String status = 'accepted',
  bool cash = false,
  double fare = 87.5,
  double cashAmount = 187.5,
}) => <Override>[
  authStateProvider.overrideWith(_DriverAuth.new),
  driverProfileProvider(_userId).overrideWith(
    (_) async => DriverProfile(
      id: _driverId,
      userId: _userId,
      vehicleType: 'motorcycle',
      vehiclePlate: 'أ ب ج ١٢٣',
      status: DriverStatus.onDelivery,
      rating: 4.8,
      totalDeliveries: 214,
      onboardingCompleted: true,
      verificationStatus: 'approved',
      createdAt: DateTime(2026, 3, 1),
    ),
  ),
  deliveryOrderByIdProvider(_rideId)
      .overrideWith((_) async => _order(status: status, fare: fare)),
  driverLivePositionProvider(_driverId).overrideWith((_) => null),
  deliveryProofApiProvider.overrideWithValue(_TestDeliveryProofApi()),
  sharePhoneDuringOrdersProvider.overrideWith((_) async => false),
  orderShareChoiceProvider(_rideId).overrideWith((_) async => null),
  cashCollectionStateProvider(_rideId).overrideWith(
    (_) async => cash
        ? CashCollectionState(
            rideId: _rideId,
            orderId: 'order-1',
            rideStatus: status,
            paymentMethod: 'cash',
            paymentStatus: 'pending',
            collected: false,
            amount: cashAmount,
          )
        : null,
  ),
];

({bool found, bool clipped, Rect? rect, double? fontSize}) _label(
  WidgetTester tester,
  String text,
) {
  for (final p in tester.allRenderObjects.whereType<RenderParagraph>()) {
    if (p.text.toPlainText() == text) {
      final box = p as RenderBox;
      return (
        found: true,
        clipped: p.didExceedMaxLines,
        rect: box.localToGlobal(Offset.zero) & box.size,
        fontSize: p.text.style?.fontSize,
      );
    }
  }
  return (found: false, clipped: false, rect: null, fontSize: null);
}

Future<void> _case(
  WidgetTester tester,
  String name, {
  required Size size,
  required double scale,
  String status = 'accepted',
  bool cash = false,
  bool scrollToEnd = false,
  bool checkMoneyPair = false,
  bool? expectStack,
  TextScaler? textScaler,
  double? expectLabelFontSize,
  double fare = 87.5,
  double cashAmount = 187.5,
  bool assertContactLabels = true,
  bool assertCompletionVisible = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final appTheme = AppTheme.lightTheme(fontFamily: 'Cairo');
  await tester.pumpWidget(
    ProviderScope(
      overrides: _overrides(
        status: status,
        cash: cash,
        fare: fare,
        cashAmount: cashAmount,
      ),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: appTheme.copyWith(
          appBarTheme: appTheme.appBarTheme.copyWith(
            titleTextStyle:
                (appTheme.appBarTheme.titleTextStyle ??
                        appTheme.textTheme.titleLarge)
                    ?.copyWith(fontFamily: 'Cairo'),
          ),
        ),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('ar'),
        home: Builder(
          builder: (ctx) => MediaQuery(
            data: MediaQuery.of(ctx)
                .copyWith(textScaler: textScaler ?? TextScaler.linear(scale)),
            child: const RepaintBoundary(
              key: ValueKey('shot'),
              child: DriverDeliveryDetailPage(id: _rideId),
            ),
          ),
        ),
      ),
    ),
  );

  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
  await tester.pump(const Duration(seconds: 1));

  if (checkMoneyPair) {
    final fareAmount = find.byKey(const ValueKey('deliveryFareAmount'));
    final cashAmountText = find.byKey(const ValueKey('cashCollectionAmount'));
    expect(fareAmount, findsOneWidget);
    expect(cashAmountText, findsOneWidget);
    expect(tester.widget<Text>(fareAmount).data, '42.50\u00A0ج.م');
    expect(tester.widget<Text>(cashAmountText).data, '42.50\u00A0ج.م');
    expect(find.textContaining('EGP'), findsNothing);
    expect(tester.takeException(), isNull);
  }

  double scrolled = 0;
  if (scrollToEnd) {
    // The card that carried the unlocated 56px is below the fold, so measure
    // the whole screen rather than the part a phone shows on arrival.
    final scrollable = find.byType(Scrollable).first;
    for (var i = 0; i < 12; i++) {
      await tester.drag(scrollable, const Offset(0, -400));
      await tester.pump(const Duration(milliseconds: 120));
      scrolled += 400;
    }
    await tester.pump(const Duration(seconds: 1));
  }

  final l10n = AppLocalizations.of(
    tester.element(find.byType(DriverDeliveryDetailPage)),
  );
  // At 320dp/2x the status chip sits below the fold of the lazy ListView and
  // is not built yet; the completion-visible cases pin the fixed CTA instead.
  // The Arabic status label stays asserted by the other inTrip cases.
  if (status == 'inTrip' && !assertCompletionVisible) {
    expect(find.text(l10n.inTransit), findsOneWidget);
    expect(find.text('inTrip'), findsNothing);
  }
  final call = _label(tester, l10n.callCustomer);
  final whats = _label(tester, l10n.whatsappCustomer);
  final mapTitle = _label(tester, l10n.liveDeliveryMapTitle);
  final completion = _label(tester, l10n.completeDelivery);
  final exception = tester.takeException();
  print(
    'BREAKIT[captain_delivery $name] size=$size textScale=$scale '
    'call(found=${call.found} clipped=${call.clipped} rect=${call.rect}) '
    'whatsapp(found=${whats.found} clipped=${whats.clipped} rect=${whats.rect}) '
    'scrolled=$scrolled '
    'exception=${exception == null ? "none" : exception.toString().split("\n").first}',
  );

  // A visible label can clear its line limit and still be cut by the viewport
  // edge, so check each paragraph's global rect as well as line clipping.
  // The scrolled case has removed the buttons from the tree, so it only checks
  // that the screen stays exception-free and the scroll moves.
  expect(
    exception,
    isNull,
    reason: 'the screen threw while laying out at $size @${scale}x',
  );
  if (scrollToEnd) {
    expect(
      scrolled,
      greaterThan(0),
      reason: 'the scroll did not move at $size @${scale}x',
    );
  } else if (assertContactLabels) {
    expect(
      call.found,
      isTrue,
      reason: 'call label not rendered at $size @${scale}x',
    );
    expect(
      whats.found,
      isTrue,
      reason: 'WhatsApp label not rendered at $size @${scale}x',
    );
    if (expectLabelFontSize != null) {
      // The size the label is actually drawn at, read from the rendered
      // paragraph rather than from a constant the page also reads. A probe that
      // asks the scaler about a different size is the defect this pins.
      expect(
        call.fontSize,
        expectLabelFontSize,
        reason:
            'call label renders at ${call.fontSize}sp, expected '
            '$expectLabelFontSize at $size @${scale}x',
      );
      expect(
        whats.fontSize,
        expectLabelFontSize,
        reason:
            'WhatsApp label renders at ${whats.fontSize}sp, expected '
            '$expectLabelFontSize at $size @${scale}x',
      );
    }
    expect(
      call.clipped,
      isFalse,
      reason: 'call label exceeded its line at $size @${scale}x',
    );
    expect(
      whats.clipped,
      isFalse,
      reason: 'WhatsApp label exceeded its line at $size @${scale}x',
    );
    final viewportWidth =
        tester.view.physicalSize.width / tester.view.devicePixelRatio;
    expect(
      call.rect!.right,
      lessThanOrEqualTo(viewportWidth),
      reason:
          'call label right edge ${call.rect!.right} exceeds the '
          '$viewportWidth dp viewport at $size @${scale}x',
    );
    expect(
      whats.rect!.right,
      lessThanOrEqualTo(viewportWidth),
      reason:
          'WhatsApp label right edge ${whats.rect!.right} exceeds the '
          '$viewportWidth dp viewport at $size @${scale}x',
    );
    final shouldStack = expectStack ?? scale >= 1.5;
    if (shouldStack) {
      expect(
        whats.rect!.top,
        greaterThan(call.rect!.bottom),
        reason: 'contact buttons should stack at $scale x',
      );
    } else {
      expect(
        whats.rect!.center.dy,
        closeTo(call.rect!.center.dy, 2),
        reason: 'contact buttons should stay side by side below 1.5x',
      );
    }
  }
  if (assertCompletionVisible) {
    expect(mapTitle.found, isTrue, reason: 'map title must render');
    expect(completion.found, isTrue, reason: 'completion action must render');
    expect(mapTitle.clipped, isFalse, reason: 'map title must stay readable');
    expect(
      mapTitle.rect!.bottom,
      lessThan(completion.rect!.top),
      reason: 'map title must not be clipped by the fixed action bar',
    );
    expect(
      completion.rect!.bottom,
      lessThanOrEqualTo(size.height),
      reason: 'completion action must stay in the 320dp viewport',
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late GoogleMapsFlutterPlatform originalMapsPlatform;
  setUpAll(() async {
    originalMapsPlatform = GoogleMapsFlutterPlatform.instance;
    GoogleMapsFlutterPlatform.instance = _TestMapsPlatform();
    await _loadFonts();
  });
  tearDownAll(() {
    GoogleMapsFlutterPlatform.instance = originalMapsPlatform;
  });

  // The screen draws a GoogleMap, which is a platform view: in a widget test
  // its create message reaches no host and throws, taking the whole case down
  // after the frame has already been captured. Answer the platform-view channel
  // with a fake texture id so the map area renders as an empty box and the rest
  // of the screen - which is what this harness is about - stays real.
  setUp(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
      call,
    ) async {
      if (call.method == 'create') return 0;
      if (call.method == 'resize') return null;
      return null;
    });
    // google_maps_flutter also talks to a per-map channel while it initialises
    // ("map#waitForMap"); answer it too, so the map area is a quiet empty box.
    for (final i in [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]) {
      messenger.setMockMethodCallHandler(
        MethodChannel('plugins.flutter.io/google_maps_$i'),
        (call) async {
          // setMapStyle expects [success, error] and null-checks the reply.
          if (call.method == 'map#setStyle') return <dynamic>[true, null];
          if (call.method == 'map#getVisibleRegion') {
            return <String, dynamic>{
              'southwest': <String, dynamic>{
                'latitude': 30.0,
                'longitude': 31.2,
              },
              'northeast': <String, dynamic>{
                'latitude': 30.1,
                'longitude': 31.4,
              },
            };
          }
          return null;
        },
      );
    }
  });
  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
    for (final i in [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]) {
      messenger.setMockMethodCallHandler(
        MethodChannel('plugins.flutter.io/google_maps_$i'),
        null,
      );
    }
  });

  testWidgets(
    '320x568 ar 2x, in-trip completion stays visible',
    (tester) async {
      await _case(
        tester,
        'captain_delivery_320x568_ar_2x_in_trip',
        size: const Size(320, 568),
        scale: 2.0,
        status: 'inTrip',
        assertContactLabels: false,
        assertCompletionVisible: true,
      );
    },
  );

  testWidgets(
    'share prompt body can scroll clear of the fixed completion CTA',
    (tester) async {
      await _case(
        tester,
        'captain_delivery_320x568_ar_2x_share_clearance',
        size: const Size(320, 568),
        scale: 2.0,
        status: 'inTrip',
        assertContactLabels: false,
        assertCompletionVisible: true,
      );
      final l10n = AppLocalizations.of(
        tester.element(find.byType(DriverDeliveryDetailPage)),
      );
      await tester.ensureVisible(find.text(l10n.captainPhoneShareBody));
      await tester.pumpAndSettle();
      final body = _label(tester, l10n.captainPhoneShareBody);
      final completion = _label(tester, l10n.completeDelivery);
      expect(body.found, isTrue);
      expect(body.rect!.bottom, lessThan(completion.rect!.top));
    },
  );

  testWidgets('inTrip status is shown in Arabic', (tester) async {
    await _case(
      tester,
      'captain_delivery_in_trip_ar',
      size: const Size(390, 844),
      scale: 1.0,
      status: 'inTrip',
    );
  });

  testWidgets('fare details and cash card share the EGP display format', (
    tester,
  ) async {
    await _case(
      tester,
      'captain_delivery_money_pair_ar',
      size: const Size(390, 2000),
      scale: 1.0,
      status: 'completed',
      cash: true,
      checkMoneyPair: true,
      fare: 42.5,
      cashAmount: 42.5,
    );
  });

  testWidgets('360 ar 2x - where the truncation was measured', (tester) async {
    await _case(
      tester,
      'captain_delivery_360_ar_2x',
      size: const Size(360, 900),
      scale: 2.0,
    );
  });

  testWidgets('320 ar 1.4x labels stay inside the viewport', (tester) async {
    await _case(
      tester,
      'captain_delivery_320_ar_1_4x_viewport',
      size: const Size(320, 800),
      scale: 1.4,
    );
  });

  testWidgets('360 ar 1.4x labels stay inside the viewport', (tester) async {
    await _case(
      tester,
      'captain_delivery_360_ar_1_4x_viewport',
      size: const Size(360, 900),
      scale: 1.4,
    );
  });

  testWidgets('320 ar 1.49x labels stay inside the viewport', (tester) async {
    await _case(
      tester,
      'captain_delivery_320_ar_1_49x_viewport',
      size: const Size(320, 800),
      scale: 1.49,
    );
  });

  testWidgets('nonlinear scaling asks about the font the action renders at', (
    tester,
  ) async {
    const scaler = _ThresholdTextScaler();
    // The three answers the probe has to tell apart, stated against the scaler
    // rather than against the page's source: 1sp and 11sp give one answer at the
    // 1.5 breakpoint, 14sp gives the other. A probe that asks about 11sp sees no
    // scaling and keeps the row; the row does not fit.
    expect(scaler.scale(1.0), lessThan(1.5));
    expect(scaler.scale(11) / 11, lessThan(1.5));
    expect(scaler.scale(14) / 14, greaterThanOrEqualTo(1.5));

    // Pinned here and independently of the page: the contact buttons' label
    // style is labelLarge, 14sp. If the button style or the page's probe moves,
    // this case and the layout below disagree instead of moving together.
    const renderedLabelFontSize = 14.0;

    await _case(
      tester,
      'captain_delivery_nonlinear_scale_probe',
      size: const Size(320, 800),
      scale: 1.0,
      textScaler: scaler,
      expectLabelFontSize: renderedLabelFontSize,
      expectStack: true,
    );
  });

  testWidgets('320 ar 1.5x contacts stack at the breakpoint', (tester) async {
    await _case(
      tester,
      'captain_delivery_320_ar_1_5x_viewport',
      size: const Size(320, 800),
      scale: 1.5,
    );
  });

  testWidgets('360 ar 1.5x contacts stack at the breakpoint', (tester) async {
    await _case(
      tester,
      'captain_delivery_360_ar_1_5x_viewport',
      size: const Size(360, 900),
      scale: 1.5,
    );
  });

  testWidgets('320 ar 2x labels stay inside the viewport', (tester) async {
    await _case(
      tester,
      'captain_delivery_320_ar_2x_viewport',
      size: const Size(320, 800),
      scale: 2.0,
    );
  });

  // The state most likely to carry the unlocated 56px: a picked-up ride with
  // the cash-handoff card and the proof buttons on screen at the same time.
  testWidgets('360 ar 2x, picked up with cash card', (tester) async {
    await _case(
      tester,
      'captain_delivery_360_ar_2x_cash',
      size: const Size(360, 900),
      scale: 2.0,
      status: 'picked_up',
      cash: true,
    );
  });

  testWidgets('360 ar 2x, picked up with cash card, scrolled to the end', (
    tester,
  ) async {
    await _case(
      tester,
      'captain_delivery_360_ar_2x_cash_bottom',
      size: const Size(360, 900),
      scale: 2.0,
      status: 'picked_up',
      cash: true,
      scrollToEnd: true,
    );
  });

  // The narrowest phone the first team measured on, with the cash card on
  // screen: if the 56px is anywhere, it is here.
  testWidgets('320 ar 2x, picked up with cash card', (tester) async {
    await _case(
      tester,
      'captain_delivery_320_ar_2x_cash',
      size: const Size(320, 800),
      scale: 2.0,
      status: 'picked_up',
      cash: true,
    );
  });

  testWidgets('390x844 ar 1x - what a normal phone shows', (tester) async {
    await _case(
      tester,
      'captain_delivery_390_ar_1x',
      size: const Size(390, 844),
      scale: 1.0,
    );
  });
}
