import 'package:flutter/material.dart';
import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/features/provider/merchant/presentation/providers/merchant_providers.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/customer/restaurant/restaurant_module.dart';
import 'package:delwaqty/features/customer/restaurant/domain/entities/offer.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/shared/widgets/shimmer_loading.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/utils/money_format.dart';
import 'package:delwaqty/core/utils/money_parse.dart';

final _merchantIdProvider = providerMerchantIdProvider;

final _offersProvider = FutureProvider<List<Offer>>((ref) async {
  final repo = ref.watch(offerRepositoryProvider);
  final merchantId = await ref.watch(_merchantIdProvider.future);
  return repo.getOffers(merchantId);
});

class MerchantOffersPage extends ConsumerStatefulWidget {
  const MerchantOffersPage({super.key});

  @override
  ConsumerState<MerchantOffersPage> createState() => _MerchantOffersPageState();
}

class _MerchantOffersPageState extends ConsumerState<MerchantOffersPage> {
  final _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final offersAsync = ref.watch(_offersProvider);
    final noOffersWithAddAction =
        offersAsync.hasValue &&
        offersAsync.value?.isEmpty == true &&
        _searchQuery.isEmpty;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.manageOffers),
        actions: [
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(_offersProvider),
          ),
        ],
      ),
      floatingActionButton: noOffersWithAddAction
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _showOfferForm(context, ref),
              icon: const Icon(Icons.add),
              label: Text(l10n.addOffer),
            ),
      body: Column(
        children: [
          if (!offersAsync.hasError)
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                controller: _searchController,
                decoration: InputDecoration(
                  hintText: l10n.searchOffers,
                  prefixIcon: const Icon(Icons.search),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          tooltip: l10n.clear,
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                ),
                onChanged: (value) => setState(() => _searchQuery = value),
              ),
            ),
          Expanded(
            child: offersAsync.when(
              loading: () => ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: 5,
                itemBuilder: (_, _) => const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: ShimmerCard(),
                ),
              ),
              error: (e, _) => Padding(
                padding: const EdgeInsets.only(bottom: 72),
                child: Center(
                  child: PremiumEmptyState(
                    icon: Icons.error_outline_rounded,
                    title: l10n.error,
                    message: l10n.errorLoading,
                    actionLabel: l10n.retry,
                    onAction: () => ref.invalidate(_offersProvider),
                  ),
                ),
              ),
              data: (offers) {
                final filtered = _searchQuery.isEmpty
                    ? offers
                    : offers.where((o) {
                        final title = o.title.toLowerCase();
                        return title.contains(_searchQuery.toLowerCase());
                      }).toList();

                if (filtered.isEmpty) {
                  return Center(
                    child: PremiumEmptyState(
                      icon: Icons.local_offer_outlined,
                      title: l10n.noOffersYet,
                      message: _searchQuery.isNotEmpty
                          ? l10n.noResultsFound
                          : l10n.noOffersMessage,
                      actionLabel: _searchQuery.isEmpty ? l10n.addOffer : null,
                      onAction: _searchQuery.isEmpty
                          ? () => _showOfferForm(context, ref)
                          : null,
                    ),
                  );
                }
                return RefreshIndicator(
                  onRefresh: () async => ref.invalidate(_offersProvider),
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 80),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final offer = filtered[index];
                      return AnimatedFadeIn(
                        delay: Duration(milliseconds: index * 50),
                        child: _OfferCard(
                          offer: offer,
                          onEdit: () =>
                              _showOfferForm(context, ref, offer: offer),
                          onDelete: () => _confirmDelete(context, offer),
                          onToggleActive: () => _toggleActive(offer),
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

  void _showOfferForm(BuildContext context, WidgetRef ref, {Offer? offer}) {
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
      builder: (_) => _OfferFormSheet(
        merchantId: merchantId,
        offer: offer,
        onSaved: () {
          ref.invalidate(_offersProvider);
          Navigator.of(context).pop();
        },
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, Offer offer) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.deleteOffer),
        content: Text(l10n.confirmDeleteOffer),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _deleteOffer(offer);
    }
  }

  Future<void> _deleteOffer(Offer offer) async {
    final repo = ref.read(offerRepositoryProvider);
    try {
      await repo.deleteOffer(offer.id);
      ref.invalidate(_offersProvider);
      if (mounted) {
        context.showAppSnackBar(AppLocalizations.of(context).offerDeleted);
      }
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(appErrorText(context, e), isError: true);
      }
    }
  }

  Future<void> _toggleActive(Offer offer) async {
    final repo = ref.read(offerRepositoryProvider);
    final updated = offer.copyWith(isActive: !offer.isActive);
    try {
      await repo.updateOffer(updated);
      ref.invalidate(_offersProvider);
    } catch (e) {
      if (mounted) {
        context.showAppSnackBar(appErrorText(context, e), isError: true);
      }
    }
  }
}

class _OfferCard extends StatelessWidget {
  const _OfferCard({
    required this.offer,
    required this.onEdit,
    required this.onDelete,
    required this.onToggleActive,
  });

  final Offer offer;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onToggleActive;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);

    // Three types, three answers. A bogo offer carries discountValue 0 because
    // it has no money value, and the old money fallback happily formatted the
    // zero: a zero-money OFF badge on a buy-one-get-one. A branch that prints
    // no amount is the honest fix; a branch that prints a number it was never
    // given is the bug. Fixed offers keep their amount, in the locale's own
    // currency string.
    final discountText = switch (offer.discountType) {
      'percentage' => l10n.percentageOff(
        offer.discountValue.toStringAsFixed(0),
      ),
      'fixed' => l10n.fixedOff(
        formatMoney(offer.discountValue),
        l10n.currencySymbol,
      ),
      _ => l10n.benefitOffer,
    };

    final isExpired =
        offer.expiresAt != null && offer.expiresAt!.isBefore(DateTime.now());

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest.withValues(
            alpha: 0.5,
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: offer.isActive
                ? theme.colorScheme.primary.withValues(alpha: 0.3)
                : theme.colorScheme.outline.withValues(alpha: 0.2),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: isExpired
                      ? [Colors.grey.shade300, Colors.grey.shade200]
                      : [
                          theme.colorScheme.primary,
                          theme.colorScheme.primary.withValues(alpha: 0.8),
                        ],
                ),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(16),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.local_offer_rounded,
                    color: Colors.white.withValues(alpha: 0.9),
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    discountText,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (isExpired) ...[
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black26,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        l10n.offerExpired,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    offer.title,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (offer.description != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      offer.description!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  // Wrap: on narrow screens the minimum-order line drops
                  // under the status chip instead of overflowing right.
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _StatusChip(
                        label: offer.isActive ? l10n.active : l10n.inactive,
                        isActive: offer.isActive,
                      ),
                      if (offer.minimumOrder > 0)
                        Text(
                          l10n.minOrderRequired(
                            formatMoney(offer.minimumOrder),
                            l10n.currencySymbol,
                          ),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: onToggleActive,
                          icon: Icon(
                            offer.isActive
                                ? Icons.pause_circle_outline
                                : Icons.play_circle_outline,
                            size: 18,
                          ),
                          label: Text(
                            offer.isActive
                                ? l10n.deactivateOffer
                                : l10n.activateOffer,
                          ),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        onPressed: onEdit,
                        icon: const Icon(Icons.edit_outlined, size: 20),
                        tooltip: l10n.editOffer,
                      ),
                      IconButton(
                        tooltip: l10n.delete,
                        onPressed: onDelete,
                        icon: Icon(
                          Icons.delete_outline,
                          size: 20,
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.isActive});

  final String label;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: isActive
            ? AppColors.successLight
            : Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: isActive
              ? AppColors.successDark
              : Theme.of(context).colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _OfferFormSheet extends ConsumerStatefulWidget {
  const _OfferFormSheet({
    required this.merchantId,
    this.offer,
    required this.onSaved,
  });

  final String merchantId;
  final Offer? offer;
  final VoidCallback onSaved;

  @override
  ConsumerState<_OfferFormSheet> createState() => _OfferFormSheetState();
}

class _OfferFormSheetState extends ConsumerState<_OfferFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _discountValueController;
  late final TextEditingController _minimumOrderController;
  late final TextEditingController _maxDiscountController;

  String _discountType = 'percentage';
  bool _isActive = true;
  DateTime? _startDate;
  DateTime? _endDate;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final offer = widget.offer;
    _titleController = TextEditingController(text: offer?.title ?? '');
    _descriptionController = TextEditingController(
      text: offer?.description ?? '',
    );
    _discountValueController = TextEditingController(
      text: offer?.discountValue.toString() ?? '',
    );
    _minimumOrderController = TextEditingController(
      text: offer?.minimumOrder.toString() ?? '',
    );
    _maxDiscountController = TextEditingController(
      text: offer?.maximumDiscount?.toString() ?? '',
    );
    _discountType = offer?.discountType ?? 'percentage';
    _isActive = offer?.isActive ?? true;
    _startDate = offer?.startsAt;
    _endDate = offer?.expiresAt;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _discountValueController.dispose();
    _minimumOrderController.dispose();
    _maxDiscountController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final isEditing = widget.offer != null;

    return Container(
      height: MediaQuery.of(context).size.height * 0.85,
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          Container(
            margin: const EdgeInsets.only(top: 12),
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    isEditing ? l10n.editOffer : l10n.addOffer,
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
              padding: const EdgeInsets.all(16),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextFormField(
                      controller: _titleController,
                      decoration: InputDecoration(
                        labelText: l10n.offerTitle,
                        hintText: l10n.enterOfferTitle,
                        border: const OutlineInputBorder(),
                      ),
                      validator: (v) =>
                          v == null || v.isEmpty ? l10n.fieldRequired : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _descriptionController,
                      decoration: InputDecoration(
                        labelText: l10n.offerDescription,
                        hintText: l10n.enterOfferDescription,
                        border: const OutlineInputBorder(),
                      ),
                      maxLines: 2,
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      initialValue: _discountType,
                      decoration: InputDecoration(
                        labelText: l10n.discountType,
                        border: const OutlineInputBorder(),
                      ),
                      items: [
                        DropdownMenuItem(
                          value: 'percentage',
                          child: Text(l10n.percentage),
                        ),
                        DropdownMenuItem(
                          value: 'fixed',
                          child: Text(l10n.fixedAmount),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _discountType = v);
                      },
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _discountValueController,
                      decoration: InputDecoration(
                        labelText: l10n.discountValue,
                        hintText: l10n.enterDiscountValue,
                        border: const OutlineInputBorder(),
                        suffixText: _discountType == 'percentage'
                            ? '%'
                            : l10n.currencySymbol,
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      validator: (v) {
                        if (v == null || v.isEmpty) return l10n.fieldRequired;
                        if (parseMoneyAmount(v, allowZero: true) == null) {
                          return l10n.enterValidAmount;
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _minimumOrderController,
                      decoration: InputDecoration(
                        labelText: l10n.minimumOrder,
                        hintText: l10n.enterMinimumOrder,
                        border: const OutlineInputBorder(),
                        prefixText: '${l10n.currencySymbol} ',
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) return null;
                        if (parseMoneyAmount(v, allowZero: true) == null) {
                          return l10n.enterValidAmount;
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _maxDiscountController,
                      decoration: InputDecoration(
                        labelText: l10n.maximumDiscount,
                        hintText: l10n.enterMaximumDiscount,
                        border: const OutlineInputBorder(),
                        prefixText: '${l10n.currencySymbol} ',
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) return null;
                        if (parseMoneyAmount(v, allowZero: true) == null) {
                          return l10n.enterValidAmount;
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: _DateField(
                            label: l10n.startDate,
                            date: _startDate,
                            onTap: () async {
                              final now = DateTime.now();
                              final firstDate =
                                  _startDate != null &&
                                      _startDate!.isBefore(now)
                                  ? _startDate!
                                  : now;
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: _startDate ?? now,
                                firstDate: firstDate,
                                lastDate: now.add(const Duration(days: 365)),
                              );
                              if (!mounted) return;
                              if (picked != null) {
                                setState(() => _startDate = picked);
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _DateField(
                            label: l10n.endDate,
                            date: _endDate,
                            onTap: () async {
                              final now = DateTime.now();
                              final firstDate =
                                  _startDate != null &&
                                      _startDate!.isBefore(now)
                                  ? _startDate!
                                  : (_startDate ?? now);
                              final defaultEnd = now.add(
                                const Duration(days: 30),
                              );
                              final rawInitial = _endDate ?? defaultEnd;
                              final initialDate = rawInitial.isBefore(firstDate)
                                  ? firstDate
                                  : rawInitial;
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: initialDate,
                                firstDate: firstDate,
                                lastDate: now.add(const Duration(days: 365)),
                              );
                              if (!mounted) return;
                              if (picked != null) {
                                setState(() => _endDate = picked);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    SwitchListTile(
                      title: Text(l10n.activateOffer),
                      subtitle: Text(_isActive ? l10n.active : l10n.inactive),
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
            padding: const EdgeInsets.all(16),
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

    final repo = ref.read(offerRepositoryProvider);
    final offer = Offer(
      id: widget.offer?.id ?? '',
      merchantId: widget.merchantId,
      branchId: widget.offer?.branchId,
      categoryId: widget.offer?.categoryId,
      title: _titleController.text.trim(),
      description: _descriptionController.text.trim().isEmpty
          ? null
          : _descriptionController.text.trim(),
      discountType: _discountType,
      discountValue: parseMoneyAmount(
        _discountValueController.text,
        allowZero: true,
      )!,
      minimumOrder:
          parseMoneyAmount(_minimumOrderController.text, allowZero: true) ?? 0,
      maximumDiscount: parseMoneyAmount(
        _maxDiscountController.text,
        allowZero: true,
      ),
      productIds: widget.offer?.productIds ?? const [],
      isActive: _isActive,
      isAutomatic: widget.offer?.isAutomatic ?? false,
      startsAt: _startDate,
      expiresAt: _endDate,
      createdAt: widget.offer?.createdAt ?? DateTime.now(),
    );

    try {
      if (widget.offer != null) {
        await repo.updateOffer(offer);
      } else {
        await repo.createOffer(offer);
      }
      if (!mounted) return;
      widget.onSaved();
    } catch (e) {
      // Previously an exception skipped setState, leaving _saving = true
      // so the Save button stayed permanently disabled with no message.
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showTrackedSnackBar(SnackBar(content: Text(appErrorText(context, e))));
      return;
    }
    if (mounted) setState(() => _saving = false);
  }
}

class _DateField extends StatelessWidget {
  const _DateField({
    required this.label,
    required this.date,
    required this.onTap,
  });

  final String label;
  final DateTime? date;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GestureDetector(
      onTap: onTap,
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          suffixIcon: const Icon(Icons.calendar_today, size: 18),
        ),
        child: Text(
          date != null
              ? '${date!.day.toString().padLeft(2, '0')}/${date!.month.toString().padLeft(2, '0')}/${date!.year}'
              : '--/--/----',
          style: theme.textTheme.bodyMedium,
        ),
      ),
    );
  }
}
