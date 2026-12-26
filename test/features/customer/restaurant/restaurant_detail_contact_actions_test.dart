import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/merchant_repository.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/branch.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/delivery_zone.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/offer.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/restaurant_settings.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/working_hours.dart';
import 'package:delwaqty/features/customer/restaurant/domain/repositories/branch_repository.dart';
import 'package:delwaqty/features/customer/restaurant/domain/repositories/offer_repository.dart';
import 'package:delwaqty/features/customer/restaurant/domain/repositories/restaurant_settings_repository.dart';
import 'package:delwaqty/features/customer/restaurant/domain/repositories/working_hours_repository.dart';
import 'package:delwaqty/features/customer/restaurant/presentation/pages/restaurant_detail_page.dart';
import 'package:delwaqty/features/customer/restaurant/presentation/widgets/delivery_zone_card.dart';
import 'package:delwaqty/features/customer/restaurant/restaurant_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/adaptive_tile_wrap.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';

const _urlLauncherChannel = MethodChannel('plugins.flutter.io/url_launcher');
const _shareChannel = MethodChannel('dev.fluttercommunity.plus/share');

final _merchant = Merchant(
  id: 'merchant-1',
  name: 'مطعم البرنس',
  type: MerchantType.restaurant,
  latitude: 30.04,
  longitude: 31.24,
  address: 'شارع الجمهورية بجوار محطة المترو، حلوان، القاهرة، مدخل شارع جانبي بعد ميدان كبير بالقرب من مبنى البريد المصري',
  rating: 4.3,
  ratingCount: 128,
  description: 'مشويات وكشري وطواجن على الأصول',
  isOpenNow: true,
  isVerified: true,
  estimatedDeliveryMinutes: 35,
  deliveryFee: 15,
  minimumOrder: 50,
  createdAt: DateTime.utc(2026, 1, 1),
);

final _branchWithCoordinates = Branch(
  id: 'branch-1',
  merchantId: _merchant.id,
  name: 'فرع وسط البلد',
  address: 'شارع التحرير، وسط البلد، القاهرة',
  latitude: 30.0444,
  longitude: 31.2357,
  isPrimary: true,
  createdAt: DateTime.utc(2026, 1, 1),
);

void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700, 800],
      materialIcons: true,
    );
  });

  final launchedCalls = <MethodCall>[];
  final shareCalls = <MethodCall>[];

  void mockChannels(WidgetTester tester) {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_urlLauncherChannel, (call) async {
      launchedCalls.add(call);
      return true;
    });
    messenger.setMockMethodCallHandler(_shareChannel, (call) async {
      shareCalls.add(call);
      return 'dev.fluttercommunity.plus/share/success';
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(_urlLauncherChannel, null);
      messenger.setMockMethodCallHandler(_shareChannel, null);
    });
  }

  Future<void> pumpPage(
    WidgetTester tester, {
    required List<Branch> branches,
    double textScale = 1,
    int width = 390,
  }) async {
    tester.view.physicalSize = Size(width.toDouble(), 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          merchantRepositoryProvider.overrideWithValue(
            _FixedMerchantRepository(),
          ),
          branchRepositoryProvider.overrideWithValue(
            _FixedBranchRepository(branches),
          ),
          workingHoursRepositoryProvider.overrideWithValue(
            _EmptyHoursRepository(),
          ),
          restaurantSettingsRepositoryProvider.overrideWithValue(
            _NoSettingsRepository(),
          ),
          offerRepositoryProvider.overrideWithValue(_NoOffersRepository()),
          deliveryZonesProvider.overrideWith(
            (ref, id) async => const <DeliveryZone>[],
          ),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale)),
              child: const RestaurantDetailPage(merchantId: 'merchant-1'),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> revealContact(WidgetTester tester, Finder target) async {
    await tester.scrollUntilVisible(
      target,
      350,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  setUp(() {
    launchedCalls.clear();
    shareCalls.clear();
  });

  testWidgets('Directions opens the selected branch coordinates', (
    tester,
  ) async {
    mockChannels(tester);
    await pumpPage(tester, branches: [_branchWithCoordinates]);
    final directions = find.text('الاتجاهات');
    await revealContact(tester, directions);
    await tester.tap(directions);
    await tester.pump();

    expect(launchedCalls, hasLength(1));
    final arguments = launchedCalls.single.arguments as Map<dynamic, dynamic>;
    final uri = Uri.parse(arguments['url'] as String);
    expect(uri.host, 'www.google.com');
    expect(uri.queryParameters['query'], '30.0444,31.2357');
  });

  testWidgets(
    'Directions searches the selected branch address when its pin is missing',
    (tester) async {
      mockChannels(tester);
      final branch = _branchWithCoordinates.copyWith(latitude: null);
      await pumpPage(tester, branches: [branch]);
      final directions = find.text('الاتجاهات');
      await revealContact(tester, directions);
      await tester.tap(directions);
      await tester.pump();

      expect(launchedCalls, hasLength(1));
      final arguments = launchedCalls.single.arguments as Map<dynamic, dynamic>;
      final uri = Uri.parse(arguments['url'] as String);
      expect(uri.queryParameters['query'], branch.address);
      expect(uri.queryParameters['query'], isNot(_merchant.address));
    },
  );

  testWidgets(
    'Directions stays disabled with an accessible reason without a branch location',
    (tester) async {
      mockChannels(tester);
      final branchWithoutLocation = Branch(
        id: 'branch-1',
        merchantId: _merchant.id,
        name: 'فرع بلا موقع',
        createdAt: DateTime.utc(2026, 1, 1),
      );
      await pumpPage(tester, branches: [branchWithoutLocation]);
      final directions = find.text('الاتجاهات');
      await revealContact(tester, directions);

      final directionSemantics = tester.widget<Semantics>(
        find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              widget.properties.button == true &&
              (widget.properties.label?.startsWith('الاتجاهات') ?? false),
        ),
      );
      final l10n = AppLocalizations.of(
        tester.element(find.byType(RestaurantDetailPage)),
      );
      expect(directionSemantics.properties.enabled, isFalse);
      expect(
        directionSemantics.properties.hint,
        l10n.directionsUnavailableReason,
      );

      await tester.tap(directions);
      await tester.pump();
      expect(launchedCalls, isEmpty);
    },
  );

  testWidgets(
    'Directions stays visible and disabled when no branch is selected',
    (tester) async {
      mockChannels(tester);
      await pumpPage(tester, branches: const []);
      final directions = find.text('الاتجاهات');
      await revealContact(tester, directions);
      expect(directions, findsOneWidget);

      final directionSemantics = tester.widget<Semantics>(
        find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              widget.properties.button == true &&
              (widget.properties.label?.startsWith('الاتجاهات') ?? false),
        ),
      );
      expect(directionSemantics.properties.enabled, isFalse);
      await tester.tap(directions);
      await tester.pump();
      expect(launchedCalls, isEmpty);
    },
  );

  testWidgets('large text keeps title clamped and branch address readable', (
    tester,
  ) async {
    mockChannels(tester);
    const longAddress =
        'شارع التحرير، وسط البلد، القاهرة، بجوار ميدان التحرير ومدخل شارع جانبي بعد محطة المترو';
    final branch = _branchWithCoordinates.copyWith(address: longAddress);
    await pumpPage(tester, branches: [branch], textScale: 2, width: 320);

    final title = tester.widget<Text>(
      find.byKey(const ValueKey('restaurant-hero-title')),
    );
    expect(title.maxLines, 2);
    expect(title.overflow, TextOverflow.ellipsis);
    final titleRect = tester.getRect(
      find.byKey(const ValueKey('restaurant-hero-title')),
    );
    expect(titleRect.top, greaterThanOrEqualTo(56));
    expect(titleRect.left, greaterThanOrEqualTo(0));
    expect(titleRect.right, lessThanOrEqualTo(320));
    // Master's AdaptiveTileWrap superseded this cut's own Wrap layout for
    // the quick actions; the assertion follows the shipped widget.
    final wrapFinder = find.ancestor(
      of: find.text('القائمة الكاملة'),
      matching: find.byType(AdaptiveTileWrap),
    );
    expect(wrapFinder, findsOneWidget);
    final actionWrap = tester.widget<AdaptiveTileWrap>(wrapFinder);
    expect(actionWrap.children, hasLength(5));
    final branchAddress = tester.widget<Text>(find.text(longAddress).first);
    expect(branchAddress.maxLines, isNull);
    expect(branchAddress.overflow, isNot(TextOverflow.ellipsis));

    final share = find.text('مشاركة المطعم');
    await revealContact(tester, share);
    await tester.tap(share);
    await tester.pump();
    expect(shareCalls, hasLength(1));
  });

  testWidgets('Share includes the restaurant, selected branch and deep link', (
    tester,
  ) async {
    mockChannels(tester);
    await pumpPage(tester, branches: [_branchWithCoordinates]);
    final share = find.text('مشاركة المطعم');
    await revealContact(tester, share);
    await tester.tap(share);
    await tester.pump();

    expect(shareCalls, hasLength(1));
    final arguments = shareCalls.single.arguments as Map<dynamic, dynamic>;
    expect(
      arguments['text'],
      'مطعم البرنس\nفرع وسط البلد\nio.delwaqty://store/merchant-1',
    );
  });
}

class _FixedMerchantRepository implements MerchantRepository {
  @override
  Future<Merchant?> getMerchantById(String id) async => _merchant;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

class _FixedBranchRepository implements BranchRepository {
  _FixedBranchRepository(this.branches);

  final List<Branch> branches;

  @override
  Future<List<Branch>> getBranches(String merchantId) async => branches;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

class _EmptyHoursRepository implements WorkingHoursRepository {
  @override
  Future<List<WorkingHours>> getHours(
    String merchantId, {
    String? branchId,
  }) async => const <WorkingHours>[];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

class _NoSettingsRepository implements RestaurantSettingsRepository {
  @override
  Future<RestaurantSettings?> getSettings(String merchantId) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

class _NoOffersRepository implements OfferRepository {
  @override
  Future<List<Offer>> getActiveOffers(String merchantId) async =>
      const <Offer>[];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}
