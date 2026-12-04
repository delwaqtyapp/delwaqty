import 'package:delwaqty/data/datasources/remote/supabase_product_images_data_source.dart';
import 'package:delwaqty/features/provider/merchant/domain/repositories/merchant_dashboard_repository.dart';
import 'package:delwaqty/features/provider/merchant/merchant_module.dart';
import 'package:delwaqty/features/provider/merchant/presentation/pages/merchant_product_form_page.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeMerchantRepo extends Fake implements MerchantDashboardRepository {
  var updateCalls = 0;
  var createCalls = 0;
  var deleteCalls = 0;

  @override
  Future<List<Map<String, dynamic>>> getMerchantProducts(
    String merchantId,
  ) async => [
    {
      'id': 'p1',
      'name': 'Old product',
      'description': 'desc',
      'price': 10,
      'barcode': '',
      'category': 'food',
      'image_url': 'https://x.test/photo.jpg',
      'is_available': true,
    },
  ];

  @override
  Future<void> createProduct(
    String merchantId,
    Map<String, dynamic> product,
  ) async {
    createCalls++;
  }

  @override
  Future<void> updateProduct(
    String productId,
    Map<String, dynamic> product,
  ) async {
    updateCalls++;
  }

  @override
  Future<void> deleteProduct(String productId) async {
    deleteCalls++;
  }
}

class _FailingImages extends Fake implements SupabaseProductImagesDataSource {
  var setImagesCalls = 0;

  @override
  Future<List<String>> fetchMine(String productId) async =>
      ['https://x.test/photo.jpg'];

  @override
  Future<void> setImages(String productId, List<String> urls) async {
    setImagesCalls++;
    throw Exception('boom');
  }
}

void main() {
  testWidgets('V1-211: a failed gallery write shows its own error and stays', (
    tester,
  ) async {
    final repo = _FakeMerchantRepo();
    final images = _FailingImages();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          providerMerchantIdProvider.overrideWith((ref) async => 'm1'),
          merchantDashboardRepositoryProvider.overrideWithValue(repo),
          supabaseProductImagesDataSourceProvider.overrideWithValue(images),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: MerchantProductFormPage(productId: 'p1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The existing product loaded (name prefilled).
    expect(find.text('Old product'), findsOneWidget);

    // The save button sits below the 600px test viewport: scroll it into
    // view first or the tap misses and nothing saves.
    await tester.ensureVisible(find.byType(FilledButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();

    // The product data saved, the gallery write failed: the merchant sees
    // the gallery error (not the generic one), stays on the form for a
    // retry, and the edit path never deletes the product.
    expect(repo.updateCalls, 1);
    expect(images.setImagesCalls, 1);
    expect(repo.deleteCalls, 0);
    expect(
      find.text("We couldn't save the product's photos. Please save again."),
      findsOneWidget,
    );
    expect(find.text('Something went wrong. Please try again.'), findsNothing);
    expect(find.byType(MerchantProductFormPage), findsOneWidget);
  });
}
