import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:postgrest/postgrest.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/features/admin/member_management/presentation/pages/member_capability_editor_page.dart';
import 'package:delwaqty/features/admin/member_management/presentation/widgets/extra_roles_section.dart';
import 'package:delwaqty/features/admin_management/presentation/providers/admin_management_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

import '../../../helpers/golden_harness.dart';

class _Call {
  _Call(this.fn, this.params);
  final String fn;
  final Map<String, dynamic>? params;
}

class _RecordingClient extends Fake implements SupabaseClient {
  final List<_Call> calls = [];
  final Set<String> refuse = {};

  @override
  PostgrestFilterBuilder<T> rpc<T>(
    String fn, {
    Map<String, dynamic>? params,
    get = false,
  }) {
    calls.add(_Call(fn, params));
    final code = params?['p_permission'] as String?;
    return _Rpc<T>(refuse.contains(code));
  }
}

class _Rpc<T> extends Fake implements PostgrestFilterBuilder<T> {
  _Rpc(this.fail);
  final bool fail;

  @override
  Future<R> then<R>(
    FutureOr<R> Function(T value) onValue, {
    Function? onError,
  }) {
    final f = fail
        ? Future<T>.error(const PostgrestException(message: 'refused'))
        : Future<T>.value(null as T);
    return f.then(onValue, onError: onError);
  }
}

void main() {
  test('pendingCapabilityChanges drops no-ops and orders revokes first', () {
    final out = pendingCapabilityChanges(
      explicit: {'ORDER_VIEW', 'MEMBER_WARN'},
      wanted: {
        'ORDER_VIEW': true,
        'MEMBER_WARN': false,
        'MEMBER_VIEW': true,
        'ORDER_CANCEL': false,
      },
    );
    expect(out.map((c) => '${c.code}:${c.grant}').toList(), [
      'MEMBER_WARN:false',
      'MEMBER_VIEW:true',
    ]);
  });

  test('capabilityShownOn keeps defaults on and applies pending edits', () {
    final on = capabilityShownOn(
      effective: {'ORDER_VIEW', 'MEMBER_WARN'},
      explicit: {'MEMBER_WARN'},
      wanted: {'MEMBER_WARN': false, 'ORDER_VIEW': false, 'MEMBER_BAN': true},
    );
    expect(on, {'ORDER_VIEW', 'MEMBER_BAN'});
  });

  setUpAll(() async {
    await loadGoldenFonts(
      cairoWeights: const [400, 500, 600, 700, 800],
      materialIcons: true,
    );
  });

  Future<_RecordingClient> pumpEditor(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
    bool dark = false,
    bool owner = true,
    bool isAdmin = true,
    String? regionId,
    Map<String, dynamic>? perms,
  }) async {
    setGoldenViewport(tester, size: const Size(390, 900));
    final client = _RecordingClient();
    ThemeData withCairoChips(ThemeData base) => base.copyWith(
      appBarTheme: base.appBarTheme.copyWith(
        titleTextStyle:
            (base.appBarTheme.titleTextStyle ?? const TextStyle(fontSize: 20))
                .copyWith(fontFamily: 'Cairo'),
      ),
      chipTheme: base.chipTheme.copyWith(
        labelStyle: base.chipTheme.labelStyle?.copyWith(fontFamily: 'Cairo'),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          supabaseClientProvider.overrideWithValue(client),
          adminIsOwnerProvider.overrideWith((ref) async => owner),
          multiRoleEnabledProvider.overrideWith((ref) async => false),
          adminsListProvider.overrideWith((ref) async => []),
          adminPermissionsProvider.overrideWith(
            (ref, id) async =>
                perms ??
                <String, dynamic>{
                  'authorized': true,
                  'grants': <String>['MEMBER_WARN'],
                  'effective': <String>[
                    'MEMBER_VIEW',
                    'ORDER_VIEW',
                    'MEMBER_WARN',
                  ],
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
          home: RepaintBoundary(
            key: const ValueKey('capture'),
            child: MemberCapabilityEditorPage(
              memberId: 'member-1',
              memberName: locale.languageCode == 'ar'
                  ? 'أحمد محمود'
                  : 'Ahmed Mahmoud',
              role: 'admin',
              isAdmin: isAdmin,
              regionId: regionId,
              regionLabel: locale.languageCode == 'ar'
                  ? 'مركز كوم النور'
                  : 'Kom El Nour',
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    return client;
  }

  testWidgets('owner toggles, saves, and the RPCs carry no region', (
    tester,
  ) async {
    final client = await pumpEditor(tester);
    expect(find.text('No changes'), findsOneWidget);
    final switches = find.byType(Switch);
    expect(switches, findsWidgets);
    await tester.tap(switches.at(1));
    await tester.pump();
    expect(find.textContaining('Save changes (1)'), findsOneWidget);
    await tester.tap(find.textContaining('Save changes (1)'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(client.calls, hasLength(1));
    expect(client.calls.single.fn, 'grant_admin_permission');
    expect(client.calls.single.params!['p_admin_id'], 'member-1');
    expect(client.calls.single.params!.containsKey('p_region_id'), isFalse);
  });

  testWidgets('delegate without an area is refused before any RPC', (
    tester,
  ) async {
    final client = await pumpEditor(tester, owner: false);
    await tester.tap(find.byType(Switch).at(1));
    await tester.pump();
    await tester.tap(find.textContaining('Save changes (1)'));
    await tester.pump();
    expect(client.calls, isEmpty);
    expect(find.textContaining('area'), findsWidgets);
  });

  testWidgets('delegate with an area sends p_region_id', (tester) async {
    final client = await pumpEditor(tester, owner: false, regionId: 'reg-1');
    await tester.tap(find.byType(Switch).at(1));
    await tester.pump();
    await tester.tap(find.textContaining('Save changes (1)'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(client.calls.single.params!['p_region_id'], 'reg-1');
  });

  testWidgets('non-admin member sees the explanation and no save bar', (
    tester,
  ) async {
    await pumpEditor(
      tester,
      isAdmin: false,
      perms: <String, dynamic>{
        'authorized': true,
        'grants': <String>[],
        'effective': <String>[],
      },
    );
    expect(find.textContaining('not an admin yet'), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
    expect(find.textContaining('Save changes'), findsNothing);
  });

  testWidgets('unauthorized read shows the no-access state', (tester) async {
    await pumpEditor(
      tester,
      perms: <String, dynamic>{
        'authorized': false,
        'grants': <String>[],
        'effective': <String>[],
      },
    );
    expect(find.textContaining("can't view"), findsOneWidget);
  });

  final variants = <String, ({Locale locale, bool dark})>{
    'en_light': (locale: const Locale('en'), dark: false),
    'en_dark': (locale: const Locale('en'), dark: true),
    'ar_light': (locale: const Locale('ar'), dark: false),
    'ar_dark': (locale: const Locale('ar'), dark: true),
  };
  for (final e in variants.entries) {
    testWidgets('golden ${e.key}', (tester) async {
      await pumpEditor(tester, locale: e.value.locale, dark: e.value.dark);
      await tester.tap(find.byType(Switch).at(1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await expectGoldenMatches(
        tester,
        find.byKey(const ValueKey('capture')),
        'goldens/member_capability_editor_${e.key}.png',
      );
    });
  }
}
