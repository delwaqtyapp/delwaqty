import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';
import 'package:delwaqty/shared/widgets/social_auth_buttons.dart';

/// Small phone + large text guards for the auth screens (defect 12).
///
/// Measured on master e7294ed3 at 320x568: welcome Google ended at 598 and
/// login Google at 707 (below the 568 fold) at 1x text, and no button was
/// visible at all at 2x. These tests pin the compact metrics that fix that,
/// the scroll affordance, and the button-label overflow protection. They
/// cover the shared pieces; the page-level rect assertions (welcome/login
/// buttons inside 568 at 1x/2x) belong with the login test harness.
void main() {
  Future<AuthCompactMetrics> pumpMetrics(
    WidgetTester tester, {
    required Size size,
    double topPadding = 24,
    double textScale = 1,
  }) async {
    late AuthCompactMetrics metrics;
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            padding: EdgeInsets.only(top: topPadding),
            textScaler: TextScaler.linear(textScale),
          ),
          child: Builder(
            builder: (context) {
              metrics = AuthCompactMetrics.of(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    return metrics;
  }

  group('AuthCompactMetrics', () {
    testWidgets('320x568 at 1x: compact logo heights match the mockups', (
      tester,
    ) async {
      final m = await pumpMetrics(tester, size: const Size(320, 568));
      expect(m.active, isTrue);
      expect(
        m.logo(full: 230, factor: 0.335, shrinkPerScale: 50),
        closeTo(182, 1),
      );
      expect(
        m.logo(full: 210, factor: 0.193, shrinkPerScale: 30),
        closeTo(105, 1),
      );
    });

    testWidgets('320x568 at 2x: logo shrinks further, floor respected', (
      tester,
    ) async {
      final m = await pumpMetrics(
        tester,
        size: const Size(320, 568),
        textScale: 2,
      );
      expect(m.active, isTrue);
      expect(
        m.logo(full: 230, factor: 0.335, shrinkPerScale: 50),
        closeTo(132, 1),
      );
      expect(
        m.logo(full: 210, factor: 0.193, shrinkPerScale: 30),
        closeTo(75, 1),
      );
    });

    testWidgets('normal phone at 1x: approved sizes untouched', (
      tester,
    ) async {
      final m = await pumpMetrics(tester, size: const Size(390, 844));
      expect(m.active, isFalse);
      expect(m.logo(full: 230, factor: 0.335, shrinkPerScale: 50), 230);
      expect(m.logo(full: 210, factor: 0.193, shrinkPerScale: 30), 210);
      expect(m.gap(30, 12), 30);
    });

    testWidgets('tall phone at 2x text still compacts', (tester) async {
      final m = await pumpMetrics(
        tester,
        size: const Size(390, 844),
        textScale: 2,
      );
      expect(m.active, isTrue);
    });
  });

  group('button labels at large text', () {
    Future<void> pumpAt(
      WidgetTester tester,
      Widget child, {
      double textScale = 3,
    }) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(320, 568),
              textScaler: TextScaler.linear(textScale),
            ),
            child: Scaffold(
              body: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(children: [child]),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('white button label ellipsizes instead of overflowing', (
      tester,
    ) async {
      await pumpAt(
        tester,
        AuthWhiteButton(label: 'إنشاء حساب جديد', onPressed: () {}),
      );
      expect(tester.takeException(), isNull);
      final button = tester.getRect(find.byType(AuthWhiteButton));
      final label = tester.getRect(find.text('إنشاء حساب جديد'));
      expect(label.left, greaterThanOrEqualTo(button.left));
      expect(label.right, lessThanOrEqualTo(button.right));
    });

    testWidgets('gradient button label stays inside at 2x', (tester) async {
      await pumpAt(
        tester,
        AuthGradientButton(
          label: 'تسجيل الدخول',
          icon: Icons.login_rounded,
          onPressed: () {},
        ),
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('social divider + Google button do not overflow at 3x', (
      tester,
    ) async {
      await pumpAt(tester, SocialAuthButtons(onGoogle: () {}));
      expect(tester.takeException(), isNull);
    });
  });

  group('AuthColumn scroll affordance', () {
    Future<void> pumpColumn(WidgetTester tester, double contentHeight) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AuthColumn(
              children: [SizedBox(height: contentHeight)],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('chevron shows only while more content is below', (
      tester,
    ) async {
      await pumpColumn(tester, 900);
      expect(find.byIcon(Icons.expand_more_rounded), findsOneWidget);
    });

    testWidgets('no chevron when everything fits', (tester) async {
      await pumpColumn(tester, 300);
      expect(find.byIcon(Icons.expand_more_rounded), findsNothing);
    });
  });
}
