import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_elevation.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/_shared/regions/domain/entities/region.dart';
import 'package:delwaqty/features/_shared/regions/presentation/providers/region_providers.dart';
import 'package:delwaqty/features/_shared/regions/presentation/widgets/region_picker_sheet.dart';
import 'package:delwaqty/features/admin/financial/presentation/providers/admin_financial_providers.dart';
import 'package:delwaqty/features/admin/presentation/providers/platform_intelligence_providers.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/app_empty_state.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AdminReceivingWalletsPage extends ConsumerStatefulWidget {
  const AdminReceivingWalletsPage({super.key});

  @override
  ConsumerState<AdminReceivingWalletsPage> createState() =>
      _AdminReceivingWalletsPageState();
}

class _AdminReceivingWalletsPageState
    extends ConsumerState<AdminReceivingWalletsPage> {
  Future<void> _showPlatformSheet() async {
    final draft = await PlatformReceivingAccountSheet.show(context);
    if (!mounted || draft == null) return;
    try {
      await ref
          .read(adminFinancialRepositoryProvider)
          .ownerCreateReceivingAccount(
            methodType: draft.methodType,
            displayName: draft.displayName,
            accountName: draft.accountName,
            accountNumber: draft.accountNumber,
            walletNumber: draft.walletNumber,
            instructions: draft.instructions,
          );
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).receivingAccountAdded),
          ),
        );
      }
      ref.invalidate(adminReceivingAccountsProvider);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(appErrorText(context, e))),
        );
      }
    }
  }

  Future<void> _showWalletSheet() async {
    Region? initialRegion;
    List<Region>? roots;
    Set<String>? allowedIds;
    try {
      final scope = await ref.read(adminRegionScopeProvider.future);
      if (!scope.unrestricted) {
        roots = await ref.read(adminScopeRootsProvider.future);
        allowedIds = scope.regionIds;
        if (roots?.length == 1) initialRegion = roots?.first;
      }
    } catch (_) {
      roots = const [];
      allowedIds = const {};
    }
    if (!mounted) return;
    final draft = await RegionalReceivingWalletSheet.show(
      context,
      initialRegion: initialRegion,
      roots: roots,
      allowedIds: allowedIds,
    );
    if (!mounted || draft == null) return;
    try {
      await ref
          .read(adminFinancialRepositoryProvider)
          .createAdminReceivingWallet(
            regionId: draft.regionId,
            methodType: draft.methodType,
            walletNumber: draft.walletNumber,
            accountName: draft.accountName,
            provider: draft.provider,
          );
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).receivingWalletAdded),
          ),
        );
      }
      ref.invalidate(adminReceivingWalletsProvider);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(appErrorText(context, e))),
        );
      }
    }
  }

  Future<void> _togglePlatform(String id, bool active) async {
    try {
      await ref
          .read(adminFinancialRepositoryProvider)
          .ownerUpdateReceivingAccount(id: id, isActive: !active);
      ref.invalidate(adminReceivingAccountsProvider);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(content: Text(appErrorText(context, e))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isOwner = ref.watch(adminIsOwnerProvider).value ?? false;
    final accountsAsync = ref.watch(adminReceivingAccountsProvider);
    final walletsAsync = ref.watch(adminReceivingWalletsProvider);

    return Scaffold(
      appBar: AppBar(
        // Explicit title style: the theme's appBarTheme.titleTextStyle is a
        // bare AppTextStyles token (no fontFamily), so the Arabic title
        // would render tofu. Same size/weight/color as the theme entry,
        // plus Cairo. Theme file itself untouched.
        titleTextStyle: AppTextStyles.titleLarge.copyWith(
          color: Theme.of(context).colorScheme.onSurface,
          fontWeight: FontWeight.w800,
          fontFamily: AppFontFamily.cairo,
        ),
        title: Text(l10n.receivingAccounts),
        actions: [
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              ref.invalidate(adminReceivingAccountsProvider);
              ref.invalidate(adminReceivingWalletsProvider);
              ref.invalidate(adminRegionScopeProvider);
              ref.invalidate(adminScopeRootsProvider);
            },
          ),
        ],
      ),
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isOwner)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 280),
              child: FittedBox(
                child: FloatingActionButton.extended(
                  heroTag: 'platform',
                  onPressed: _showPlatformSheet,
                  icon: const Icon(Icons.business_rounded),
                  label: Text(l10n.addPlatformReceivingAccount),
                ),
              ),
            ),
          if (isOwner) const SizedBox(height: 10),
          FloatingActionButton.extended(
            heroTag: 'wallet',
            onPressed: _showWalletSheet,
            icon: const Icon(Icons.add),
            label: Text(l10n.wallet),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Text(
            l10n.platformReceivingAccounts,
            style: AppTextStyles.titleMedium.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          accountsAsync.when(
            loading: () => const Center(child: AppLoaderCircular()),
            error: (e, _) => AppEmptyState(
              art: GenieKind.error,
              icon: Icons.error_outline_rounded,
              title: l10n.error,
              message: appErrorText(context, e),
            ),
            data: (accounts) {
              if (accounts.isEmpty) {
                return AppEmptyState(
                  art: GenieKind.emptyWallet,
                  icon: Icons.account_balance_rounded,
                  title: l10n.addPlatformReceivingAccount,
                  message: l10n.receivingAccountsEmptyHint,
                  actionLabel: isOwner ? l10n.addLabel : null,
                  onAction: isOwner ? _showPlatformSheet : null,
                );
              }
              return Column(
                children: [
                  for (final a in accounts)
                    GlassCard(
                      borderRadius: AppSpacing.radiusCard,
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  a.displayName,
                                  style: AppTextStyles.titleSmall.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  '${_methodLabel(a.methodType, l10n)} • ${a.accountName ?? a.walletNumber ?? '-'}',
                                  style: AppTextStyles.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          if (isOwner)
                            Switch(
                              value: a.isActive,
                              onChanged: (_) =>
                                  _togglePlatform(a.id, a.isActive),
                            ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          Text(
            l10n.regionalReceivingWallets,
            style: AppTextStyles.titleMedium.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          walletsAsync.when(
            loading: () => const Center(child: AppLoaderCircular()),
            error: (e, _) => AppEmptyState(
              art: GenieKind.error,
              icon: Icons.error_outline_rounded,
              title: l10n.error,
              message: appErrorText(context, e),
            ),
            data: (wallets) {
              if (wallets.isEmpty) {
                return AppEmptyState(
                  art: GenieKind.emptyWallet,
                  icon: Icons.wallet_rounded,
                  title: l10n.addReceivingWallet,
                  message: l10n.receivingWalletsEmptyHint,
                  actionLabel: l10n.addLabel,
                  onAction: _showWalletSheet,
                );
              }
              return Column(
                children: [
                  for (final w in wallets)
                    GlassCard(
                      borderRadius: AppSpacing.radiusCard,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${_methodLabel(w['method_type'] as String? ?? '', l10n)} • ${w['provider'] ?? ''}',
                            style: AppTextStyles.titleSmall.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          _RegionName(
                            regionId: w['region_id'] as String? ?? '',
                          ),
                          if (w['wallet_number'] != null)
                            Text(
                              '${l10n.walletNumberLabel}: ${w['wallet_number']}',
                              style: AppTextStyles.bodySmall,
                            ),
                          if (w['account_name'] != null)
                            Text(
                              '${l10n.accountNameLabel}: ${w['account_name']}',
                              style: AppTextStyles.bodySmall,
                            ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class PlatformReceivingAccountDraft {
  const PlatformReceivingAccountDraft({
    required this.methodType,
    required this.displayName,
    required this.accountName,
    required this.accountNumber,
    required this.walletNumber,
    required this.instructions,
  });

  final String methodType;
  final String displayName;
  final String accountName;
  final String accountNumber;
  final String walletNumber;
  final String instructions;
}

class PlatformReceivingAccountSheet extends StatefulWidget {
  const PlatformReceivingAccountSheet({super.key});

  static Future<PlatformReceivingAccountDraft?> show(BuildContext context) {
    return showModalBottomSheet<PlatformReceivingAccountDraft>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppSpacing.radiusSheet),
        ),
      ),
      builder: (_) => const PlatformReceivingAccountSheet(),
    );
  }

  @override
  State<PlatformReceivingAccountSheet> createState() =>
      _PlatformReceivingAccountSheetState();
}

class _PlatformReceivingAccountSheetState
    extends State<PlatformReceivingAccountSheet> {
  String _method = 'instapay';
  final _displayNameController = TextEditingController();
  final _accountNameController = TextEditingController();
  final _accountNumberController = TextEditingController();
  final _walletNumberController = TextEditingController();
  final _instructionsController = TextEditingController();

  @override
  void dispose() {
    _displayNameController.dispose();
    _accountNameController.dispose();
    _accountNumberController.dispose();
    _walletNumberController.dispose();
    _instructionsController.dispose();
    super.dispose();
  }

  void _save() {
    final l10n = AppLocalizations.of(context);
    final isInstapay = _method == 'instapay';
    if (_displayNameController.text.trim().isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showTrackedSnackBar(SnackBar(content: Text(l10n.displayNameRequired)));
      return;
    }
    if ((isInstapay && _accountNumberController.text.trim().isEmpty) ||
        (!isInstapay && _walletNumberController.text.trim().isEmpty)) {
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(content: Text(l10n.receivingNumberRequired)),
      );
      return;
    }
    Navigator.of(context).pop(
      PlatformReceivingAccountDraft(
        methodType: _method,
        displayName: _displayNameController.text.trim(),
        accountName: _accountNameController.text.trim(),
        accountNumber: isInstapay ? _accountNumberController.text.trim() : '',
        walletNumber: isInstapay ? '' : _walletNumberController.text.trim(),
        instructions: _instructionsController.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isInstapay = _method == 'instapay';
    return Padding(
      padding: EdgeInsets.only(
        left: AppSpacing.lg,
        right: AppSpacing.lg,
        top: AppSpacing.md,
        bottom: MediaQuery.viewInsetsOf(context).bottom + AppSpacing.lg,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.addPlatformReceivingAccount,
                    style: AppTextStyles.titleMedium.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: l10n.close,
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            DropdownButtonFormField<String>(
              initialValue: _method,
              decoration: InputDecoration(labelText: l10n.methodType),
              items: [
                DropdownMenuItem(
                  value: 'instapay',
                  child: Text(l10n.paymentInstapay),
                ),
                DropdownMenuItem(
                  value: 'vodafone_cash',
                  child: Text(l10n.paymentVodafoneCash),
                ),
              ],
              onChanged: (v) => setState(() => _method = v ?? 'instapay'),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _displayNameController,
              decoration: InputDecoration(
                labelText: l10n.displayNameLabel,
                hintText: l10n.displayNameHint,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _accountNameController,
              decoration: InputDecoration(
                labelText: l10n.accountNameLabel,
                hintText: l10n.accountNameHint,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            if (isInstapay)
              TextField(
                controller: _accountNumberController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: l10n.accountNumberLabel,
                  hintText: l10n.accountNumberHint,
                ),
              )
            else
              TextField(
                controller: _walletNumberController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: l10n.walletNumberLabel,
                  hintText: l10n.walletNumberHint,
                ),
              ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _instructionsController,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: l10n.instructionsLabel,
                hintText: l10n.instructionsHint,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.cancel),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: _GradientButton(
                    label: l10n.addLabel,
                    onPressed: _save,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class RegionalReceivingWalletDraft {
  const RegionalReceivingWalletDraft({
    required this.regionId,
    required this.methodType,
    required this.walletNumber,
    required this.accountName,
    required this.provider,
  });

  final String regionId;
  final String methodType;
  final String walletNumber;
  final String accountName;
  final String provider;
}

class RegionalReceivingWalletSheet extends ConsumerStatefulWidget {
  const RegionalReceivingWalletSheet({
    super.key,
    required this.initialRegion,
    required this.roots,
    required this.allowedIds,
  });

  final Region? initialRegion;
  final List<Region>? roots;
  final Set<String>? allowedIds;

  static Future<RegionalReceivingWalletDraft?> show(
    BuildContext context, {
    Region? initialRegion,
    List<Region>? roots,
    Set<String>? allowedIds,
  }) {
    return showModalBottomSheet<RegionalReceivingWalletDraft>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppSpacing.radiusSheet),
        ),
      ),
      builder: (_) => RegionalReceivingWalletSheet(
        initialRegion: initialRegion,
        roots: roots,
        allowedIds: allowedIds,
      ),
    );
  }

  @override
  ConsumerState<RegionalReceivingWalletSheet> createState() =>
      _RegionalReceivingWalletSheetState();
}

class _RegionalReceivingWalletSheetState
    extends ConsumerState<RegionalReceivingWalletSheet> {
  Region? _region;
  String _method = 'bank_transfer';
  final _walletController = TextEditingController();
  final _accountController = TextEditingController();
  final _providerController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _region = widget.initialRegion;
  }

  @override
  void dispose() {
    _walletController.dispose();
    _accountController.dispose();
    _providerController.dispose();
    super.dispose();
  }

  Future<void> _pickRegion() async {
    final picked = await RegionPickerSheet.show(
      context,
      selectedRegionId: _region?.id,
      roots: widget.roots,
      allowedIds: widget.allowedIds,
    );
    if (picked != null) setState(() => _region = picked);
  }

  void _save() {
    final l10n = AppLocalizations.of(context);
    if (_region == null) {
      ScaffoldMessenger.of(context)
          .showTrackedSnackBar(SnackBar(content: Text(l10n.regionRequired)));
      return;
    }
    Navigator.of(context).pop(
      RegionalReceivingWalletDraft(
        regionId: _region!.id,
        methodType: _method,
        walletNumber: _walletController.text.trim(),
        accountName: _accountController.text.trim(),
        provider: _providerController.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    return Padding(
      padding: EdgeInsets.only(
        left: AppSpacing.lg,
        right: AppSpacing.lg,
        top: AppSpacing.md,
        bottom: MediaQuery.viewInsetsOf(context).bottom + AppSpacing.lg,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.addReceivingWallet,
                    style: AppTextStyles.titleMedium.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: l10n.close,
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            RegionSelectorButton(
              label: l10n.region,
              selectedName: _region?.displayName(lang),
              onTap: _pickRegion,
            ),
            const SizedBox(height: AppSpacing.md),
            DropdownButtonFormField<String>(
              initialValue: _method,
              decoration: InputDecoration(labelText: l10n.methodType),
              items: [
                DropdownMenuItem(
                  value: 'instapay',
                  child: Text(l10n.paymentInstapay),
                ),
                DropdownMenuItem(
                  value: 'vodafone_cash',
                  child: Text(l10n.paymentVodafoneCash),
                ),
                DropdownMenuItem(
                  value: 'bank_transfer',
                  child: Text(l10n.paymentBankTransfer),
                ),
              ],
              onChanged: (v) => setState(() => _method = v ?? 'bank_transfer'),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _walletController,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: l10n.walletNumberLabel,
                hintText: l10n.walletNumberHint,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _accountController,
              decoration: InputDecoration(
                labelText: l10n.accountNameLabel,
                hintText: l10n.accountNameHint,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _providerController,
              decoration: InputDecoration(
                labelText: l10n.provider,
                hintText: l10n.providerHint,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.cancel),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: _GradientButton(
                    label: l10n.addLabel,
                    onPressed: _save,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _methodLabel(String code, AppLocalizations l10n) {
  switch (code) {
    case 'instapay':
      return l10n.paymentInstapay;
    case 'vodafone_cash':
      return l10n.paymentVodafoneCash;
    case 'bank_transfer':
      return l10n.paymentBankTransfer;
    default:
      return code;
  }
}

class _RegionName extends ConsumerWidget {
  const _RegionName({required this.regionId});

  final String regionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = Localizations.localeOf(context).languageCode;
    final regionAsync = ref.watch(regionByIdProvider(regionId));
    return regionAsync.when(
      data: (region) {
        final name = region?.displayName(lang);
        if (name == null) return const SizedBox.shrink();
        return Text(name, style: AppTextStyles.bodySmall);
      },
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
    );
  }
}

class _GradientButton extends StatelessWidget {
  const _GradientButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.brandGradientStart, AppColors.brandGradientEnd],
        ),
        borderRadius: BorderRadius.circular(AppSpacing.radiusButton),
        boxShadow: AppElevation.shadowGlow,
      ),
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.cardPaddingHorizontal,
            vertical: AppSpacing.cardPaddingVertical,
          ),
          foregroundColor: Theme.of(context).colorScheme.onPrimary,
        ),
        child: Text(label, style: AppTextStyles.labelLarge),
      ),
    );
  }
}
