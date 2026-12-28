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
/// Records the call and then fails it, so a refusal can be asserted on the
/// screen rather than only in the code.
class _RefusingClient extends _RecordingClient {
  _RefusingClient(this.reason);

  final String reason;

  @override
  PostgrestFilterBuilder<T> rpc<T>(
    String fn, {
    Map<String, dynamic>? params,
    get = false,
  }) {
    super.rpc<T>(fn, params: params, get: get);
    return _FailingRpc<T>(PostgrestException(message: reason, code: 'P0001'));
  }
}

class _FailingRpc<T> extends Fake implements PostgrestFilterBuilder<T> {
  _FailingRpc(this.error);

  final Object error;

  @override
  Future<R> then<R>(
    FutureOr<R> Function(T value) onValue, {
    Function? onError,
  }) => Future<T>.error(error).then(onValue, onError: onError);
}

class _CompletedRpc<T> extends Fake implements PostgrestFilterBuilder<T> {
  @override
  Future<R> then<R>(
    FutureOr<R> Function(T value) onValue, {
    Function? onError,
  }) => Future<T>.value(null as T).then(onValue, onError: onError);
}

Widget _harness(
  _RecordingClient client,
  Map<String, dynamic> profile, {
  bool owner = true,
}) {
  return ProviderScope(
    overrides: [
      supabaseClientProvider.overrideWithValue(client),
      adminIsOwnerProvider.overrideWith((ref) async => owner),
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
  String? regionId,
}) {
  return {
    'basic': {
      'role': role,
      'user_type': role,
      'email': 'm@example.com',
      'region_id': ?regionId,
    },
    'permissions': {'can_moderate': true},
    'grants': grants,
  };
}

Future<void> _pumpExpanded(
  WidgetTester tester,
  _RecordingClient client,
  Map<String, dynamic> profile, {
  bool owner = true,
}) async {
  tester.view.physicalSize = const Size(900, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(_harness(client, profile, owner: owner));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));

  // The card starts expanded only for admins; expand it otherwise.
  if (find.text('Members').evaluate().isEmpty) {
    await tester.tap(find.byIcon(Icons.admin_panel_settings_rounded).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }
  // Groups without a grant start closed; open Members.
  if (find.byType(Switch).evaluate().isEmpty) {
    await tester.tap(find.text('Members'));
    await tester.pump();
  }
  expect(find.byType(Switch), findsWidgets);
}

void main() {
  testWidgets(
    'non-admin member: hint line is shown, ungranted chips are disabled, '
    'and tapping changes nothing',
    (tester) async {
      final client = _RecordingClient();
      await _pumpExpanded(tester, client, _profile(role: 'merchant'));

      expect(find.textContaining('needs an admin role first'), findsOneWidget);

      // Every row is ungranted here, so every switch must be disabled.
      final switches = tester.widgetList<Switch>(find.byType(Switch)).toList();
      expect(switches, isNotEmpty);
      for (final sw in switches) {
        expect(sw.onChanged, isNull);
      }

      await tester.tap(find.text('See members'), warnIfMissed: false);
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
      _profile(role: 'merchant', grants: const ['MEMBER_VIEW']),
    );

    // Chip 0 is USERS_VIEW (first in _kDrawerGranularPermissionCodes).
    await tester.tap(find.byType(Switch).at(0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(client.rpcCalls, hasLength(1));
    expect(client.rpcCalls.single.fn, 'revoke_admin_permission');
    expect(client.rpcCalls.single.params, {
      'p_admin_id': 'member-1',
      'p_permission': 'MEMBER_VIEW',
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
        _profile(role: 'admin', grants: const ['MEMBER_VIEW']),
      );

      // Chip 0 is the granted USERS_VIEW, chip 1 is ungranted USERS_MODERATE.
      await tester.tap(find.byType(Switch).at(0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text("See a member's history"));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(client.rpcCalls, hasLength(2));
      expect(client.rpcCalls[0].fn, 'revoke_admin_permission');
      expect(client.rpcCalls[0].params, {
        'p_admin_id': 'member-1',
        'p_permission': 'MEMBER_VIEW',
      });
      expect(client.rpcCalls[1].fn, 'grant_admin_permission');
      expect(client.rpcCalls[1].params, {
        'p_admin_id': 'member-1',
        'p_permission': 'MEMBER_VIEW_TIMELINE',
      });
    },
  );

  testWidgets('delegate: grant and revoke carry the admin\'s area', (
    tester,
  ) async {
    final client = _RecordingClient();
    await _pumpExpanded(
      tester,
      client,
      _profile(
        role: 'admin',
        grants: const ['MEMBER_VIEW'],
        regionId: 'region-9',
      ),
      owner: false,
    );
    await tester.tap(find.text('See members'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text("See a member's history"));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(client.rpcCalls, hasLength(2));
    expect(client.rpcCalls[0].fn, 'revoke_admin_permission');
    expect(client.rpcCalls[0].params, {
      'p_admin_id': 'member-1',
      'p_permission': 'MEMBER_VIEW',
      'p_region_id': 'region-9',
    });
    expect(client.rpcCalls[1].fn, 'grant_admin_permission');
    expect(client.rpcCalls[1].params, {
      'p_admin_id': 'member-1',
      'p_permission': 'MEMBER_VIEW_TIMELINE',
      'p_region_id': 'region-9',
    });
  });

  testWidgets('delegate with no area: no call, plain message', (tester) async {
    final client = _RecordingClient();
    await _pumpExpanded(tester, client, _profile(role: 'admin'), owner: false);
    await tester.tap(find.text("See a member's history"));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(client.rpcCalls, isEmpty);
    expect(
      find.text("Choose this admin's area first, then try again."),
      findsOneWidget,
    );
  });

  testWidgets('owner calls stay unscoped (no p_region_id)', (tester) async {
    final client = _RecordingClient();
    await _pumpExpanded(
      tester,
      client,
      _profile(role: 'admin', regionId: 'region-9'),
    );
    await tester.tap(find.text('See members'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(client.rpcCalls.single.params, {
      'p_admin_id': 'member-1',
      'p_permission': 'MEMBER_VIEW',
    });
  });

  // 1414: promotion requires a region. The drawer knows the member's region,
  // and the call has to carry it - before this the parameter map had two keys
  // and the create branch refused.
  testWidgets('a role change carries the member region', (tester) async {
    final client = _RecordingClient();
    await _pumpExpanded(
      tester,
      client,
      _profile(role: 'merchant', regionId: 'region-9'),
    );

    await tester.tap(
      find.descendant(
        of: find.byType(ChoiceChip),
        matching: find.text('Admin'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(client.rpcCalls.single.fn, 'assign_admin_role');
    expect(client.rpcCalls.single.params, {
      'p_email': 'm@example.com',
      'p_role': 'admin',
      'p_region_id': 'region-9',
    });
  });

  testWidgets('a promotion refused for want of a region says what to do', (
    tester,
  ) async {
    final client = _RefusingClient('REGION_REQUIRED');
    await _pumpExpanded(tester, client, _profile(role: 'merchant'));

    await tester.tap(
      find.descendant(
        of: find.byType(ChoiceChip),
        matching: find.text('Admin'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Sent with a null region, refused by the server, and the refusal reaches
    // the person as a sentence they can act on rather than "something went
    // wrong".
    expect(client.rpcCalls.single.params!['p_region_id'], isNull);
    expect(find.textContaining('Choose a region first'), findsOneWidget);
  });
}
