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

/// Admin notifications as a floating rounded card anchored under the bell,
/// with All / Unread / Orders tabs. Same data and actions as the glass bubble
/// used by the other apps, and the same pop-in style.
class AdminNotificationsPanel {
  AdminNotificationsPanel._();

  static OverlayEntry? _entry;

  static void open(BuildContext context, {Rect? anchor}) {
    if (_entry != null) return;
    final overlay = Overlay.of(context, rootOverlay: true);
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _PanelOverlay(
        anchor: anchor,
        onDismiss: () {
          entry.remove();
          _entry = null;
        },
      ),
    );
    _entry = entry;
    overlay.insert(entry);
  }

  @visibleForTesting
  static void resetForTesting() {
    _entry?.remove();
    _entry = null;
  }
}

class _PanelOverlay extends StatefulWidget {
  const _PanelOverlay({required this.anchor, required this.onDismiss});
  final Rect? anchor;
  final VoidCallback onDismiss;

  @override
  State<_PanelOverlay> createState() => _PanelOverlayState();
}

class _PanelOverlayState extends State<_PanelOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
    reverseDuration: const Duration(milliseconds: 200),
  )..forward();
  late final CurvedAnimation _pop = CurvedAnimation(
    parent: _c,
    curve: Curves.easeOutBack,
    reverseCurve: Curves.easeInCubic,
  );
  bool _closing = false;

  @override
  void dispose() {
    _pop.dispose();
    _c.dispose();
    super.dispose();
  }

  Future<void> _close([VoidCallback? after]) async {
    if (_closing) return;
    _closing = true;
    await _c.reverse();
    if (!mounted) return;
    widget.onDismiss();
    after?.call();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final size = mq.size;
    const margin = 12.0;
    final width = (size.width - margin * 2).clamp(260.0, 400.0);
    final anchor = widget.anchor;
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    double top = mq.padding.top + 60;
    double left = isRtl ? margin : size.width - width - margin;
    var align = isRtl ? Alignment.topLeft : Alignment.topRight;
    if (anchor != null) {
      top = (anchor.bottom + 8).clamp(mq.padding.top + 8, size.height * 0.5);
      if (anchor.center.dx >= size.width / 2) {
        left = (anchor.right - width).clamp(
          margin,
          size.width - width - margin,
        );
        align = Alignment.topRight;
      } else {
        left = anchor.left.clamp(margin, size.width - width - margin);
        align = Alignment.topLeft;
      }
    }
    final maxH = (size.height - top - mq.padding.bottom - 90).clamp(
      280.0,
      560.0,
    );
    return Material(
      color: Colors.transparent,
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: _close,
              behavior: HitTestBehavior.translucent,
              child: const SizedBox.expand(),
            ),
          ),
          Positioned(
            top: top,
            left: left,
            width: width,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxH),
              child: AnimatedBuilder(
                animation: _pop,
                builder: (context, child) {
                  final t = _pop.value;
                  return Opacity(
                    opacity: t.clamp(0.0, 1.0),
                    child: Transform.scale(
                      scale: 0.35 + 0.65 * t,
                      alignment: align,
                      child: child,
                    ),
                  );
                },
                child: AdminNotificationsPanelBody(onClose: _close),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class AdminNotificationsPanelBody extends ConsumerStatefulWidget {
  const AdminNotificationsPanelBody({super.key, required this.onClose});
  final Future<void> Function([VoidCallback? after]) onClose;

  @override
  ConsumerState<AdminNotificationsPanelBody> createState() => _PanelBodyState();
}

class _PanelBodyState extends ConsumerState<AdminNotificationsPanelBody> {
  int _tab = 0;

  void _refresh() {
    ref.invalidate(unreadCountProvider);
    ref.invalidate(unreadCountStreamProvider);
    ref.invalidate(notificationsProvider);
  }

  Future<void> _open(AppNotification n) async {
    final router = GoRouter.of(context);
    try {
      await ref.read(notificationRepositoryProvider).markAsRead(n.id);
      _refresh();
    } catch (_) {}
    final route = NotificationRouteResolver.safe(
      deepLink: n.deepLink,
      context: AppContext.admin,
    );
    await widget.onClose(() {
      if (route != '/notifications') unawaited(router.push(route));
    });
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
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: Theme.of(context).brightness == Brightness.dark
                  ? 0.42
                  : 0.16,
            ),
            blurRadius: 40,
            offset: const Offset(0, 14),
          ),
        ],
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
                  onPressed: () => widget.onClose(),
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
                  widget.onClose(
                    () => unawaited(router.push('/notifications')),
                  );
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
