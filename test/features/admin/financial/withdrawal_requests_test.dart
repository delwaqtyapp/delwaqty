import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/provider/merchant/data/merchant_payouts_api.dart';

/// Unit tests for the withdrawal review queue API (601 H1 + 605 list RPC).
///
/// `unwrapPayoutResult` is the guarantee behind "never an unconditional
/// success message": every money action in the new pages goes through it,
/// so an `{ok: false, code}` answer throws instead of showing success.
void main() {
  group('WithdrawalRequest.fromRow', () {
    test('parses a full row', () {
      final row = WithdrawalRequest.fromRow({
        'id': 'wr-1',
        'driver_id': 'dr-1',
        'driver_name': 'Fixture Driver',
        'amount': 150.50,
        'method': 'bank',
        'status': 'pending',
        'created_at': '2026-12-01T10:00:00.000Z',
        'processed_at': null,
        'reviewed_by': null,
        'rejection_reason': null,
        'paid_by': null,
      });
      expect(row.id, 'wr-1');
      expect(row.driverName, 'Fixture Driver');
      expect(row.amount, 150.50);
      expect(row.method, 'bank');
      expect(row.status, 'pending');
      expect(row.reviewedBy, isNull);
      expect(row.paidBy, isNull);
    });

    test('parses review columns on a decided row', () {
      final row = WithdrawalRequest.fromRow({
        'id': 'wr-2',
        'driver_id': 'dr-2',
        'driver_name': null,
        'amount': 75,
        'method': null,
        'status': 'rejected',
        'created_at': '2026-12-01T10:00:00.000Z',
        'processed_at': '2026-12-01T11:00:00.000Z',
        'reviewed_by': 'admin-1',
        'rejection_reason': 'Wrong account',
        'paid_by': null,
      });
      expect(row.driverName, isNull);
      expect(row.method, isNull);
      expect(row.status, 'rejected');
      expect(row.reviewedBy, 'admin-1');
      expect(row.rejectionReason, 'Wrong account');
      expect(row.processedAt, isNotNull);
    });
  });

  group('unwrapPayoutResult', () {
    test('returns the map when ok is true', () {
      final map = unwrapPayoutResult({'ok': true, 'requests': []});
      expect(map['requests'], isEmpty);
    });

    test('throws PayoutException with the server code when ok is false', () {
      expect(
        () => unwrapPayoutResult({
          'ok': false,
          'code': 'SELF_REVIEW_NOT_ALLOWED',
        }),
        throwsA(
          isA<PayoutException>().having(
            (e) => e.code,
            'code',
            'SELF_REVIEW_NOT_ALLOWED',
          ),
        ),
      );
    });

    test('throws with UNKNOWN when the server sends no code', () {
      expect(
        () => unwrapPayoutResult({'ok': false}),
        throwsA(
          isA<PayoutException>().having((e) => e.code, 'code', 'UNKNOWN'),
        ),
      );
    });
  });
}
