import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/data/datasources/local/biometric_auth_store.dart';
import 'package:delwaqty/features/_shared/auth/presentation/recovery_state.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/services/supabase/supabase_service.dart';
import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';

/// Landing screen of the password-recovery email. The recovery link has
/// already signed a temporary session in; this page sets the new password,
/// then ends that session and sends the member to the login screen.
class ResetPasswordPage extends ConsumerStatefulWidget {
  const ResetPasswordPage({super.key});

  @override
  ConsumerState<ResetPasswordPage> createState() => _ResetPasswordPageState();
}

class _ResetPasswordPageState extends ConsumerState<ResetPasswordPage> {
  final _formKey = GlobalKey<FormState>();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  bool _hide = true;
  bool _isLoading = false;

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  /// Ends the recovery session. Everything needed after the sign-out is read
  /// BEFORE it: the user id change rebuilds the whole provider scope and
  /// disposes this page, so no ref or context is touched afterwards.
  Future<void> _finish({required bool changed}) async {
    final failed = AppLocalizations.of(context).somethingWentWrong;
    final ctx = context;
    void notify(String m) => ctx.showAppSnackBar(m, isError: true);
    final auth = ref.read(authStateProvider.notifier);
    final client = ref.read(supabaseClientProvider);
    final biometrics = ref.read(biometricAuthStoreProvider);
    final userId = client.auth.currentUser?.id;
    try {
      if (changed && userId != null) {
        // The saved fingerprint credential holds the OLD password.
        await biometrics.clearForUser(userId);
      }
    } catch (_) {}
    RecoveryGate.changedNotice.value = changed;
    // Cancelling signs out locally; the global sign-out is only for a
    // successful change (it also ends the member's other sessions).
    try {
      await client.auth.signOut(
        scope: changed ? SignOutScope.global : SignOutScope.local,
      );
    } catch (_) {
      await auth.signOut();
    }
    if (client.auth.currentSession != null) {
      // Still signed in: keep the flag so the member stays on this page.
      RecoveryGate.changedNotice.value = false;
      if (mounted) {
        setState(() => _isLoading = false);
        notify(failed);
      }
      return;
    }
    await RecoveryGate.clear();
  }

  Future<void> _save() async {
    if (_isLoading) return;
    if (!_formKey.currentState!.validate()) return;
    final client = ref.read(supabaseClientProvider);
    final failed = AppLocalizations.of(context).resetPasswordFailed;
    final messenger = context;
    setState(() => _isLoading = true);
    try {
      await client.auth.updateUser(
        UserAttributes(password: _passwordController.text),
      );
    } catch (_) {
      if (mounted) {
        setState(() => _isLoading = false);
        messenger.showAppSnackBar(failed, isError: true);
      }
      return;
    }
    // The password is saved: from here nothing may report a failure.
    await _finish(changed: true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AuthBackdrop(
      child: AuthColumn(
        onBack: () => _finish(changed: false),
        children: [
          const SizedBox(height: 4),
          const AuthLogo(height: 170),
          const SizedBox(height: 14),
          AuthTitle(l10n.resetPasswordTitle),
          const SizedBox(height: 10),
          Text(
            l10n.resetPasswordIntro,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              height: 1.5,
              fontWeight: FontWeight.w700,
              color: AuthTone.of(context).title,
            ),
          ),
          const SizedBox(height: 22),
          Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AuthField(
                  controller: _passwordController,
                  hint: l10n.newPassword,
                  icon: Icons.lock_outline_rounded,
                  obscure: _hide,
                  onToggleObscure: () => setState(() => _hide = !_hide),
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.newPassword],
                  validator: (v) =>
                      (v ?? '').length < 8 ? l10n.passwordTooShort : null,
                ),
                const SizedBox(height: 14),
                AuthField(
                  controller: _confirmController,
                  hint: l10n.confirmPassword,
                  icon: Icons.lock_outline_rounded,
                  obscure: _hide,
                  onToggleObscure: () => setState(() => _hide = !_hide),
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.newPassword],
                  onSubmitted: (_) => _save(),
                  validator: (v) {
                    if ((v ?? '').isEmpty) return l10n.fieldRequired;
                    return v != _passwordController.text
                        ? l10n.passwordsDoNotMatch
                        : null;
                  },
                ),
                const SizedBox(height: 20),
                AuthGradientButton(
                  label: l10n.resetPasswordSave,
                  icon: Icons.check_rounded,
                  isLoading: _isLoading,
                  onPressed: _isLoading ? null : _save,
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Center(
            child: AuthLink(
              l10n.backToLogin,
              onTap: () => _finish(changed: false),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
