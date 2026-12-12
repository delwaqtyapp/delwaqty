import 'package:delwaqty/features/admin/presentation/pages/admin_pharmacy_licenses_page.dart';
import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_pharmacy_license_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('pharmacyLicenseNumberValid', () {
    test('refuses a number the server would refuse', () {
      expect(pharmacyLicenseNumberValid(''), isFalse);
      expect(pharmacyLicenseNumberValid('  '), isFalse);
      expect(pharmacyLicenseNumberValid('ab'), isFalse);
    });

    test('accepts three non-space characters and trims', () {
      expect(pharmacyLicenseNumberValid('LIC-1'), isTrue);
      expect(pharmacyLicenseNumberValid('  LIC-1  '), isTrue);
    });
  });

  group('pharmacyLicenseDocumentPath', () {
    test('puts the proof under the shop prefix the doors enforce', () {
      expect(
        pharmacyLicenseDocumentPath('shop-1', 'proof.pdf'),
        'pharmacy_licenses/shop-1/proof.pdf',
      );
    });
  });

  group('pharmacyLicenseRefusalCode', () {
    test('a success has no refusal code', () {
      expect(pharmacyLicenseRefusalCode({'ok': true}), isNull);
    });

    test('a refusal keeps its code for the sentence', () {
      expect(
        pharmacyLicenseRefusalCode({
          'ok': false,
          'code': 'INVALID_LICENSE_NUMBER',
        }),
        'INVALID_LICENSE_NUMBER',
      );
    });

    test('a codeless refusal still refuses, never celebrates', () {
      expect(pharmacyLicenseRefusalCode({'ok': false}), 'UNKNOWN');
      expect(pharmacyLicenseRefusalCode({}), 'UNKNOWN');
    });
  });

  group('pharmacyLicenseErrorOf', () {
    test('maps the server refusals the merchant can fix', () {
      expect(
        pharmacyLicenseErrorOf(Exception('INVALID_LICENSE_NUMBER')),
        PharmacyLicenseError.invalidNumber,
      );
      expect(
        pharmacyLicenseErrorOf(Exception('INVALID_DOCUMENT_PATH')),
        PharmacyLicenseError.invalidDocument,
      );
      expect(
        pharmacyLicenseErrorOf(Exception('FORBIDDEN')),
        PharmacyLicenseError.forbidden,
      );
      expect(
        pharmacyLicenseErrorOf(Exception('network down')),
        PharmacyLicenseError.other,
      );
    });
  });

  group('pharmacyLicenseReasonValid', () {
    test('a rejection or revocation needs a readable reason', () {
      expect(pharmacyLicenseReasonValid(''), isFalse);
      expect(pharmacyLicenseReasonValid('no'), isFalse);
      expect(pharmacyLicenseReasonValid('blurry proof'), isTrue);
    });
  });

  group('pharmacyLicenseDecisionErrorForCode', () {
    test('maps every 1355 decision refusal by name', () {
      expect(
        pharmacyLicenseDecisionErrorForCode('FORBIDDEN'),
        PharmacyLicenseDecisionError.forbidden,
      );
      expect(
        pharmacyLicenseDecisionErrorForCode('INVALID_REASON'),
        PharmacyLicenseDecisionError.invalidReason,
      );
      expect(
        pharmacyLicenseDecisionErrorForCode('INVALID_EXPIRY'),
        PharmacyLicenseDecisionError.invalidExpiry,
      );
      expect(
        pharmacyLicenseDecisionErrorForCode('ALREADY_DECIDED'),
        PharmacyLicenseDecisionError.alreadyDecided,
      );
      expect(
        pharmacyLicenseDecisionErrorForCode('NOT_SUBMITTED'),
        PharmacyLicenseDecisionError.notSubmitted,
      );
      expect(
        pharmacyLicenseDecisionErrorForCode('NOT_APPROVED'),
        PharmacyLicenseDecisionError.notApproved,
      );
      expect(
        pharmacyLicenseDecisionErrorForCode('SOMETHING_ELSE'),
        PharmacyLicenseDecisionError.other,
      );
    });
  });
}
