import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';

/// Full-page registration-confirmation screen, on the approved design
/// (062626 ar / 062628 en): glass backdrop, wordmark, title with gradient
/// underline, body with the email on its own line inside an LTR isolate,
/// gradient action button, resend button. Rendered as one piece, not a
/// floating dialog.
///
/// This screen REPLACES the AlertDialog register used to show after
/// sign-up (register_page showed one Text with
/// [AppLocalizations.emailConfirmationSent]). The dialog was an
/// implementation shortcut; the approved Dec 6 mockup is this full page.
///
/// The body text comes from the real l10n strings
/// ([AppLocalizations.emailConfirmationSent]) and the button from
/// ([AppLocalizations.ok]); the email is the address the confirmation was
/// sent to. The wordmark is drawn as text: the reference shows the wordmark
/// text only, while [AuthLogo] is the genie + wordmark image.
///
/// [renderStamp] is render provenance only (branch head + date, printed
/// under the button by the golden test). It is null in the app: the design
/// has no stamp.
class EmailConfirmationPage extends ConsumerStatefulWidget {
  const EmailConfirmationPage({
    super.key,
    required this.email,
    required this.onConfirm,
    this.onBack,
    this.renderStamp,
  });

  final String email;
  final VoidCallback onConfirm;
  final VoidCallback? onBack;
  final String? renderStamp;

  @override
  ConsumerState<EmailConfirmationPage> createState() =>
      _EmailConfirmationPageState();
}

class _EmailConfirmationPageState
    extends ConsumerState<EmailConfirmationPage> {
  bool _isResending = false;

  Future<void> _resend() async {
    if (_isResending) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _isResending = true);
    try {
      await ref
          .read(authStateProvider.notifier)
          .resendEmailConfirmation(email: widget.email);
      if (mounted) {
        context.showAppSnackBar(l10n.emailConfirmationSent(widget.email));
      }
    } catch (_) {
      if (mounted) context.showAppSnackBar(l10n.tryAgain, isError: true);
    } finally {
      if (mounted) setState(() => _isResending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AuthBackdrop(
      child: AuthColumn(
        onBack: widget.onBack,
        children: [
          const SizedBox(height: 80),
          Text(
            'دلوقتي',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 34,
              fontWeight: FontWeight.w900,
              color: AuthTone.of(context).title,
            ),
          ),
          const SizedBox(height: 80),
          _ConfirmationTitle(l10n.emailConfirmationTitle),
          const SizedBox(height: 36),
          _ConfirmationBody(email: widget.email),
          const SizedBox(height: 28),
          AuthGradientButton(label: l10n.ok, onPressed: widget.onConfirm),
          const SizedBox(height: 12),
          Opacity(
            opacity: _isResending ? 0.55 : 1,
            child: AuthWhiteButton(
              label: l10n.resendActivationEmail,
              onPressed: _isResending ? null : _resend,
              leading: _isResending
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AuthKit.ink,
                      ),
                    )
                  : null,
            ),
          ),
          if (widget.renderStamp != null) ...[
            const SizedBox(height: 24),
            _RenderStamp(widget.renderStamp!),
            const SizedBox(height: 16),
          ],
        ],
      ),
    );
  }
}

/// Title block of the approved design: 36sp w900 ink text with the
/// teal-to-purple gradient underline. Same construction as [AuthTitle]
/// (which is 30sp on the register page); this screen's design measures
/// ~36sp, so the size follows the design, not the register page.
class _ConfirmationTitle extends StatelessWidget {
  const _ConfirmationTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 36,
            fontWeight: FontWeight.w900,
            color: AuthTone.of(context).title,
          ),
        ),
        const SizedBox(height: 4),
        Container(
          width: 150,
          height: 5,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(5),
            gradient: const LinearGradient(
              colors: [AuthKit.gradientEnd, AppColors.brandPurple],
            ),
          ),
        ),
      ],
    );
  }
}

/// Body of the approved design: the sentence in muted 14sp, the email in
/// ink 20sp (the design draws the address larger and darker than the
/// sentence), the email on its own line inside an LTR isolate.
class _ConfirmationBody extends StatelessWidget {
  const _ConfirmationBody({required this.email});

  final String email;

  static const _muted = Color(0xFF716983);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final body = l10n.emailConfirmationSent(email);
    final parts = body.split(email);
    final before = parts.isNotEmpty ? parts[0].trimRight() : '';
    final after = parts.length > 1 ? parts[1] : '';
    // The sentence's full stop sits right after the address; the design
    // draws it in the address ink, not the sentence grey.
    final dot = after.startsWith('.') ? '.' : '';
    final rest = (dot.isEmpty ? after : after.substring(1)).trimLeft();
    return Column(
      children: [
        if (before.isNotEmpty)
          Text(
            before,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontSize: 14,
              color: _muted,
            ),
          ),
        if (before.isNotEmpty) const SizedBox(height: 6),
        _EmailLine(email: email, dot: dot),
        if (rest.isNotEmpty) const SizedBox(height: 6),
        if (rest.isNotEmpty)
          Text(
            rest,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontSize: 14,
              color: _muted,
            ),
          ),
      ],
    );
  }
}

/// The address on its own line, inside an LTR isolate, laid out as one
/// unit (Dec 9 decision). The isolate is a Directionality widget: there is
/// no invisible character anywhere in the string. The line may break at @
/// (between the two parts) and nowhere else: each part is its own Text,
/// and Wrap moves a part to the next line whole instead of splitting it
/// mid-word. The address is never set smaller to make it fit.
class _EmailLine extends StatelessWidget {
  const _EmailLine({required this.email, required this.dot});

  final String email;
  final String dot;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(
      fontFamily: 'Cairo',
      fontSize: 20,
      color: AuthKit.ink,
    );
    final at = email.indexOf('@');
    if (at <= 0) {
      return Directionality(
        textDirection: TextDirection.ltr,
        child: Text(email + dot, textAlign: TextAlign.center, style: style),
      );
    }
    final local = email.substring(0, at);
    final domain = email.substring(at + 1);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Wrap(
        key: const ValueKey('confirmation-email'),
        alignment: WrapAlignment.center,
        children: [
          Text('$local@', style: style),
          Text('$domain$dot', style: style),
        ],
      ),
    );
  }
}

/// Provenance stamp, after the Dec 7 convention (head on every render).
/// Rendered only when the test passes a stamp; the app never shows one.
class _RenderStamp extends StatelessWidget {
  const _RenderStamp(this.stamp);

  final String stamp;

  @override
  Widget build(BuildContext context) {
    return Text(
      stamp,
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 10, color: Color(0xFF716983)),
    );
  }
}
