import 'package:delwaqty/features/customer/delivery/domain/entities/cash_collection.dart';
import 'package:delwaqty/features/driver/presentation/widgets/cash_collection_card.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/golden_harness.dart';

// Money strings in this file follow the owner's rule of 17:21 and his choice
// of per amount over uniform decimals at 17:25: a whole amount prints with no
// decimal point, an amount with any fraction prints exactly two. The goldens
// were regenerated when the formatter stopped padding whole amounts.

void main() {
  setUpAll(() async {
    await (FontLoader(
      'Cairo',
    )..addFont(rootBundle.load('fonts/Cairo-400.ttf'))).load();
  });

  CashCollectionState state({required bool collected, double amount = 115}) =>
      CashCollectionState(
        rideId: 'ride-1',
        orderId: 'order-1',
        rideStatus: 'completed',
        paymentMethod: 'cash',
        paymentStatus: collected ? 'paid' : 'pending',
        collected: collected,
        amount: amount,
        currency: 'EGP',
      );

  Widget app({
    required bool collected,
    bool busy = false,
    double amount = 115,
    VoidCallback? onCollect,
    VoidCallback? onDone,
  }) {
    return RepaintBoundary(
      key: const ValueKey('capture'),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: ThemeData(fontFamily: 'Cairo'),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: CashCollectionCard(
              state: state(collected: collected, amount: amount),
              busy: busy,
              onCollect: onCollect ?? () {},
              onDone: onDone ?? () {},
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('Arabic uncollected card shows amount and اتحصّل', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var taps = 0;
    await tester.pumpWidget(app(collected: false, onCollect: () => taps++));
    await tester.pumpAndSettle();

    expect(find.text('مبلغ مطلوب تحصيله'), findsOneWidget);
    expect(find.text('115\u00A0ج.م'), findsOneWidget);
    expect(find.text('اتحصّل'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('cashCollectButton')));
    expect(taps, 1);

    await expectGoldenMatches(
      tester,
      find.byKey(const ValueKey('capture')),
      'goldens/cash_collection_due_ar.png',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'fractional amount keeps both piastres and the Arabic currency label',
    (tester) async {
      await tester.pumpWidget(app(collected: false, amount: 42.5));
      await tester.pumpAndSettle();

      expect(find.text('42.50\u00A0ج.م'), findsOneWidget);
      expect(find.textContaining('EGP'), findsNothing);
    },
  );

  testWidgets('busy state disables the collect button', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      app(collected: false, busy: true, onCollect: () => taps++),
    );
    // The busy spinner animates forever, so settle would time out.
    await tester.pump();

    final button = tester.widget<FilledButton>(
      find.byKey(const ValueKey('cashCollectButton')),
    );
    expect(button.onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('cashCollectButton')));
    expect(taps, 0);
  });

  testWidgets('Arabic collected card confirms and offers Done', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var done = 0;
    await tester.pumpWidget(app(collected: true, onDone: () => done++));
    await tester.pumpAndSettle();

    expect(find.text('المبلغ اتحصّل'), findsOneWidget);
    expect(find.text('اتحصّل'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('cashCollectionDone')));
    expect(done, 1);

    await expectGoldenMatches(
      tester,
      find.byKey(const ValueKey('capture')),
      'goldens/cash_collected_done_ar.png',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Arabic retry card shows the error and retries', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var retries = 0;
    await tester.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('capture'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: ThemeData(fontFamily: 'Cairo'),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: CashCollectionRetryCard(onRetry: () => retries++),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('مقدرناش نحمّل حالة التحصيل. شوف اتصالك وجرّب تاني.'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('cashCollectionRetry')));
    expect(retries, 1);

    await expectGoldenMatches(
      tester,
      find.byKey(const ValueKey('capture')),
      'goldens/cash_collection_retry_ar.png',
    );
    expect(tester.takeException(), isNull);
  });

  Widget sectionApp(AsyncValue<CashCollectionState?> state) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Scaffold(
        body: CashCollectionSection(
          state: state,
          busy: false,
          onCollect: () {},
          onDone: () {},
          onRetry: () {},
        ),
      ),
    );
  }

  testWidgets('section fails closed on null and error, hides on non-cash', (
    tester,
  ) async {
    // #84: unknown (null) state → retry card, never silently blank.
    await tester.pumpWidget(sectionApp(const AsyncData(null)));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('cashCollectionRetryCard')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('cashCollectionCard')), findsNothing);

    // Error → retry card.
    await tester.pumpWidget(
      sectionApp(AsyncError(Exception('x'), StackTrace.empty)),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('cashCollectionRetryCard')),
      findsOneWidget,
    );

    // Positively known NON-cash → nothing renders.
    await tester.pumpWidget(
      sectionApp(
        AsyncData(
          CashCollectionState(
            rideId: 'ride-1',
            rideStatus: 'completed',
            paymentMethod: 'wallet',
            paymentStatus: 'paid',
            collected: true,
            currency: 'EGP',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cashCollectionRetryCard')), findsNothing);
    expect(find.byKey(const ValueKey('cashCollectionCard')), findsNothing);

    // Cash → the collection card.
    await tester.pumpWidget(sectionApp(AsyncData(state(collected: false))));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cashCollectionCard')), findsOneWidget);
  });
}
