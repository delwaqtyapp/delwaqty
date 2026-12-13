import 'package:delwaqty/features/admin/presentation/pages/admin_pharmacy_licenses_page.dart';
import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_pharmacy_license_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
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
        pharmacyLicenseDecisionErrorForCode('VERSION_REQUIRED'),
        PharmacyLicenseDecisionError.versionChanged,
      );
      expect(
        pharmacyLicenseDecisionErrorForCode('VERSION_CHANGED'),
        PharmacyLicenseDecisionError.versionChanged,
      );
      expect(
        pharmacyLicenseDecisionErrorForCode('SOMETHING_ELSE'),
        PharmacyLicenseDecisionError.other,
      );
    });
  });

  group('pharmacyLicenseDecideParams', () {
    final row = <String, dynamic>{
      'merchant_id': 'shop-1',
      'submitted_at': '2026-12-12T10:00:00Z',
      'document_path': 'pharmacy_licenses/shop-1/proof.pdf',
      'document_etag': 'etag-1',
    };

    test('an approval names the reviewed version trio from the row', () {
      final params = pharmacyLicenseDecideParams(
        row: row,
        approve: true,
        expiresAt: '2027-12-12',
      );
      expect(params['p_merchant_id'], 'shop-1');
      expect(params['p_approve'], isTrue);
      expect(params['p_expires_at'], '2027-12-12');
      expect(params['p_expected_submitted_at'], '2026-12-12T10:00:00Z');
      expect(
        params['p_expected_document_path'],
        'pharmacy_licenses/shop-1/proof.pdf',
      );
      expect(params['p_expected_document_etag'], 'etag-1');
    });

    test('a rejection names the same trio, never a bare merchant', () {
      final params = pharmacyLicenseDecideParams(
        row: row,
        approve: false,
        reason: 'blurry proof',
      );
      expect(params['p_approve'], isFalse);
      expect(params['p_reason'], 'blurry proof');
      expect(params['p_expected_submitted_at'], row['submitted_at']);
      expect(params['p_expected_document_path'], row['document_path']);
      expect(params['p_expected_document_etag'], row['document_etag']);
    });
  });

  group('pharmacyLicenseDisplayStatusOf', () {
    final today = DateTime(2026, 12, 12);

    test('a rejection is not "never submitted"', () {
      expect(
        pharmacyLicenseDisplayStatusOf(
          status: 'none',
          approved: false,
          decisionReason: 'blurry proof',
          today: today,
        ),
        PharmacyLicenseDisplayStatus.rejected,
      );
      expect(
        pharmacyLicenseDisplayStatusOf(
          status: 'none',
          approved: false,
          today: today,
        ),
        PharmacyLicenseDisplayStatus.none,
      );
    });

    test('the screen shows the server verdict, not the raw status', () {
      expect(
        pharmacyLicenseDisplayStatusOf(
          status: 'approved',
          approved: true,
          expiresAt: '2027-01-01',
          today: today,
        ),
        PharmacyLicenseDisplayStatus.approved,
      );
      expect(
        pharmacyLicenseDisplayStatusOf(
          status: 'approved',
          approved: false,
          expiresAt: '2026-12-11',
          today: today,
        ),
        PharmacyLicenseDisplayStatus.expired,
      );
      expect(
        pharmacyLicenseDisplayStatusOf(
          status: 'approved',
          approved: false,
          expiresAt: '2026-12-12',
          today: today,
        ),
        PharmacyLicenseDisplayStatus.inactive,
      );
      expect(
        pharmacyLicenseDisplayStatusOf(
          status: 'approved',
          approved: false,
          today: today,
        ),
        PharmacyLicenseDisplayStatus.inactive,
      );
    });

    test('submitted and revoked pass through', () {
      expect(
        pharmacyLicenseDisplayStatusOf(
          status: 'submitted',
          approved: false,
          today: today,
        ),
        PharmacyLicenseDisplayStatus.submitted,
      );
      expect(
        pharmacyLicenseDisplayStatusOf(
          status: 'revoked',
          approved: false,
          decisionReason: 'forged proof',
          today: today,
        ),
        PharmacyLicenseDisplayStatus.revoked,
      );
    });
  });

  group('pharmacyLicenseProofFileCheck', () {
    test('accepts the bucket types at or under the cap', () {
      expect(
        pharmacyLicenseProofFileCheck('proof.pdf', 1024),
        PharmacyLicenseProofFileCheck.ok,
      );
      expect(
        pharmacyLicenseProofFileCheck('proof.JPG', 1024),
        PharmacyLicenseProofFileCheck.ok,
      );
      expect(
        pharmacyLicenseProofFileCheck('proof.png', 1024),
        PharmacyLicenseProofFileCheck.ok,
      );
      expect(
        pharmacyLicenseProofFileCheck('proof.webp', 1024),
        PharmacyLicenseProofFileCheck.ok,
      );
      expect(
        pharmacyLicenseProofFileCheck(
          'proof.pdf',
          pharmacyLicenseProofMaxBytes,
        ),
        PharmacyLicenseProofFileCheck.ok,
      );
    });

    test('refuses a type the bucket refuses, whatever the size', () {
      expect(
        pharmacyLicenseProofFileCheck('proof.exe', 1024),
        PharmacyLicenseProofFileCheck.badType,
      );
      expect(
        pharmacyLicenseProofFileCheck('proof', 1024),
        PharmacyLicenseProofFileCheck.badType,
      );
      expect(
        pharmacyLicenseProofFileCheck(
          'proof.exe',
          pharmacyLicenseProofMaxBytes + 1,
        ),
        PharmacyLicenseProofFileCheck.badType,
      );
    });

    test('refuses a proof over the bucket cap', () {
      expect(
        pharmacyLicenseProofFileCheck(
          'proof.pdf',
          pharmacyLicenseProofMaxBytes + 1,
        ),
        PharmacyLicenseProofFileCheck.tooBig,
      );
    });
  });

  group('showPharmacyLicenseSubmitConfirmation', () {
    Future<void> pumpOpener(WidgetTester tester, void Function(bool) done) {
      return tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                final go = await showPharmacyLicenseSubmitConfirmation(
                  context,
                  licenseNumber: 'LIC-99',
                  fileName: 'proof.pdf',
                );
                done(go);
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
    }

    testWidgets('names the number and the file before anything is sent', (
      tester,
    ) async {
      bool? result;
      await pumpOpener(tester, (go) => result = go);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.textContaining('LIC-99'), findsOneWidget);
      expect(find.textContaining('proof.pdf'), findsOneWidget);
      await tester.tap(find.text('Submit for review'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
    });

    testWidgets('cancel sends nothing', (tester) async {
      bool? result;
      await pumpOpener(tester, (go) => result = go);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(result, isFalse);
    });
  });
}
