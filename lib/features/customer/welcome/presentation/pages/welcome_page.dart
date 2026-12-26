import 'package:delwaqty/features/_shared/auth/auth_flags.dart';
import 'package:delwaqty/core/config/app_mode_provider.dart';
import 'package:delwaqty/core/router/post_auth_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:delwaqty/features/_shared/auth/presentation/auth_provider.dart';
import 'package:delwaqty/shared/widgets/animated_fade_in.dart';
import 'package:delwaqty/shared/widgets/animated_slide_in.dart';
import 'package:delwaqty/shared/widgets/auth/auth_kit.dart';
import 'package:delwaqty/shared/widgets/social_auth_buttons.dart';
import 'package:delwaqty/l10n/app_localizations.dart';

/// First screen: the genie large and alone on the approved auth scene, then
/// the two main choices, Google and guest mode. Same family as login.
class WelcomePage extends ConsumerWidget {
  const WelcomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final m = AuthCompactMetrics.of(context);

    return AuthBackdrop(
      child: AuthColumn(
        children: [
          SizedBox(height: m.gap(12, 6)),
          AnimatedFadeIn(
            duration: const Duration(milliseconds: 900),
            child: AuthLogo(
              height: m.logo(full: 230, factor: 0.335, shrinkPerScale: 50),
            ),
          ),
          SizedBox(height: m.gap(14, 8)),
          AnimatedSlideIn(
            delay: const Duration(milliseconds: 200),
            child: Text(
              l10n.welcomeTitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w900,
                color: AuthTone.of(context).title,
              ),
            ),
          ),
          SizedBox(height: m.gap(8, 4)),
          AnimatedSlideIn(
            delay: const Duration(milliseconds: 350),
            child: Text(
              l10n.welcomeSubtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: AuthTone.of(context).soft,
              ),
            ),
          ),
          SizedBox(height: m.gap(30, 12)),
          AnimatedSlideIn(
            delay: const Duration(milliseconds: 500),
            child: AuthGradientButton(
              label: l10n.welcomeLoginButton,
              onPressed: () => context.pushNamed('login'),
            ),
          ),
          SizedBox(height: m.gap(12, 10)),
          AnimatedSlideIn(
            delay: const Duration(milliseconds: 600),
            child: AuthWhiteButton(
              label: l10n.welcomeRegisterButton,
              onPressed: () => context.pushNamed('register'),
            ),
          ),
          SizedBox(height: m.gap(18, 14)),
          AnimatedSlideIn(
            delay: const Duration(milliseconds: 700),
            child: SocialAuthButtons(
              onGoogle: () =>
                  ref.read(authStateProvider.notifier).signInWithGoogle(),
              onFacebook:
                  kFacebookSignInEnabled &&
                      ref.watch(authMethodsProvider).asData?.value.facebook ==
                          true
                  ? () => ref
                        .read(authStateProvider.notifier)
                        .signInWithFacebook()
                  : null,
              dividerColor: AuthTone.of(context).soft,
            ),
          ),
          const SizedBox(height: 8),
          if (kGuestBrowsingEnabled)
            AnimatedFadeIn(
              delay: const Duration(milliseconds: 800),
              child: AuthLink(
                l10n.welcomeGuestButton,
                onTap: () {
                  ref.read(authStateProvider.notifier).enterGuestMode();
                  context.go(postAuthRoute(ref.read(appFlavorProvider)));
                },
              ),
            ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}
