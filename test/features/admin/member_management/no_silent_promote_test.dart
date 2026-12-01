import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:postgrest/postgrest.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/features/admin/member_management/presentation/pages/member_drawer.dart';
import 'package:delwaqty/features/admin_management/presentation/providers/admin_management_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';

/// Records every RPC call and completes immediately with a null result.
class _RecordingClient extends Fake implements SupabaseClient {
  final List<({String fn, Map<String, dynamic>? params})> rpcCalls = [];

  @override
  PostgrestFilterBuilder<T> rpc<T>(
    String fn, {
    Map<String, dynamic>? params,
    get = false,
  }) {
    rpcCalls.add((fn: fn, params: params));
    return _CompletedRpc<T>();
  }
}

/// A PostgrestFilterBuilder whose await completes with null. Only [then] is
/// exercised by `await`; every other member stays the Fake noSuchMethod.
class _CompletedRpc<T> extends Fake implements PostgrestFilterBuilder<T> {
  @override
  Future<R> then<R>(
    FutureOr<R> Function(T value) onValue, {
    Function? onError,
  }) => Future<T>.value(null as T).then(onValue, onError: onError);
}

Widget _harness(_RecordingClient client, Map<String, dynamic> profile) {
  return ProviderScope(
    overrides: [
      supabaseClientProvider.overrideWithValue(client),
      adminIsOwnerProvider.overrideWith((ref) async => true),
      adminDetailProvider.overrideWith((ref, id) async => null),
      adminPermissionsProvider.overrideWith(
        (ref, id) async => <String, dynamic>{
          'grants': (profile['grants'] as List<String>?) ?? const <String>[],
        },
      ),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(
        body: SingleChildScrollView(
          child: MemberAdminRoleAndPermissionsSection(
            memberId: 'member-1',
            profile: profile,
          ),
        ),
      ),
    ),
  );
}

Map<String, dynamic> _profile({
  required String role,
  List<String> grants = const [],
}) {
  return {
    'basic': {'role': role, 'user_type': role, 'email': 'm@example.com'},
    'permissions': {'can_moderate': true},
    'grants': grants,
  };
}

Future<void> _pumpExpanded(
  WidgetTester tester,
  _RecordingClient client,
  Map<String, dynamic> profile,
) async {
  tester.view.physicalSize = const Size(900, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(_harness(client, profile));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));

  // The card starts expanded only for admins; expand it otherwise.
  if (find.byType(FilterChip).evaluate().isEmpty) {
    await tester.tap(find.byIcon(Icons.admin_panel_settings_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }
  expect(find.byType(FilterChip), findsWidgets);
}

void main() {
  testWidgets(
    'non-admin member: hint line is shown, ungranted chips are disabled, '
    'and tapping changes nothing',
    (tester) async {
      final client = _RecordingClient();
      await _pumpExpanded(tester, client, _profile(role: 'merchant'));

      expect(find.textContaining('needs an admin role first'), findsOneWidget);

      // Every chip is ungranted here, so every chip must be disabled.
      final chips = tester
          .widgetList<MemberPermissionChip>(find.byType(MemberPermissionChip))
          .toList();
      expect(chips, isNotEmpty);
      for (final chip in chips) {
        expect(chip.enabled, isFalse);
      }

      await tester.tap(find.byType(FilterChip).first, warnIfMissed: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(client.rpcCalls, isEmpty);
    },
  );

  testWidgets('non-admin member with a leftover grant: the granted chip stays '
      'tappable and revokes, never grants', (tester) async {
    final client = _RecordingClient();
    await _pumpExpanded(
      tester,
      client,
      _profile(role: 'merchant', grants: const ['USERS_VIEW']),
    );

    // Chip 0 is USERS_VIEW (first in _kDrawerGranularPermissionCodes).
    await tester.tap(find.byType(FilterChip).at(0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(client.rpcCalls, hasLength(1));
    expect(client.rpcCalls.single.fn, 'revoke_admin_permission');
    expect(client.rpcCalls.single.params, {
      'p_admin_id': 'member-1',
      'p_permission': 'USERS_VIEW',
    });
  });

  testWidgets(
    'admin target (positive control): grant and revoke both reach their '
    'RPCs',
    (tester) async {
      final client = _RecordingClient();
      await _pumpExpanded(
        tester,
        client,
        _profile(role: 'admin', grants: const ['USERS_VIEW']),
      );

      // Chip 0 is the granted USERS_VIEW, chip 1 is ungranted USERS_MODERATE.
      await tester.tap(find.byType(FilterChip).at(0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byType(FilterChip).at(1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(client.rpcCalls, hasLength(2));
      expect(client.rpcCalls[0].fn, 'revoke_admin_permission');
      expect(client.rpcCalls[0].params, {
        'p_admin_id': 'member-1',
        'p_permission': 'USERS_VIEW',
      });
      expect(client.rpcCalls[1].fn, 'grant_admin_permission');
      expect(client.rpcCalls[1].params, {
        'p_admin_id': 'member-1',
        'p_permission': 'USERS_MODERATE',
      });
    },
  );
}
