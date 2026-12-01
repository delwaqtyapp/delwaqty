import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/features/admin/presentation/providers/work_request_providers.dart';
import 'package:delwaqty/shared/widgets/count_badge.dart';

/// Red pill with the total number of pending work requests (merchant,
/// provider, driver and area-admin applications). Renders nothing at zero.
class WorkRequestsPendingBadge extends ConsumerWidget {
  const WorkRequestsPendingBadge({super.key, this.semanticsLabel});

  final String? semanticsLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final total = ref.watch(pendingWorkRequestTotalProvider);
    return CountBadge(count: total, semanticsLabel: semanticsLabel);
  }
}
