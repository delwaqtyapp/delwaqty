import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/config/app_mode_provider.dart';
import 'package:delwaqty/core/errors/app_error_text.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/router/post_auth_route.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/utils/egypt_phone.dart';
import 'package:delwaqty/core/utils/validators.dart';
import 'package:delwaqty/domain/enums/user_type.dart';
import 'package:delwaqty/features/_shared/auth/domain/auth_state.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/features/_shared/auth/presentation/signup_error_text.dart';
import 'package:delwaqty/features/customer/commerce/data/referral_api.dart';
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
  final _inviteCodeController = TextEditingController();
  bool _obscure = true;
  bool _obscureConfirm = true;
  bool _acceptedTerms = false;
  bool _termsError = false;
  bool _showInviteCode = false;

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    _inviteCodeController.dispose();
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
    // 727: best-effort invite registration — never blocks signup.
    final inviteCode = _inviteCodeController.text.trim();
    if (inviteCode.isNotEmpty) {
      await ReferralApi().register(inviteCode);
    }
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/login');
    }
  }

  void _revealInviteCode() => setState(() => _showInviteCode = true);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final authState = ref.watch(authStateProvider);
    final isLoading = authState is AuthLoading;
    final methods = ref.watch(authMethodsProvider);
    final signupOpen = methods.asData?.value.email == true;
    final methodsLoading = methods.isLoading;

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
                  // 727: optional invite code. Collapsed behind one line so
                  // the form stays as short as it was for someone without one.
                  if (_showInviteCode)
                    AuthField(
                      controller: _inviteCodeController,
                      hint: l10n.referralInviteCodeHint,
                      icon: Icons.group_add_rounded,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => isLoading ? null : _onRegister(),
                      ltr: true,
                      autofocus: true,
                      // "كود الدعوة (اختياري)" needs two lines at 2x text in
                      // a 320dp field. Scoped here rather than in the kit:
                      // no other field on any auth screen had this problem.
                      hintMaxLines: 3,
                    )
                  else
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      // AuthLink carries the button role and the keyboard path
                      // in the kit; the 48dp target is the only thing this
                      // line asks for beyond the default.
                      child: AuthLink(
                        l10n.referralHaveCode,
                        onTap: _revealInviteCode,
                        minTargetHeight: 48,
                      ),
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

/// Shown instead of the form while the server keeps email sign-up closed
/// (auth_methods.email false, or the lookup failed).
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
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          Icon(Icons.auto_awesome_rounded, size: 36, color: tone.title),
          const SizedBox(height: 12),
          Text(
            l10n.authSignupClosedTitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: tone.title,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.authSignupClosedBody,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, color: tone.title),
          ),
          if (google) ...[
            const SizedBox(height: 8),
            Text(
              l10n.authSignupClosedGoogle,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, color: tone.title),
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
        // The same 4dp inset as the invite link, so the two teal lines on
        // this screen sit the same distance from the edge. The box sits at
        // the end of the row so the label keeps the edge and the box can
        // never be orphaned from it at a large text scale.
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 4, end: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      l10n.authAgreeTo,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AuthTone.of(context).title,
                      ),
                    ),
                    // The link is its own node with its own tap action. It
                    // must not be merged into the box: a merged node carries
                    // one tap handler, and the box toggles consent while the
                    // link opens the terms, so one of the two would be lost -
                    // and a customer who cannot open the terms cannot consent
                    // to them.
                    AuthLink(l10n.authTermsLink, onTap: onOpenTerms),
                  ],
                ),
              ),
              // The box speaks for the consent line, which is what a screen
              // reader needs to hear when it reaches the checkbox.
              MergeSemantics(
                child: Semantics(
                  label: l10n.authAgreeTo,
                  child: Checkbox(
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
                ),
              ),
            ],
          ),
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
