import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/data/datasources/local/shared_preferences_service.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/gen/assets.gen.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_shell.dart';

class _FakeAuthNotifier extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

const _homeLabel = 'HOME_STUB';
const _searchLabel = 'SEARCH_STUB';

double? capturedShellBodyPaddingBottom;

Widget _stub(String label) {
  return Scaffold(
    body: Builder(
      builder: (context) {
        capturedShellBodyPaddingBottom = MediaQuery.paddingOf(context).bottom;
        return Center(child: Text(label, style: const TextStyle(fontSize: 24)));
      },
    ),
  );
}

void main() {
  late SharedPreferencesService prefsService;
  late GoRouter router;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    SharedPreferences.setMockInitialValues(<String, Object>{});
    prefsService = SharedPreferencesService(
      await SharedPreferences.getInstance(),
    );
    router = GoRouter(
      initialLocation: '/home',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, navigationShell) =>
              AppShell(navigationShell: navigationShell),
          branches: [
            StatefulShellBranch(
              routes: [
                GoRoute(path: '/home', builder: (c, s) => _stub(_homeLabel)),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/search',
                  builder: (c, s) => _stub(_searchLabel),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  });

  Widget buildTestApp([
    AuthStateNotifier? notifier,
    Locale? locale,
    double textScale = 1,
  ]) {
    return ProviderScope(
      overrides: [
        authStateProvider.overrideWith(() => notifier ?? _FakeAuthNotifier()),
        sharedPreferencesProvider.overrideWithValue(prefsService),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale ?? const Locale('en'),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    );
  }

  testWidgets('back on a non-home tab returns to the home tab', (tester) async {
    await tester.pumpWidget(buildTestApp());
    router.go('/search');
    await tester.pumpAndSettle();
    expect(find.text(_searchLabel), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(_homeLabel), findsOneWidget);
    expect(find.text(_searchLabel), findsNothing);
  });

  testWidgets('back on the home tab shows the exit confirmation dialog', (
    tester,
  ) async {
    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();
    expect(find.text(_homeLabel), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    // The title is a sentence; the button that carries it out is one word.
    expect(find.text('Exit app'), findsOneWidget);
    expect(find.text('Exit'), findsOneWidget);
    expect(find.text('Are you sure you want to exit the app?'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    final logoFinder = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(Image),
    );
    expect(logoFinder, findsOneWidget);
    final logoImage = tester.widget<Image>(logoFinder);
    expect(
      (logoImage.image as AssetImage).assetName,
      Assets.egypt.delwaqtyLogoMark.path,
    );
  });

  testWidgets('cancelling the exit dialog keeps the app open on home', (
    tester,
  ) async {
    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(OutlinedButton),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsNothing);
    expect(find.text(_homeLabel), findsOneWidget);
  });

  // The owner's report: the confirm button's label wrapped and spilled
  // outside the button's own shape. These hold the invariant that failed -
  // the label's box stays inside the button's box, and the button is one
  // label line tall, not two - at the scales he actually uses. They compile
  // against the widget as it was before the fix, so they can be run on master
  // to show the defect rather than only to guard the repair.
  for (final locale in const [Locale('ar'), Locale('en')]) {
    for (final scale in const [1.0, 1.5, 2.0]) {
      testWidgets(
        'exit dialog: confirm label stays inside its button at ${scale}x '
        '(${locale.languageCode})',
        (tester) async {
          tester.view.physicalSize = const Size(390, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(buildTestApp(null, locale, scale));
          await tester.pumpAndSettle();
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();

          // Both actions, and every assertion names which one it measured.
          // On the unfixed widget the cancel label wrapped first at 1.5x:
          // 84dp against the confirm's 54dp. A test that measures only the
          // primary button cannot see that, and a failure that does not say
          // which button broke sends the next reader to the wrong one.
          const actions = <String, Type>{
            'cancel': OutlinedButton,
            'confirm': FilledButton,
          };
          for (final action in actions.entries) {
            final who = action.key;
            final buttonFinder = find.descendant(
              of: find.byType(Dialog),
              matching: find.byType(action.value),
            );
            final label = find.descendant(
              of: buttonFinder,
              matching: find.byType(Text),
            );
            final button = tester.getRect(buttonFinder);
            final ink = tester.getRect(label);

            expect(
              ink.top,
              greaterThanOrEqualTo(button.top - 0.5),
              reason: '$who label spills above its button',
            );
            expect(
              ink.bottom,
              lessThanOrEqualTo(button.bottom + 0.5),
              reason: '$who label spills below its button',
            );
            expect(
              ink.left,
              greaterThanOrEqualTo(button.left - 0.5),
              reason: '$who label spills left of its button',
            );
            expect(
              ink.right,
              lessThanOrEqualTo(button.right + 0.5),
              reason: '$who label spills right of its button',
            );
            // One line of label, not two: a two-line button is what the wrap
            // produced (84dp at 1.5x against a 54dp button).
            expect(
              button.height,
              lessThan(70),
              reason: 'two-line $who button: the label wrapped and grew it',
            );
          }
        },
      );
    }
  }

  testWidgets('confirming the exit dialog requests the system pop', (
    tester,
  ) async {
    final popCalls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemNavigator.pop') {
          popCalls.add(call.method);
        }
        return null;
      },
    );

    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    // Tap the button widget, not a Text finder. The first version of this
    // test tapped find.text('Exit app').last; once the button was relabelled
    // the only 'Exit app' left was the title, so the tap landed on the title
    // and the pop handler was never reached.
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(FilledButton),
      ),
    );
    await tester.pump();

    expect(popCalls, contains('SystemNavigator.pop'));
  });

  testWidgets('wide viewport: shell body bottom padding stays small (W-007)', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    capturedShellBodyPaddingBottom = null;
    await tester.pumpWidget(buildTestApp());
    await tester.pumpAndSettle();
    expect(capturedShellBodyPaddingBottom, isNotNull);
    expect(capturedShellBodyPaddingBottom!, lessThan(100));
  });
}
