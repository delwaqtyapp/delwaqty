import 'package:delwaqty/features/customer/commerce/commerce_module.dart';
import 'package:delwaqty/features/customer/commerce/domain/entities/merchant.dart';
import 'package:delwaqty/features/customer/commerce/domain/repositories/merchant_repository.dart';
import 'package:delwaqty/features/customer/commerce/presentation/pages/commerce_discovery_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

class _Repo extends Mock implements MerchantRepository {}

Merchant _m(String id, String name, {required bool open}) => Merchant(
  id: id,
  name: name,
  type: MerchantType.restaurant,
  latitude: 0,
  longitude: 0,
  isOpenNow: open,
  createdAt: DateTime(2024),
);

void main() {
  testWidgets('open-now chip hides closed merchants in the list only', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    final repo = _Repo();
    final open = _m('1', 'OpenShop', open: true);
    final closed = _m('2', 'ClosedShop', open: false);
    when(() => repo.getMerchants()).thenAnswer((_) async => [open, closed]);
    when(() => repo.getFeaturedMerchants()).thenAnswer((_) async => [closed]);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, __) => const CommerceDiscoveryPage()),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [merchantRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('ClosedShop'), findsWidgets);
    final before = find.text('ClosedShop').evaluate().length;

    await tester.ensureVisible(find.byKey(const Key('openNowFilterChip')));
    await tester.tap(find.byKey(const Key('openNowFilterChip')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('OpenShop'), findsWidgets);
    // The featured row above is not filtered; only the list loses it.
    expect(find.text('ClosedShop').evaluate().length, before - 1);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });
}
