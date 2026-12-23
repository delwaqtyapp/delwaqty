import 'package:delwaqty/core/extensions/context_extensions.dart'
    show TrackedSnackBar;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/shimmer_loading.dart';

/// Status of the verified badge for one member (get_verified_badge_status).
final verifiedBadgeStatusProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>((ref, memberId) async {
      final res = await Supabase.instance.client.rpc(
        'get_verified_badge_status',
        params: {'p_user_id': memberId},
      );
      return Map<String, dynamic>.from(res as Map);
    });

/// Maps a set_verified_badge failure to a plain message.
String verifiedBadgeErrorText(
  AppLocalizations l10n,
  BuildContext context,
  Object error,
) {
  final text = error.toString();
  if (text.contains('DOCUMENTS_INCOMPLETE'))
    return l10n.verifiedBadgeDocsMissing;
  if (text.contains('REVIEW_INCOMPLETE'))
    return l10n.verifiedBadgeReviewIncomplete;
  if (text.contains('Not authorized')) return l10n.verifiedBadgeNoPermission;
  return appErrorText(context, error);
}

/// Admin card: shows the badge state and lets the owner, or an admin the owner
/// gave the verification permission, grant or revoke it.
class VerifiedBadgeSection extends ConsumerWidget {
  const VerifiedBadgeSection({
    super.key,
    required this.memberId,
    required this.role,
  });

  final String memberId;
  final String role;

  static const _badgeRoles = {'driver', 'merchant', 'provider'};

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!_badgeRoles.contains(role)) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final async = ref.watch(verifiedBadgeStatusProvider(memberId));
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ExpansionTile(
        initiallyExpanded: true,
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        leading: const Icon(Icons.verified_rounded, size: 20),
        title: Text(l10n.verifiedBadgeTitle),
        children: [
          async.when(
            loading: () => const ShimmerLoading(child: SizedBox(height: 60)),
            error: (e, _) => Text(l10n.failedToLoad),
            data: (s) {
              final badge = s['badge'] == true;
              final eligible = s['eligible'] == true;
              final canGrant = s['can_grant'] == true;
              final missing =
                  (s['missing_documents'] as List?)
                      ?.map((e) => _docLabel(l10n, e.toString()))
                      .toList() ??
                  const <String>[];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    badge
                        ? l10n.verifiedBadgeGranted
                        : l10n.verifiedBadgeNotGranted,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  if (!badge && s['reviewed'] != true) ...[
                    const SizedBox(height: 6),
                    Text(l10n.verifiedBadgeReviewIncomplete),
                  ],
                  if (!badge && missing.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      l10n.verifiedBadgeMissingDocs(
                        missing.join(l10n.localeName == 'ar' ? '، ' : ', '),
                      ),
                    ),
                  ],
                  if (canGrant) ...[
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: badge || eligible
                          ? () => _run(context, ref, !badge)
                          : null,
                      icon: Icon(
                        badge
                            ? Icons.remove_moderator_outlined
                            : Icons.verified_rounded,
                        size: 16,
                      ),
                      label: Text(
                        badge
                            ? l10n.verifiedBadgeRevoke
                            : l10n.verifiedBadgeGrant,
                      ),
                    ),
                  ] else ...[
                    const SizedBox(height: 6),
                    Text(
                      l10n.verifiedBadgeOwnerOnly,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  String _docLabel(AppLocalizations l10n, String key) => switch (key) {
    'id_card' => l10n.verifiedBadgeDocIdCard,
    'driving_license' => l10n.verifiedBadgeDocDrivingLicense,
    'trade_license' => l10n.verifiedBadgeDocTradeLicense,
    'commercial_register' => l10n.verifiedBadgeDocCommercialRegister,
    _ => key,
  };

  Future<void> _run(BuildContext context, WidgetRef ref, bool grant) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await Supabase.instance.client.rpc(
        'set_verified_badge',
        params: {'p_user_id': memberId, 'p_grant': grant},
      );
      ref.invalidate(verifiedBadgeStatusProvider(memberId));
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(l10n.verifiedBadgeDone)),
      );
    } catch (e) {
      if (!context.mounted) return;
      messenger.showTrackedSnackBar(
        SnackBar(content: Text(verifiedBadgeErrorText(l10n, context, e))),
      );
    }
  }
}
