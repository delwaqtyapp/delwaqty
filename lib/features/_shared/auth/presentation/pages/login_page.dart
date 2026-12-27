import 'package:delwaqty/core/router/post_auth_route.dart';

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/config/app_mode_provider.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/utils/validators.dart';
import 'package:delwaqty/data/datasources/local/biometric_auth_store.dart';
import 'package:delwaqty/data/datasources/local/shared_preferences_service.dart';
import 'package:delwaqty/core/platform/secure_screen.dart';
import 'package:delwaqty/features/_shared/auth/data/saved_session_service.dart';
import 'package:delwaqty/features/_shared/auth/data/saved_session_store.dart';
import 'package:delwaqty/features/_shared/auth/presentation/widgets/saved_account_card.dart';
import 'package:delwaqty/features/_shared/auth/presentation/widgets/set_password_sheet.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/auth_flags.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/presentation/recovery_state.dart';
import 'package:delwaqty/features/_shared/device_lock/device_lock_provider.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';

import 'dart:async';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage>
    with TickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _passwordFocusNode = FocusNode();
  bool _obscurePassword = true;

  /// Accounts saved with a fingerprint-locked token (every app).
  List<SavedLoginAccount> _sessions = const [];

  /// The phone has an enrolled strong biometric. False until checked, so a
  /// phone without one never shows a fingerprint button or a saved-account
  /// card that cannot work.
  bool _bioAvailable = false;

  /// "Save this account" switch on the form. Turned off by "Not now" on the
  /// enrollment sheet or by the switch itself; always reversible from the form.
  static const _saveOffKey = 'save_account_off_v1';
  bool _saveOff = false;

  /// Returning-user card state. "Use password instead", "Add
  /// another account" or three failed fingerprint tries show the form.
  bool _forceForm = false;
  String? _activeId;
  int _failures = 0;
  bool _autoTried = false;

  SavedLoginAccount? get _active {
    if (_sessions.isEmpty) return null;
    return _sessions.firstWhere(
      (a) => a.userId == _activeId,
      orElse: () => _sessions.last,
    );
  }

  bool get _showCard => _active != null && !_forceForm;

  bool _postLoginHandled = false;

  /// True only after the member pressed a sign-in on this page. A session the
  /// app restored by itself must never open the app lock (#958).
  bool _userSignIn = false;

  late final AnimationController _shakeController;
  late final Animation<double> _shakeAnimation;
  late final AnimationController _fadeController;

  @override
  void initState() {
    super.initState();
    _showPasswordChangedNotice();
    _saveOff = ref.read(sharedPreferencesProvider).getBool(key: _saveOffKey);
    unawaited(_loadSavedAccounts());
    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    _shakeAnimation = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _shakeController, curve: Curves.elasticOut),
    );
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    )..forward();
  }

  @override
  void dispose() {
    unawaited(SecureScreen.set(false));
    _emailController.dispose();
    _passwordController.dispose();
    _passwordFocusNode.dispose();
    _shakeController.dispose();
    _fadeController.dispose();
    super.dispose();
  }

  /// Saved accounts are tokens locked behind the fingerprint; the list holds
  /// labels only. Old stored-password entries (admin, driver, provider) are
  /// wiped here and the first identifier is put in the form, so the next
  /// password sign-in offers the token-based save.
  Future<void> _loadSavedAccounts() async {
    try {
      await _migrateLegacyPasswords();
    } catch (_) {}
    try {
      final store = ref.read(savedSessionStoreProvider);
      final bio = await store.available();
      final sessions = visibleSavedAccounts(await store.accounts(), bio);
      if (mounted) {
        setState(() {
          _bioAvailable = bio;
          _sessions = sessions;
        });
      }
      _maybeAutoPrompt();
      unawaited(SecureScreen.set(sessions.isNotEmpty));
      unawaited(_retryPendingRevokes());
    } catch (_) {}
  }

  Future<void> _migrateLegacyPasswords() async {
    final legacy = ref.read(biometricAuthStoreProvider);
    final prefs = ref.read(sharedPreferencesProvider);
    final ids = await legacy.savedIdentifiers();
    final had = ids.isNotEmpty || await legacy.hasAnyCredentials();
    String? first = ids.isEmpty ? null : ids.first;
    if (had) {
      await legacy.clearAll();
      await prefs.remove(key: 'saved_accounts');
      await prefs.remove(key: 'save_account_declined_v1');
    }
    // The startup migration may already have wiped; it left the identifier.
    first ??= prefs.getString(key: legacyPrefillSlot);
    if (first == null) return;
    await prefs.remove(key: legacyPrefillSlot);
    if (mounted && _emailController.text.isEmpty) _emailController.text = first;
  }

  /// The fingerprint sheet opens once on launch for the card's account.
  void _maybeAutoPrompt() {
    if (_autoTried || !mounted || !_showCard) return;
    final a = _active;
    if (a == null || a.needsSignIn) return;
    _autoTried = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _showCard) unawaited(_signInWithSession(a));
    });
  }

  void _showForm({String? prefill}) {
    setState(() {
      _forceForm = true;
      if (prefill != null) _emailController.text = prefill;
    });
  }

  void _onLogin() async {
    // Retry (snackbar action) and the button can both land here: never start a
    // second sign-in while one is pending.
    if (ref.read(authStateProvider) is AuthLoading) return;
    if (!_formKey.currentState!.validate()) {
      _shakeController.forward(from: 0);
      return;
    }
    _postLoginHandled = false;
    _userSignIn = true;
    unawaited(
      ref
          .read(authStateProvider.notifier)
          .signIn(
            email: _emailController.text.trim(),
            password: _passwordController.text,
          ),
    );
  }

  static bool _isConfirmationRequiredError(String msg) {
    final lower = msg.toLowerCase();
    return lower.contains('not confirmed') ||
        lower.contains('confirm your email') ||
        lower.contains('email_not_confirmed') ||
        lower.contains('email not confirmed');
  }

  Future<void> _offerConfirmationResend() async {
    final l10n = AppLocalizations.of(context);
    final email = _emailController.text.trim();
    final resend = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(l10n.emailConfirmationTitle),
        content: Text(l10n.emailNotConfirmed),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.ok),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.resendActivationEmail),
          ),
        ],
      ),
    );
    if (resend != true || !mounted) return;
    try {
      await ref
          .read(authStateProvider.notifier)
          .resendEmailConfirmation(email: email);
      if (mounted) context.showAppSnackBar(l10n.emailConfirmationSent(email));
    } catch (_) {
      if (mounted) context.showAppSnackBar(l10n.tryAgain);
    }
  }

  /// Saving is opt-in. A account already in secure storage keeps its entry
  /// (the password is refreshed in place); otherwise the user is asked once.
  Future<void> _handlePostLoginSave() => _handleSessionSave();

  /// After ANY successful login (password, Google or a saved
  /// account) offer "Set a password" to password-less accounts, then ask once
  /// to save the account. The saved entry holds a refresh token, never a
  /// password.
  ///
  /// The router sends an authenticated member to /home the moment the state
  /// turns authenticated, and its listener is registered before this page's,
  /// so the first secure-storage read below usually outlives this page. Every
  /// prompt is therefore shown from the navigator's own context, which
  /// survives the page, and the guard is on that context. Guarding on this
  /// page's `mounted` is what silently dropped the save offer: nothing was
  /// stored, the form's switch stayed on, and the fingerprint button kept
  /// answering "sign in once first" to a member who had just done exactly
  /// that.
  Future<void> _handleSessionSave() async {
    final host = Navigator.of(context, rootNavigator: true).context;
    final typed = _emailController.text.trim();
    try {
      final user = ref
          .read(authStateProvider)
          .whenOrNull(authenticated: (u) => u);
      if (user == null) return;
      final store = ref.read(savedSessionStoreProvider);
      final svc = ref.read(savedSessionServiceProvider);
      // Old password-based entries are deleted on the next successful login.
      await _dropLegacyEntry(user.id);
      if (await store.isSaved(user.id)) return;
      // The same window as the save offer below, and the same answer: this
      // prompt is shown from the navigator's context, not the page's, because
      // the router has usually replaced the page by the time the
      // secure-storage read returns. A set-password prompt that never appears
      // is the same failure as the save offer that never appeared.
      if (svc.needsPassword && host.mounted) {
        final set = await showSetPasswordSheet(host, ref);
        if (set && host.mounted) {
          host.showAppSnackBar(
            AppLocalizations.of(host).passwordSetOthersSignedOut,
          );
        }
      }
      final label =
          biometricLoginIdentifier(
            phone: user.phone,
            username: user.username,
            email: user.email,
          ) ??
          typed;
      final token = svc.currentRefreshToken;
      if (label.isEmpty || token == null) return;
      if (_saveOff) return;
      if (!await store.available()) return;
      if (!host.mounted) return;
      final save = await _askSaveAccount(host);
      // Only "Not now" is an answer. A sheet dismissed with the back button or
      // a tap outside used to switch the feature off for good.
      if (save == null) return;
      if (!save) {
        await _setSaveOff(true);
        if (host.mounted) {
          host.showAppSnackBar(AppLocalizations.of(host).saveAccountOffNotice);
        }
        return;
      }
      if (!host.mounted) return;
      final l10n = AppLocalizations.of(host);
      final ok = await store.save(
        userId: user.id,
        label: label,
        refreshToken: svc.currentRefreshToken ?? token,
        promptMessage: l10n.biometricReason,
        name: svc.currentName,
        google: svc.currentIsGoogle,
      );
      if (!host.mounted) return;
      if (ok) {
        host.showAppSnackBar(l10n.accountSaved);
        host.showAppSnackBar(l10n.savedAccountStaysSignedIn);
      } else {
        host.showAppSnackBar(l10n.fingerprintSavedAccountsOff);
      }
      if (mounted) await _loadSavedAccounts();
    } catch (_) {}
  }

  Future<void> _dropLegacyEntry(String userId) async {
    try {
      await ref.read(biometricAuthStoreProvider).clearForUser(userId);
    } catch (_) {}
  }

  /// Sign-ins that were revoked while offline are retried when the login
  /// screen opens; the stored copy is removed once the server confirms.
  Future<void> _retryPendingRevokes() async {
    try {
      final store = ref.read(savedSessionStoreProvider);
      final svc = ref.read(savedSessionServiceProvider);
      for (final e in (await store.pendingRevokes()).entries) {
        if (await svc.revokeRemote(e.value)) {
          await store.clearPendingRevoke(e.key);
        }
      }
    } catch (_) {}
  }

  /// The card's big button: fingerprint, or Google / password when the saved
  /// token is no longer usable.
  void _onCardPrimary(SavedLoginAccount a) {
    if (!a.needsSignIn) {
      unawaited(_signInWithSession(a));
    } else if (a.google) {
      _postLoginHandled = false;
      _userSignIn = true;
      unawaited(ref.read(authStateProvider.notifier).signInWithGoogle());
    } else {
      _showForm(prefill: a.label);
      _passwordFocusNode.requestFocus();
    }
  }

  void _openSwitchSheet() {
    final active = _active;
    if (active == null) return;
    unawaited(
      showSwitchAccountSheet(
        context,
        accounts: _sessions,
        activeId: active.userId,
        onSelect: (a) {
          setState(() {
            _activeId = a.userId;
            _failures = 0;
          });
          if (!a.needsSignIn) unawaited(_signInWithSession(a));
        },
        onRemove: _removeSession,
        onAdd: () {
          _emailController.clear();
          _showForm();
        },
      ),
    );
  }

  /// Fingerprint, then sign in with the saved token. A rejected or missing
  /// token leaves the account on "needs sign-in" with the identifier filled.
  Future<void> _signInWithSession(SavedLoginAccount account) async {
    final l10n = AppLocalizations.of(context);
    void fillOnly() {
      if (!mounted) return;
      _showForm(prefill: account.label);
      _passwordFocusNode.requestFocus();
    }

    void failed() {
      _failures++;
      if (_failures >= 3) fillOnly();
    }

    if (account.needsSignIn) {
      fillOnly();
      return;
    }
    final store = ref.read(savedSessionStoreProvider);
    final res = await store.unlock(
      account.userId,
      promptMessage: l10n.biometricReason,
    );
    if (!mounted) return;
    switch (res.status) {
      case UnlockStatus.ok:
        _postLoginHandled = false;
        _userSignIn = true;
        final ok = await ref
            .read(authStateProvider.notifier)
            .signInWithSavedSession(
              userId: account.userId,
              refreshToken: res.refreshToken!,
            );
        if (!mounted) break;
        if (ok == SavedSignIn.rejected) {
          await _loadSavedAccounts();
          fillOnly();
          context.showAppSnackBar(l10n.savedAccountNeedsPassword);
        } else if (ok == SavedSignIn.network) {
          // The saved token is kept: offline or a server error is retryable.
          context.showAppSnackBar(l10n.networkError, isError: true);
        }
      case UnlockStatus.canceled:
        failed();
      case UnlockStatus.needsSignIn:
        await _loadSavedAccounts();
        fillOnly();
        context.showAppSnackBar(l10n.savedAccountNeedsPassword);
      case UnlockStatus.unavailable:
        context.showAppSnackBar(l10n.biometricFailed);
        failed();
    }
  }

  /// Fingerprint button: one saved account signs in at once; with several,
  /// the picker comes first (each account is its own fingerprint check).
  Future<void> _fingerprintSessions() async {
    final usable = _sessions.where((a) => !a.needsSignIn).toList();
    if (usable.isEmpty) {
      if (_sessions.isNotEmpty) {
        setState(() => _emailController.text = _sessions.first.label);
        _passwordFocusNode.requestFocus();
      } else if (mounted) {
        context.showAppSnackBar(
          AppLocalizations.of(context).biometricSignInFirst,
        );
      }
      return;
    }
    if (usable.length == 1) return _signInWithSession(usable.first);
    final l10n = AppLocalizations.of(context);
    final pick = await showModalBottomSheet<SavedLoginAccount>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                l10n.chooseSavedAccount,
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
            ),
            for (final a in usable)
              ListTile(
                minTileHeight: 56,
                leading: CircleAvatar(child: Text(a.initial.toUpperCase())),
                title: Text(a.label, textDirection: TextDirection.ltr),
                onTap: () => Navigator.pop(ctx, a),
              ),
          ],
        ),
      ),
    );
    if (pick != null && mounted) await _signInWithSession(pick);
  }

  /// Removing a saved account revokes it on the server first (needs the
  /// fingerprint to read the token); offline it is queued and retried.
  Future<void> _removeSession(SavedLoginAccount account) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(l10n.removeAccount),
        content: Text(l10n.removeSessionConfirm(account.displayName)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final store = ref.read(savedSessionStoreProvider);
    var pending = false;
    var notRevoked = account.needsSignIn;
    if (!account.needsSignIn) {
      final res = await store.unlock(
        account.userId,
        promptMessage: l10n.biometricReason,
      );
      if (!mounted) return;
      if (res.status == UnlockStatus.canceled) return;
      final token = res.refreshToken;
      if (res.status == UnlockStatus.ok && token != null) {
        final revoked = await ref
            .read(savedSessionServiceProvider)
            .revokeRemote(token);
        if (!revoked) {
          await store.addPendingRevoke(account.userId, token);
          pending = true;
        }
      } else {
        // Key invalid or token gone: nothing to revoke with.
        notRevoked = true;
      }
    }
    await store.remove(account.userId);
    await _loadSavedAccounts();
    if (mounted) {
      context.showAppSnackBar(
        notRevoked
            ? l10n.accountRemovedNotRevoked
            : pending
            ? l10n.accountRemovedPendingRevoke
            : l10n.accountRemoved,
      );
    }
  }

  Future<void> _setSaveOff(bool off) async {
    if (mounted) setState(() => _saveOff = off);
    try {
      await ref
          .read(sharedPreferencesProvider)
          .saveBool(key: _saveOffKey, value: off);
    } catch (_) {}
  }

  /// The save offer. [host] is the navigator's context, so the sheet does not
  /// vanish with the login page it was started from. True on "Yes, turn on",
  /// false on "Not now", null when the sheet was dismissed.
  Future<bool?> _askSaveAccount(BuildContext host) {
    final l10n = AppLocalizations.of(host);
    {
      return showModalBottomSheet<bool>(
        context: host,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(
                  Icons.fingerprint_rounded,
                  size: 52,
                  color: AppColors.brandPurple,
                ),
                const SizedBox(height: 12),
                Text(
                  l10n.turnOnFingerprintTitle,
                  textAlign: TextAlign.center,
                  style: Theme.of(ctx).textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.saveAccountPromptMessageV2,
                  textAlign: TextAlign.center,
                  style: Theme.of(ctx).textTheme.bodyMedium,
                ),
                const SizedBox(height: 20),
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(l10n.turnOnFingerprintYes),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(l10n.turnOnFingerprintNotNow),
                ),
              ],
            ),
          ),
        ),
      );
    }
  }

  /// After a successful password reset the app restarts its scope on the
  /// login screen; say so once.
  void _showPasswordChangedNotice() {
    if (!RecoveryGate.changedNotice.value) return;
    RecoveryGate.changedNotice.value = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.showAppSnackBar(AppLocalizations.of(context).resetPasswordDone);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final m = AuthCompactMetrics.of(context);
    final authState = ref.watch(authStateProvider);
    final isAdminApp = ref.watch(isAdminAppProvider);
    final isLoading = authState is AuthLoading;

    ref.listen<AuthState>(authStateProvider, (prev, next) {
      next.whenOrNull(
        authenticated: (_) async {
          if (_postLoginHandled) return;
          _postLoginHandled = true;
          final deviceLockNotifier = ref.read(deviceLockProvider.notifier);
          await _handlePostLoginSave();
          if (!mounted) return;
          // Only a sign-in the member started here opens the gate.
          if (_userSignIn) deviceLockNotifier.markUnlocked();
        },
        guest: () => context.go(postAuthRoute(ref.read(appFlavorProvider))),
        error: (msg) {
          _postLoginHandled = false;
          if (_isConfirmationRequiredError(msg)) {
            _offerConfirmationResend();
          } else {
            final kind = classifyAuthFailure(msg);
            final canRetry =
                kind == AuthFailureKind.network ||
                kind == AuthFailureKind.timeout ||
                kind == AuthFailureKind.server;
            context.showAppSnackBar(
              authFailureText(l10n, msg),
              isError: kind != AuthFailureKind.other,
              actionLabel: canRetry ? l10n.retry : null,
              onAction: canRetry ? _onLogin : null,
            );
          }
        },
      );
    });

    return AuthBackdrop(
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedBuilder(
            animation: _shakeAnimation,
            builder: (context, child) {
              final shake =
                  sin(_shakeAnimation.value * 3 * 3.14159) *
                  8 *
                  (1 - _shakeAnimation.value);
              return Transform.translate(
                offset: Offset(shake, 0),
                child: child,
              );
            },
            child: FadeTransition(
              opacity: CurvedAnimation(
                parent: _fadeController,
                curve: Curves.easeOut,
              ),
              child: AuthColumn(
                // Only the customer app can arrive here from another screen
                // (the welcome page pushes login). The admin, merchant and
                // captain apps have no screen behind login, so the back
                // button never shows there, even if a stray route sits under
                // it after a redirect or a lock screen.
                onBack:
                    !isAdminApp &&
                        ref.watch(appFlavorProvider) == AppFlavor.customer &&
                        Navigator.canPop(context)
                    ? () => context.pop()
                    : null,
                children: [
                  const SizedBox(height: 4),
                  // Compact logo factor 0.193 = mockup option B (105 on
                  // 320x568): everything visible including the register
                  // link. CEO decision 2026-12-26 per office instruction:
                  // a visitor screen with no visible way to register is
                  // the wrong screen however good the logo looks.
                  AuthLogo(
                    height: m.logo(
                      full: 210,
                      factor: 0.193,
                      shrinkPerScale: 30,
                    ),
                  ),
                  SizedBox(height: m.gap(20, 8)),
                  if (_showCard) ...[
                    SavedAccountCard(
                      account: _active!,
                      hasOthers: _sessions.length > 1,
                      enabled: !isLoading,
                      onPrimary: () => _onCardPrimary(_active!),
                      onUsePassword: () => _showForm(prefill: _active!.label),
                      onSwitch: _openSwitchSheet,
                      onRemove: () => _removeSession(_active!),
                    ),
                    const SizedBox(height: 22),
                    _buildRegisterLink(l10n),
                    const SizedBox(height: 24),
                  ] else ...[
                    _buildForm(l10n, authState, m),
                    if (!isAdminApp) ...[
                      SizedBox(height: m.gap(22, 10)),
                      _buildSocial(l10n, isLoading, m),
                      SizedBox(height: m.gap(18, 10)),
                      _buildRegisterLink(l10n),
                      if (ref.watch(appFlavorProvider) !=
                          AppFlavor.customer) ...[
                        const SizedBox(height: 10),
                        Text(
                          l10n.authApplicantHint,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AuthTone.of(context).title,
                          ),
                        ),
                      ],
                    ],
                    const SizedBox(height: 24),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSocial(
    AppLocalizations l10n,
    bool isLoading,
    AuthCompactMetrics m,
  ) {
    final facebookOn =
        kFacebookSignInEnabled &&
        ref.watch(authMethodsProvider).asData?.value.facebook == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Divider(color: AuthTone.of(context).soft)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                l10n.authOr,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: AuthTone.of(context).title,
                ),
              ),
            ),
            Expanded(child: Divider(color: AuthTone.of(context).soft)),
          ],
        ),
        SizedBox(height: m.gap(16, 8)),
        AuthWhiteButton(
          label: l10n.authContinueWithGoogle,
          leading: Image.asset(
            'assets/branding/google_logo.png',
            width: 26,
            height: 26,
          ),
          onPressed: isLoading
              ? null
              : () {
                  _userSignIn = true;
                  unawaited(
                    ref.read(authStateProvider.notifier).signInWithGoogle(),
                  );
                },
        ),
        if (facebookOn) ...[
          const SizedBox(height: 10),
          AuthWhiteButton(
            label: l10n.authContinueWithFacebook,
            leading: Image.asset(
              'assets/branding/facebook_logo.png',
              width: 26,
              height: 26,
            ),
            onPressed: isLoading
                ? null
                : () {
                    _userSignIn = true;
                    unawaited(
                      ref.read(authStateProvider.notifier).signInWithFacebook(),
                    );
                  },
          ),
        ],
      ],
    );
  }

  Widget _buildForm(
    AppLocalizations l10n,
    AuthState authState,
    AuthCompactMetrics m,
  ) {
    final isLoading = authState is AuthLoading;
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AuthField(
            controller: _emailController,
            hint: l10n.authLoginIdentifierHint,
            icon: Icons.person_outline_rounded,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            compact: m.active,
            autofillHints: const [AutofillHints.username],
            onSubmitted: (_) => _passwordFocusNode.requestFocus(),
            validator: (v) => AppValidators.loginIdentifier(v),
          ),
          SizedBox(height: m.gap(14, 8)),
          AuthField(
            controller: _passwordController,
            hint: l10n.password,
            icon: Icons.lock_outline_rounded,
            obscure: _obscurePassword,
            focusNode: _passwordFocusNode,
            textInputAction: TextInputAction.done,
            compact: m.active,
            autofillHints: const [AutofillHints.password],
            onSubmitted: (_) => isLoading ? null : _onLogin(),
            validator: (v) => AppValidators.password(v),
            onToggleObscure: () =>
                setState(() => _obscurePassword = !_obscurePassword),
          ),
          SizedBox(height: m.gap(10, 4)),
          Center(
            child: AuthLink(
              l10n.forgotPassword,
              onTap: () => context.push('/forgot-password'),
            ),
          ),
          _buildSaveSwitch(l10n),
          SizedBox(height: m.gap(8, 4)),
          Row(
            children: [
              Expanded(
                child: AuthGradientButton(
                  onPressed: isLoading ? null : _onLogin,
                  isLoading: isLoading,
                  label: l10n.signIn,
                  icon: Icons.login_rounded,
                ),
              ),
              if (_bioAvailable) ...[
                const SizedBox(width: 12),
                _BiometricIconButton(
                  onPressed: isLoading ? null : _fingerprintSessions,
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  /// Always visible on the form so saving an account is never a one-time,
  /// forgotten choice: on means the next successful sign-in offers (or keeps)
  /// the fingerprint-locked save, off means it never asks.
  Widget _buildSaveSwitch(AppLocalizations l10n) {
    return MergeSemantics(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => unawaited(_setSaveOff(!_saveOff)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              Icon(
                Icons.fingerprint_rounded,
                size: 22,
                color: AuthTone.of(context).title,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l10n.saveAccountSwitchLabel,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AuthTone.of(context).title,
                  ),
                ),
              ),
              Switch(
                value: !_saveOff,
                onChanged: (v) => unawaited(_setSaveOff(!v)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRegisterLink(AppLocalizations l10n) {
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 4,
      children: [
        Text(
          l10n.dontHaveAccount,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: AuthTone.of(context).title,
          ),
        ),
        AuthLink(l10n.register, onTap: () => context.push('/register')),
      ],
    );
  }
}

/// Compact gold-accented fingerprint button that sits beside the sign-in
/// button (same 58px height) so biometric users never scroll for it.

/// Fingerprint button beside the sign-in button, same height.
class _BiometricIconButton extends StatelessWidget {
  const _BiometricIconButton({required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: AppLocalizations.of(context).fingerprintLogin,
      child: GestureDetector(
        onTap: onPressed,
        child: Container(
          width: AuthKit.buttonHeight + 6,
          height: AuthKit.buttonHeight + 6,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [AppColors.brandViolet, AppColors.brandPurpleDeep],
            ),
            border: Border(
              top: BorderSide(color: Color(0x59FFFFFF)),
              right: BorderSide(color: Color(0x59FFFFFF)),
              bottom: BorderSide(color: Color(0x59FFFFFF)),
              left: BorderSide(color: Color(0x59FFFFFF)),
            ),
          ),
          child: const Icon(
            Icons.fingerprint_rounded,
            color: Colors.white,
            size: 34,
          ),
        ),
      ),
    );
  }
}

/// Saved accounts the login screen may show. Without a usable strong
/// biometric the card is hidden: the saved tokens stay on the phone (they
/// work again if the fingerprint is enrolled later) and the form is shown.
List<SavedLoginAccount> visibleSavedAccounts(
  List<SavedLoginAccount> accounts,
  bool biometricAvailable,
) => biometricAvailable ? accounts : const [];
