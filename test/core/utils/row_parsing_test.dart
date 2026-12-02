import 'package:delwaqty/core/utils/row_parsing.dart';
import 'package:flutter_test/flutter_test.dart';

// Area A finding 25: one bad row must never fail a whole list.
void main() {
  test(
    'parseListSafely skips rows with a null id and returns the good rows',
    () {
      final bad = <Map<String, dynamic>>[];
      final rows = parseListSafely<String>(
        [
          {'id': 'a', 'total_amount': 10},
          {'id': null, 'total_amount': 20},
          {'total_amount': 30},
          {'id': 'b', 'total_amount': null},
        ],
        (row) {
          final id = safeId(row, 'id');
          if (id == null) throw const FormatException('no id');
          return '$id:${safeDouble(row, 'total_amount')}';
        },
        onBadRow: (e, row) => bad.add(row),
      );
      expect(rows, ['a:10.0', 'b:0.0']);
      expect(bad.length, 2);
    },
  );

  test('safe helpers default instead of throwing', () {
    const row = <String, dynamic>{'n': 'not-a-number', 'd': 'not-a-date'};
    expect(safeDouble(row, 'n'), 0);
    expect(safeInt(row, 'n'), 0);
    expect(safeDateTime(row, 'd'), isNull);
    expect(safeString(row, 'missing', 'fallback'), 'fallback');
    expect(safeId(row, 'missing'), isNull);
  });
}
