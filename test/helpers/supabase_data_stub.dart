// A Supabase client that answers with canned rows, so a page that calls
// `Supabase.instance.client` inside its build can be seen with data - and with
// a failure - in a widget test, without a live project and without a network.
//
// This is NOT the fail-fast client used by the render harness
// (`initReviewEnv()` points a real client at 127.0.0.1:1 so every read throws).
// That one answers "does this page construct at all". This one answers "what
// does it do with rows, and what does it do when the read fails".
//
// Usage, before the first Supabase touch in the file:
//
//   final stub = await installSupabaseDataStub(
//     rows: {'remittances': [{'id': 'r1', 'amount': 400.5}]},
//     failingTables: {'driver_wallet'},
//   );
//   ...render the page...
//   expect(stub.calls, contains('GET /rest/v1/remittances'));
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseDataStub {
  SupabaseDataStub({
    Map<String, List<Map<String, dynamic>>>? rows,
    Set<String>? failingTables,
  }) : rows = rows ?? <String, List<Map<String, dynamic>>>{},
       failingTables = failingTables ?? <String>{};

  /// Table name to the rows a select on it returns. A key of the form
  /// `rpc:<fn>` answers a call to that Postgres function.
  final Map<String, List<Map<String, dynamic>>> rows;

  /// Tables whose reads fail with a 500, so the page's error path is drivable.
  final Set<String> failingTables;

  /// Every request the client made, as `METHOD /rest/v1/table`. Assert on it to
  /// prove the page actually asked for what you think it asked for.
  final List<String> calls = <String>[];

  late final http.Client client = _StubClient(this);

  /// The rows a table served, after filters.
  List<Map<String, dynamic>> rowsFor(String table) =>
      rows[table] ?? const <Map<String, dynamic>>[];
}

/// [mockPreferences] must stay true unless the caller has already installed
/// its own mock preferences: Supabase keeps the auth session in
/// SharedPreferences and initialise throws without a store.
Future<SupabaseDataStub> installSupabaseDataStub({
  Map<String, List<Map<String, dynamic>>>? rows,
  Set<String>? failingTables,
  bool mockPreferences = true,
}) async {
  if (mockPreferences) {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  }
  final stub = SupabaseDataStub(rows: rows, failingTables: failingTables);
  await Supabase.initialize(
    url: 'https://stub.delwaqty.test',
    anonKey: 'stub-anon-key',
    httpClient: stub.client,
  );
  return stub;
}

class _StubClient extends http.BaseClient {
  _StubClient(this.stub);

  final SupabaseDataStub stub;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final segments = request.url.pathSegments;
    final restAt = segments.indexOf('rest');
    final path = request.url.path;
    stub.calls.add('${request.method} $path');

    // /rest/v1/<table> and /rest/v1/rpc/<fn>; anything else (auth, storage)
    // answers empty so an unrelated call cannot hang the test.
    if (restAt < 0 || segments.length < restAt + 3) {
      return _json(const <dynamic>[], request);
    }
    final isRpc = segments[restAt + 2] == 'rpc';
    final name = isRpc && segments.length > restAt + 3
        ? 'rpc:${segments[restAt + 3]}'
        : segments[restAt + 2];

    if (!isRpc && stub.failingTables.contains(name)) {
      return _json(
        {
          'code': 'PGRST000',
          'message': 'stub: the read of "$name" failed',
          'details': 'raised by SupabaseDataStub',
          'hint': null,
        },
        request,
        status: 500,
      );
    }

    final filtered = _applyFilters(name, request.url.queryParameters);
    // A Postgres function returning a composite answers with one object, not a
    // list; a page that checks `res is Map` depends on that.
    if (isRpc && filtered.length == 1) return _json(filtered.first, request);
    final wantsObject = (request.headers['Accept'] ?? '').contains(
      'pgrst.object',
    );
    if (wantsObject) {
      if (filtered.isEmpty) {
        // PostgREST answers 406 for a single() that matched nothing; the client
        // turns that into a PostgrestException, which is the real behaviour.
        return _json(
          {
            'code': 'PGRST116',
            'message': 'stub: no rows returned',
            'details': '0 rows',
            'hint': null,
          },
          request,
          status: 406,
        );
      }
      return _json(filtered.first, request);
    }
    return _json(filtered, request);
  }

  List<Map<String, dynamic>> _applyFilters(
    String table,
    Map<String, String> query,
  ) {
    var out = stub.rowsFor(table);
    const reserved = {
      'select',
      'order',
      'limit',
      'offset',
      'apikey',
      'columns',
      'count',
      'on_conflict',
    };
    for (final entry in query.entries) {
      if (reserved.contains(entry.key)) continue;
      final value = entry.value;
      if (!value.startsWith('eq.')) continue;
      final wanted = value.substring(3);
      out = out.where((row) {
        final actual = row[entry.key];
        return actual?.toString() == wanted;
      }).toList();
    }
    return out;
  }

  http.StreamedResponse _json(
    Object? body,
    http.BaseRequest request, {
    int status = 200,
  }) {
    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode(jsonEncode(body))),
      status,
      headers: const {'content-type': 'application/json; charset=utf-8'},
      request: request,
    );
  }
}
