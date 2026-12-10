import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/admin/financial/presentation/pages/admin_refund_requests_page.dart';
import 'package:delwaqty/l10n/app_localizations_en.dart';

Map<String, dynamic> _row({required bool platformFiled, String? askedBy}) => {
  'id': 'r1',
  'status': 'pending',
  'platform_filed': platformFiled,
  'cancel_requested_by': askedBy,
};

void main() {
  group('adminRefundActions', () {
    test('a customer request is approved or rejected, exactly as before', () {
      expect(adminRefundActions(_row(platformFiled: false), 'admin-1'), [
        AdminRefundAction.approve,
        AdminRefundAction.reject,
      ]);
    });

    test('an obligation is withdrawn, never rejected and never approved', () {
      final actions = adminRefundActions(_row(platformFiled: true), 'admin-1');
      expect(actions, [AdminRefundAction.withdraw]);
      expect(actions, isNot(contains(AdminRefundAction.reject)));
      expect(actions, isNot(contains(AdminRefundAction.approve)));
    });

    test('once someone asked, a different admin confirms', () {
      expect(
        adminRefundActions(
          _row(platformFiled: true, askedBy: 'admin-2'),
          'admin-1',
        ),
        [AdminRefundAction.confirmWithdraw],
      );
    });

    test('the admin who asked is offered no button at all', () {
      expect(
        adminRefundActions(
          _row(platformFiled: true, askedBy: 'admin-1'),
          'admin-1',
        ),
        isEmpty,
      );
    });

    test('an absent platform_filed never unlocks reject', () {
      // The app ships before 1005 does, so this is the case that actually happens:
      // the first admin to open the queue is on a server that does not send the key.
      final row = <String, dynamic>{'id': 'r1', 'status': 'pending'};
      final actions = adminRefundActions(row, null);
      expect(actions, [AdminRefundAction.approve]);
      expect(actions, isNot(contains(AdminRefundAction.reject)));
    });

    test('an unrecognised platform_filed is treated the same way', () {
      final row = <String, dynamic>{
        'id': 'r1',
        'status': 'pending',
        'platform_filed': 'yes',
      };
      expect(adminRefundActions(row, 'admin-1'), [AdminRefundAction.approve]);
    });
  });

  group('adminRefundRefusal', () {
    final l10n = AppLocalizationsEn();

    test('each refusal 1005 can answer with has words of its own', () {
      expect(
        adminRefundRefusal(l10n, 'PLATFORM_OBLIGATION_NOT_REJECTABLE'),
        l10n.adminRefundNotRejectable,
      );
      expect(
        adminRefundRefusal(l10n, 'SECOND_APPROVER_REQUIRED'),
        l10n.adminRefundSecondApprover,
      );
      expect(
        adminRefundRefusal(l10n, 'CANCEL_NOT_REQUESTED'),
        l10n.adminRefundNotRequested,
      );
      expect(
        adminRefundRefusal(l10n, 'NOT_AN_OBLIGATION'),
        l10n.adminRefundNotAnObligation,
      );
    });

    test('an unknown code has no words, so the caller shows the code', () {
      expect(adminRefundRefusal(l10n, 'SOMETHING_NEW'), isNull);
    });
  });
}
