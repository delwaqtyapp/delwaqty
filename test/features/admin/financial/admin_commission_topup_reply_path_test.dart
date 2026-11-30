import 'package:delwaqty/features/admin/financial/data/datasources/remote/supabase_admin_financial_data_source.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a retried reply upload gets a distinct object name', () {
    final first = AdminFinancialDataSource.replyObjectPath(
      'uid-1',
      'topup-1',
      DateTime.utc(2026, 11, 30, 23, 0, 0, 1),
    );
    final retry = AdminFinancialDataSource.replyObjectPath(
      'uid-1',
      'topup-1',
      DateTime.utc(2026, 11, 30, 23, 0, 1, 2),
    );
    // Same top-up, second attempt: a different object, so Storage cannot
    // answer "already exists" and the owner can still attach the reply.
    expect(retry, isNot(first));
    expect(first, startsWith('uid-1/replies/topup-1-'));
    expect(first, endsWith('.jpg'));
    expect(retry, startsWith('uid-1/replies/topup-1-'));
    expect(retry, endsWith('.jpg'));
  });
}
