import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/utils/validators.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';

/// Sends the branded password-recovery email. The reply is the same
/// whether or not the address has an account, so the page never reveals
/// which emails are registered.
class ForgotPasswordPage extends ConsumerStatefulWidget {
  const ForgotPasswordPage({super.key});

  @override
  ConsumerState<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends ConsumerState<ForgotPasswordPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  bool _isLoading = false;
  bool _sent = false;
  int _cooldown = 0;
  Timer? _timer;

  static const int cooldownSeconds = 60;

  @override
  void dispose() {
    _timer?.cancel();
    _emailController.dispose();
    super.dispose();
  }

  void _startCooldown() {
    _timer?.cancel();
    setState(() => _cooldown = cooldownSeconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() => _cooldown--);
      if (_cooldown <= 0) t.cancel();
    });
  }

  /// A rate-limit answer is only ever returned for an address that exists,
  /// so showing an error for it would reveal registered emails. It is
  /// treated exactly like a normal send.
  static bool _isRateLimit(Object e) {
    final text = e.toString().toLowerCase();
    return text.contains('429') ||
        text.contains('rate_limit') ||
        text.contains('rate limit');
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/login');
    }
  }

  Future<void> _send() async {
    if (_isLoading || _cooldown > 0) return;
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);
    try {
      await ref
          .read(authStateProvider.notifier)
          .resetPassword(email: _emailController.text.trim());
      if (mounted) {
        setState(() => _sent = true);
        _startCooldown();
      }
    } catch (e) {
      if (!mounted) return;
      if (_isRateLimit(e)) {
        setState(() => _sent = true);
        _startCooldown();
      } else {
        context.showAppSnackBar(
          AppLocalizations.of(context).somethingWentWrong,
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AuthBackdrop(
      child: AuthColumn(
        onBack: _back,
        children: [
          const SizedBox(height: 4),
          const AuthLogo(height: 170),
          const SizedBox(height: 14),
          AuthTitle(l10n.forgotPassword),
          const SizedBox(height: 22),
          _InfoCard(
            text: _sent ? l10n.forgotPasswordSent : l10n.forgotPasswordIntro,
          ),
          const SizedBox(height: 18),
          Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AuthField(
                  controller: _emailController,
                  hint: l10n.email,
                  icon: Icons.mail_outline_rounded,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.email],
                  onSubmitted: (_) => _send(),
                  // W-fix follow-up: this page had its own email regex (a
                  // second copy beside AppValidators.email, so #505's
                  // single-copy claim was inaccurate). The single copy
                  // decides validity; the page keeps its own message.
                  validator: (v) => AppValidators.email(v) == null
                      ? null
                      : l10n.forgotPasswordEmailInvalid,
                ),
                const SizedBox(height: 20),
                AuthGradientButton(
                  label: _cooldown > 0
                      ? l10n.forgotPasswordResendIn(_cooldown)
                      : l10n.forgotPasswordSendLink,
                  icon: Icons.send_rounded,
                  isLoading: _isLoading,
                  onPressed: _isLoading || _cooldown > 0 ? null : _send,
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Center(
            child: AuthLink(
              l10n.backToLogin,
              onTap: () => context.go('/login'),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(AuthKit.fieldRadius + 4),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadowFloat,
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 62,
            height: 62,
            decoration: BoxDecoration(
              color: AppColors.brandLavender,
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Icon(
              Icons.mark_email_unread_rounded,
              color: AppColors.brandPurple,
              size: 34,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 16,
                height: 1.5,
                fontWeight: FontWeight.w800,
                color: AuthKit.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
