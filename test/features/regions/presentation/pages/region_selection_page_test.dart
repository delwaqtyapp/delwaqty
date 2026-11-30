import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/regions/domain/entities/region.dart';
import 'package:delwaqty/features/_shared/regions/presentation/pages/region_selection_page.dart';
import 'package:delwaqty/features/_shared/regions/presentation/providers/region_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import '../../data/mock_region_repository.dart';

class _GuestAuthNotifier extends AuthStateNotifier {
  @override
  AuthState build() => const AuthState.guest();
}

class _FakeAuthNotifier extends AuthStateNotifier {
  @override
  AuthState build() => AuthState.authenticated(
    user: User(
      id: 'u1',
      email: 'user@delwaqty.com',
      createdAt: DateTime(2026, 8, 15),
    ),
  );
}

void main() {
  final now = DateTime(2026, 8, 15);

  final cairo = Region(
    id: 'r-cairo',
    code: 'EG-C',
    type: RegionType.governorate,
    nameAr: 'القاهرة',
    nameEn: 'Cairo',
    createdAt: now,
  );
  final giza = Region(
    id: 'r-giza',
    code: 'EG-GZ',
    type: RegionType.governorate,
    nameAr: 'الجيزة',
    nameEn: 'Giza',
    createdAt: now,
  );

  final markazDokki = Region(
    id: 'r-dokki',
    code: 'EG-C-DK',
    type: RegionType.markaz,
    nameAr: 'الدقي',
    nameEn: 'Dokki',
    createdAt: now,
  );

  Widget buildTestApp(MockRegionRepository repository) {
    return ProviderScope(
      overrides: [
        authStateProvider.overrideWith(_FakeAuthNotifier.new),
        regionRepositoryProvider.overrideWithValue(repository),
      ],
      child: const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: Locale('en'),
        home: RegionSelectionPage(),
      ),
    );
  }

  /// The loader genie bobs forever, so pumpAndSettle would never return:
  /// pump in small steps until no loader is left (5s cap).
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 50; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (find.byType(GenieLoader).evaluate().isEmpty) break;
    }
    // Let snack bars / page transitions finish too.
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('shows governorates with a loading indicator first', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildTestApp(MockRegionRepository(governorates: [cairo, giza])),
    );
    expect(find.byType(GenieLoader), findsWidgets);

    await settle(tester);
    expect(find.text('Cairo'), findsOneWidget);
    expect(find.text('Giza'), findsOneWidget);
  });

  testWidgets('marks the currently selected region', (tester) async {
    final repository = MockRegionRepository(
      governorates: [cairo, giza],
      preference: UserRegionPreference(
        userId: 'u1',
        regionId: 'r-cairo',
        source: RegionPreferenceSource.verified,
        updatedAt: now,
      ),
    );

    await tester.pumpWidget(buildTestApp(repository));
    await settle(tester);

    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    final checkTile = find.ancestor(
      of: find.byIcon(Icons.check_circle_rounded),
      matching: find.byType(ListTile),
    );
    expect(
      find.descendant(of: checkTile, matching: find.text('Cairo')),
      findsOneWidget,
    );
  });

  testWidgets('search filters the governorate list', (tester) async {
    final repository = MockRegionRepository(governorates: [cairo, giza]);

    await tester.pumpWidget(buildTestApp(repository));
    await settle(tester);

    await tester.enterText(find.byType(TextField), 'giz');
    await settle(tester);

    expect(find.text('Giza'), findsOneWidget);
    expect(find.text('Cairo'), findsNothing);
  });

  testWidgets('selecting a governorate persists and pops with the region', (
    tester,
  ) async {
    final repository = MockRegionRepository(governorates: [cairo, giza]);
    Region? popped;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_FakeAuthNotifier.new),
          regionRepositoryProvider.overrideWithValue(repository),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    popped = await Navigator.of(context).push<Region>(
                      MaterialPageRoute(
                        builder: (_) => const RegionSelectionPage(),
                      ),
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await settle(tester);

    await tester.tap(find.text('Giza'));
    await settle(tester);

    expect(repository.preference?.regionId, 'r-giza');
    expect(repository.preference?.source, RegionPreferenceSource.manual);
    expect(popped, giza);
    expect(find.byType(RegionSelectionPage), findsNothing);
  });

  testWidgets('a guest picks an area: saved on the device, no server write', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final repository = MockRegionRepository(governorates: [cairo, giza]);
    Region? popped;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_GuestAuthNotifier.new),
          regionRepositoryProvider.overrideWithValue(repository),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    popped = await Navigator.of(context).push<Region>(
                      MaterialPageRoute(
                        builder: (_) => const RegionSelectionPage(),
                      ),
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
    await tester.tap(find.text('Giza'));
    await settle(tester);

    expect(popped, giza);
    expect(repository.preference, isNull);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(guestRegionPrefsKey), 'r-giza');
  });

  testWidgets('shows a failure snack bar when saving fails', (tester) async {
    final repository = MockRegionRepository(governorates: [cairo]);

    await tester.pumpWidget(buildTestApp(repository));
    await settle(tester);

    repository.throwOnNextCall(Exception('db down'));
    await tester.tap(find.byIcon(Icons.check_circle_outline).first);
    await settle(tester);

    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('shows no-results text when nothing matches', (tester) async {
    final repository = MockRegionRepository(governorates: [cairo, giza]);

    await tester.pumpWidget(buildTestApp(repository));
    await settle(tester);

    await tester.enterText(find.byType(TextField), 'zzz');
    await settle(tester);

    expect(find.text('No results found'), findsOneWidget);
  });

  testWidgets('drills into a governorate and selects a deeper region', (
    tester,
  ) async {
    final repository = MockRegionRepository(
      governorates: [cairo],
      childrenByParent: {
        'r-cairo': [markazDokki],
      },
    );
    Region? popped;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(_FakeAuthNotifier.new),
          regionRepositoryProvider.overrideWithValue(repository),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    popped = await Navigator.of(context).push<Region>(
                      MaterialPageRoute(
                        builder: (_) => const RegionSelectionPage(),
                      ),
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await settle(tester);

    await tester.tap(find.text('Cairo'));
    await settle(tester);

    expect(find.text('Dokki'), findsOneWidget);
    expect(find.text('All Egypt'), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right_rounded), findsNWidgets(2));

    await tester.tap(find.text('Dokki'));
    await settle(tester);

    expect(repository.preference?.regionId, 'r-dokki');
    expect(popped, markazDokki);
    expect(find.byType(RegionSelectionPage), findsNothing);
  });

  testWidgets('breadcrumb navigates back to the governorate level', (
    tester,
  ) async {
    final repository = MockRegionRepository(
      governorates: [cairo],
      childrenByParent: {
        'r-cairo': [markazDokki],
      },
    );

    await tester.pumpWidget(buildTestApp(repository));
    await settle(tester);

    await tester.tap(find.text('Cairo'));
    await settle(tester);

    expect(find.text('Dokki'), findsOneWidget);

    await tester.tap(find.text('All Egypt'));
    await settle(tester);

    expect(find.text('Giza'), findsNothing);
    expect(
      find.descendant(of: find.byType(ListView), matching: find.text('Cairo')),
      findsOneWidget,
    );
    expect(find.text('Dokki'), findsNothing);
  });
}
