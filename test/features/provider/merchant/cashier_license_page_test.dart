import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/provider/merchant/domain/cashier_pricing.dart';
import 'package:delwaqty/features/provider/merchant/presentation/pages/cashier_license_page.dart';

void main() {
  group('cashierLicenseErrorOf', () {
    test('maps the server error codes', () {
      expect(
        cashierLicenseErrorOf(Exception('TRIAL_ALREADY_USED')),
        CashierLicenseError.trialUsed,
      );
      expect(
        cashierLicenseErrorOf(Exception('PAID_PLANS_REQUIRE_OWNER')),
        CashierLicenseError.ownerOnly,
      );
      expect(
        cashierLicenseErrorOf(Exception('PAID_PLANS_REQUIRE_ADMIN')),
        CashierLicenseError.ownerOnly,
      );
      expect(
        cashierLicenseErrorOf(Exception('INVALID_DAYS')),
        CashierLicenseError.invalidDays,
      );
      expect(
        cashierLicenseErrorOf(Exception('Not authorized')),
        CashierLicenseError.notAllowed,
      );
      expect(
        cashierLicenseErrorOf(Exception('boom')),
        CashierLicenseError.other,
      );
    });
  });

  group('canIssuePaidPlan', () {
    test('only an owner-confirmed admin gets the paid door', () {
      expect(
        canIssuePaidPlan(adminMode: true, paidIssueAllowed: true),
        isTrue,
      );
      expect(
        canIssuePaidPlan(adminMode: true, paidIssueAllowed: false),
        isFalse,
      );
      expect(
        canIssuePaidPlan(adminMode: false, paidIssueAllowed: true),
        isFalse,
      );
      expect(
        canIssuePaidPlan(adminMode: false, paidIssueAllowed: false),
        isFalse,
      );
    });
  });

  group('formatCashierCode', () {
    test('groups 12 digits as 4-4-4', () {
      expect(formatCashierCode('264755798237'), '2647-5579-8237');
      expect(formatCashierCode('2647-5579-8237'), '2647-5579-8237');
    });
    test('leaves other shapes alone', () {
      expect(formatCashierCode('abc'), 'abc');
    });
  });

  test('the issue list is whatever the catalog publishes, minus the trial', () {
    final catalog = CashierPlanCatalog.fromJson({
      'plans': [
        {'plan': 'trial', 'label_ar': 'تجربة', 'months': 0, 'price_egp': null},
        {
          'plan': 'core_monthly',
          'label_ar': 'شهر واحد',
          'months': 1,
          'price_egp': 100,
        },
        {
          'plan': 'core_bimonthly',
          'label_ar': 'شهرين',
          'months': 2,
          'price_egp': 180,
        },
        {
          'plan': 'core_lifetime',
          'label_ar': 'مدى الحياة',
          'months': null,
          'price_egp': 3999,
        },
      ],
    });
    expect(catalog.issuablePlans, [
      'core_monthly',
      'core_bimonthly',
      'core_lifetime',
    ]);
  });

  test('an empty catalog offers nothing to issue', () {
    expect(CashierPlanCatalog.empty.issuablePlans, isEmpty);
  });

  test('lifetime takes no day count, other paid plans do', () {
    expect(planTakesDays('core_lifetime'), isFalse);
    expect(planTakesDays('core_monthly'), isTrue);
    expect(planTakesDays('core_annual'), isTrue);
  });
}
