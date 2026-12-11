import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:delwaqty/core/extensions/context_extensions.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/core/theme/app_text_styles.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';
import 'package:delwaqty/shared/widgets/glass_card.dart';

/// Full-page registration-confirmation screen, on the approved design
/// (062626 ar / 062628 en) rebuilt in the glass language (Elsayed, 6 Dec
/// 2026: glass on every screen): the content block (title, body, email,
/// buttons) sits in a [GlassCard] whose top overlaps the lower part of
/// the wordmark, so the wordmark's sharp letterforms are the real content
/// the glass blurs. Rendered as one piece, not a floating dialog.
///
/// This screen REPLACES the AlertDialog register used to show after
/// sign-up (register_page showed one Text with
/// [AppLocalizations.emailConfirmationSent]). The dialog was an
/// implementation shortcut; the approved Dec 6 mockup is this full page.
///
/// DELIBERATE LAYOUT CHANGE from 062622 (declared, not drift): in 062622
/// the wordmark is full and exposed above the content; here the glass card
/// covers its lower part — the bottom ~26dp of its ink, which is the
/// baseline, the tail of ي, and its two dots below the baseline
/// (measured from the renders: edge energy in the covered band is 0.36x
/// with the card vs without it, over 924+ strong-edge pixels, so the
/// covered part has real edges to blur). The wordmark itself stays in its
/// 062622 horizontal/vertical position; only the card moves up over it.
/// Reason: glass needs sharp content behind it on this screen, and the
/// auth flow has nothing behind the card except the wordmark. The
/// alternative (the home hero skyline behind the card) was considered and
/// set aside because the wordmark is already on this screen in its 062622
/// position and needs no new asset. This is the FIRST glass page in the
/// auth family: it overrides the "gradient-only" note of
/// [CinematicAuthBackground] (see ADR-204).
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
///
/// [glass] is a test/render hook: when false the content block renders in
/// the same position and size but without the [GlassCard] (no
/// BackdropFilter, no fill, no border), so the keeper can measure the blur
/// by comparing the same region with and without the glass. It is true in
/// the app.
class EmailConfirmationPage extends ConsumerStatefulWidget {
  const EmailConfirmationPage({
    super.key,
    required this.email,
    required this.onConfirm,
    this.onBack,
    this.renderStamp,
    this.glass = true,
  });

  final String email;
  final VoidCallback onConfirm;
  final VoidCallback? onBack;
  final String? renderStamp;
  final bool glass;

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
    final cardContent = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
      ],
    );
    return AuthBackdrop(
      child: AuthColumn(
        onBack: widget.onBack,
        children: [
          // Top spacing is 48dp (not the 60dp of the flat design): the
          // long-email card is taller, and the provenance stamp below it
          // must fit in the 680dp viewport — at 60dp the stamp falls
          // below the fold in Arabic and the render carries no head.
          const SizedBox(height: 48),
          // The card overlaps the wordmark's lower part (see class doc).
          // A negative margin corrupts the raster in the test harness, so
          // the overlap is a Stack: the wordmark paints first (behind the
          // glass) and the card is pushed down by 26dp, so its top sits
          // ~26dp above the wordmark's lowest ink (measured: 26.0dp of
          // overlap in every light/dark, ar/en pair).
          Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.topCenter,
            children: [
              Text(
                l10n.wordmark,
                textAlign: TextAlign.center,
                style: AppTextStyles.confirmationWordmark.copyWith(
                  color: AuthTone.of(context).title,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 26),
                child: SizedBox(
                  width: double.infinity,
                  child: widget.glass
                      ? GlassCard(child: cardContent)
                      : Container(
                          padding: const EdgeInsets.all(16),
                          child: cardContent,
                        ),
                ),
              ),
            ],
          ),
          if (widget.renderStamp != null) ...[
            // No gap above the stamp: it is provenance, not content, and
            // the long-email card already fills the viewport — any gap
            // pushes the stamp below the fold in Arabic.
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
/// character anywhere in the string. The line may break between its
/// dot-separated segments (at a dot, or at the @) and nowhere else: each
/// segment is its own Text, and Wrap moves a segment to the next line
/// whole instead of splitting it mid-word. The address is never set
/// smaller to make it fit. The glass card narrows the content to 240dp,
/// and the pinned long address is 490dp at 20sp, so it cannot fit on one
/// line — it breaks between segments, which is the correct behaviour.
/// (Dec 10: measured at 20sp Cairo — short 254dp, long local 290dp,
/// long domain 201dp — so even the short address breaks at @ inside
/// the card, and the long local must break at its dots.)
class _EmailLine extends StatelessWidget {
  const _EmailLine({required this.email});

  final String email;

  /// The dot-separated segments of [part], each its own Text: a trailing
  /// dot on every segment except the last, which carries [suffix] (@ for
  /// the local part, nothing for the domain).
  List<Widget> _segments(String part, String suffix, TextStyle style) {
    final pieces = part.split('.');
    return [
      for (var i = 0; i < pieces.length; i++)
        Text(
          i < pieces.length - 1 ? '${pieces[i]}.' : '${pieces[i]}$suffix',
          style: style,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    // The email is the title ink: dark in light mode, white in dark mode.
    // A fixed AuthKit.ink here is unreadable in dark mode (dark ink on
    // the dark glass card) — the dark pair exposed it.
    final style = AppTextStyles.confirmationEmail.copyWith(
      color: AuthTone.of(context).title,
    );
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
          ..._segments(local, '@', style),
          if (domain.isNotEmpty) ..._segments(domain, '', style),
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
