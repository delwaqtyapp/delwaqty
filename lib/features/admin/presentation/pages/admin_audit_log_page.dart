import 'dart:async';

import 'package:delwaqty/shared/widgets/genie_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' as intl;
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/features/admin/domain/entities/admin_models.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/admin/admin_providers.dart';
import 'package:delwaqty/shared/widgets/app_loader.dart';
import 'package:delwaqty/shared/widgets/premium_empty_state.dart';

/// Audit trail.
///
/// Every moderation and finance RPC writes to `activity_logs`, and
/// `getRecentActivity` + `recentActivityProvider` already existed — but no
/// page consumed the provider, so the console had no audit view at all
/// despite the database recording every administrative action.
class AdminAuditLogPage extends ConsumerStatefulWidget {
  const AdminAuditLogPage({super.key});

  @override
  ConsumerState<AdminAuditLogPage> createState() => _AdminAuditLogPageState();
}

class _AdminAuditLogPageState extends ConsumerState<AdminAuditLogPage> {
  String _filter = '';
  // Page size, not a fixed cap: grows by 20 on every load-more tap and the
  // repository ranges [offset, offset + limit) server-side (F38).
  int _limit = 20;
  Timer? _debounce;

  AdminAuditQuery get _query => AdminAuditQuery(
    search: _filter.trim().isEmpty ? null : _filter.trim(),
    limit: _limit,
  );

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final logsAsync = ref.watch(recentActivityProvider(_query));

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.auditLog),
        actions: [
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(recentActivityProvider(_query)),
          ),
        ],
      ),
      body: logsAsync.when(
        loading: () => const Center(child: AppLoaderCircular()),
        error: (e, _) => PremiumEmptyState(
          art: GenieKind.error,
          icon: Icons.error_outline,
          title: l10n.error,
          message: l10n.failedToLoad,
          actionLabel: l10n.retry,
          onAction: () => ref.invalidate(recentActivityProvider(_query)),
        ),
        data: (logs) {
          if (logs.isEmpty) {
            return PremiumEmptyState(
              art: GenieKind.auditLog,
              icon: Icons.history_rounded,
              title: l10n.noAuditEntries,
              message: l10n.noAuditEntriesDescription,
            );
          }

          // Search already ran server-side (F38); the list below is the
          // server page. A load failure reaches the error branch above
          // now that AdminService rethrows instead of returning [] (F33),
          // so an empty list really means no entries.
          final hasMore = logs.length >= _limit;
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: TextField(
                  onChanged: (v) {
                    _debounce?.cancel();
                    _debounce = Timer(const Duration(milliseconds: 400), () {
                      setState(() {
                        _filter = v;
                        _limit = 20;
                      });
                    });
                  },
                  decoration: InputDecoration(
                    hintText: l10n.searchAudit,
                    prefixIcon: const Icon(Icons.search),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () async =>
                      ref.invalidate(recentActivityProvider(_query)),
                  child: ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    itemCount: logs.length + (hasMore ? 1 : 0),
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (context, index) {
                      if (index >= logs.length) {
                        return FilledButton.tonalIcon(
                          onPressed: () => setState(() => _limit += 20),
                          icon: const Icon(Icons.expand_more_rounded),
                          label: Text(l10n.loadMore),
                        );
                      }
                      return _LogTile(log: logs[index]);
                    },
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _LogTile extends StatelessWidget {
  const _LogTile({required this.log});

  final AdminActivityLog log;

  @override
  Widget build(BuildContext context) {
    final isDestructive = _isDestructive(log.action);
    final color = isDestructive ? AppColors.errorLight : AppColors.brandPurple;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: color.withValues(alpha: 0.18)),
      ),
      child: ListTile(
        dense: true,
        leading: CircleAvatar(
          radius: 18,
          backgroundColor: color.withValues(alpha: 0.12),
          child: Icon(_icon(log.action), size: 18, color: color),
        ),
        // An action with no localized label is a code, and it is shown as one:
        // a tinted chip with the raw code inside reads as "this is a code",
        // where plain text reads as a failed translation. No monospace family
        // is requested - the app does not bundle one, and an unknown family
        // renders as empty boxes rather than as a code.
        title: _isMappedAction(log.action)
            ? Text(
                _actionLabel(AppLocalizations.of(context), log.action),
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              )
            : Align(
                alignment: AlignmentDirectional.centerStart,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    log.action,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                      letterSpacing: 0.3,
                      color: color,
                    ),
                  ),
                ),
              ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _resourceLabel(AppLocalizations.of(context), log.resource),
              style: const TextStyle(fontSize: 11),
            ),
            Text(
              intl.DateFormat('yyyy/MM/dd HH:mm')
                  .format(log.timestamp.toLocal()),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 10),
            ),
          ],
        ),
        isThreeLine: true,
        trailing: (log.details ?? '').isEmpty
            ? null
            : Tooltip(
                message: log.details!,
                child: Icon(Icons.tag_rounded, size: 16, color: color),
              ),
      ),
    );
  }

  // Localized label for known audit actions; unknown keys are
  // humanized so a raw snake_case code never shows in Arabic.
  static bool _isMappedAction(String action) =>
      action == 'commission_rate_updated' || action == 'role_updated';

  static String _actionLabel(AppLocalizations l10n, String action) {
    switch (action) {
      case 'commission_rate_updated':
        return l10n.auditCommissionRateUpdated;
      case 'role_updated':
        return l10n.roleUpdated;
      default:
        return _humanize(action);
    }
  }

  // Known resource types are localized; the rest of the path (a
  // category or entity name) is humanized.
  static String _resourceLabel(AppLocalizations l10n, String resource) {
    // A row like "settlement:9f2c1b40-1a2b-4c3d-9e8f-7a6b5c4d3e2f" printed a
    // full uuid across three lines: unreadable, and useless for scanning a
    // log. The type and the first eight characters identify the row; the full
    // value stays in the tooltip so it is still recoverable.
    final colon = resource.indexOf(':');
    final head = colon == -1 ? resource : resource.substring(0, colon);
    final tail = colon == -1 ? '' : resource.substring(colon + 1);
    final parts = head.split('/');
    final typeLabel = switch (parts.first) {
      'service_category' => l10n.auditResourceServiceCategory,
      _ => _humanize(parts.first),
    };
    final label = parts.length == 1
        ? typeLabel
        : [typeLabel, ...parts.skip(1).map(_humanize)].join(' › ');
    if (tail.isEmpty) return label;
    final shortId = tail.length > 8 ? tail.substring(0, 8) : tail;
    return '$label › $shortId';
  }

  static String _humanize(String raw) =>
      raw.replaceAll('/', ' › ').replaceAll('_', ' ').trim();

  static bool _isDestructive(String action) {
    final a = action.toLowerCase();
    return a.contains('delete') ||
        a.contains('ban') ||
        a.contains('suspend') ||
        a.contains('reject') ||
        a.contains('restrict') ||
        a.contains('deactivat');
  }

  static IconData _icon(String action) {
    final a = action.toLowerCase();
    if (a.contains('delete')) return Icons.delete_outline_rounded;
    if (a.contains('create') || a.contains('add')) {
      return Icons.add_circle_outline_rounded;
    }
    if (a.contains('update') || a.contains('edit')) {
      return Icons.edit_outlined;
    }
    if (a.contains('ban') || a.contains('suspend') || a.contains('reject')) {
      return Icons.block_rounded;
    }
    if (a.contains('approve') || a.contains('grant')) {
      return Icons.check_circle_outline_rounded;
    }
    if (a.contains('login') || a.contains('sign')) {
      return Icons.login_rounded;
    }
    return Icons.history_rounded;
  }
}
