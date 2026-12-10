// The home "are you in?" card must keep its answer inside its own pill.
//
// Measured at 320dp with text scale 2.0 before this fix: the yes pill was a fixed
// 36dp box while the word inside it doubled, so "نعم" painted above and below the
// purple background - the customer saw a label hanging out of a button whose tap
// target no longer matched it. The 36 was a height; it is a floor now, and the
// height comes from the scaled label.
//
// This asserts the property rather than the picture: the label's rectangle is
// inside the button's rectangle, the button grew to make room at 2x, and the
// 1x pill is exactly the 36dp it always was - a fix that moves the normal-size
// card would be a regression wearing a fix's clothes.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/home/presentation/providers/home_area_provider.dart';
import 'package:delwaqty/features/customer/home/presentation/widgets/home_top_area.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import '../../../../../helpers/golden_harness.dart';

class _Guest extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

class _NotDone extends HomeConfirmDoneNotifier {
  @override
  Future<bool> build() async => false;
}

void main() {
  // The Cairo font is what the app ships; the test font is a square per glyph and
  // would measure a different layout than the customer sees.
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700, 800, 900],
      materialIcons: true,
    );
  });

  Future<void> pumpHome(
    WidgetTester tester, {
    required double textScale,
  }) async {
    SharedPreferences.setMockInitialValues({});
    setGoldenViewport(tester, size: const Size(320, 900));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_Guest.new),
          homeConfirmDoneProvider.overrideWith(_NotDone.new),
          homeAreaProvider.overrideWith(
            (ref) async => const HomeArea(
              nameAr: 'المنيل',
              nameEn: 'El Manial',
              markazAr: 'مركز المنيل',
              governorateAr: 'القاهرة',
              doubtful: true,
            ),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.lightTheme(fontFamily: 'Cairo'),
          home: const Scaffold(body: HomeTopArea()),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child ?? const SizedBox.shrink(),
          ),
        ),
      ),
    );
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  testWidgets('at 2x the yes label stays inside its pill', (tester) async {
    await pumpHome(tester, textScale: 2.0);

    expect(tester.takeException(), isNull);

    final label = find.text('نعم');
    expect(label, findsOneWidget, reason: 'the card must be on screen');
    final button = find.ancestor(
      of: label,
      matching: find.byType(FilledButton),
    );
    expect(button, findsOneWidget);

    final buttonRect = tester.getRect(button);
    final labelRect = tester.getRect(label);
    expect(
      labelRect.top,
      greaterThanOrEqualTo(buttonRect.top - 0.5),
      reason: 'the label paints above the pill',
    );
    expect(
      labelRect.bottom,
      lessThanOrEqualTo(buttonRect.bottom + 0.5),
      reason: 'the label paints below the pill',
    );
    expect(
      buttonRect.height,
      greaterThan(36.0),
      reason: 'the pill has to grow with its label, not stay 36dp',
    );
  });

  testWidgets('at 1x the pill is still exactly 36dp', (tester) async {
    await pumpHome(tester, textScale: 1.0);

    expect(tester.takeException(), isNull);
    final label = find.text('نعم');
    final button = find.ancestor(
      of: label,
      matching: find.byType(FilledButton),
    );
    expect(
      tester.getRect(button).height,
      moreOrLessEquals(36.0, epsilon: 0.01),
      reason: 'the 1x card must not move',
    );
  });
}
