import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_providers.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/customer/restaurant/restaurant_module.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/delivery_zone.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/shared/widgets/shimmer_loading.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/shared/widgets/design/premium_card.dart';

/// The platform-wide default delivery reach (migration 672:
/// platform_settings.default_max_delivery_radius_km DEFAULT 15).
///
/// Shown READ-ONLY. The merchant cannot change it here (owner decision
/// #15 pending), and the screen does not read it live: migration 564
/// made platform_settings admin-only, and 564's own roll-out note says a
/// non-admin read returns empty and falls back to this built-in default.
/// platform_public_config does not carry the radius either, so 15 is the
/// honest value this screen can show. If the owner later changes the
/// default, this banner goes stale until the value is published to the
/// public config — a follow-up, not this screen.
const _kPlatformDefaultRadiusKm = 15;

/// Numeric keyboard with a decimal point, shared by the radius / fee /
/// minimum-order fields so the sheet stays format-clean without deep
/// continuation splits.
const _decimalKeyboard = TextInputType.numberWithOptions(decimal: true);

final _merchantIdProvider = providerMerchantIdProvider;

final _zonesProvider = FutureProvider<List<DeliveryZone>>((ref) async {
  final repo = ref.watch(deliveryZoneRepositoryProvider);
  final merchantId = await ref.watch(_merchantIdProvider.future);
  return repo.getZones(merchantId);
});

class MerchantDeliveryZonesPage extends ConsumerStatefulWidget {
  const MerchantDeliveryZonesPage({super.key});

  @override
  ConsumerState<MerchantDeliveryZonesPage> createState() =>
      _MerchantDeliveryZonesPageState();
}

class _MerchantDeliveryZonesPageState
    extends ConsumerState<MerchantDeliveryZonesPage> {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final zonesAsync = ref.watch(_zonesProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.deliveryZones),
        actions: [
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(_zonesProvider),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showZoneForm(context, ref),
        icon: const Icon(Icons.add),
        label: Text(l10n.addDeliveryZone),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.lg,
              0,
            ),
            child: _PlatformDefaultCard(l10n: l10n),
          ),
          Expanded(
            child: zonesAsync.when(
              loading: () => ListView.builder(
                padding: const EdgeInsets.all(AppSpacing.lg),
                itemCount: 5,
                itemBuilder: (_, _) => const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: ShimmerCard(height: 100),
                ),
              ),
              error: (e, _) => Center(
                child: PremiumEmptyState(
                  art: GenieKind.error,
                  icon: Icons.error_outline_rounded,
                  title: l10n.error,
                  message: l10n.errorLoading,
                  actionLabel: l10n.retry,
                  onAction: () => ref.invalidate(_zonesProvider),
                ),
              ),
              data: (zones) {
                if (zones.isEmpty) {
                  return Center(
                    child: PremiumEmptyState(
                      art: GenieKind.merchantStore,
                      icon: Icons.local_shipping_outlined,
                      title: l10n.deliveryZones,
                      message: l10n.noDeliveryZones,
                      actionLabel: l10n.addDeliveryZone,
                      onAction: () => _showZoneForm(context, ref),
                    ),
                  );
                }
                return RefreshIndicator(
                  onRefresh: () async => ref.invalidate(_zonesProvider),
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.lg,
                      AppSpacing.lg,
                      80,
                    ),
                    itemCount: zones.length,
                    itemBuilder: (context, index) {
                      final zone = zones[index];
                      return AnimatedFadeIn(
                        delay: Duration(milliseconds: index * 50),
                        child: _ZoneCard(
                          zone: zone,
                          onTap: () => _showZoneForm(context, ref, zone: zone),
                          onDelete: () => _confirmDelete(context, zone),
                          onToggleActive: () => _toggleActive(zone),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  void _showZoneForm(
    BuildContext context,
    WidgetRef ref, {
    DeliveryZone? zone,
  }) {
    final merchantId = ref.read(providerMerchantIdProvider).value ?? '';
    if (merchantId.isEmpty) {
      context.showAppSnackBar(
        AppLocalizations.of(context).noMerchantAccount,
        isError: true,
      );
      return;
    }
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _ZoneFormSheet(
        merchantId: merchantId,
        zone: zone,
        onSaved: () {
          ref.invalidate(_zonesProvider);
          context.showAppSnackBar(AppLocalizations.of(context).zoneSaved);
          Navigator.of(context).pop();
        },
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, DeliveryZone zone) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.delete),
        content: Text('${l10n.areYouSureYouWantToDelete} ${zone.name}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _deleteZone(zone);
    }
  }

  Future<void> _deleteZone(DeliveryZone zone) async {
    final repo = ref.read(deliveryZoneRepositoryProvider);
    try {
      await repo.deleteZone(zone.id);
      ref.invalidate(_zonesProvider);
      if (mounted) {
        context.showAppSnackBar(AppLocalizations.of(context).zoneDeleted);
      }
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(appErrorText(context, e), isError: true);
      }
    }
  }

  Future<void> _toggleActive(DeliveryZone zone) async {
    final repo = ref.read(deliveryZoneRepositoryProvider);
    final updated = zone.copyWith(isActive: !zone.isActive);
    try {
      await repo.updateZone(updated);
      ref.invalidate(_zonesProvider);
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(appErrorText(context, e), isError: true);
      }
    }
  }
}

/// The platform default, shown read-only above the merchant's own zones.
/// The merchant's own numbers always win over it (migration 672); it only
/// decides for merchants that declare no reach of their own.
class _PlatformDefaultCard extends StatelessWidget {
  const _PlatformDefaultCard({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PremiumCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.brandPurple.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
            ),
            child: const Icon(
              Icons.info_outline_rounded,
              color: AppColors.brandPurple,
              size: 20,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${l10n.defaultDeliveryRadiusKm}: '
                  '$_kPlatformDefaultRadiusKm ${l10n.km}',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  l10n.zoneDefaultNote(_kPlatformDefaultRadiusKm),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ZoneCard extends StatelessWidget {
  const _ZoneCard({
    required this.zone,
    required this.onTap,
    required this.onDelete,
    required this.onToggleActive,
  });

  final DeliveryZone zone;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final VoidCallback onToggleActive;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);

    return Dismissible(
      key: ValueKey(zone.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsetsDirectional.only(end: 24),
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: theme.colorScheme.error,
          borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
        ),
        child: Icon(
          Icons.delete_outline_rounded,
          color: theme.colorScheme.onError,
        ),
      ),
      confirmDismiss: (_) async {
        onDelete();
        return false;
      },
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: PremiumCard(
          onTap: onTap,
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                zone.name,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    Icons.place_outlined,
                    size: 16,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '${zone.radiusKm.toStringAsFixed(1)} ${l10n.km}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    zone.deliveryFee == 0
                        ? l10n.freeDelivery
                        : '${zone.deliveryFee.toStringAsFixed(0)} ${l10n.egp}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: zone.deliveryFee == 0
                          ? AppColors.successLight
                          : null,
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.zoneMinOrder(
                        zone.minimumOrder.toStringAsFixed(0),
                        l10n.egp,
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Text(
                    l10n.estimatedMinutesValue(zone.estimatedMinutes),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text(
                    l10n.active,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const Spacer(),
                  Switch(
                    value: zone.isActive,
                    onChanged: (_) => onToggleActive(),
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ZoneFormSheet extends ConsumerStatefulWidget {
  const _ZoneFormSheet({
    required this.merchantId,
    this.zone,
    required this.onSaved,
  });

  final String merchantId;
  final DeliveryZone? zone;
  final VoidCallback onSaved;

  @override
  ConsumerState<_ZoneFormSheet> createState() => _ZoneFormSheetState();
}

class _ZoneFormSheetState extends ConsumerState<_ZoneFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _radiusController;
  late final TextEditingController _feeController;
  late final TextEditingController _minOrderController;
  late final TextEditingController _minutesController;
  bool _isActive = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final zone = widget.zone;
    _nameController = TextEditingController(text: zone?.name ?? '');
    _radiusController = TextEditingController(
      text: zone?.radiusKm.toString() ?? '',
    );
    _feeController = TextEditingController(
      text: zone == null ? '' : zone.deliveryFee.toString(),
    );
    _minOrderController = TextEditingController(
      text: zone == null ? '' : zone.minimumOrder.toString(),
    );
    _minutesController = TextEditingController(
      text: zone?.estimatedMinutes.toString() ?? '30',
    );
    _isActive = zone?.isActive ?? true;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _radiusController.dispose();
    _feeController.dispose();
    _minOrderController.dispose();
    _minutesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final isEditing = widget.zone != null;

    return Container(
      height: MediaQuery.of(context).size.height * 0.85,
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppSpacing.radiusSheet),
        ),
      ),
      child: Column(
        children: [
          Container(
            margin: const EdgeInsets.only(top: AppSpacing.sm),
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
              borderRadius: AppSpacing.borderRadiusSm,
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    isEditing ? l10n.editDeliveryZone : l10n.addDeliveryZone,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: l10n.close,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextFormField(
                      controller: _nameController,
                      decoration: InputDecoration(
                        labelText: l10n.zoneName,
                        hintText: l10n.zoneName,
                        border: const OutlineInputBorder(),
                      ),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) {
                          return l10n.fieldRequired;
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    TextFormField(
                      controller: _radiusController,
                      decoration: InputDecoration(
                        labelText: l10n.zoneRadiusKm,
                        hintText: '5',
                        border: const OutlineInputBorder(),
                      ),
                      keyboardType: _decimalKeyboard,
                      // A merchant's own radius always wins over the
                      // platform default (migration 672), so there is no
                      // upper cap here — only "a positive number".
                      validator: (v) {
                        final parsed = double.tryParse((v ?? '').trim());
                        if (parsed == null || parsed <= 0) {
                          return l10n.invalidNumber;
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _feeController,
                            decoration: InputDecoration(
                              labelText: l10n.deliveryFee,
                              hintText: '0',
                              border: const OutlineInputBorder(),
                            ),
                            keyboardType: _decimalKeyboard,
                            validator: (v) {
                              final text = (v ?? '').trim();
                              if (text.isEmpty) return null;
                              final parsed = double.tryParse(text);
                              if (parsed == null || parsed < 0) {
                                return l10n.invalidNumber;
                              }
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: TextFormField(
                            controller: _minOrderController,
                            decoration: InputDecoration(
                              labelText: l10n.minimumOrder,
                              hintText: '0',
                              border: const OutlineInputBorder(),
                            ),
                            keyboardType: _decimalKeyboard,
                            validator: (v) {
                              final text = (v ?? '').trim();
                              if (text.isEmpty) return null;
                              final parsed = double.tryParse(text);
                              if (parsed == null || parsed < 0) {
                                return l10n.invalidNumber;
                              }
                              return null;
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    TextFormField(
                      controller: _minutesController,
                      decoration: InputDecoration(
                        labelText: l10n.estimatedMinutesLabel,
                        hintText: '30',
                        border: const OutlineInputBorder(),
                      ),
                      keyboardType: TextInputType.number,
                      validator: (v) {
                        final text = (v ?? '').trim();
                        if (text.isEmpty) return null;
                        final parsed = int.tryParse(text);
                        if (parsed == null || parsed <= 0) {
                          return l10n.invalidNumber;
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    SwitchListTile(
                      title: Text(l10n.active),
                      subtitle: Text(_isActive ? l10n.yes : l10n.no),
                      value: _isActive,
                      onChanged: (v) => setState(() => _isActive = v),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(l10n.saveChanges),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    final repo = ref.read(deliveryZoneRepositoryProvider);
    final zone = DeliveryZone(
      id: widget.zone?.id ?? '',
      merchantId: widget.merchantId,
      name: _nameController.text.trim(),
      radiusKm: double.parse(_radiusController.text.trim()),
      deliveryFee: double.tryParse(_feeController.text.trim()) ?? 0,
      minimumOrder: double.tryParse(_minOrderController.text.trim()) ?? 0,
      estimatedMinutes: int.tryParse(_minutesController.text.trim()) ?? 30,
      isActive: _isActive,
      createdAt: widget.zone?.createdAt ?? DateTime.now(),
    );

    try {
      if (widget.zone != null) {
        await repo.updateZone(zone);
      } else {
        await repo.createZone(zone);
      }
      if (!mounted) return;
      setState(() => _saving = false);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showTrackedSnackBar(SnackBar(content: Text(appErrorText(context, e))));
      return;
    }
    widget.onSaved();
  }
}
