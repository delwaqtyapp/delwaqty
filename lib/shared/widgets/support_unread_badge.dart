import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/features/_shared/notifications/notifications_module.dart';
import 'package:delwaqty/shared/widgets/count_badge.dart';

/// Red count pill for unread support messages. Renders nothing at zero.
class SupportUnreadBadge extends ConsumerWidget {
  const SupportUnreadBadge({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      CountBadge(count: ref.watch(unreadSupportCountProvider).value ?? 0);
}
