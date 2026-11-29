import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/customer/work_with_us/presentation/work_approval_popup.dart';

const _roles = {'driver', 'merchant', 'provider'};

/// A grant counts as new for this long; older badges never celebrate.
const kVerifiedCelebrationWindow = Duration(days: 7);

String verifiedCelebrationKey(User u) =>
    'verified_celebration_shown_${u.id}_${u.verifiedBadgeAt?.millisecondsSinceEpoch}';

/// True when [u] holds a verified badge granted within the window and has a
/// role that can be verified.
bool shouldCelebrateVerified(User u, DateTime now) {
  final at = u.verifiedBadgeAt;
  if (!u.verifiedBadge || at == null || !_roles.contains(u.role)) return false;
  final age = now.difference(at);
  return !age.isNegative && age < kVerifiedCelebrationWindow ||
      (age.isNegative && age > -const Duration(minutes: 5));
}

/// Zero-size gate: shows the verified celebration once per grant.
class VerifiedCelebrationGate extends ConsumerStatefulWidget {
  const VerifiedCelebrationGate({super.key});

  @override
  ConsumerState<VerifiedCelebrationGate> createState() =>
      _VerifiedCelebrationGateState();
}

class _VerifiedCelebrationGateState
    extends ConsumerState<VerifiedCelebrationGate> {
  String? _handled;

  Future<void> _maybeShow(User u) async {
    final key = verifiedCelebrationKey(u);
    if (_handled == key) return;
    _handled = key;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(key) ?? false) return;
      await prefs.setBool(key, true);
    } catch (_) {
      return;
    }
    if (!mounted) return;
    showVerifiedCelebration(context, u.role);
  }

  @override
  Widget build(BuildContext context) {
    final user = ref
        .watch(authStateProvider)
        .whenOrNull(authenticated: (u) => u);
    if (user != null && shouldCelebrateVerified(user, DateTime.now())) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _maybeShow(user);
      });
    }
    return const SizedBox.shrink();
  }
}
