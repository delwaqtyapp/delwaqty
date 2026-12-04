import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/config/app_mode_provider.dart';
import 'package:delwaqty/core/router/post_auth_route.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/shared/widgets/delwa_intro_cinematic.dart';

/// Splash: plays the intro, then navigates exactly once — only after the
/// auth restore has settled (T3/T4, 2026-12-04).
///
/// The intro used to force `go('/login')` the moment its animation ended,
/// while the restore was still running; the redirect then treated the
/// undecided state as signed-out (`/welcome`) and, once the session
/// resolved, forced `/home` — the welcome/login flash on every cold start,
/// and any deep link losing its target. Now the splash waits for both the
/// intro AND a settled auth state, then routes once to the settled
/// destination. If the restore hangs (offline backend), a 25s safety timer
/// sends the member to `/welcome`; the redirect sends a late-authenticated
/// member on from there, so nobody is stranded.
class SplashPage extends ConsumerStatefulWidget {
  const SplashPage({super.key});

  @override
  ConsumerState<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends ConsumerState<SplashPage> {
  bool _introDone = false;
  bool _navigated = false;
  Timer? _settleTimer;

  @override
  void dispose() {
    _settleTimer?.cancel();
    super.dispose();
  }

  void _onIntroFinished() {
    if (_introDone) return;
    _introDone = true;
    _settleTimer = Timer(const Duration(seconds: 25), () {
      if (mounted && !_navigated) _goToWelcome();
    });
    _maybeNavigate();
  }

  void _maybeNavigate() {
    if (!_introDone || _navigated) return;
    final target = _targetFor(ref.read(authStateProvider));
    // Restore still settling: keep waiting on the splash.
    if (target == null) return;
    _navigated = true;
    _settleTimer?.cancel();
    if (!mounted) return;
    context.go(target);
  }

  void _goToWelcome() {
    if (_navigated) return;
    _navigated = true;
    _settleTimer?.cancel();
    if (!mounted) return;
    context.go('/welcome');
  }

  /// The settled destination for an auth state, or null while the restore
  /// has not settled. Mirrors the router redirect's settled-state mapping.
  String? _targetFor(AuthState authState) {
    if (authState is AuthAuthenticated || authState is AuthGuest) {
      return postAuthRoute(ref.read(appFlavorProvider));
    }
    if (authState is AuthUnauthenticated) {
      return '/welcome';
    }
    if (authState is AuthPendingVerification) {
      return '/pending-verification';
    }
    if (authState is AuthEmailConfirmationRequired ||
        authState is AuthPhoneVerification) {
      return '/register';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authStateProvider, (previous, next) {
      _maybeNavigate();
    });
    return DelwaIntroScene(onFinished: _onIntroFinished);
  }
}
