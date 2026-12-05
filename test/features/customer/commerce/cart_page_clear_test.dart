import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/data/repositories/local_cart_repository.dart';
import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/cart.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/merchant_repository.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/cart_page.dart';
import 'package:delwaqty/features/customer/commerce/presentation/providers/cart_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/glass_dialog.dart';

final _merchant = Merchant(
  id: 'm1',
  name: 'Store One',
  type: MerchantType.grocery,
  latitude: 30.1,
  longitude: 31.2,
  city: 'Cairo',
  rating: 5,
  ratingCount: 0,
  estimatedDeliveryMinutes: 30,
  deliveryFee: 15,
  minimumOrder: 0,
  createdAt: DateTime(2026),
);

class _Merchants implements MerchantRepository {
  @override
  Future<Merchant?> getMerchantById(String id) async => _merchant;
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// The real cart page over a real local-storage-backed cart holding one
/// item, mirroring the pump in glass_dialogs_golden_test.dart (which opens
/// the clear-cart dialog but never taps confirm).
Future<LocalCartRepository> _pumpCartPage(WidgetTester tester) async {
  final repo = LocalCartRepository(userId: 'u1');
  await repo.addToCart(
    merchantId: 'm1',
    merchantName: 'Store One',
    item: const CartItem(
      id: 'i1',
      productId: 'p1',
      productName: 'Product A',
      quantity: 1,
      unitPrice: 10,
    ),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        cartRepositoryProvider.overrideWithValue(repo),
        merchantRepositoryProvider.overrideWithValue(_Merchants()),
        // No Supabase in widget tests: pin the flag off so the guard
        // resolves deterministically.
        multiStoreCartEnabledProvider.overrideWith((_) async => false),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: const CartPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

/// Opens the "Clear cart?" dialog from the top-right app-bar action.
Future<void> _openClearDialog(WidgetTester tester) async {
  await tester.tap(
    find.descendant(of: find.byType(AppBar), matching: find.byType(TextButton)),
  );
  await tester.pumpAndSettle();
  expect(find.byType(GlassDialog), findsOneWidget);
  expect(find.text('Clear cart?'), findsOneWidget);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('T7: confirming the clear-cart dialog empties the cart', (
    tester,
  ) async {
    final repo = await _pumpCartPage(tester);
    expect(find.text('Product A'), findsOneWidget);

    await _openClearDialog(tester);

    // The dialog's FilledButton: the app-bar action behind it shows the
    // same label, so the type disambiguates.
    await tester.tap(find.widgetWithText(FilledButton, 'Clear Cart'));
    // Bounded pumps: the empty state repeats its bounce animation forever,
    // so pumpAndSettle() would time out by construction.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(GlassDialog), findsNothing);
    expect(find.text('Your cart is empty'), findsOneWidget);
    expect(await repo.getCarts(), isEmpty);
  });

  testWidgets('T7: cancelling the clear-cart dialog keeps the cart', (
    tester,
  ) async {
    final repo = await _pumpCartPage(tester);
    expect(find.text('Product A'), findsOneWidget);

    await _openClearDialog(tester);

    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();

    expect(find.byType(GlassDialog), findsNothing);
    expect(find.text('Product A'), findsOneWidget);
    final carts = await repo.getCarts();
    expect(carts, hasLength(1));
    expect(carts.single.items, hasLength(1));
  });

  testWidgets('T7 control: stepper minus on the last unit clears cart', (
    tester,
  ) async {
    final repo = await _pumpCartPage(tester);
    expect(find.text('Product A'), findsOneWidget);

    await tester.tap(find.byTooltip('Decrease'));
    // Bounded pumps: see the clear-cart test above — the empty state
    // never settles under pumpAndSettle().
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Your cart is empty'), findsOneWidget);
    expect(await repo.getCarts(), isEmpty);
  });
}
