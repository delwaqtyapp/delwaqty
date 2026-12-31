import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase_data_stub.dart';

/// The stub exists so a page that reaches Supabase directly can be seen with
/// rows and with a failure. These cases pin the three things a page relies on:
/// a select returns the canned rows, a filter narrows them, and a table named
/// as failing produces the same exception a real outage would.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SupabaseDataStub stub;

  setUpAll(() async {
    stub = await installSupabaseDataStub(
      rows: {
        'remittances': [
          {'id': 'r1', 'captain_id': 'c1', 'amount': 400.5},
          {'id': 'r2', 'captain_id': 'c2', 'amount': 1275},
        ],
      },
      failingTables: {'driver_wallet'},
    );
  });

  test('a select answers with the canned rows', () async {
    final rows = await Supabase.instance.client.from('remittances').select();
    expect(rows, hasLength(2));
    expect(rows.first['amount'], 400.5);
    expect(stub.calls, contains('GET /rest/v1/remittances'));
  });

  test('an eq filter narrows to the row the page asked for', () async {
    final rows = await Supabase.instance.client
        .from('remittances')
        .select()
        .eq('captain_id', 'c2');
    expect(rows, hasLength(1));
    expect(rows.single['id'], 'r2');
  });

  test('single() returns the object, not a list', () async {
    final row = await Supabase.instance.client
        .from('remittances')
        .select()
        .eq('id', 'r1')
        .single();
    expect(row['id'], 'r1');
  });

  test('a table named as failing raises PostgrestException', () async {
    await expectLater(
      Supabase.instance.client.from('driver_wallet').select(),
      throwsA(isA<PostgrestException>()),
    );
  });

  test('an unknown table answers empty rather than hanging', () async {
    final rows = await Supabase.instance.client
        .from('nobody_reads_this')
        .select();
    expect(rows, isEmpty);
  });
}
