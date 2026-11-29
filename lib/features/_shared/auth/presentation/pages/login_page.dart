import 'package:delwaqty/core/router/post_auth_route.dart';

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:local_auth/local_auth.dart';
import 'package:delwaqty/core/config/app_mode_provider.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/utils/validators.dart';
import 'package:delwaqty/data/datasources/local/biometric_auth_store.dart';
import 'package:delwaqty/domain/entities/user.dart';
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
  bool _postLoginHandled = false;
  String? _pendingBiometricUserId;
  final LocalAuthentication _localAuth = LocalAuthentication();
  late final AnimationController _shakeController;
  late final Animation<double> _shakeAnimation;
  late final AnimationController _fadeController;

  @override
  void initState() {
    super.initState();
    _showPasswordChangedNotice();
    _checkBiometric();
    _loadSavedAccounts();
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
    _emailController.dispose();
    _passwordController.dispose();
    _passwordFocusNode.dispose();
    _shakeController.dispose();
    _fadeController.dispose();
    super.dispose();
  }

  /// Saved accounts are the identifiers that have a secure-storage entry.
  /// Passwords are never read here; only [_signInWithSavedAccount] reads one.
  Future<void> _loadSavedAccounts() async {
    try {
      final store = ref.read(biometricAuthStoreProvider);
      final accounts = <SavedAccount>[];
      for (final uid in await store.allUserIds()) {
        final creds = await store.credentialsFor(uid);
        if (creds != null) {
          accounts.add(SavedAccount(email: creds.identifier));
        }
      }
      if (mounted) setState(() => _savedAccounts = accounts);
    } catch (_) {}
  }

  Future<void> _checkBiometric() async {
    try {
      final canCheck = await _localAuth.canCheckBiometrics;
      final hasCreds = await ref
          .read(biometricAuthStoreProvider)
          .hasAnyCredentials();
      if (mounted) {
        setState(() {
          _biometricAvailable = canCheck && hasCreds;
        });
      }
    } catch (_) {}
  }

  void _onLogin() async {
    if (!_formKey.currentState!.validate()) {
      _shakeController.forward(from: 0);
      return;
    }
    _postLoginHandled = false;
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
    final identifier = _emailController.text.trim();
    final biometricStore = ref.read(biometricAuthStoreProvider);
    try {
      final user = ref
          .read(authStateProvider)
          .whenOrNull(authenticated: (u) => u);
      if (user == null || identifier.isEmpty) return;
      final alreadySaved = await biometricStore.credentialsFor(user.id) != null;
      var save = alreadySaved;
      if (!alreadySaved && mounted) save = await _askSaveAccount() ?? false;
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

  Future<bool?> _askSaveAccount() {
    final l10n = AppLocalizations.of(context);
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(l10n.saveAccountPromptTitle),
        content: Text(l10n.saveAccountPromptMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.enableBiometricLater),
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
    void fillOnly() {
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
    if (_biometricAvailable && !user.isBiometricEnabled) {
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
      messenger.showSnackBar(
        SnackBar(
          content: Text(l10n.fingerprintEnabled),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _authenticateWithBiometric() async {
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
            context.showAppSnackBar(msg);
          }
        },
      );
    });

    return AuthBackdrop(
      child: AnimatedBuilder(
        animation: _shakeAnimation,
        builder: (context, child) {
          final shake =
              sin(_shakeAnimation.value * 3 * 3.14159) *
              8 *
              (1 - _shakeAnimation.value);
          return Transform.translate(offset: Offset(shake, 0), child: child);
        },
        child: FadeTransition(
          opacity: CurvedAnimation(
            parent: _fadeController,
            curve: Curves.easeOut,
          ),
          child: AuthColumn(
            onBack: () {
              if (context.canPop()) {
                context.pop();
              } else {
                context.go('/welcome');
              }
            },
            children: [
              const SizedBox(height: 4),
              const AuthLogo(height: 210),
              const SizedBox(height: 20),
              _buildForm(l10n, authState),
              if (!isAdminApp) ...[
                const SizedBox(height: 22),
                _buildSocial(l10n, isLoading),
                const SizedBox(height: 18),
                _buildRegisterLink(l10n),
                if (ref.watch(appFlavorProvider) != AppFlavor.customer) ...[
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
          ),
        ),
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
              if (_savedAccounts.isNotEmpty) ...[
                const SizedBox(width: 10),
                Builder(
                  builder: (btnContext) => _SavedAccountsButton(
                    onPressed: isLoading
                        ? null
                        : () => _openSavedAccounts(btnContext),
                  ),
                ),
              ],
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
        child: Container(
          width: AuthKit.buttonHeight + 6,
          height: AuthKit.buttonHeight + 6,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: 0.9),
            border: Border.all(
              color: AppColors.brandPurple.withValues(alpha: 0.35),
            ),
          ),
          child: const Icon(
            Icons.people_alt_rounded,
            color: AppColors.brandPurple,
            size: 28,
          ),
        ),
      ),
    );
  }
}
