import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/features/_shared/delivery_proof/delivery_proof_api.dart';
import 'package:delwaqty/features/_shared/delivery_proof/delivery_proof_card.dart';
import 'package:delwaqty/features/_shared/delivery_proof/no_code_delivery_page.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

class FakeProofApi extends DeliveryProofApi {
  FakeProofApi()
    : super(
        client: SupabaseClient(
          'https://example.invalid',
          'fixture',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      );
  int uploads = 0, submits = 0, reads = 0;
  bool failSubmit = true;
  bool? lastAdmin;
  DeliveryProof proof = const DeliveryProof(
    method: 'photo_no_code',
    reason: 'Fixture reason',
    photoPath: 'fixture/fixture/photo.png',
  );
  @override
  Future<String> upload(String rideId, Uint8List bytes) async {
    uploads++;
    return 'fixture/fixture/photo.png';
  }

  @override
  Future<void> completeNoCode({
    required String rideId,
    required String driverId,
    required String path,
    required String reason,
  }) async {
    submits++;
    if (failSubmit) throw const DeliveryProofException('UNKNOWN');
  }

  @override
  Future<DeliveryProof> read(String rideId, {bool admin = false}) async {
    reads++;
    lastAdmin = admin;
    return proof;
  }
}

Widget proofTestApp(
  Widget page,
  FakeProofApi api, {
  String locale = 'en',
  bool dark = false,
  double scale = 1,
}) => ProviderScope(
  overrides: [deliveryProofApiProvider.overrideWithValue(api)],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: Locale(locale),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    theme: dark ? AppTheme.darkTheme() : AppTheme.lightTheme(),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: page,
  ),
);
void main() {
  testWidgets(
    'fallback disabled until camera and reason; failure preserves upload for retry',
    (t) async {
      final api = FakeProofApi();
      await t.pumpWidget(
        proofTestApp(
          NoCodeDeliveryPage(
            rideId: 'ride',
            driverId: 'driver',
            camera: () async => Uint8List.fromList([255, 216, 255, 0]),
          ),
          api,
        ),
      );
      await t.pumpAndSettle();
      expect(
        t.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await t.tap(find.text('Take a delivery photo'));
      await t.pumpAndSettle();
      expect(
        t.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await t.tap(find.text('Customer absent'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Complete with photo'));
      await t.tap(find.text('Complete with photo'));
      await t.pumpAndSettle();
      expect(api.submits, 1);
      expect(api.uploads, 1);
      expect(
        find.textContaining('Your delivery has not been confirmed'),
        findsOneWidget,
      );
      await t.tap(find.text('Complete with photo'));
      await t.pumpAndSettle();
      expect(api.submits, 2);
      expect(api.uploads, 1);
    },
  );
  testWidgets('scoped admin view uses admin read, never asks for challenge', (
    t,
  ) async {
    final api = FakeProofApi();
    await t.pumpWidget(
      proofTestApp(
        const Scaffold(body: DeliveryProofCard(rideId: 'ride', admin: true)),
        api,
      ),
    );
    await t.pumpAndSettle();
    expect(api.lastAdmin, true);
    expect(find.text('Fixture reason'), findsOneWidget);
    expect(find.text('View delivery photo'), findsOneWidget);
  });
  testWidgets('unknown provenance is not presented as verified code', (
    t,
  ) async {
    final api = FakeProofApi()..proof = const DeliveryProof();
    await t.pumpWidget(
      proofTestApp(
        const Scaffold(body: DeliveryProofCard(rideId: 'ride')),
        api,
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('No verified proof recorded'), findsNothing);
    expect(find.byType(Card), findsNothing);
    expect(find.text('Completed with verified code'), findsNothing);
  });
  testWidgets('lost completion response reconciles recorded photo and closes', (
    t,
  ) async {
    final api = FakeProofApi()
      ..proof = const DeliveryProof(
        status: 'completed',
        method: 'photo_no_code',
        photoPath: 'fixture/fixture/photo.png',
      );
    await t.pumpWidget(
      proofTestApp(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => NoCodeDeliveryPage(
                    rideId: 'ride',
                    driverId: 'driver',
                    camera: () async => Uint8List.fromList([255, 216, 255, 0]),
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
        api,
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.text('Take a delivery photo'));
    await t.pumpAndSettle();
    await t.tap(find.text('Customer absent'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Complete with photo'));
    await t.tap(find.text('Complete with photo'));
    await t.pumpAndSettle();
    expect(find.byType(NoCodeDeliveryPage), findsNothing);
    expect(api.reads, 1);
  });
  testWidgets('customer never sees captain free text or admin review label', (
    t,
  ) async {
    final api = FakeProofApi();
    await t.pumpWidget(
      proofTestApp(
        const Scaffold(body: DeliveryProofCard(rideId: 'ride')),
        api,
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Fixture reason'), findsNothing);
    expect(find.text('Delivered with a confirmation photo'), findsOneWidget);
    expect(find.textContaining('Needs review'), findsNothing);
  });
}
