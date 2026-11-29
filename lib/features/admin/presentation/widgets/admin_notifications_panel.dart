import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/domain/entities/app_notification.dart';
import 'package:delwaqty/domain/repositories/notification_repository.dart';
import 'package:delwaqty/features/_shared/notifications/notifications_module.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/notifications/notification_localizer.dart';
import 'package:delwaqty/shared/notifications/notification_route_resolver.dart';
import 'package:delwaqty/shared/widgets/animated_feedback.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';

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
    final width = (size.width * 0.84).clamp(270.0, 340.0);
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
    return BackButtonListener(
      onBackButtonPressed: () async {
        unawaited(_close());
        return true;
      },
      child: Material(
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

  Future<void> _bulk(Future<BulkNotificationResult> Function() run) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final msg = AppLocalizations.of(context).somethingWentWrong;
    var failed = false;
    try {
      final result = await run();
      failed = !result.completed;
    } catch (_) {
      failed = true;
    }
    _refresh();
    if (failed) {
      messenger?.showTrackedSnackBar(SnackBar(content: Text(msg)));
    }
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
    final tabs = [l10n.all, l10n.adminNotifUnreadTab, l10n.orders];

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.14),
            blurRadius: 44,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(26),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 40, sigmaY: 40),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.34)
                  : Colors.white.withValues(alpha: 0.62),
              borderRadius: BorderRadius.circular(26),
              border: Border.all(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.14)
                    : Colors.black.withValues(alpha: 0.06),
                width: 0.5,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 10, 10),
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: cs.primary.withValues(alpha: 0.14),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.notifications_rounded,
                          size: 18,
                          color: cs.primary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                l10n.notifications,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                            ),
                            if (unread.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: cs.error,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  unread.length > 99
                                      ? '99+'
                                      : '${unread.length}',
                                  style: Theme.of(context).textTheme.labelSmall
                                      ?.copyWith(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w700,
                                      ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: l10n.markAllRead,
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.done_all_rounded, size: 19),
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        onPressed: unread.isEmpty
                            ? null
                            : () => _bulk(
                                () => ref
                                    .read(notificationRepositoryProvider)
                                    .markAllAsRead(),
                              ),
                      ),
                      IconButton(
                        tooltip: l10n.deleteAllNotifications,
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.delete_sweep_rounded, size: 19),
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        onPressed: all.isEmpty
                            ? null
                            : () async {
                                final ok = await showAnimatedConfirmDialog(
                                  context,
                                  title: l10n.deleteAllNotifications,
                                  message: l10n.deleteAllNotificationsConfirm,
                                  confirmLabel: l10n.deleteAllNotifications,
                                  cancelLabel: l10n.cancel,
                                );
                                if (!ok || !mounted) return;
                                await _bulk(
                                  () => ref
                                      .read(notificationRepositoryProvider)
                                      .clearAll(),
                                );
                              },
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
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: _tab == i
                                      ? cs.surface
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                alignment: Alignment.center,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    tabs[i],
                                    maxLines: 1,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: _tab == i
                                          ? AppColors.brandPurple
                                          : cs.onSurfaceVariant,
                                    ),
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
                            final color = NotificationLocalizer.typeColor(
                              n.type,
                              cs,
                            );
                            return InkWell(
                              onTap: () => _open(n),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 14,
                                ),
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
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            NotificationLocalizer.title(
                                              context,
                                              n,
                                            ),
                                            style: TextStyle(
                                              fontWeight: n.isRead
                                                  ? FontWeight.w600
                                                  : FontWeight.w800,
                                              fontSize: 15,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            NotificationLocalizer.body(
                                              context,
                                              n,
                                            ),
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
                                              color: cs.onSurfaceVariant
                                                  .withValues(alpha: 0.7),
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
                Divider(
                  height: 0.5,
                  thickness: 0.5,
                  color: cs.onSurface.withValues(alpha: 0.08),
                ),
                InkWell(
                  onTap: () {
                    final router = GoRouter.of(context);
                    widget.onClose(
                      () => unawaited(router.push('/notifications')),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          l10n.viewAll,
                          style: Theme.of(context).textTheme.labelLarge
                              ?.copyWith(
                                color: cs.primary,
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                        const SizedBox(width: 6),
                        Icon(
                          Icons.open_in_new_rounded,
                          size: 16,
                          color: cs.primary,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
