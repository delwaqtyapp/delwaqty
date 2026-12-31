import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:delwaqty/core/utils/avatar_initial.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/shared/widgets/glass_dialog.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/customer/home/presentation/widgets/category_visuals.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_category.dart';
import 'package:delwaqty/features/customer/home_services/domain/entities/service_provider.dart';
import 'package:delwaqty/features/customer/home_services/data/repositories/service_booking_repository_impl.dart';
import 'package:delwaqty/features/customer/location/presentation/providers/location_provider.dart';
import 'package:delwaqty/features/customer/location/presentation/widgets/smart_map_picker_sheet.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';
import 'package:delwaqty/shared/widgets/shimmer_loading.dart';

import 'dart:async';

final _providersProvider =
    FutureProvider.family<List<dynamic>, ServiceCategoryType>((
      ref,
      type,
    ) async {
      final repo = ref.watch(serviceBookingRepositoryProvider);
      return repo.getProviders(categoryType: type);
    });

class ServiceBookingPage extends ConsumerStatefulWidget {
  const ServiceBookingPage({
    super.key,
    required this.categoryType,
    this.preselectedProvider,
    this.initialDate,
  });

  final ServiceCategoryType categoryType;
  final ServiceProvider? preselectedProvider;

  /// The booking date the page opens on.
  ///
  /// Production passes nothing and the page takes tomorrow. A test passes a
  /// fixed date, because a golden of this page otherwise pins whichever day it
  /// was captured on: the four narrow-arabic frames rendered 28/12/2026 because
  /// they were captured on the 27th, and were red from the next morning on.
  final DateTime? initialDate;

  @override
  ConsumerState<ServiceBookingPage> createState() => _ServiceBookingPageState();
}

class _ServiceBookingPageState extends ConsumerState<ServiceBookingPage> {
  late DateTime _selectedDate;
  TimeOfDay _selectedTime = const TimeOfDay(hour: 10, minute: 0);
  final _addressController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _notesController = TextEditingController();
  String? _selectedProviderId;
  String? _selectedProviderName;
  bool _isSubmitting = false;
  bool _addressPrefilled = false;

  @override
  void initState() {
    super.initState();
    _selectedDate =
        widget.initialDate ?? DateTime.now().add(const Duration(days: 1));
    final p = widget.preselectedProvider;
    if (p != null) {
      _selectedProviderId = p.id;
      _selectedProviderName = p.name;
    }
    final locAddress =
        ref.read(userLocationProvider).value?.detailedAddress ?? '';
    if (locAddress.isNotEmpty) {
      _addressController.text = locAddress;
      _addressPrefilled = true;
    }
    ref.listenManual(userLocationProvider, (_, next) {
      final addr = next.value?.detailedAddress ?? '';
      if (!_addressPrefilled &&
          _addressController.text.isEmpty &&
          addr.isNotEmpty) {
        _addressController.text = addr;
        _addressPrefilled = true;
      }
    });
  }

  @override
  void dispose() {
    _addressController.dispose();
    _descriptionController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _pickAddressOnMap() async {
    final picked = await SmartMapPickerSheet.show(context);
    if (picked != null && mounted) {
      setState(() {
        _addressController.text = picked.detailedAddress;
        _addressPrefilled = true;
      });
    }
  }

  String _categoryName(AppLocalizations l10n) =>
      serviceTypeLabel(widget.categoryType, l10n);

  Future<void> _pickDate() async {
    // One read of the clock, and bounds that always contain the date the page
    // opens on: an injected date must not fall outside them.
    final now = DateTime.now();
    final monthOut = now.add(const Duration(days: 30));
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: _selectedDate.isBefore(now) ? _selectedDate : now,
      lastDate: monthOut.isBefore(_selectedDate) ? _selectedDate : monthOut,
    );
    if (picked != null) setState(() => _selectedDate = picked);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _selectedTime,
    );
    if (picked != null) setState(() => _selectedTime = picked);
  }

  Future<void> _submitBooking() async {
    final l10n = AppLocalizations.of(context);
    if (_selectedProviderId == null || _selectedProviderName == null) return;

    final authState = ref.read(authStateProvider);
    if (authState is! AuthAuthenticated) {
      unawaited(context.push('/login'));
      return;
    }

    final resolvedAddress = _addressController.text.trim().isNotEmpty
        ? _addressController.text.trim()
        : (ref.read(userLocationProvider).value?.detailedAddress ?? '').trim();
    if (resolvedAddress.isEmpty) {
      ScaffoldMessenger.of(context).showTrackedSnackBar(
        SnackBar(
          content: Text(l10n.addressRequired),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: kGlassBarrierColor,
      builder: (ctx) => GlassDialog(
        title: Text(l10n.confirmBooking),
        content: Text(l10n.confirmBookingMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.confirm),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isSubmitting = true);

    try {
      final repo = ref.read(serviceBookingRepositoryProvider);
      await repo.createBooking(
        userId: authState.user.id,
        providerId: _selectedProviderId!,
        providerName: _selectedProviderName!,
        categoryType: widget.categoryType,
        description: _descriptionController.text.isEmpty
            ? null
            : _descriptionController.text,
        scheduledDate: _selectedDate,
        scheduledTime:
            '${_selectedTime.hour.toString().padLeft(2, '0')}:${_selectedTime.minute.toString().padLeft(2, '0')}',
        address: resolvedAddress,
        notes: _notesController.text.isEmpty ? null : _notesController.text,
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(
            content: Text(l10n.bookingSubmitted),
            backgroundColor: AppColors.successLight,
          ),
        );
        context.pop();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showTrackedSnackBar(
          SnackBar(
            content: Text(l10n.bookingErrorRetry),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final providersAsync = ref.watch(_providersProvider(widget.categoryType));
    final stackDateTimeFields =
        MediaQuery.sizeOf(context).width < 360 &&
        MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final dateTimeControls = stackDateTimeFields
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _DateTimeButton(
                icon: Icons.calendar_today_rounded,
                label:
                    '${_selectedDate.day}/${_selectedDate.month}/${_selectedDate.year}',
                onTap: _pickDate,
              ),
              const SizedBox(height: 12),
              _DateTimeButton(
                icon: Icons.access_time_rounded,
                label: _selectedTime.format(context),
                onTap: _pickTime,
              ),
            ],
          )
        : Row(
            children: [
              Expanded(
                child: _DateTimeButton(
                  icon: Icons.calendar_today_rounded,
                  label:
                      '${_selectedDate.day}/${_selectedDate.month}/${_selectedDate.year}',
                  onTap: _pickDate,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _DateTimeButton(
                  icon: Icons.access_time_rounded,
                  label: _selectedTime.format(context),
                  onTap: _pickTime,
                ),
              ),
            ],
          );

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _categoryName(l10n),
          style: context.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        centerTitle: false,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedFadeIn(
              child: Text(
                l10n.selectServiceProvider,
                style: context.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 12),
            providersAsync.when(
              loading: () => const ShimmerCard(height: 100),
              error: (_, _) => PremiumEmptyState(
                art: GenieKind.error,
                icon: Icons.error_outline,
                title: l10n.error,
                message: l10n.failedToLoadProviders,
                actionLabel: l10n.retry,
                onAction: () =>
                    ref.invalidate(_providersProvider(widget.categoryType)),
              ),
              data: (providers) {
                if (providers.isEmpty) {
                  return PremiumEmptyState(
                    art: GenieKind.trackSearching,
                    icon: Icons.person_off_outlined,
                    title: l10n.noProvidersAvailable,
                    message: l10n.noProvidersDescription,
                  );
                }
                // Height is content-driven so scaled text and two-line
                // names never spill out of the provider cards.
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var index = 0; index < providers.length; index++)
                          Padding(
                            padding: EdgeInsetsDirectional.only(
                              end: index < providers.length - 1 ? 12 : 0,
                            ),
                            child: Builder(
                              builder: (context) {
                                final provider = providers[index];
                                final isSelected =
                                    _selectedProviderId == provider.id;
                                return GestureDetector(
                                  onTap: () => setState(() {
                                    _selectedProviderId = provider.id;
                                    _selectedProviderName = provider.name;
                                  }),
                                  child: Container(
                                    width: 140,
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? AppColors.brandPurple.withValues(
                                              alpha: 0.12,
                                            )
                                          : Theme.of(context)
                                                .colorScheme
                                                .surfaceContainerHighest
                                                .withValues(alpha: 0.35),
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                        color: isSelected
                                            ? AppColors.brandPurple
                                            : Theme.of(context)
                                                  .colorScheme
                                                  .outlineVariant
                                                  .withValues(alpha: 0.2),
                                        width: isSelected ? 2 : 1,
                                      ),
                                    ),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        CircleAvatar(
                                          radius: 20,
                                          backgroundColor: AppColors.brandPurple
                                              .withValues(alpha: 0.12),
                                          child: Text(
                                            safeInitial(provider.name),
                                            style: AppTextStyles.titleMedium
                                                .copyWith(
                                                  color: AppColors.brandPurple,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        Text(
                                          provider.name,
                                          style: AppTextStyles.labelMedium
                                              .copyWith(
                                                fontWeight: FontWeight.w600,
                                              ),
                                          textAlign: TextAlign.center,
                                        ),
                                        if (provider.rating > 0) ...[
                                          const SizedBox(height: 2),
                                          Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              const Icon(
                                                Icons.star_rounded,
                                                size: 12,
                                                color: AppColors.rating,
                                              ),
                                              const SizedBox(width: 2),
                                              Text(
                                                provider.rating.toStringAsFixed(
                                                  1,
                                                ),
                                                style: AppTextStyles.labelSmall
                                                    .copyWith(fontSize: 10),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 24),
            AnimatedFadeIn(
              delay: const Duration(milliseconds: 100),
              child: Text(
                l10n.bookingDateTime,
                style: context.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 12),
            AnimatedFadeIn(
              delay: const Duration(milliseconds: 150),
              child: dateTimeControls,
            ),
            const SizedBox(height: 24),
            AnimatedFadeIn(
              delay: const Duration(milliseconds: 175),
              child: Text(
                l10n.deliveryAddress,
                style: context.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 12),
            AnimatedFadeIn(
              delay: const Duration(milliseconds: 190),
              child: TextField(
                controller: _addressController,
                minLines: 2,
                maxLines: null,
                decoration: InputDecoration(
                  hintText: l10n.selectDeliveryAddress,
                  hintMaxLines: 2,
                  prefixIcon: const Icon(Icons.location_on_outlined),
                  suffixIcon: IconButton(
                    tooltip: l10n.pickLocationOnMap,
                    icon: const Icon(Icons.map_rounded),
                    onPressed: _pickAddressOnMap,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
            AnimatedFadeIn(
              delay: const Duration(milliseconds: 200),
              child: Text(
                l10n.problemDescription,
                style: context.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 12),
            AnimatedFadeIn(
              delay: const Duration(milliseconds: 250),
              child: TextField(
                controller: _descriptionController,
                maxLines: 3,
                decoration: InputDecoration(
                  hintText: l10n.problemDescriptionHint,
                  hintMaxLines: 3,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            AnimatedFadeIn(
              delay: const Duration(milliseconds: 300),
              child: TextField(
                controller: _notesController,
                minLines: 2,
                maxLines: null,
                decoration: InputDecoration(
                  hintText: l10n.additionalNotes,
                  hintMaxLines: 3,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 32),
            AnimatedFadeIn(
              delay: const Duration(milliseconds: 350),
              child: SizedBox(
                width: double.infinity,
                height: 54,
                child: FilledButton(
                  onPressed: _selectedProviderId == null || _isSubmitting
                      ? null
                      : _submitBooking,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.brandPurple,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: _isSubmitting
                      ? SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: Theme.of(context).colorScheme.onPrimary,
                          ),
                        )
                      : Text(
                          l10n.confirmBooking,
                          style: AppTextStyles.labelLarge.copyWith(
                            color: Theme.of(context).colorScheme.onPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ),
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }
}

class _DateTimeButton extends StatelessWidget {
  const _DateTimeButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: MediaQuery.sizeOf(context).width < 360 ? 8 : 16,
          vertical: 14,
        ),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest
              .withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant
                .withValues(alpha: 0.2),
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: AppColors.brandPurple),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: AppTextStyles.bodyMedium.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
