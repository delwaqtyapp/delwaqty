import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/domain/entities/app_notification.dart';
import 'package:delwaqty/features/_shared/notifications/notifications_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/notifications/notification_localizer.dart';
import 'package:delwaqty/shared/notifications/notification_route_resolver.dart';

/// Admin notifications as a bottom sheet with All / Unread / Orders tabs.
/// Same data and actions as the glass bubble used by the other apps.
class AdminNotificationsSheet extends ConsumerStatefulWidget {
  const AdminNotificationsSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const AdminNotificationsSheet(),
    );
  }

  @override
  ConsumerState<AdminNotificationsSheet> createState() =>
      _AdminNotificationsSheetState();
}

class _AdminNotificationsSheetState
    extends ConsumerState<AdminNotificationsSheet> {
  int _tab = 0;

  void _refresh() {
    ref.invalidate(unreadCountProvider);
    ref.invalidate(unreadCountStreamProvider);
    ref.invalidate(notificationsProvider);
  }

  Future<void> _open(AppNotification n) async {
    final router = GoRouter.of(context);
    final nav = Navigator.of(context);
    try {
      await ref.read(notificationRepositoryProvider).markAsRead(n.id);
      _refresh();
    } catch (_) {}
    final route = NotificationRouteResolver.safe(
      deepLink: n.deepLink,
      context: AppContext.admin,
    );
    nav.pop();
    if (route != '/notifications') unawaited(router.push(route));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final async = ref.watch(notificationsProvider);
    final all = async.value ?? const <AppNotification>[];
    final unread = all.where((n) => !n.isRead).toList();
    final shown = switch (_tab) {
      1 => unread,
      2 =>
        all
            .where(
              (n) =>
                  n.type == NotificationType.order ||
                  n.type == NotificationType.payment ||
                  n.type == NotificationType.topupApproved ||
                  n.type == NotificationType.adminTopup,
            )
            .toList(),
      _ => all,
    };
    final tabs = [
      l10n.all,
      '${l10n.adminNotifUnreadTab}${unread.isEmpty ? '' : ' (${unread.length})'}',
      l10n.orders,
    ];

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.82,
      ),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 16, 12),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppColors.brandPurple.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.notifications_none_rounded,
                    color: AppColors.brandPurple,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.notifications,
                        style: Theme.of(context).textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        unread.isEmpty
                            ? l10n.adminNotifAllRead
                            : l10n.adminNotifUnreadCount(unread.length),
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                IconButton.outlined(
                  tooltip: l10n.markAllRead,
                  onPressed: unread.isEmpty
                      ? null
                      : () async {
                          try {
                            await ref
                                .read(notificationRepositoryProvider)
                                .markAllAsRead();
                          } catch (_) {}
                          _refresh();
                        },
                  icon: const Icon(Icons.done_all_rounded),
                ),
                const SizedBox(width: 4),
                IconButton.outlined(
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: AppColors.brandPurple.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  for (var i = 0; i < tabs.length; i++)
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() => _tab = i),
                        behavior: HitTestBehavior.opaque,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          decoration: BoxDecoration(
                            color: _tab == i ? cs.surface : Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            tabs[i],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: _tab == i
                                  ? AppColors.brandPurple
                                  : cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Flexible(
            child: async.isLoading && all.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(32),
                    child: CircularProgressIndicator(),
                  )
                : shown.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      l10n.noNotifications,
                      style: TextStyle(color: cs.onSurfaceVariant),
                    ),
                  )
                : ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: shown.length,
                    separatorBuilder: (_, _) => Divider(
                      height: 1,
                      color: cs.outlineVariant.withValues(alpha: 0.5),
                    ),
                    itemBuilder: (context, i) {
                      final n = shown[i];
                      final color = NotificationLocalizer.typeColor(n.type, cs);
                      return InkWell(
                        onTap: () => _open(n),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: color.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Icon(
                                  NotificationLocalizer.typeIcon(n.type),
                                  color: color,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      NotificationLocalizer.title(context, n),
                                      style: TextStyle(
                                        fontWeight: n.isRead
                                            ? FontWeight.w600
                                            : FontWeight.w800,
                                        fontSize: 15,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      NotificationLocalizer.body(context, n),
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: cs.onSurfaceVariant,
                                        fontSize: 13,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      NotificationLocalizer.formatRelativeTime(
                                        n.createdAt,
                                        l10n,
                                      ),
                                      style: TextStyle(
                                        color: cs.onSurfaceVariant.withValues(
                                          alpha: 0.7,
                                        ),
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (!n.isRead)
                                Container(
                                  margin: const EdgeInsets.only(top: 6),
                                  width: 10,
                                  height: 10,
                                  decoration: const BoxDecoration(
                                    color: AppColors.brandPurple,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.tonal(
                onPressed: () {
                  final router = GoRouter.of(context);
                  Navigator.of(context).pop();
                  unawaited(router.push('/notifications'));
                },
                child: Text(l10n.viewAll),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
