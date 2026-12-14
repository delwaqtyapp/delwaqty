import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/features/provider/merchant/data/merchant_payouts_api.dart';
import 'package:delwaqty/l10n/app_localizations_ar.dart';
import 'package:delwaqty/l10n/app_localizations_en.dart';
import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_payouts_page.dart';

void main() {
  group('parsePayoutAmount', () {
    test('accepts positive amounts with up to two decimals', () {
      expect(parsePayoutAmount('100'), 100);
      expect(parsePayoutAmount(' 12.5 '), 12.5);
      expect(parsePayoutAmount('12,25'), 12.25);
    });
    test('rejects zero, negative, junk and sub-cent amounts', () {
      for (final s in ['', '0', '-5', 'abc', '1.234', 'NaN', 'Infinity']) {
        expect(parsePayoutAmount(s), isNull, reason: s);
      }
    });
    test('reads a thousands separator as thousands, not a decimal point', () {
      expect(parsePayoutAmount('1,000'), 1000);
      expect(parsePayoutAmount('2,500'), 2500);
      expect(parsePayoutAmount('10,000'), 10000);
      expect(parsePayoutAmount('1,200'), 1200);
      expect(parsePayoutAmount('1,000,000'), 1000000);
      expect(parsePayoutAmount('1,000.50'), 1000.50);
      expect(parsePayoutAmount('1.000,50'), 1000.50);
    });
    test('reads Arabic-Indic digits and Arabic separators', () {
      expect(parsePayoutAmount('١٠٠٠'), 1000);
      expect(parsePayoutAmount('١٬٠٠٠'), 1000);
      expect(parsePayoutAmount('١٢٫٢٥'), 12.25);
      expect(parsePayoutAmount('١٬٢٠٠٫٥٠'), 1200.50);
    });
    test('rejects ambiguous separator shapes instead of collapsing them', () {
      for (final s in ['12,345', '1,234', '12,34,56', '1 000', '12,', '0,00']) {
        expect(parsePayoutAmount(s), isNull, reason: s);
      }
    });
  });

  group('unwrapPayoutResult', () {
    test('returns the map when ok', () {
      expect(unwrapPayoutResult({'ok': true, 'id': 'x'})['id'], 'x');
    });
    test('throws the server code when refused', () {
      expect(
        () => unwrapPayoutResult({'ok': false, 'code': 'PENDING_EXISTS'}),
        throwsA(
          isA<PayoutException>().having(
            (e) => e.code,
            'code',
            'PENDING_EXISTS',
          ),
        ),
      );
    });
  });

  test('ledger parsing matches the server balance rule', () {
    final l = MerchantLedger.fromResult({
      'ok': true,
      'balance': 300,
      'entries': [
        {
          'entry_type': 'debit',
          'amount': 200,
          'created_at': '2026-11-27T10:00:00Z',
          'description': 'Payout request x',
        },
        {
          'entry_type': 'credit',
          'amount': 500,
          'created_at': '2026-11-26T10:00:00Z',
        },
      ],
    });
    expect(l.balance, 300);
    expect(l.entries.first.isCredit, isFalse);
    expect(l.entries.last.isCredit, isTrue);
    expect(l.entries.last.description, isNull);
  });

  test('payoutErrorKey exposes the server code', () {
    expect(
      payoutErrorKey(PayoutException('AMBIGUOUS_MERCHANT')),
      'AMBIGUOUS_MERCHANT',
    );
    expect(payoutErrorKey(Exception('x')), '');
  });

  group('payoutErrorText FORBIDDEN', () {
    final forbidden = PayoutException('FORBIDDEN');
    test('EN and AR give a neutral missing-permission message', () {
      final en = AppLocalizationsEn();
      final ar = AppLocalizationsAr();
      expect(payoutErrorText(en, forbidden), en.payoutErrorForbidden);
      expect(payoutErrorText(ar, forbidden), ar.payoutErrorForbidden);
      expect(en.payoutErrorForbidden, contains('permission'));
      expect(ar.payoutErrorForbidden, contains('صلاحية'));
      expect(payoutErrorText(en, forbidden), isNot(en.payoutErrorGeneric));
      expect(payoutErrorText(ar, forbidden), isNot(ar.payoutErrorGeneric));
    });
    test('other codes keep their messages', () {
      final en = AppLocalizationsEn();
      expect(
        payoutErrorText(en, PayoutException('PENDING_EXISTS')),
        en.payoutErrorPending,
      );
      expect(payoutErrorText(en, Exception('x')), en.payoutErrorGeneric);
    });
  });

  group('payoutErrorText 1023 caps', () {
    test('the request cap message carries the limit the server sent', () {
      final en = AppLocalizationsEn();
      final ar = AppLocalizationsAr();
      final refused = PayoutException('OVER_REQUEST_LIMIT', limit: 5000);
      final enText = payoutErrorText(en, refused);
      final arText = payoutErrorText(ar, refused);
      expect(enText, contains('5000'));
      expect(arText, contains('5000'));
      expect(enText, isNot(en.payoutErrorGeneric));
      expect(arText, isNot(ar.payoutErrorGeneric));
    });

    test('the daily cap message carries the limit and what is left', () {
      final en = AppLocalizationsEn();
      final refused = PayoutException(
        'OVER_DAILY_LIMIT',
        limit: 10000,
        used: 10000,
        remaining: 0,
      );
      final text = payoutErrorText(en, refused);
      expect(text, contains('10000'));
      expect(text, isNot(en.payoutErrorGeneric));
    });
  });
}
