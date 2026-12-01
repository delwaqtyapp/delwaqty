import 'dart:async';

import 'package:delwaqty/core/router/post_auth_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:local_auth/local_auth.dart';
import 'package:delwaqty/core/config/app_mode_provider.dart';
import 'package:delwaqty/features/_shared/auth/data/saved_session_store.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/device_lock/device_lock_provider.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';

class DeviceUnlockPage extends ConsumerStatefulWidget {
  const DeviceUnlockPage({super.key});

  @override
  ConsumerState<DeviceUnlockPage> createState() => _DeviceUnlockPageState();
}

class _DeviceUnlockPageState extends ConsumerState<DeviceUnlockPage> {
  final LocalAuthentication _localAuth = LocalAuthentication();
  bool _isAuthenticating = false;
  String? _label;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadAccount();
    // Open the fingerprint sheet once on arrival; the button re-opens it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_unlock());
    });
  }

  Future<void> _loadAccount() async {
    try {
      final id = ref.read(persistedSessionUserIdProvider);
      final accounts = await ref.read(savedSessionStoreProvider).accounts();
      final match = accounts.where((a) => a.userId == id);
      if (!mounted || match.isEmpty) return;
      setState(() => _label = match.first.displayName);
    } catch (_) {}
  }

  Future<void> _unlock() async {
    if (_isAuthenticating) return;
    final l10n = AppLocalizations.of(context);
    setState(() {
      _isAuthenticating = true;
      _error = null;
    });
    try {
      final didAuth = await _localAuth.authenticate(
        localizedReason: l10n.biometricReason,
      );
      if (!mounted) return;
      if (!didAuth) {
        setState(() => _isAuthenticating = false);
        return;
      }
      // The restored session is still being checked at cold start. Wait for
      // it with the lock still on, so the gate opens only when the next
      // screen is known and no login flash shows.
      await _awaitAuthResolved();
      if (!mounted) return;
      ref.read(deviceLockProvider.notifier).markUnlocked();
      final signedIn = ref.read(authStateProvider) is AuthAuthenticated;
      final target = !signedIn
          ? '/login'
          : ref.read(isAdminAppProvider)
          ? '/admin'
          : postAuthRoute(ref.read(appFlavorProvider));
      context.go(target);
    } on Exception catch (e) {
      // Branch on the technical text (never rendered), then show a localized
      // sentence: the two failure modes a member can act on differently are
      // "locked out" and "not enrolled", everything else is generic.
      final detail = appErrorDetail(e);
      final message = appErrorMessage(l10n, e);
      if (!mounted) return;
      setState(() {
        _isAuthenticating = false;
        _error = detail.contains('LockedOut') || detail.contains('Too many')
            ? l10n.deviceUnlockLockedOut
            : detail.contains('NotEnrolled')
            ? l10n.deviceUnlockNotEnrolled
            : message;
      });
    }
  }

  Future<void> _awaitAuthResolved() async {
    bool resolved(AuthState a) => a is! AuthInitial && a is! AuthLoading;
    if (resolved(ref.read(authStateProvider))) return;
    final done = Completer<void>();
    final sub = ref.listenManual<AuthState>(authStateProvider, (_, next) {
      if (resolved(next) && !done.isCompleted) done.complete();
    });
    try {
      await done.future.timeout(const Duration(seconds: 8));
    } catch (_) {
    } finally {
      sub.close();
    }
  }

  /// Signs out on this phone (the saved account and its fingerprint login
  /// stay) and opens the sign-in screen. The gate opens ONLY when the phone
  /// really has no session left. If the sign-out did not clear it (storage
  /// unreadable, offline), the lock stays and the member sees why.
  Future<void> _useAnotherAccount() async {
    if (_isAuthenticating) return;
    final l10n = AppLocalizations.of(context);
    setState(() {
      _isAuthenticating = true;
      _error = null;
    });
    try {
      await ref.read(authStateProvider.notifier).signOut();
    } catch (_) {}
    if (!mounted) return;
    ref.invalidate(persistedSessionUserIdProvider);
    final stillSignedIn =
        ref.read(persistedSessionUserIdProvider) != null ||
        ref.read(authStateProvider) is AuthAuthenticated;
    if (stillSignedIn) {
      setState(() {
        _isAuthenticating = false;
        _error = l10n.deviceUnlockSignOutFailed;
      });
      return;
    }
    ref.read(deviceLockProvider.notifier).markUnlocked();
    context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: const Color(0xFF241E44),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: constraints.maxHeight - 48,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 96,
                    height: 96,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        colors: [Color(0xFF7A5CFF), Color(0xFF2DD4BF)],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF7A5CFF).withValues(alpha: 0.3),
                          blurRadius: 30,
                          spreadRadius: 4,
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.lock_open_rounded,
                      color: Colors.white,
                      size: 44,
                    ),
                  ),
                  const SizedBox(height: 28),
                  Text(
                    l10n.deviceUnlockTitle,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.deviceUnlockSubtitle,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.white.withValues(alpha: 0.6),
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (_label != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        _label!,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  const SizedBox(height: 24),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.redAccent.shade200,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  GestureDetector(
                    onTap: _isAuthenticating ? null : _unlock,
                    child: Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF7A5CFF)
                                .withValues(alpha: 0.25),
                            blurRadius: 18,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: _isAuthenticating
                          ? const CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Color(0xFF7A5CFF),
                            )
                          : Icon(
                              Icons.fingerprint_rounded,
                              color: const Color(0xFF7A5CFF)
                                  .withValues(alpha: 0.8),
                              size: 38,
                            ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    l10n.deviceUnlockAction,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Colors.white.withValues(alpha: 0.85),
                    ),
                  ),
                  const SizedBox(height: 32),
                  TextButton(
                    onPressed: _isAuthenticating ? null : _useAnotherAccount,
                    child: Text(
                      l10n.deviceUnlockAnotherAccount,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.55),
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
