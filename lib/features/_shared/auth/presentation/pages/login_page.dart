import 'package:delwaqty/core/router/post_auth_route.dart';

import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:local_auth/local_auth.dart';
import 'package:delwaqty/core/config/app_mode_provider.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/utils/validators.dart';
import 'package:delwaqty/data/datasources/local/biometric_auth_store.dart';
import 'package:delwaqty/data/datasources/local/shared_preferences_service.dart';
import 'package:delwaqty/core/platform/secure_screen.dart';
import 'package:delwaqty/domain/entities/user.dart';
import 'package:delwaqty/features/_shared/auth/data/saved_session_service.dart';
import 'package:delwaqty/features/_shared/auth/data/saved_session_store.dart';
import 'package:delwaqty/features/_shared/auth/presentation/widgets/saved_account_card.dart';
import 'package:delwaqty/features/_shared/auth/presentation/widgets/set_password_sheet.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/domain/saved_account.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/presentation/recovery_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/widgets/saved_accounts_popup.dart';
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
  bool _biometricAvailable = false;
  List<SavedAccount> _savedAccounts = const [];

  /// Customer app only: accounts saved with a fingerprint-locked token.
  List<SavedLoginAccount> _sessions = const [];
  bool get _isCustomer => ref.read(appFlavorProvider) == AppFlavor.customer;

  /// Returning-user card state (customer app). "Use password instead", "Add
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

  bool get _showCard => _isCustomer && _active != null && !_forceForm;

  bool _postLoginHandled = false;
  bool _askedSaveThisLogin = false;

  /// True only while a password sign-in started on this page is in flight.
  /// Google and other sign-ins never set it, so they never reach the save.
  bool _passwordSignInPending = false;
  String? _pendingBiometricUserId;
  final LocalAuthentication _localAuth = LocalAuthentication();
  late final AnimationController _shakeController;
  late final Animation<double> _shakeAnimation;
  late final AnimationController _fadeController;

  @override
  void initState() {
    super.initState();
    _showPasswordChangedNotice();
    _loadSavedAccounts().then((_) => _checkBiometric());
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

  /// Saved accounts are the identifiers kept in secure storage. Only the
  /// label entries are read here, never a password.
  Future<void> _loadSavedAccounts() async {
    try {
      final ids = await ref.read(biometricAuthStoreProvider).savedIdentifiers();
      if (_isCustomer) {
        final store = ref.read(savedSessionStoreProvider);
        final sessions = await store.accounts();
        if (mounted) setState(() => _sessions = sessions);
        _maybeAutoPrompt();
        unawaited(SecureScreen.set(sessions.isNotEmpty || ids.isNotEmpty));
        unawaited(_retryPendingRevokes());
        // Old password-based entries stay usable until the next login
        // upgrades them to a token entry.
        final known = sessions.map((a) => a.label.toLowerCase()).toSet();
        ids.removeWhere((id) => known.contains(id.toLowerCase()));
      }
      if (mounted) {
        setState(
          () =>
              _savedAccounts = [for (final id in ids) SavedAccount(email: id)],
        );
      }
    } catch (_) {}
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

  Future<void> _checkBiometric() async {
    try {
      final canCheck = await _localAuth.canCheckBiometrics;
      final hasCreds =
          _sessions.isNotEmpty ||
          await ref.read(biometricAuthStoreProvider).hasAnyCredentials();
      if (mounted) {
        setState(() {
          _biometricAvailable = canCheck && hasCreds;
        });
      }
    } catch (_) {}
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
    _askedSaveThisLogin = false;
    _passwordSignInPending = true;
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
  Future<void> _handlePostLoginSave() async {
    if (_isCustomer) return _handleSessionSave();
    final viaPassword = _passwordSignInPending;
    _passwordSignInPending = false;
    if (!viaPassword) return;
    final identifier = _emailController.text.trim();
    final biometricStore = ref.read(biometricAuthStoreProvider);
    try {
      final user = ref
          .read(authStateProvider)
          .whenOrNull(authenticated: (u) => u);
      // Google / other non-password sign-ins have no password: leave any
      // saved entry untouched and never ask.
      if (user == null ||
          identifier.isEmpty ||
          _passwordController.text.isEmpty) {
        return;
      }
      final alreadySaved = await biometricStore.credentialsFor(user.id) != null;
      var save = alreadySaved;
      if (!alreadySaved && !_wasDeclined(identifier) && mounted) {
        _askedSaveThisLogin = true;
        save = await _askSaveAccount() ?? false;
        if (!save) await _rememberDecline(identifier);
      }
      if (!save) return;
      await biometricStore.saveCredentials(
        userId: user.id,
        identifier: identifier,
        password: _passwordController.text,
      );
      if (!alreadySaved && mounted) {
        context.showAppSnackBar(AppLocalizations.of(context).accountSaved);
      }
      if (mounted) setState(() => _biometricAvailable = true);
      await _loadSavedAccounts();
    } catch (_) {}
  }

  /// Customer app: after ANY successful login (password, Google or a saved
  /// account) offer "Set a password" to password-less accounts, then ask once
  /// to save the account. The saved entry holds a refresh token, never a
  /// password.
  Future<void> _handleSessionSave() async {
    final typed = _emailController.text.trim();
    _passwordSignInPending = false;
    try {
      final user = ref
          .read(authStateProvider)
          .whenOrNull(authenticated: (u) => u);
      if (user == null) return;
      final store = ref.read(savedSessionStoreProvider);
      // Old password-based entries are deleted on the next successful login.
      await _dropLegacyEntry(user.id);
      if (await store.isSaved(user.id)) return;
      final svc = ref.read(savedSessionServiceProvider);
      if (svc.needsPassword && mounted) {
        _askedSaveThisLogin = true;
        final set = await showSetPasswordSheet(context, ref);
        if (set && mounted) {
          context.showAppSnackBar(
            AppLocalizations.of(context).passwordSetOthersSignedOut,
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
      if (label.isEmpty || token == null || !mounted) return;
      if (_wasDeclined(label)) return;
      if (!await store.available()) return;
      _askedSaveThisLogin = true;
      final save = await _askSaveAccount() ?? false;
      if (!save) {
        await _rememberDecline(label);
        return;
      }
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      final ok = await store.save(
        userId: user.id,
        label: label,
        refreshToken: svc.currentRefreshToken ?? token,
        promptMessage: l10n.biometricReason,
        name: svc.currentName,
        google: svc.currentIsGoogle,
      );
      if (!mounted) return;
      if (ok) {
        context.showAppSnackBar(l10n.accountSaved);
        context.showAppSnackBar(l10n.savedAccountStaysSignedIn);
      } else {
        context.showAppSnackBar(l10n.fingerprintSavedAccountsOff);
      }
      await _loadSavedAccounts();
      await _checkBiometric();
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
    await _checkBiometric();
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

  static const _declinedKey = 'save_account_declined_v1';

  bool _wasDeclined(String identifier) {
    try {
      final raw = ref
          .read(sharedPreferencesProvider)
          .getString(key: _declinedKey);
      if (raw == null) return false;
      return (jsonDecode(raw) as List).contains(identifier.toLowerCase());
    } catch (_) {
      return false;
    }
  }

  Future<void> _rememberDecline(String identifier) async {
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      final raw = prefs.getString(key: _declinedKey);
      final list = raw == null ? <dynamic>[] : (jsonDecode(raw) as List);
      final id = identifier.toLowerCase();
      if (!list.contains(id)) list.add(id);
      await prefs.saveString(key: _declinedKey, value: jsonEncode(list));
    } catch (_) {}
  }

  Future<bool?> _askSaveAccount() {
    final l10n = AppLocalizations.of(context);
    if (_isCustomer) {
      return showModalBottomSheet<bool>(
        context: context,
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
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(l10n.saveAccountPromptTitle),
        content: Text(l10n.saveAccountPromptMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.saveAccountNoThanks),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.saveAccount),
          ),
        ],
      ),
    );
  }

  Future<void> _openSavedAccounts(BuildContext buttonContext) async {
    final box = buttonContext.findRenderObject() as RenderBox;
    final origin = box.localToGlobal(Offset.zero);
    final choice = await showSavedAccountsPopup(
      context: context,
      anchor: origin & box.size,
      accounts: _savedAccounts,
    );
    if (choice == null || !mounted) return;
    if (choice.remove) {
      await _confirmRemoveAccount(choice.account);
    } else {
      await _signInWithSavedAccount(choice.account);
    }
  }

  /// Tap on a saved account: device unlock first, then sign in with the
  /// password held in secure storage. Without a device lock, only the
  /// identifier is filled.
  Future<void> _signInWithSavedAccount(SavedAccount account) async {
    final l10n = AppLocalizations.of(context);
    final store = ref.read(biometricAuthStoreProvider);
    final creds = await store.credentialsForIdentifier(account.email);
    if (!mounted) return;
    void fillOnly() {
      if (!mounted) return;
      setState(() => _emailController.text = account.email);
      _passwordFocusNode.requestFocus();
    }

    if (creds == null) {
      fillOnly();
      return;
    }
    try {
      if (!await _localAuth.isDeviceSupported()) {
        fillOnly();
        return;
      }
      final ok = await _localAuth.authenticate(
        localizedReason: l10n.biometricReason,
      );
      if (!ok || !mounted) return;
      _emailController.text = creds.identifier;
      _passwordController.text = creds.password;
      _postLoginHandled = false;
      _pendingBiometricUserId = creds.userId;
      _passwordSignInPending = true;
      unawaited(
        ref
            .read(authStateProvider.notifier)
            .signIn(email: creds.identifier, password: creds.password),
      );
    } on Exception {
      if (mounted) context.showAppSnackBar(l10n.biometricFailed);
    }
  }

  Future<void> _handlePostLoginNavigation(User user) async {
    if (!mounted) return;
    // One dialog per login: skip the fingerprint offer right after the
    // save-account question.
    if (_biometricAvailable &&
        !user.isBiometricEnabled &&
        !_askedSaveThisLogin) {
      await _offerBiometricEnrollment(user);
    }
  }

  Future<void> _offerBiometricEnrollment(User user) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(l10n.enableBiometricPromptTitle),
        content: Text(l10n.enableBiometricPromptMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.enableBiometricLater),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.enableBiometricConfirm),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    unawaited(
      ref
          .read(authStateProvider.notifier)
          .updateBiometricEnabled(enabled: true)
          .catchError((_) {}),
    );
    if (mounted) {
      messenger.showTrackedSnackBar(
        SnackBar(
          content: Text(l10n.fingerprintEnabled),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _authenticateWithBiometric() async {
    if (_isCustomer && _sessions.isNotEmpty) return _fingerprintSessions();
    final l10n = AppLocalizations.of(context);
    final store = ref.read(biometricAuthStoreProvider);

    final email = _emailController.text.trim();
    BiometricCredentials? credentials;
    if (email.isNotEmpty) {
      credentials = await store.credentialsForIdentifier(email);
    }
    credentials ??= await store.activeCredentials();
    credentials ??= await _pickCredentialsFromAll();

    if (credentials == null) {
      if (mounted) context.showAppSnackBar(l10n.biometricSignInFirst);
      return;
    }
    try {
      var didAuth = false;
      try {
        didAuth = await _localAuth.authenticate(
          localizedReason: l10n.biometricReason,
          biometricOnly: true,
        );
      } on Exception {
        didAuth = await _localAuth.authenticate(
          localizedReason: l10n.biometricReason,
        );
      }
      if (!didAuth || !mounted) return;
      _emailController.text = credentials.identifier;
      _passwordController.text = credentials.password;
      _postLoginHandled = false;
      _pendingBiometricUserId = credentials.userId;
      _passwordSignInPending = true;
      unawaited(
        ref
            .read(authStateProvider.notifier)
            .signIn(
              email: credentials.identifier,
              password: credentials.password,
            ),
      );
    } on Exception catch (e) {
      if (!mounted) return;
      final isNotEnrolled =
          e.toString().contains('noAvailableEnrollment') ||
          e.toString().contains('NotEnrolled');
      final message = isNotEnrolled
          ? l10n.biometricNotEnrolled
          : l10n.biometricFailed;
      context.showAppSnackBar(message);
    }
  }

  Future<BiometricCredentials?> _pickCredentialsFromAll() async {
    final store = ref.read(biometricAuthStoreProvider);
    final userIds = await store.allUserIds();
    for (final uid in userIds) {
      final creds = await store.credentialsFor(uid);
      if (creds != null) return creds;
    }
    return null;
  }

  Future<void> _confirmRemoveAccount(SavedAccount account) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(l10n.removeAccount),
        content: Text(l10n.removeSavedAccountConfirm(account.email)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final store = ref.read(biometricAuthStoreProvider);
    final creds = await store.credentialsForIdentifier(account.email);
    if (creds != null) await store.clearForUser(creds.userId);
    await _loadSavedAccounts();
    await _checkBiometric();
    if (mounted) context.showAppSnackBar(l10n.accountRemoved);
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
    final authState = ref.watch(authStateProvider);
    final isAdminApp = ref.watch(isAdminAppProvider);
    final isLoading = authState is AuthLoading;

    ref.listen<AuthState>(authStateProvider, (prev, next) {
      next.whenOrNull(
        authenticated: (user) async {
          if (_postLoginHandled) return;
          _postLoginHandled = true;
          _pendingBiometricUserId = null;
          final deviceLockNotifier = ref.read(deviceLockProvider.notifier);
          await _handlePostLoginSave();
          if (!mounted) return;
          deviceLockNotifier.markUnlocked();
          await _handlePostLoginNavigation(user);
        },
        guest: () => context.go(postAuthRoute(ref.read(appFlavorProvider))),
        error: (msg) {
          _postLoginHandled = false;
          _passwordSignInPending = false;
          final pendingBiometricUserId = _pendingBiometricUserId;
          _pendingBiometricUserId = null;
          if (pendingBiometricUserId != null) {
            ref
                .read(authStateProvider.notifier)
                .invalidateBiometricCredentials(userId: pendingBiometricUserId);
            _checkBiometric();
            context.showAppSnackBar(l10n.biometricStaleCredentials);
          } else if (_isConfirmationRequiredError(msg)) {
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
                // Only when there is a screen to go back to (the customer
                // welcome page pushes login). When login is the root (admin,
                // driver, provider, or a redirect), there is no back button.
                onBack: Navigator.canPop(context) ? () => context.pop() : null,
                children: [
                  const SizedBox(height: 4),
                  const AuthLogo(height: 210),
                  const SizedBox(height: 20),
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
                    _buildForm(l10n, authState),
                    if (!isAdminApp) ...[
                      const SizedBox(height: 22),
                      _buildSocial(l10n, isLoading),
                      const SizedBox(height: 18),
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
          // Overlay in the empty corner opposite the back button: takes no
          // layout space and moves nothing in the login form.
          if (_savedAccounts.isNotEmpty && !_isCustomer)
            PositionedDirectional(
              top: 4,
              end: 20,
              child: Builder(
                builder: (btnContext) => _SavedAccountsButton(
                  onPressed: isLoading
                      ? null
                      : () => _openSavedAccounts(btnContext),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSocial(AppLocalizations l10n, bool isLoading) {
    final facebookOn =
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
        const SizedBox(height: 16),
        AuthWhiteButton(
          label: l10n.authContinueWithGoogle,
          leading: Image.asset(
            'assets/branding/google_logo.png',
            width: 26,
            height: 26,
          ),
          onPressed: isLoading
              ? null
              : () => ref.read(authStateProvider.notifier).signInWithGoogle(),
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
                : () =>
                      ref.read(authStateProvider.notifier).signInWithFacebook(),
          ),
        ],
      ],
    );
  }

  Widget _buildForm(AppLocalizations l10n, AuthState authState) {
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
            autofillHints: const [AutofillHints.username],
            onSubmitted: (_) => _passwordFocusNode.requestFocus(),
            validator: (v) => AppValidators.loginIdentifier(v),
          ),
          const SizedBox(height: 14),
          AuthField(
            controller: _passwordController,
            hint: l10n.password,
            icon: Icons.lock_outline_rounded,
            obscure: _obscurePassword,
            focusNode: _passwordFocusNode,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.password],
            onSubmitted: (_) => isLoading ? null : _onLogin(),
            validator: (v) => AppValidators.password(v),
            onToggleObscure: () =>
                setState(() => _obscurePassword = !_obscurePassword),
          ),
          const SizedBox(height: 10),
          Center(
            child: AuthLink(
              l10n.forgotPassword,
              onTap: () => context.push('/forgot-password'),
            ),
          ),
          const SizedBox(height: 14),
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
              const SizedBox(width: 12),
              _BiometricIconButton(
                onPressed: isLoading ? null : _authenticateWithBiometric,
              ),
            ],
          ),
        ],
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
            boxShadow: [
              BoxShadow(
                color: Color(0x405B3DF0),
                blurRadius: 14,
                offset: Offset(0, 6),
              ),
            ],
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

/// Small round button beside sign-in that opens the saved accounts popup.
class _SavedAccountsButton extends StatelessWidget {
  const _SavedAccountsButton({required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: AppLocalizations.of(context).savedAccounts,
      child: GestureDetector(
        onTap: onPressed,
        behavior: HitTestBehavior.opaque,
        // 4dp transparent ring: 44dp tap target, same 36dp look.
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.8),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.people_alt_rounded,
              color: AuthKit.ink,
              size: 18,
            ),
          ),
        ),
      ),
    );
  }
}
