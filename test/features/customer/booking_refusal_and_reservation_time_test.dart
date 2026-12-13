import 'dart:convert';
import 'dart:ui';

import 'package:delwaqty/core/errors/booking_refusal.dart';
import 'package:delwaqty/core/errors/booking_refusal_text.dart';
import 'package:delwaqty/features/customer/home_services/data/repositories/service_booking_repository_impl.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_category.dart';
import 'package:delwaqty/features/customer/home_services/presentation/pages/service_booking_page.dart';
import 'package:delwaqty/features/customer/restaurant/data/datasources/remote/supabase_reservation_data_source.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart' show TimeOfDay;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

SupabaseClient _client(
  Future<http.Response> Function(http.Request request) handler,
) {
  return SupabaseClient(
    'https://example.invalid',
    'test-key',
    authOptions: const AuthClientOptions(
      autoRefreshToken: false,
      authFlowType: AuthFlowType.implicit,
    ),
    httpClient: MockClient(handler),
  );
}

http.Response _json(Object body, http.Request request) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json'},
  request: request,
);

void main() {
  group('reservation instants', () {
    test('a picked local slot is sent as an explicit UTC instant', () {
      final slot = DateTime(2026, 12, 14, 19, 30);
      final sent = reservationInstantParam(slot);

      expect(sent.endsWith('Z'), isTrue, reason: sent);
      expect(DateTime.parse(sent).isAtSameMomentAs(slot), isTrue);
    });

    test('a stored instant is read back as local wall-clock time', () {
      final slot = DateTime(2026, 12, 14, 19, 30);
      final stored = slot.toUtc().toIso8601String().replaceAll('Z', '+00:00');
      final read = parseReservationInstant(stored);

      expect(read.isUtc, isFalse);
      expect(read.hour, 19);
      expect(read.minute, 30);
    });

    test(
      'the day window and booked slots use the same instants the server stores',
      () async {
        final day = DateTime.now().add(const Duration(days: 2));
        final booked = DateTime(day.year, day.month, day.day, 20);
        Uri? seen;
        final ds = SupabaseReservationDataSource(
          _client((request) async {
            seen = request.url;
            return _json([
              {'reservation_time': booked.toUtc().toIso8601String()},
            ], request);
          }),
        );

        final slots = await ds.getAvailableSlots(
          merchantId: 'm1',
          date: day,
          partySize: 2,
        );

        final params = seen!.queryParametersAll['reservation_time']!;
        expect(params, hasLength(2));
        for (final p in params) {
          expect(p.endsWith('Z'), isTrue, reason: p);
        }
        final at = {
          for (final s in slots) '${s.time.hour}:${s.time.minute}': s,
        };
        expect(at['20:0']!.isAvailable, isFalse);
        expect(at['19:0']!.isAvailable, isFalse);
        expect(at['21:30']!.isAvailable, isTrue);
        expect(at['18:0']!.isAvailable, isTrue);
      },
    );

    test('slots earlier than now are not offered', () async {
      final now = DateTime(2026, 12, 13, 15, 10);
      final ds = SupabaseReservationDataSource(
        _client((request) async => _json(<Object>[], request)),
        clock: () => now,
      );

      final slots = await ds.getAvailableSlots(
        merchantId: 'm1',
        date: DateTime(2026, 12, 13),
        partySize: 2,
      );

      final open = slots.where((s) => s.isAvailable).map((s) => s.time);
      expect(open.first, DateTime(2026, 12, 13, 15, 30));
      expect(slots.where((s) => !s.isAvailable), hasLength(11));
    });
  });

  group('service booking refusal', () {
    test(
      'the server refusal code reaches the caller as a BookingRefusal',
      () async {
        Map<String, dynamic>? body;
        final repo = ServiceBookingRepositoryImpl(
          _client((request) async {
            body = jsonDecode(request.body) as Map<String, dynamic>;
            return _json({'ok': false, 'code': 'SLOT_TAKEN'}, request);
          }),
        );

        await expectLater(
          repo.createBooking(
            userId: 'u1',
            providerId: 'p1',
            providerName: 'P',
            categoryType: ServiceCategoryType.values.first,
            scheduledDate: DateTime(2026, 12, 20),
            scheduledTime: '10:00',
            address: 'A',
          ),
          throwsA(
            isA<BookingRefusal>().having((e) => e.code, 'code', 'SLOT_TAKEN'),
          ),
        );
        expect(body!['p_scheduled_date'], '2026-12-20');
      },
    );

    test('a slot is in the future only when its local time is after now', () {
      final now = DateTime(2026, 12, 13, 15, 0);
      final today = DateTime(2026, 12, 13);

      expect(
        isServiceSlotInFuture(
          today,
          const TimeOfDay(hour: 14, minute: 59),
          now,
        ),
        isFalse,
      );
      expect(
        isServiceSlotInFuture(today, const TimeOfDay(hour: 15, minute: 0), now),
        isFalse,
      );
      expect(
        isServiceSlotInFuture(today, const TimeOfDay(hour: 15, minute: 1), now),
        isTrue,
      );
      expect(
        isServiceSlotInFuture(
          DateTime(2026, 12, 14),
          const TimeOfDay(hour: 8, minute: 0),
          now,
        ),
        isTrue,
      );
    });
  });

  group('bookingRefusalText', () {
    for (final locale in const [Locale('ar'), Locale('en')]) {
      test('every refusal the two RPCs can return a person can act on '
          'has its own sentence (${locale.languageCode})', () {
        final l10n = lookupAppLocalizations(locale);
        const fallback = 'FALLBACK';
        String text(String code) =>
            bookingRefusalText(BookingRefusal(code), l10n, fallback: fallback);

        expect(text('PAST_SLOT'), l10n.bookingSlotPassed);
        expect(text('SLOT_TAKEN'), l10n.bookingSlotTaken);
        expect(text('PROVIDER_UNAVAILABLE'), l10n.bookingProviderUnavailable);
        expect(text('PROVIDER_NOT_FOUND'), l10n.bookingProviderUnavailable);
        expect(text('RESERVATIONS_DISABLED'), l10n.reservationsUnavailable);
        expect(text('MERCHANT_NOT_FOUND'), l10n.reservationsUnavailable);
        expect(text('INVALID_INPUT'), fallback);
        expect(
          bookingRefusalText(StateError('x'), l10n, fallback: fallback),
          fallback,
        );

        final sentences = {
          l10n.bookingSlotPassed,
          l10n.bookingSlotTaken,
          l10n.bookingProviderUnavailable,
          l10n.reservationsUnavailable,
        };
        expect(sentences, hasLength(4));
        expect(sentences, isNot(contains(l10n.bookingErrorRetry)));
      });
    }
  });
}
