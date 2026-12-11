import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delwaqty/data/repositories/category_repository_impl.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/admin/data/admin_service_category_repository.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_categories_management_page.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_category.dart';
import 'package:delwaqty/features/customer/home/domain/entities/platform_category.dart';
import 'package:delwaqty/features/customer/home/domain/repositories/platform_category_repository.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

class _FakeCategoryRepository implements PlatformCategoryRepository {
  _FakeCategoryRepository(this.categories);

  final List<PlatformCategory> categories;

  @override
  Future<List<PlatformCategory>> getActiveCategories() async => categories;

  @override
  Future<List<PlatformCategory>> getAllCategories() async => categories;

  @override
  Future<PlatformCategory?> getCategoryById(String id) async => null;

  @override
  Future<PlatformCategory> createCategory({
    required String name,
    String? nameAr,
    String? nameEn,
    String? icon,
    int sortOrder = 0,
    bool isActive = true,
  }) async {
    return categories.first;
  }

  @override
  Future<PlatformCategory> updateCategory({
    required String id,
    String? name,
    String? nameAr,
    String? nameEn,
    String? icon,
    int? sortOrder,
    bool? isActive,
    String? imageUrl,
  }) async {
    return categories.first;
  }

  @override
  Future<void> deleteCategory(String id) async {}

  @override
  Future<String?> uploadCategoryImage({
    required String categoryId,
    required Uint8List imageBytes,
    required String fileName,
  }) async {
    return 'https://example.com/cat.png';
  }

  @override
  Future<void> deleteCategoryImage(String imageUrl) async {}
}

class _FakeServiceCategoryRepository
    implements AdminServiceCategoryRepository {
  _FakeServiceCategoryRepository(this.categories);

  final List<ServiceCategory> categories;
  String? toggledId;
  bool? toggledActive;

  @override
  Future<List<ServiceCategory>> getAllServiceCategories() async =>
      categories;

  @override
  Future<void> setServiceCategoryActive({
    required String id,
    required bool isActive,
  }) async {
    toggledId = id;
    toggledActive = isActive;
  }

  @override
  Future<void> uploadServiceCategoryIcon({
    required ServiceCategory category,
    required Uint8List imageBytes,
    required String fileName,
  }) async {}

  @override
  Future<void> removeServiceCategoryIcon(ServiceCategory category) async {}
}

class _RoleAuthNotifier extends AuthStateNotifier {
  _RoleAuthNotifier(this.user);

  final User user;

  @override
  AuthState build() => AuthState.authenticated(user: user);
}

void main() {
  final createdAt = DateTime(2026, 9, 26);
  final category = PlatformCategory(
    id: 'c1',
    name: 'Restaurants',
    nameAr: 'مطاعم',
    nameEn: 'Restaurants',
    imageUrl: 'https://example.com/restaurants.png',
    sortOrder: 1,
    createdAt: createdAt,
  );

  User userWithRole(String role) => User(
    id: 'u1',
    email: 'admin@example.com',
    role: role,
    createdAt: createdAt,
  );

  Future<void> pumpPage(
    WidgetTester tester, {
    required String role,
    required PlatformCategoryRepository repo,
    AdminServiceCategoryRepository? serviceRepo,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          platformCategoryRepositoryProvider.overrideWithValue(repo),
          adminServiceCategoryRepositoryProvider.overrideWithValue(
            serviceRepo ?? _FakeServiceCategoryRepository(const []),
          ),
          authStateProvider.overrideWith(
            () => _RoleAuthNotifier(userWithRole(role)),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('en'),
          home: AdminCategoriesManagementPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('renders category rows for any logged-in admin', (tester) async {
    await pumpPage(
      tester,
      role: 'admin',
      repo: _FakeCategoryRepository([category]),
    );

    expect(find.text('مطاعم'), findsOneWidget);
    expect(find.text('Restaurants'), findsOneWidget);
    expect(find.byIcon(Icons.edit_rounded), findsOneWidget);
  });

  testWidgets('hides image upload/remove controls from non-owner admins', (
    tester,
  ) async {
    await pumpPage(
      tester,
      role: 'admin',
      repo: _FakeCategoryRepository([category]),
    );

    expect(find.byTooltip('Upload image'), findsNothing);
    expect(find.byTooltip('Remove image'), findsNothing);
  });

  testWidgets('shows image upload/remove controls only for the owner', (
    tester,
  ) async {
    await pumpPage(
      tester,
      role: 'owner',
      repo: _FakeCategoryRepository([category]),
    );

    expect(find.byTooltip('Upload image'), findsOneWidget);
    expect(find.byTooltip('Remove image'), findsOneWidget);
    expect(find.byTooltip('Remove image'), findsOneWidget);
  });

  testWidgets('renders home-service section and toggles is_active', (
    tester,
  ) async {
    final serviceRepo = _FakeServiceCategoryRepository([
      ServiceCategory(
        id: 's1',
        nameAr: 'سباكة',
        nameEn: 'Plumbing',
        type: ServiceCategoryType.plumbing,
        iconUrl: 'https://example.com/plumbing.png',
        createdAt: createdAt,
      ),
    ]);
    await pumpPage(
      tester,
      role: 'admin',
      repo: _FakeCategoryRepository([category]),
      serviceRepo: serviceRepo,
    );

    await tester.scrollUntilVisible(find.text('سباكة'), 200);
    await tester.pumpAndSettle();
    expect(find.text('Home service categories'), findsOneWidget);
    expect(find.text('Plumbing'), findsOneWidget);
    // Upload controls stay owner-only in the service section too.
    expect(find.byTooltip('Upload image'), findsNothing);

    await tester.tap(
      find.byKey(const ValueKey('service-category-toggle-s1')),
    );
    await tester.pumpAndSettle();
    expect(serviceRepo.toggledId, 's1');
    expect(serviceRepo.toggledActive, isFalse);
  });

  testWidgets('owner sees service icon upload/remove controls', (
    tester,
  ) async {
    final serviceRepo = _FakeServiceCategoryRepository([
      ServiceCategory(
        id: 's1',
        nameAr: 'سباكة',
        nameEn: 'Plumbing',
        type: ServiceCategoryType.plumbing,
        iconUrl: 'https://example.com/plumbing.png',
        createdAt: createdAt,
      ),
    ]);
    await pumpPage(
      tester,
      role: 'owner',
      repo: _FakeCategoryRepository([category]),
      serviceRepo: serviceRepo,
    );

    await tester.scrollUntilVisible(find.text('سباكة'), 200);
    await tester.pumpAndSettle();
    // One upload/remove pair for the platform category, one for the
    // home-service category.
    expect(find.byTooltip('Upload image'), findsNWidgets(2));
    expect(find.byTooltip('Remove image'), findsNWidgets(2));
  });
}
