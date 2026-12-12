import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:postgrest/postgrest.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/features/admin/member_management/presentation/pages/member_drawer.dart';
import 'package:delwaqty/features/admin_management/presentation/providers/admin_management_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

import '../../../helpers/golden_harness.dart';

/// Render-only goldens for review #965: a non-admin member with one leftover
/// granted permission, at 320 dp width and text scale 2, in EN/AR x
/// light/dark. The hint line must sit above the chips and wrap, ungranted
/// chips render disabled, the granted chip stays enabled, and the "1." step
/// digit must land correctly in RTL.
class _NoopClient extends Fake implements SupabaseClient {
  @override
  PostgrestFilterBuilder<T> rpc<T>(
    String fn, {
    Map<String, dynamic>? params,
    get = false,
  }) => _CompletedRpc<T>();
}

class _CompletedRpc<T> extends Fake implements PostgrestFilterBuilder<T> {
  @override
  Future<R> then<R>(
    FutureOr<R> Function(T value) onValue, {
    Function? onError,
  }) => Future<T>.value(null as T).then(onValue, onError: onError);
}

void main() {
  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700],
      materialIcons: true,
    );
  });

  Future<void> pumpSection(
    WidgetTester tester, {
    required Locale locale,
    required bool dark,
    List<String> grants = const ['MEMBER_VIEW'],
  }) async {
    setGoldenViewport(tester, size: const Size(320, 1900));
    // The app's chipTheme builds its label style from the raw
    // AppTextStyles.labelLarge, which carries no font family, so chip labels
    // resolve to the platform font in production and to the test fallback
    // font here. Apply Cairo in the harness only so the chips render
    // legibly; this does not change app code.
    ThemeData withCairoChips(ThemeData base) => base.copyWith(
      chipTheme: base.chipTheme.copyWith(
        labelStyle: base.chipTheme.labelStyle?.copyWith(fontFamily: 'Cairo'),
        secondaryLabelStyle: base.chipTheme.secondaryLabelStyle?.copyWith(
          fontFamily: 'Cairo',
        ),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          supabaseClientProvider.overrideWithValue(_NoopClient()),
          adminIsOwnerProvider.overrideWith((ref) async => true),
          adminDetailProvider.overrideWith((ref, id) async => null),
          adminPermissionsProvider.overrideWith(
            (ref, id) async => <String, dynamic>{
              'grants': grants,
            },
          ),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: withCairoChips(AppTheme.lightTheme(fontFamily: 'Cairo')),
          darkTheme: withCairoChips(AppTheme.darkTheme(fontFamily: 'Cairo')),
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2.0)),
            child: child!,
          ),
          home: const Scaffold(
            body: SingleChildScrollView(
              child: RepaintBoundary(
                key: ValueKey('capture'),
                child: MemberAdminRoleAndPermissionsSection(
                  memberId: 'member-1',
                  profile: {
                    'basic': {
                      'role': 'merchant',
                      'user_type': 'merchant',
                      'email': 'm@example.com',
                    },
                    'permissions': {'can_moderate': true},
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    // The card starts collapsed for a non-admin; expand it.
    await tester.tap(find.byIcon(Icons.admin_panel_settings_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(Switch), findsWidgets);
  }

  final variants = <String, ({Locale locale, bool dark})>{
    'en_light': (locale: const Locale('en'), dark: false),
    'en_dark': (locale: const Locale('en'), dark: true),
    'ar_light': (locale: const Locale('ar'), dark: false),
    'ar_dark': (locale: const Locale('ar'), dark: true),
  };

  // UI HOLD on 7e48b5ae: with only MEMBER_VIEW granted the Merchants
  // group stays collapsed, so no golden rendered the new
  // PHARMACY_LICENSE_APPROVE row. Granting MERCHANT_VIEW opens the
  // group; the row must render its plain-language label, never the
  // raw server code, in AR/EN x light/dark at 320dp / text scale 2.
  for (final entry in variants.entries) {
    testWidgets('merchants group open renders the pharmacy label ${entry.key}', (
      tester,
    ) async {
      await pumpSection(
        tester,
        locale: entry.value.locale,
        dark: entry.value.dark,
        grants: const ['MERCHANT_VIEW'],
      );
      expect(find.text('PHARMACY_LICENSE_APPROVE'), findsNothing);
      expect(
        find.text(
          entry.key.startsWith('ar')
              ? 'وافق على تراخيص الصيدليات'
              : 'Approve pharmacy licenses',
        ),
        findsOneWidget,
      );
      await expectLater(
        find.byKey(const ValueKey('capture')),
        matchesGoldenFile(
          'goldens/member_drawer_permissions_merchants_open_${entry.key}.png',
        ),
      );
      expect(tester.takeException(), isNull);
    });
  }

  for (final entry in variants.entries) {
    testWidgets('non-admin permission chips ${entry.key}', (tester) async {
      await pumpSection(
        tester,
        locale: entry.value.locale,
        dark: entry.value.dark,
      );
      await expectLater(
        find.byKey(const ValueKey('capture')),
        matchesGoldenFile(
          'goldens/member_drawer_permissions_non_admin_${entry.key}.png',
        ),
      );
      expect(tester.takeException(), isNull);
    });
  }
}
