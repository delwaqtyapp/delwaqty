import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/errors/exceptions.dart';
import 'package:delwaqty/features/customer/commerce/presentation/widgets/merchant_review_section.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

PostgrestException pg(String code) => PostgrestException(
  message: 'new row violates row-level security policy for table "reviews"',
  code: code,
  details: 'Forbidden',
  hint: null,
);

void main() {
  group('isReviewNotEligibleError', () {
    test('matches a raw PostgREST 42501', () {
      expect(isReviewNotEligibleError(pg('42501')), isTrue);
    });

    test('matches a 42501 wrapped in ServerException', () {
      final wrapped = ServerException(message: pg('42501').toString());
      expect(isReviewNotEligibleError(wrapped), isTrue);
    });

    test('does not match other failures', () {
      expect(isReviewNotEligibleError(pg('23505')), isFalse);
      expect(
        isReviewNotEligibleError(
          const ServerException(message: 'code: 23505 duplicate'),
        ),
        isFalse,
      );
      expect(isReviewNotEligibleError(Exception('boom')), isFalse);
      expect(isReviewNotEligibleError(null), isFalse);
    });
  });

  group('isDuplicateReviewError', () {
    test('matches a raw PostgREST 23505', () {
      expect(isDuplicateReviewError(pg('23505')), isTrue);
    });

    test('matches a 23505 wrapped in ServerException', () {
      final wrapped = ServerException(message: pg('23505').toString());
      expect(isDuplicateReviewError(wrapped), isTrue);
    });

    test('ignores a 23505 from outside the review flows', () {
      const unrelated = ServerException(
        message:
            'PostgrestException(message: duplicate key value violates unique '
            'constraint "orders_number_key", code: 23505, details: ..., hint: null)',
      );
      expect(isDuplicateReviewError(unrelated), isFalse);
    });

    test('does not match a 42501 eligibility failure', () {
      expect(isDuplicateReviewError(pg('42501')), isFalse);
      expect(
        isDuplicateReviewError(
          ServerException(message: pg('42501').toString()),
        ),
        isFalse,
      );
    });
  });
}
