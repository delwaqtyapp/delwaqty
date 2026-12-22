import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/admin/admin_shell.dart';
import 'package:delwaqty/features/admin/presentation/providers/shop_type_requests_providers.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_card.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_page_header.dart';
import 'package:delwaqty/features/admin/presentation/widgets/admin_states.dart';
import 'package:delwaqty/features/admin/presentation/widgets/shop_type_label.dart';
import 'package:delwaqty/features/admin/presentation/widgets/shop_type_request_dialogs.dart';
import 'package:delwaqty/features/admin/shop_type_requests/domain/shop_type_request.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// The shop-type request queue: merchants whose shop type was
/// recorded as "other" (or wrong) wrote their activity by hand, and
/// an admin with MERCHANT_EDIT decides which of the 29 cashier
/// types it is — or rejects the request. The server owns every
/// rule (permission, region scope, the cashier-type check); this
/// page only carries the decision and reports the answer.
///
/// Before the RPC migration is applied the queue answers PGRST202
/// and the page shows its "not available yet" state with retry —
/// shipping the screen ahead of the server breaks nothing.
class AdminShopTypeRequestsPage extends ConsumerStatefulWidget {
  const AdminShopTypeRequestsPage({super.key});

  @override
  ConsumerState<AdminShopTypeRequestsPage> createState() =>
      _AdminShopTypeRequestsPageState();
}

class _AdminShopTypeRequestsPageState
    extends ConsumerState<AdminShopTypeRequestsPage> {
  static const List<String> _statuses = ['pending', 'approved', 'rejected'];

  String _status = 'pending';
  String? _decidingId;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 200) {
      unawaited(
        ref.read(shopTypeRequestsProvider(_status).notifier).loadMore(),
      );
    }
  }

  void _retry() {
    ref.invalidate(shopTypeRequestsProvider(_status));
  }

  String _transientErrorText(
    AppLocalizations l10n,
    ShopTypeRequestError error,
  ) {
    return switch (error) {
      ShopTypeRequestError.unavailable => l10n.shopTypeUnavailableBody,
      ShopTypeRequestError.forbidden => l10n.adminForbiddenBody,
      ShopTypeRequestError.outsideRegion => l10n.adminForbiddenBody,
      _ => l10n.shopTypeLoadFailed,
    };
  }

  void _announceOutcome(
    ShopTypeDecisionOutcome outcome, {
    required bool approve,
  }) {
    if (outcome == ShopTypeDecisionOutcome.cancelled) return;
    final l10n = AppLocalizations.of(context);
    switch (outcome) {
      case ShopTypeDecisionOutcome.success:
        // The decided row leaves the pending bucket and lands in
        // its own; re-read the other buckets so they are current
        // when the admin switches to them.
        for (final status in _statuses) {
          if (status != _status) {
            ref.invalidate(shopTypeRequestsProvider(status));
          }
        }
        context.showAppSnackBar(
          approve ? l10n.shopTypeApprovedDone : l10n.shopTypeRejectedDone,
        );
      case ShopTypeDecisionOutcome.alreadyDecided:
        context.showAppSnackBar(l10n.shopTypeAlreadyDecided);
      case ShopTypeDecisionOutcome.requestNotFound:
        context.showAppSnackBar(l10n.shopTypeNotFound);
      case ShopTypeDecisionOutcome.merchantNotFound:
        context.showAppSnackBar(l10n.shopTypeMerchantNotFound);
      case ShopTypeDecisionOutcome.forbidden:
      case ShopTypeDecisionOutcome.outsideRegion:
        context.showAppSnackBar(l10n.adminForbiddenBody, isError: true);
      case ShopTypeDecisionOutcome.cancelled:
        break;
    }
  }

  Future<void> _approve(ShopTypeRequest request) async {
    setState(() => _decidingId = request.id);
    final outcome = await showShopTypeApproveDialog(
      context,
      request: request,
      onConfirm: (type, note) => ref
          .read(shopTypeRequestsProvider(_status).notifier)
          .decide(request: request, approve: true, type: type, note: note),
    );
    if (!mounted) return;
    setState(() => _decidingId = null);
    _announceOutcome(outcome, approve: true);
  }

  Future<void> _reject(ShopTypeRequest request) async {
    setState(() => _decidingId = request.id);
    final outcome = await showShopTypeRejectDialog(
      context,
      request: request,
      onConfirm: (note) => ref
          .read(shopTypeRequestsProvider(_status).notifier)
          .decide(request: request, approve: false, note: note),
    );
    if (!mounted) return;
    setState(() => _decidingId = null);
    _announceOutcome(outcome, approve: false);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final async = ref.watch(shopTypeRequestsProvider(_status));

    // A failed load-more or refresh keeps the rows on screen; the
    // failure itself is announced once per bump of the sequence.
    ref.listen(shopTypeRequestsProvider(_status), (previous, next) {
      final error = next.value?.transientError;
      final seq = next.value?.transientErrorSeq ?? 0;
      final previousSeq = previous?.value?.transientErrorSeq ?? 0;
      if (error != null && seq != previousSeq) {
        context.showAppSnackBar(
          _transientErrorText(l10n, error),
          isError: true,
        );
      }
    });

    return Scaffold(
      appBar: AppBar(
        leading: MediaQuery.sizeOf(context).width < 1100
            ? const AdminMenuButton()
            : null,
        actions: [
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              unawaited(
                ref.read(shopTypeRequestsProvider(_status).notifier).refresh(),
              );
            },
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.md,
            ),
            child: AdminPageHeader(
              title: l10n.shopTypeRequestsTitle,
              subtitle: l10n.shopTypeRequestsSubtitle,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'pending', label: Text(l10n.pending)),
                ButtonSegment(value: 'approved', label: Text(l10n.approved)),
                ButtonSegment(value: 'rejected', label: Text(l10n.rejected)),
              ],
              selected: {_status},
              onSelectionChanged: (selection) {
                setState(() => _status = selection.first);
              },
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Expanded(child: _buildBody(async)),
        ],
      ),
    );
  }

  Widget _buildBody(AsyncValue<ShopTypeRequestsState> async) {
    final l10n = AppLocalizations.of(context);
    if (async.hasError) {
      final error = shopTypeRequestErrorOf(async.error!);
      // A forbidden answer replaces the list even mid-session:
      // Riverpod keeps the previous rows on the AsyncError, so
      // this check must come before the data branch or refused
      // rows would stay actionable.
      if (error == ShopTypeRequestError.forbidden ||
          error == ShopTypeRequestError.outsideRegion) {
        return _ShopTypeForbiddenState(onRetry: _retry);
      }
      // Any other AsyncError is a build failure (the initial
      // load, or a Retry rebuild). Transient refresh and
      // load-more failures arrive as AsyncData carrying a
      // transientError instead, so an AsyncError never falls
      // through to retained rows: rows from a refused state
      // stay hidden behind the error state.
      return switch (error) {
        ShopTypeRequestError.unavailable => _ShopTypeUnavailableState(
          onRetry: _retry,
        ),
        _ => AdminErrorState(message: l10n.shopTypeLoadFailed, onRetry: _retry),
      };
    }
    final data = async.value;
    if (data != null) {
      return _buildList(data);
    }
    return const AdminLoadingState();
  }

  Widget _buildList(ShopTypeRequestsState data) {
    final l10n = AppLocalizations.of(context);
    final notifier = ref.read(shopTypeRequestsProvider(_status).notifier);
    if (data.items.isEmpty) {
      return RefreshIndicator(
        onRefresh: notifier.refresh,
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: SizedBox(
              height: constraints.maxHeight,
              child: AdminEmptyState(message: _emptyMessage(l10n)),
            ),
          ),
        ),
      );
    }
    final showFooter = data.hasMore || data.loadingMore;
    return RefreshIndicator(
      onRefresh: notifier.refresh,
      child: ListView.builder(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.xs,
          AppSpacing.lg,
          AppSpacing.xl,
        ),
        itemCount: data.items.length + (showFooter ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= data.items.length) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
              child: Center(
                child: data.loadingMore
                    ? const CircularProgressIndicator()
                    : OutlinedButton.icon(
                        onPressed: notifier.loadMore,
                        icon: const Icon(Icons.expand_more_rounded),
                        label: Text(l10n.shopTypeLoadMore),
                      ),
              ),
            );
          }
          final request = data.items[index];
          return Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: _ShopTypeRequestCard(
              request: request,
              busy: _decidingId != null,
              onApprove: () => _approve(request),
              onReject: () => _reject(request),
            ),
          );
        },
      ),
    );
  }

  String _emptyMessage(AppLocalizations l10n) {
    return switch (_status) {
      'approved' => l10n.shopTypeEmptyApproved,
      'rejected' => l10n.shopTypeEmptyRejected,
      _ => l10n.shopTypeEmptyPending,
    };
  }
}

class _ShopTypeRequestCard extends StatelessWidget {
  const _ShopTypeRequestCard({
    required this.request,
    required this.busy,
    required this.onApprove,
    required this.onReject,
  });

  final ShopTypeRequest request;
  final bool busy;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  /// Chip ink, brightness-aware: the chip paints its text in this
  /// colour on a 12% tint of itself, so the fill colours that read
  /// as accents fail as text (brandGold 2.01:1, brandTeal 2.22:1
  /// in light). Light takes the darker text shades; dark keeps the
  /// bright brand colours, which pass on the dark tint.
  Color _statusColor(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return switch (request.status) {
      ShopTypeRequestStatus.approved =>
        dark ? AppColors.brandTeal : AppColors.brandTealTextLight,
      ShopTypeRequestStatus.rejected => theme.colorScheme.error,
      ShopTypeRequestStatus.pending =>
        dark ? AppColors.brandGold : AppColors.warningTextLight,
      ShopTypeRequestStatus.unknown =>
        dark ? theme.colorScheme.onSurfaceVariant : AppColors.textMutedStrong,
    };
  }

  String _statusLabel(AppLocalizations l10n) {
    return switch (request.status) {
      ShopTypeRequestStatus.approved => l10n.approved,
      ShopTypeRequestStatus.rejected => l10n.rejected,
      ShopTypeRequestStatus.pending => l10n.pending,
      ShopTypeRequestStatus.unknown => request.statusRaw,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final mutedStyle = AppTextStyles.bodySmall.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return AdminCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  request.merchantName,
                  style: AppTextStyles.titleMedium.copyWith(
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              // Bounded so the chip label ellipsises instead of
              // pushing the row wide if a status string is long.
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 180),
                child: AdminStatusChip(
                  label: _statusLabel(l10n),
                  color: _statusColor(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Text(l10n.shopTypeCurrentType, style: mutedStyle),
              const SizedBox(width: AppSpacing.sm),
              // Flexible so the longest type label ("Advertising
              // & Promotion") ellipsises inside its chip instead
              // of overflowing the row at narrow widths or large
              // text scales.
              Flexible(
                child: AdminStatusChip(
                  label: shopTypeLabel(l10n, request.merchantType),
                  // brandViolet is the fill colour: as chip text on
                  // the dark tint it measures 2.74:1, so dark takes
                  // the foreground violet (7.28:1); light keeps the
                  // fill, which passes there (4.75:1).
                  color: theme.brightness == Brightness.dark
                      ? AppColors.brandVioletForeground
                      : AppColors.brandViolet,
                  icon: shopTypeIcon(request.merchantType),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(l10n.shopTypeRequestedActivity, style: mutedStyle),
          const SizedBox(height: AppSpacing.xs),
          Text(
            request.requestedName,
            style: AppTextStyles.titleLarge.copyWith(
              color: theme.colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Icon(
                Icons.schedule_rounded,
                size: 16,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: AppSpacing.xs),
              // Flexible so the submitted line wraps instead of
              // overflowing the row at narrow widths or large
              // text scales.
              Flexible(
                child: Text(
                  l10n.shopTypeSubmittedAt(
                    formatShopTypeRequestDate(request.createdAt),
                  ),
                  style: mutedStyle,
                ),
              ),
            ],
          ),
          if (request.approvedType != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              l10n.shopTypeApprovedType(
                shopTypeLabel(l10n, request.approvedType!),
              ),
              style: AppTextStyles.bodyMedium.copyWith(
                color: theme.colorScheme.onSurface,
              ),
            ),
          ],
          if (request.reviewNote != null && request.reviewNote!.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              l10n.shopTypeReviewNote(request.reviewNote!),
              style: AppTextStyles.bodyMedium.copyWith(
                color: theme.colorScheme.onSurface,
              ),
            ),
          ],
          if (request.reviewedAt != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              l10n.shopTypeReviewedAt(
                formatShopTypeRequestDate(request.reviewedAt),
              ),
              style: mutedStyle,
            ),
          ],
          if (request.isPending) ...[
            const SizedBox(height: AppSpacing.lg),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                FilledButton.icon(
                  key: Key('shopTypeApprove-${request.id}'),
                  onPressed: busy ? null : onApprove,
                  icon: const Icon(Icons.check_rounded),
                  label: Text(l10n.approve),
                ),
                OutlinedButton.icon(
                  key: Key('shopTypeReject-${request.id}'),
                  onPressed: busy ? null : onReject,
                  icon: const Icon(Icons.close_rounded),
                  label: Text(l10n.reject),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Shown before the RPC migration is applied: the feature is not
/// switched on yet, and retrying is the only honest action.
class _ShopTypeUnavailableState extends StatelessWidget {
  const _ShopTypeUnavailableState({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.cloud_off_rounded,
              size: 48,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              l10n.shopTypeUnavailableTitle,
              style: AppTextStyles.titleMedium.copyWith(
                color: theme.colorScheme.onSurface,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              l10n.shopTypeUnavailableBody,
              style: AppTextStyles.bodyMedium.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.lg),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: Text(l10n.retry),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shown when the server refuses the caller (no MERCHANT_EDIT, or
/// the queue's merchants sit outside their region scope).
class _ShopTypeForbiddenState extends StatelessWidget {
  const _ShopTypeForbiddenState({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.lock_outline_rounded,
              size: 48,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              l10n.adminForbiddenTitle,
              style: AppTextStyles.titleMedium.copyWith(
                color: theme.colorScheme.onSurface,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              l10n.adminForbiddenBody,
              style: AppTextStyles.bodyMedium.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.lg),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: Text(l10n.retry),
            ),
          ],
        ),
      ),
    );
  }
}
