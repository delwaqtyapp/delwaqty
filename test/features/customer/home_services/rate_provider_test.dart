import 'dart:async';

import 'package:delwaqty/features/customer/home_services/data/repositories/service_review_repository_impl.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_booking.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_category.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_review.dart';
import 'package:delwaqty/features/customer/home_services/presentation/pages/my_service_bookings_page.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/home_services/domain/repositories/service_review_repository.dart';
import 'package:delwaqty/features/customer/home_services/presentation/pages/service_reviews_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

ServiceBooking _booking(
  String id,
  BookingStatus status, {
  String providerId = 'prov-1',
}) {
  return ServiceBooking(
    id: id,
    userId: 'u1',
    providerId: providerId,
    providerName: 'Provider $providerId',
    categoryType: ServiceCategoryType.plumbing,
    status: status,
    scheduledDate: DateTime(2026, 12, 1),
    scheduledTime: '10:00',
    createdAt: DateTime(2026, 11, 30),
  );
}

ServiceReview _review(String providerId, double rating) {
  return ServiceReview(
    id: 'r-$providerId',
    categoryType: ServiceCategoryType.plumbing.name,
    providerId: providerId,
    userName: 'Elsayed',
    rating: rating,
  );
}

class _ReviewRepo extends Mock implements ServiceReviewRepository {}

class _Auth extends AuthStateNotifier {
  @override
  AuthState build() => AuthState.authenticated(
    user: User(id: 'u1', email: 'a@b.c', createdAt: DateTime(2026, 1, 1)),
  );
}

Future<void> _pump(
  WidgetTester tester, {
  required List<ServiceBooking> bookings,
  Map<String, ServiceReview> reviews = const {},
  ServiceReviewRepository? repo,
  bool reviewsPending = false,
  bool reviewsFail = false,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        myServiceBookingsProvider.overrideWith((ref) async => bookings),
        myServiceReviewsProvider.overrideWith(
          (ref) => reviewsFail
              ? Future<Map<String, ServiceReview>>.error(Exception('boom'))
              : reviewsPending
              ? Completer<Map<String, ServiceReview>>().future
              : Future.value(reviews),
        ),
        authStateProvider.overrideWith(_Auth.new),
        if (repo != null)
          serviceReviewRepositoryProvider.overrideWithValue(repo),
      ],
      child: const MaterialApp(
        locale: Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MyServiceBookingsPage(),
      ),
    ),
  );
  if (reviewsPending || reviewsFail) {
    // A pending map keeps a spinner alive, so pumpAndSettle would never return.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  } else {
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('a completed booking offers "Rate your provider"', (
    tester,
  ) async {
    await _pump(tester, bookings: [_booking('b1', BookingStatus.completed)]);

    expect(find.text('Rate your provider'), findsOneWidget);
    expect(find.text('Cancel'), findsNothing);
  });

  testWidgets('a booking already rated shows the stars and Edit, not a new '
      'rating prompt', (tester) async {
    await _pump(
      tester,
      bookings: [_booking('b1', BookingStatus.completed)],
      reviews: {
        serviceReviewKey(ServiceCategoryType.plumbing.name, 'prov-1'): _review(
          'prov-1',
          4,
        ),
      },
    );

    expect(find.text('Rate your provider'), findsNothing);
    expect(find.text('Edit'), findsOneWidget);
  });

  testWidgets('only completed bookings prompt: pending ones keep Cancel', (
    tester,
  ) async {
    await _pump(
      tester,
      bookings: [
        _booking('b1', BookingStatus.pending),
        _booking('b2', BookingStatus.confirmed),
      ],
    );

    expect(find.text('Rate your provider'), findsNothing);
    expect(find.text('Cancel'), findsOneWidget);
  });

  testWidgets('the prompt is per provider: a review of one provider does not '
      'mark another booking as rated', (tester) async {
    await _pump(
      tester,
      bookings: [
        _booking('b1', BookingStatus.completed),
        _booking('b2', BookingStatus.completed, providerId: 'prov-2'),
      ],
      reviews: {
        serviceReviewKey(ServiceCategoryType.plumbing.name, 'prov-1'): _review(
          'prov-1',
          4,
        ),
      },
    );

    expect(find.text('Rate your provider'), findsOneWidget);
    expect(find.text('Edit'), findsOneWidget);
  });

  testWidgets('tapping the prompt opens the review sheet for that provider', (
    tester,
  ) async {
    await _pump(tester, bookings: [_booking('b1', BookingStatus.completed)]);

    await tester.tap(find.text('Rate your provider'));
    await tester.pumpAndSettle();

    expect(find.text('Plumbing · Provider prov-1'), findsOneWidget);
    expect(find.text('Submit Review'), findsOneWidget);
  });

  testWidgets('editing an existing 4-star review opens on 4 and submitting '
      'untouched keeps 4', (tester) async {
    final repo = _ReviewRepo();
    when(
      () => repo.submitServiceReview(
        userId: any(named: 'userId'),
        userName: any(named: 'userName'),
        categoryType: any(named: 'categoryType'),
        providerId: any(named: 'providerId'),
        bookingId: any(named: 'bookingId'),
        rating: any(named: 'rating'),
        comment: any(named: 'comment'),
      ),
    ).thenAnswer((_) async {});

    await _pump(
      tester,
      bookings: [_booking('b1', BookingStatus.completed)],
      reviews: {
        serviceReviewKey(ServiceCategoryType.plumbing.name, 'prov-1'): _review(
          'prov-1',
          4,
        ),
      },
      repo: repo,
    );

    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();

    final sheet = find.byType(WriteServiceReviewSheet);
    expect(sheet, findsOneWidget);
    expect(
      find.descendant(of: sheet, matching: find.byIcon(Icons.star_rounded)),
      findsNWidgets(4),
    );
    expect(
      find.descendant(
        of: sheet,
        matching: find.byIcon(Icons.star_border_rounded),
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Submit Review'));
    await tester.pumpAndSettle();

    verify(
      () => repo.submitServiceReview(
        userId: 'u1',
        userName: any(named: 'userName'),
        categoryType: ServiceCategoryType.plumbing.name,
        providerId: 'prov-1',
        bookingId: 'b1',
        rating: 4,
        comment: any(named: 'comment'),
      ),
    ).called(1);
  });

  testWidgets('while the review map is still loading a completed booking '
      'offers no rating control at all', (tester) async {
    await _pump(
      tester,
      bookings: [_booking('b1', BookingStatus.completed)],
      reviewsPending: true,
    );

    expect(find.text('Rate your provider'), findsNothing);
    expect(find.text('Edit'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('a failed review fetch offers a retry instead of a spinner or '
      'a wrong prompt', (tester) async {
    await _pump(
      tester,
      bookings: [_booking('b1', BookingStatus.completed)],
      reviewsFail: true,
    );

    expect(find.text('Rate your provider'), findsNothing);
    expect(find.text('Edit'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
  });
}
