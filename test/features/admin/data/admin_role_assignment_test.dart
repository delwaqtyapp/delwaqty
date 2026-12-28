import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:postgrest/postgrest.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:delwaqty/features/admin/data/admin_role_assignment.dart';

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

class _CompletedRpc<T> extends Fake implements PostgrestFilterBuilder<T> {
  @override
  Future<R> then<R>(
    FutureOr<R> Function(T value) onValue, {
    Function? onError,
  }) => Future<T>.value(null as T).then(onValue, onError: onError);
}

void main() {
  test('the promotion carries its region', () async {
    final client = _RecordingClient();

    await assignAdminRole(
      client,
      email: 'm@example.com',
      role: 'admin',
      regionId: 'region-9',
    );

    expect(client.rpcCalls.single.fn, 'assign_admin_role');
    expect(client.rpcCalls.single.params, {
      'p_email': 'm@example.com',
      'p_role': 'admin',
      'p_region_id': 'region-9',
    });
  });

  test('a promotion with no region still sends the key, as null', () async {
    final client = _RecordingClient();

    await assignAdminRole(client, email: 'm@example.com', role: 'admin');

    // Explicit null, not an omitted key: the server refuses a create on it and
    // the caller is saying it knew there was no region.
    expect(client.rpcCalls.single.params!.containsKey('p_region_id'), isTrue);
    expect(client.rpcCalls.single.params!['p_region_id'], isNull);
  });

  // The reason this helper exists: three screens built their own parameter
  // maps and two of them never sent the region. A future screen that calls the
  // RPC directly would reintroduce exactly that, so the string may appear in
  // one file only.
  // Two callers are allowed, both deliberately, and both were checked rather
  // than assumed:
  //  * the by-id wrapper in admin_management_data_source - a different
  //    function, assign_admin_role(uuid,text,text), which takes no region at
  //    all and which 1414 leaves alone;
  //  * the fallback in member_operations_center, which only runs when
  //    admin_promote_and_configure_member is absent from the server.
  // Anything else has to go through the helper.
  test('nothing outside the helper and its two known callers calls '
      'assign_admin_role directly', () {
    const allowed = {
      'lib/features/admin_management/data/datasources/remote/admin_management_data_source.dart',
      'lib/features/admin/member_management/presentation/pages/member_operations_center.dart',
    };
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.path.endsWith('admin_role_assignment.dart')) continue;
      if (allowed.contains(entity.path)) continue;
      if (entity.readAsStringSync().contains("'assign_admin_role'")) {
        offenders.add(entity.path);
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'these files call assign_admin_role without the shared helper, '
          'which is how the region stopped being sent: $offenders',
    );
  });
}
