import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/features/admin/sanctions/data/merchant_penalties_admin_api.dart';
import 'package:delwaqty/features/admin/sanctions/domain/entities/admin_merchant_penalty.dart';

/// Review queue for one state filter ('disputed', 'escalated', or null =
/// every state the server returns).
final adminMerchantPenaltiesProvider =
    FutureProvider.family<List<AdminMerchantPenalty>, String?>((ref, state) {
      final api = ref.read(merchantPenaltiesAdminApiProvider);
      return api.listPenalties(state: state);
    });

/// Current merchant ack timeout in hours
/// (`platform_settings.penalty_ack_timeout_hours`).
final penaltyAckTimeoutHoursProvider = FutureProvider<int?>((ref) {
  final api = ref.read(merchantPenaltiesAdminApiProvider);
  return api.ackTimeoutHours();
});
