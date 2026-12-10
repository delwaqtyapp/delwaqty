import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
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
/// The body text comes from the screen's own l10n strings
/// ([AppLocalizations.emailConfirmationIntro] and
/// [AppLocalizations.emailConfirmationCheckInbox]) and the button from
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

class _EmailConfirmationPageState extends ConsumerState<EmailConfirmationPage> {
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
          const SizedBox(height: 60),
          Text(
            l10n.wordmark,
            textAlign: TextAlign.center,
            style: AppTextStyles.confirmationWordmark.copyWith(
              color: AuthTone.of(context).title,
            ),
          ),
          const SizedBox(height: 60),
          _ConfirmationTitle(l10n.emailConfirmationTitle),
          const SizedBox(height: 24),
          _ConfirmationBody(email: widget.email),
          const SizedBox(height: 20),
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
    // Arabic descenders (the tail of ي in «الإلكتروني») paint below the
    // line box the Latin font metrics report: at the designed 4dp the bar
    // touches the ink in Arabic (0px gap at 2x) while English has 31px.
    // The gap is per-script — Arabic gets the extra leading the
    // descenders need; English keeps the designed 4dp.
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    return Column(
      children: [
        Text(
          text,
          textAlign: TextAlign.center,
          style: AppTextStyles.confirmationTitle.copyWith(
            color: AuthTone.of(context).title,
          ),
        ),
        SizedBox(height: isArabic ? 20 : 4),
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

/// Body of the approved design: the intro in muted 14sp, the email in
/// ink 20sp (the design draws the address larger and darker than the
/// sentence), the email on its own line inside an LTR isolate, then the
/// check-inbox sentence in muted 14sp.
///
/// The screen composes its own text from [AppLocalizations.emailConfirmationIntro]
/// and [AppLocalizations.emailConfirmationCheckInbox] — it does NOT split
/// [AppLocalizations.emailConfirmationSent]. One l10n key shared by two uses
/// that must say two different things will break one of them: the SnackBar
/// toast confirms an action in one line, this screen presents a value. The
/// shared key stays for the toast (register/login). The intro ends with a
/// colon and the address carries no punctuation, so a long-press copy takes
/// the address alone — the sentence's full stop never lands on it.
class _ConfirmationBody extends StatelessWidget {
  const _ConfirmationBody({required this.email});

  final String email;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Column(
      children: [
        Text(
          l10n.emailConfirmationIntro,
          textAlign: TextAlign.center,
          style: AppTextStyles.confirmationBody,
        ),
        const SizedBox(height: 6),
        _EmailLine(email: email),
        const SizedBox(height: 6),
        Text(
          l10n.emailConfirmationCheckInbox,
          textAlign: TextAlign.center,
          style: AppTextStyles.confirmationBody,
        ),
      ],
    );
  }
}

/// The address on its own line, inside an LTR isolate, laid out as one
/// unit (Dec 9 decision), with no punctuation of its own: the intro line
/// ends with the colon, so nothing trails the address for a copy to pick
/// up. The isolate is a Directionality widget: there is no invisible
/// character anywhere in the string. The line may break at @ (between the
/// two parts) and nowhere else: each part is its own Text, and Wrap moves
/// a part to the next line whole instead of splitting it mid-word. The
/// address is never set smaller to make it fit.
class _EmailLine extends StatelessWidget {
  const _EmailLine({required this.email});

  final String email;

  @override
  Widget build(BuildContext context) {
    final style = AppTextStyles.confirmationEmail.copyWith(color: AuthKit.ink);
    final at = email.indexOf('@');
    if (at <= 0) {
      return Directionality(
        textDirection: TextDirection.ltr,
        child: Text(email, textAlign: TextAlign.center, style: style),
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
          Text(domain, style: style),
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
      style: AppTextStyles.renderStamp,
    );
  }
}
