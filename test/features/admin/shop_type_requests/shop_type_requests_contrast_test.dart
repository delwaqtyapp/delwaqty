import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/domain/entities/platform_intelligence.dart';
import 'package:delwaqty/features/admin/presentation/pages/admin_shop_type_requests_page.dart';
import 'package:delwaqty/features/admin/presentation/providers/shop_type_requests_providers.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_finance_sections.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_kpi_card.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_states.dart';
import 'package:delwaqty/features/admin/shop_type_requests/domain/shop_type_request.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

import 'shop_type_requests_fakes.dart';

/// WCAG contrast, computed from the colours the widgets actually
/// render with (read back from the pumped tree, both themes).
/// Normal text must measure at least 4.5:1 against the background
/// it sits on. These fail on the pre-fix head: the pending chip
/// measured 2.01:1 in light, the type chip 2.74:1 in dark, the KPI
/// value 1.05:1 in dark, the shared state text 3.54:1 in dark.
double _ratio(Color foreground, Color background) {
  final l1 = foreground.computeLuminance();
  final l2 = background.computeLuminance();
  return (math.max(l1, l2) + 0.05) / (math.min(l1, l2) + 0.05);
}

void _expectAa(Color foreground, Color background, String what) {
  expect(
    _ratio(foreground, background),
    greaterThanOrEqualTo(4.5),
    reason:
        '$what measures '
        '${_ratio(foreground, background).toStringAsFixed(2)}:1, '
        'below WCAG AA 4.5:1 for normal text',
  );
}

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  required bool dark,
}) async {
  tester.view.physicalSize = const Size(1200, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: dark
          ? AppTheme.darkTheme(fontFamily: 'Cairo')
          : AppTheme.lightTheme(fontFamily: 'Cairo'),
      home: Scaffold(body: child),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

Color _textColor(WidgetTester tester, String text) {
  final widget = tester.widget<Text>(find.text(text));
  return widget.style!.color!;
}

void main() {
  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';

    testWidgets('AdminKpiCard ink passes AA on the card ($mode)', (
      tester,
    ) async {
      await _pump(
        tester,
        const AdminKpiCard(
          value: '42',
          label: 'Orders',
          icon: Icons.shopping_bag_rounded,
          delta: '+3',
        ),
        dark: dark,
      );
      final theme = Theme.of(tester.element(find.byType(AdminKpiCard)));
      final surface = theme.colorScheme.surface;
      _expectAa(_textColor(tester, '42'), surface, 'KPI value ($mode)');
      _expectAa(_textColor(tester, 'Orders'), surface, 'KPI label ($mode)');
      if (!dark) {
        // Light keeps the exact hex it always rendered.
        expect(_textColor(tester, '42'), const Color(0xFF1A1035));
        expect(_textColor(tester, 'Orders'), const Color(0xFF6B7280));
      }
    });

    testWidgets('AdminInfoRow ink passes AA on the card ($mode)', (
      tester,
    ) async {
      await _pump(
        tester,
        const ProviderScope(
          child: AdminInfoRow(label: 'Region', value: 'Cairo'),
        ),
        dark: dark,
      );
      final theme = Theme.of(tester.element(find.byType(AdminInfoRow)));
      final surface = theme.colorScheme.surface;
      _expectAa(_textColor(tester, 'Cairo'), surface, 'info value ($mode)');
      _expectAa(_textColor(tester, 'Region'), surface, 'info label ($mode)');
    });

    testWidgets('finance card ink passes AA on the card ($mode)', (
      tester,
    ) async {
      await _pump(
        tester,
        Column(
          children: [
            FinanceKpiGrid(
              items: const [
                FinanceKpi(
                  'GMV',
                  '1,000',
                  Icons.payments_rounded,
                  AppColors.brandPurple,
                ),
              ],
            ),
            const FinanceRulesCard(
              summary: CommissionSummary(
                totalCommission: 100,
                pendingCommission: 40,
                fulfilledCommission: 60,
              ),
            ),
          ],
        ),
        dark: dark,
      );
      final theme = Theme.of(tester.element(find.byType(FinanceKpiGrid)));
      final surface = theme.colorScheme.surface;
      _expectAa(
        _textColor(tester, '1,000'),
        surface,
        'finance KPI value ($mode)',
      );
      _expectAa(
        _textColor(tester, 'GMV'),
        surface,
        'finance KPI label ($mode)',
      );
      // The three commission stats render through financeMoney.
      final l10n = AppLocalizations.of(
        tester.element(find.byType(FinanceRulesCard)),
      );
      _expectAa(
        _textColor(tester, financeMoney(l10n, 100)),
        surface,
        'finance total stat ($mode)',
      );
      _expectAa(
        _textColor(tester, financeMoney(l10n, 40)),
        surface,
        'finance pending stat ($mode)',
      );
      _expectAa(
        _textColor(tester, financeMoney(l10n, 60)),
        surface,
        'finance realized stat ($mode)',
      );
      _expectAa(
        _textColor(tester, l10n.total),
        surface,
        'finance stat label ($mode)',
      );
    });

    testWidgets('shared state text passes AA ($mode)', (tester) async {
      await _pump(
        tester,
        const AdminEmptyState(message: 'Nothing here'),
        dark: dark,
      );
      final theme = Theme.of(tester.element(find.byType(AdminEmptyState)));
      _expectAa(
        _textColor(tester, 'Nothing here'),
        theme.colorScheme.surface,
        'empty-state text ($mode)',
      );
      if (!dark) {
        expect(_textColor(tester, 'Nothing here'), const Color(0xFF6B7280));
      }
    });

    testWidgets('progress spinner passes AA ($mode)', (tester) async {
      await _pump(tester, const AdminLoadingState(), dark: dark);
      final theme = Theme.of(tester.element(find.byType(AdminLoadingState)));
      final colorScheme = theme.colorScheme;
      // The spinner arc is a glyph stroke, not a fill: the theme
      // must paint it primaryForeground (#1764), not the fill
      // violet, which measured 3.01:1 on the dark surface and
      // 2.20:1 on a disabled button container.
      final spinnerColor = theme.progressIndicatorTheme.color!;
      expect(spinnerColor, colorScheme.primaryForeground);
      _expectAa(
        spinnerColor,
        colorScheme.surface,
        'spinner on surface ($mode)',
      );
      // The dialog busy spinners sit on the disabled FilledButton
      // container: onSurface at 12% over the surface.
      final disabledContainer = Color.alphaBlend(
        colorScheme.onSurface.withValues(alpha: 0.12),
        colorScheme.surface,
      );
      _expectAa(
        spinnerColor,
        disabledContainer,
        'spinner on disabled button container ($mode)',
      );
      if (!dark) {
        // Light is unchanged: primaryForeground is primary there.
        expect(spinnerColor, colorScheme.primary);
      }
      // Fixed-light surfaces pin their loading spinners to
      // brandPurple locally (pending-verification scaffold
      // 0xFFF8F6FF; region-scope white cards): the theme
      // foreground violet measures 1.72:1 / 1.85:1 there in
      // dark, below the 3:1 non-text floor.
      _expectAa(
        AppColors.brandPurple,
        const Color(0xFFF8F6FF),
        'fixed-light spinner on pending scaffold ($mode)',
      );
      _expectAa(
        AppColors.brandPurple,
        Colors.white,
        'fixed-light spinner on region card ($mode)',
      );
    });

    testWidgets('queue chips pass AA on their tints ($mode)', (tester) async {
      final unknown = ShopTypeRequest(
        id: 'req-unknown',
        merchantId: 'merchant-9',
        merchantName: 'Odd Shop',
        merchantType: 'general',
        requestedName: 'Odd activity',
        status: ShopTypeRequestStatus.unknown,
        statusRaw: 'escalated',
        createdAt: DateTime.utc(2026, 12, 14, 10, 30),
      );
      final fake = FakeShopTypeRequestsRepository(
        pages: {
          'pending:0': [pendingRequest(), unknown],
          'approved:0': [approvedRequest()],
        },
      );
      await _pump(
        tester,
        ProviderScope(
          overrides: [
            shopTypeRequestsRepositoryProvider.overrideWithValue(fake),
          ],
          child: const AdminShopTypeRequestsPage(),
        ),
        dark: dark,
      );
      final theme = Theme.of(
        tester.element(find.byType(AdminShopTypeRequestsPage)),
      );
      final surface = theme.colorScheme.surface;

      void chipAa(String label, String what) {
        final chip = tester.widget<AdminStatusChip>(
          find.ancestor(
            of: find.text(label),
            matching: find.byType(AdminStatusChip),
          ),
        );
        // The chip background is its own colour at 12% over the card.
        final background = Color.alphaBlend(
          chip.color.withValues(alpha: 0.12),
          surface,
        );
        _expectAa(chip.color, background, what);
      }

      final l10n = AppLocalizations.of(
        tester.element(find.byType(AdminShopTypeRequestsPage)),
      );
      chipAa(l10n.pending, 'pending status chip ($mode)');
      chipAa('escalated', 'unknown status chip ($mode)');
      chipAa(l10n.typeOther, 'current-type chip ($mode)');

      // Approved bucket: switch tabs and check its chip too.
      await tester.tap(find.text(l10n.approved));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      chipAa(l10n.approved, 'approved status chip ($mode)');
    });
  }

  testWidgets('approve-dialog selected icons pass AA in dark', (tester) async {
    final fake = FakeShopTypeRequestsRepository(
      pages: {
        'pending:0': [pendingRequest()],
      },
    );
    await _pump(
      tester,
      ProviderScope(
        overrides: [shopTypeRequestsRepositoryProvider.overrideWithValue(fake)],
        child: const AdminShopTypeRequestsPage(),
      ),
      dark: true,
    );
    await tester.tap(find.byKey(const Key('shopTypeApprove-req-1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.byKey(const Key('shopTypeOption-grocery')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    final theme = Theme.of(tester.element(find.byType(AlertDialog)));
    // The selected tile's title takes ListTile.selectedColor.
    final tile = tester.widget<ListTile>(
      find.byKey(const Key('shopTypeOption-grocery')),
    );
    _expectAa(
      tile.selectedColor!,
      theme.colorScheme.primaryContainer,
      'dialog selected title (dark)',
    );
    final check = tester.widget<Icon>(find.byIcon(Icons.check_circle_rounded));
    // The selected tile paints primaryContainer behind the glyph.
    _expectAa(
      check.color!,
      theme.colorScheme.primaryContainer,
      'dialog selected check icon (dark)',
    );
    _expectAa(
      check.color!,
      theme.colorScheme.surface,
      'dialog selected check icon on surface (dark)',
    );
  });
}
