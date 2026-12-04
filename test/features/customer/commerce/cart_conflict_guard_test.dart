import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/data/repositories/local_cart_repository.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/merchant_repository.dart';
import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/cart_conflict_guard.dart';
import 'package:delwaqty/shared/widgets/glass_dialog.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

class _MockMerchantRepository extends Mock implements MerchantRepository {}

CartItem _item(String id) => CartItem(
  id: id,
  productId: 'p-$id',
  productName: 'Product $id',
  quantity: 1,
  unitPrice: 10,
  totalPrice: 10,
);

/// Pumps a button that runs the guard and records its result.
Future<void> _pumpGuard(
  WidgetTester tester,
  LocalCartRepository repo,
  String merchantId,
  void Function(CartSwitchDecision) onResult, {
  bool flagOn = false,
  Map<String, FulfillmentType> types = const {},
}) async {
  final merchantRepo = _MockMerchantRepository();
  when(() => merchantRepo.getFulfillmentTypes(any()))
      .thenAnswer((_) async => types);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        cartRepositoryProvider.overrideWithValue(repo),
        multiStoreCartEnabledProvider.overrideWith((_) async => flagOn),
        merchantRepositoryProvider.overrideWithValue(merchantRepo),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => FilledButton(
              onPressed: () async {
                final result = await confirmCartMerchantSwitch(
                  context: context,
                  ref: ref,
                  merchantId: merchantId,
                );
                onResult(result);
              },
              child: const Text('add'),
            ),
          ),
        ),
      ),
    ),
  );
  // Let the cart provider finish its initial load.
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('same merchant proceeds without any dialog', (tester) async {
    final repo = LocalCartRepository(userId: 'u1');
    await repo.addToCart(
      merchantId: 'm1',
      merchantName: 'Store One',
      item: _item('a'),
    );
    CartSwitchDecision? result;
    await _pumpGuard(tester, repo, 'm1', (r) => result = r);
    await tester.tap(find.text('add'));
    await tester.pumpAndSettle();
    expect(result, CartSwitchDecision.proceed);
    expect(find.byType(GlassDialog), findsNothing);
  });

  testWidgets('flag off: different merchant asks first; cancel keeps the '
      'old cart', (tester) async {
    final repo = LocalCartRepository(userId: 'u1');
    await repo.addToCart(
      merchantId: 'm1',
      merchantName: 'Store One',
      item: _item('a'),
    );
    CartSwitchDecision? result;
    await _pumpGuard(tester, repo, 'm2', (r) => result = r);
    await tester.tap(find.text('add'));
    await tester.pumpAndSettle();

    expect(find.byType(GlassDialog), findsOneWidget);
    expect(find.text('Items from another store'), findsOneWidget);
    expect(find.textContaining('Store One'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(result, CartSwitchDecision.cancel);
    final carts = await repo.getCarts();
    expect(carts, hasLength(1));
    expect(carts.single.merchantId, 'm1');
    expect(carts.single.items, hasLength(1));
  });

  testWidgets('flag off: different merchant asks first; confirm starts new', (
    tester,
  ) async {
    final repo = LocalCartRepository(userId: 'u1');
    await repo.addToCart(
      merchantId: 'm1',
      merchantName: 'Store One',
      item: _item('a'),
    );
    CartSwitchDecision? result;
    await _pumpGuard(tester, repo, 'm2', (r) => result = r);
    await tester.tap(find.text('add'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Start new cart'));
    await tester.pumpAndSettle();
    expect(result, CartSwitchDecision.startNew);
  });

  testWidgets('flag on and all stores delivery: the three-option dialog '
      'offers adding from the other store', (tester) async {
    final repo = LocalCartRepository(userId: 'u1');
    await repo.addToCart(
      merchantId: 'm1',
      merchantName: 'Store One',
      item: _item('a'),
    );
    CartSwitchDecision? result;
    await _pumpGuard(
      tester,
      repo,
      'm2',
      (r) => result = r,
      flagOn: true,
      types: const {
        'm1': FulfillmentType.delivery,
        'm2': FulfillmentType.delivery,
      },
    );
    await tester.tap(find.text('add'));
    await tester.pumpAndSettle();

    expect(find.text('Add from another store?'), findsOneWidget);
    expect(find.textContaining('Store One'), findsOneWidget);
    expect(find.text('Add from another store (+5 EGP)'), findsOneWidget);

    await tester.tap(find.text('Add from another store (+5 EGP)'));
    await tester.pumpAndSettle();
    expect(result, CartSwitchDecision.addFromOtherStore);
  });

  testWidgets('flag on but a store ships: no mixing, replace-only dialog', (
    tester,
  ) async {
    final repo = LocalCartRepository(userId: 'u1');
    await repo.addToCart(
      merchantId: 'm1',
      merchantName: 'Store One',
      item: _item('a'),
    );
    CartSwitchDecision? result;
    await _pumpGuard(
      tester,
      repo,
      'm2',
      (r) => result = r,
      flagOn: true,
      types: const {
        'm1': FulfillmentType.delivery,
        'm2': FulfillmentType.shipping,
      },
    );
    await tester.tap(find.text('add'));
    await tester.pumpAndSettle();

    expect(find.text('Items from another store'), findsOneWidget);
    expect(find.text('Add from another store (+5 EGP)'), findsNothing);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(result, CartSwitchDecision.cancel);
  });

  testWidgets('flag on but a type is unknown: fails closed to the '
      'replace-only dialog', (tester) async {
    final repo = LocalCartRepository(userId: 'u1');
    await repo.addToCart(
      merchantId: 'm1',
      merchantName: 'Store One',
      item: _item('a'),
    );
    CartSwitchDecision? result;
    // m2 missing from the map: its type could not be proven.
    await _pumpGuard(
      tester,
      repo,
      'm2',
      (r) => result = r,
      flagOn: true,
      types: const {'m1': FulfillmentType.delivery},
    );
    await tester.tap(find.text('add'));
    await tester.pumpAndSettle();

    expect(find.text('Items from another store'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(result, CartSwitchDecision.cancel);
  });

  testWidgets('carts [A,B], add from A: no dialog, B survives (reviewer '
      '#1555)', (tester) async {
    final repo = LocalCartRepository(userId: 'u1');
    await repo.addToCart(
      merchantId: 'm1',
      merchantName: 'Store One',
      item: _item('a'),
    );
    await repo.addToCart(
      merchantId: 'm2',
      merchantName: 'Store Two',
      item: _item('b'),
      keepOtherMerchants: true,
    );
    CartSwitchDecision? result;
    await _pumpGuard(tester, repo, 'm1', (r) => result = r);
    await tester.tap(find.text('add'));
    await tester.pumpAndSettle();

    expect(result, CartSwitchDecision.proceedKeepingOthers);
    expect(find.byType(GlassDialog), findsNothing);

    // Act on the decision the way the call sites do: B must survive.
    await repo.addToCart(
      merchantId: 'm1',
      merchantName: 'Store One',
      item: _item('a2'),
      keepOtherMerchants: result!.keepsOtherMerchants,
    );
    final carts = await repo.getCarts();
    expect(carts.map((c) => c.merchantId), containsAll(['m1', 'm2']));
  });

  group('checkout group persistence (reviewer #1556)', () {
    test('set, reload, clear', () async {
      var repo = LocalCartRepository(userId: 'u1');
      await repo.addToCart(
        merchantId: 'm1',
        merchantName: 'Store One',
        item: _item('a'),
      );
      expect(await repo.getCheckoutGroupId(), isNull);
      await repo.setCheckoutGroupId('g-1');
      // A fresh repository over the same stored payload must see it: a
      // retry after an app restart reuses the group.
      repo = LocalCartRepository(userId: 'u1');
      expect(await repo.getCheckoutGroupId(), 'g-1');
      await repo.setCheckoutGroupId(null);
      expect(await repo.getCheckoutGroupId(), isNull);
    });

    test('the group dies with the last cart', () async {
      final repo = LocalCartRepository(userId: 'u1');
      await repo.addToCart(
        merchantId: 'm1',
        merchantName: 'Store One',
        item: _item('a'),
      );
      await repo.setCheckoutGroupId('g-1');
      await repo.clearCart();
      expect(await repo.getCheckoutGroupId(), isNull);
    });
  });
}
