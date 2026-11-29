import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/services/admin/admin_providers.dart';

void main() {
  test('counts: active is every status except delivered and cancelled, totals and today sum', () {
    final c = AdminOrderCounts.fromRows([
      {'status': 'cancelled', 'total': 2, 'today': 1},
      {'status': 'delivering', 'total': 1, 'today': 0},
      {'status': 'pending', 'total': 3, 'today': 2},
      {'status': 'delivered', 'total': 5, 'today': 1},
      {'status': 'confirmed', 'total': 2, 'today': 1},
      {'status': 'preparing', 'total': 4, 'today': 0},
      {'status': 'ready', 'total': 6, 'today': 2},
    ]);
    expect(c.total, 23);
    expect(c.active, 16);
    expect(c.cancelled, 2);
    expect(c.today, 7);
  });

  test('counts: empty rows are zeros', () {
    final c = AdminOrderCounts.fromRows(const []);
    expect([c.total, c.active, c.cancelled, c.today], [0, 0, 0, 0]);
  });
}
