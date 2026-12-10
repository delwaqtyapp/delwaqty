import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/config/app_mode_provider.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/router/post_auth_route.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_spacing.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/core/utils/egypt_phone.dart';
import 'package:delwaqty/core/utils/validators.dart';
import 'package:delwaqty/domain/enums/user_type.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/presentation/signup_error_text.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';

/// Sign-up on the approved design. Every new account is a customer. The
/// mobile number is a contact field only: it is never verified here and it
/// never becomes a login handle. Merchants, providers and captains apply
/// later from the customer profile ("اعمل معنا").
class RegisterPage extends ConsumerStatefulWidget {
  const RegisterPage({super.key});

  @override
  ConsumerState<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends ConsumerState<RegisterPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  bool _obscure = true;
  bool _obscureConfirm = true;
  bool _acceptedTerms = false;
  bool _termsError = false;

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _onRegister() async {
    final valid = _formKey.currentState!.validate();
    setState(() => _termsError = !_acceptedTerms);
    if (!valid || !_acceptedTerms) return;
    final language = Localizations.localeOf(context).languageCode;
    await ref
        .read(authStateProvider.notifier)
        .signUp(
          email: _emailController.text.trim().toLowerCase(),
          password: _passwordController.text,
          fullName: _nameController.text.trim(),
          contactPhone: normalizeEgyptPhone(_phoneController.text),
          userType: UserType.customer,
          language: language,
        );
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/login');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final authState = ref.watch(authStateProvider);
    final isLoading = authState is AuthLoading;
    final methods = ref.watch(authMethodsProvider);
    final signupOpen = methods.asData?.value.email == true;
    final methodsLoading = methods.isLoading;
    final methodsError = methods.hasError;

    ref.listen<AuthState>(authStateProvider, (prev, next) {
      next.whenOrNull(
        authenticated: (_) =>
            context.go(postAuthRoute(ref.read(appFlavorProvider))),
        pendingVerification: () => context.go('/pending-verification'),
        emailConfirmationRequired: (email) {
          showDialog<void>(
            context: context,
            builder: (_) => AlertDialog(
              scrollable: true,
              title: Text(l10n.emailConfirmationTitle),
              content: Text(l10n.emailConfirmationSent(email)),
              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.pop(context);
                    context.go('/login');
                  },
                  child: Text(l10n.ok),
                ),
              ],
            ),
          );
        },
        error: (message) => context.showAppSnackBar(
          classifyAuthFailure(message) == AuthFailureKind.other
              ? signupErrorText(l10n, message)
              : authFailureText(l10n, message),
          isError: true,
        ),
      );
    });

    return AuthBackdrop(
      child: AuthColumn(
        onBack: _back,
        children: [
          const SizedBox(height: 4),
          const AuthLogo(height: 130),
          const SizedBox(height: 6),
          AuthTitle(l10n.register),
          const SizedBox(height: 20),
          if (methodsLoading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (methodsError)
            _SignupLookupFailedCard(
              error: methods.error,
              onRetry: () => ref.invalidate(authMethodsProvider),
            )
          else if (!signupOpen)
            _SignupClosedCard(google: methods.asData?.value.google ?? true)
          else
            Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AuthField(
                    controller: _nameController,
                    hint: l10n.authFullNameHint,
                    icon: Icons.person_outline_rounded,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.name],
                    validator: (v) =>
                        (v ?? '').trim().length < 2 ? l10n.fieldRequired : null,
                  ),
                  const SizedBox(height: 12),
                  AuthField(
                    controller: _phoneController,
                    hint: l10n.authMobileHint,
                    icon: Icons.smartphone_rounded,
                    keyboardType: TextInputType.phone,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.telephoneNumber],
                    ltr: true,
                    validator: (v) =>
                        isEgyptMobilePhone(v ?? '') ? null : l10n.phoneInvalid,
                  ),
                  const SizedBox(height: 12),
                  AuthField(
                    controller: _emailController,
                    hint: l10n.email,
                    icon: Icons.mail_outline_rounded,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.email],
                    ltr: true,
                    validator: (v) => AppValidators.email(v) == null
                        ? null
                        : l10n.emailInvalid,
                  ),
                  const SizedBox(height: 12),
                  AuthField(
                    controller: _passwordController,
                    hint: l10n.password,
                    icon: Icons.lock_outline_rounded,
                    obscure: _obscure,
                    onToggleObscure: () => setState(() => _obscure = !_obscure),
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.newPassword],
                    validator: (v) =>
                        (v ?? '').length < 8 ? l10n.passwordTooShort : null,
                  ),
                  const SizedBox(height: 12),
                  AuthField(
                    controller: _confirmController,
                    hint: l10n.confirmPassword,
                    icon: Icons.lock_outline_rounded,
                    obscure: _obscureConfirm,
                    onToggleObscure: () =>
                        setState(() => _obscureConfirm = !_obscureConfirm),
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => isLoading ? null : _onRegister(),
                    validator: (v) => v != _passwordController.text
                        ? l10n.passwordsDoNotMatch
                        : null,
                  ),
                  const SizedBox(height: 12),
                  _TermsRow(
                    accepted: _acceptedTerms,
                    showError: _termsError,
                    onChanged: (v) => setState(() {
                      _acceptedTerms = v;
                      _termsError = false;
                    }),
                    onOpenTerms: () => context.push('/terms'),
                  ),
                  const SizedBox(height: 14),
                  AuthGradientButton(
                    label: l10n.register,
                    icon: Icons.person_add_alt_1_rounded,
                    isLoading: isLoading,
                    onPressed: isLoading ? null : _onRegister,
                  ),
                ],
              ),
            ),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            children: [
              Text(
                l10n.authHaveAccount,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AuthTone.of(context).title,
                ),
              ),
              AuthLink(l10n.signIn, onTap: () => context.go('/login')),
            ],
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

/// Shown instead of the form when the auth_methods lookup failed, so the
/// user can retry instead of being told sign-up is closed. The lookup
/// outcome is unknown here, not closed. The body names the kind of failure
/// (no connection, too slow, server-side, or unknown) instead of blaming
/// the user's connection for every failure.
class _SignupLookupFailedCard extends StatelessWidget {
  const _SignupLookupFailedCard({required this.error, required this.onRetry});

  /// The lookup failure, classified by [appErrorMessage] into user-safe
  /// text; null only when Riverpod reports an error without a value.
  final Object? error;

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tone = AuthTone.of(context);
    return Container(
      key: const Key('signup_lookup_failed_card'),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: tone.dark
            ? Colors.black.withValues(alpha: 0.35)
            : Colors.white.withValues(alpha: 0.82),
        borderRadius: BorderRadius.circular(AppSpacing.radiusPanel),
      ),
      child: Column(
        children: [
          Icon(Icons.cloud_off_rounded, size: 36, color: tone.title),
          const SizedBox(height: 12),
          Text(
            l10n.failedToLoad,
            textAlign: TextAlign.center,
            style: AppTextStyles.titleEmphasis.copyWith(color: tone.title),
          ),
          const SizedBox(height: 8),
          Text(
            appErrorMessage(l10n, error),
            textAlign: TextAlign.center,
            style: AppTextStyles.bodyTight.copyWith(color: tone.title),
          ),
          const SizedBox(height: 16),
          AuthGradientButton(
            label: l10n.retry,
            icon: Icons.refresh_rounded,
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}

/// Shown instead of the form while the server keeps email sign-up closed
/// (auth_methods.email false on a successful lookup).
class _SignupClosedCard extends StatelessWidget {
  const _SignupClosedCard({required this.google});

  final bool google;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tone = AuthTone.of(context);
    return Container(
      key: const Key('signup_closed_card'),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: tone.dark
            ? Colors.black.withValues(alpha: 0.35)
            : Colors.white.withValues(alpha: 0.82),
        borderRadius: BorderRadius.circular(AppSpacing.radiusPanel),
      ),
      child: Column(
        children: [
          Icon(Icons.auto_awesome_rounded, size: 36, color: tone.title),
          const SizedBox(height: 12),
          Text(
            l10n.authSignupClosedTitle,
            textAlign: TextAlign.center,
            style: AppTextStyles.titleEmphasis.copyWith(color: tone.title),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.authSignupClosedBody,
            textAlign: TextAlign.center,
            style: AppTextStyles.bodyTight.copyWith(color: tone.title),
          ),
          if (google) ...[
            const SizedBox(height: 8),
            Text(
              l10n.authSignupClosedGoogle,
              textAlign: TextAlign.center,
              style: AppTextStyles.bodyTight.copyWith(color: tone.title),
            ),
          ],
        ],
      ),
    );
  }
}

class _TermsRow extends StatelessWidget {
  const _TermsRow({
    required this.accepted,
    required this.showError,
    required this.onChanged,
    required this.onOpenTerms,
  });

  final bool accepted;
  final bool showError;
  final ValueChanged<bool> onChanged;
  final VoidCallback onOpenTerms;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Checkbox(
              value: accepted,
              onChanged: (v) => onChanged(v ?? false),
              activeColor: AppColors.brandPurple,
              side: BorderSide(
                color: showError
                    ? Theme.of(context).colorScheme.error
                    : (Theme.of(context).brightness == Brightness.dark
                          ? Colors.white
                          : AppColors.brandPurpleDeep),
                width: 2,
              ),
            ),
            Text(
              l10n.authAgreeTo,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AuthTone.of(context).title,
              ),
            ),
            AuthLink(l10n.authTermsLink, onTap: onOpenTerms),
          ],
        ),
        if (showError)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 12),
            child: Text(
              l10n.authTermsRequired,
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
      ],
    );
  }
}
