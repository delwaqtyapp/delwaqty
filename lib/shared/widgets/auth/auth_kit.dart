import 'dart:math';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:delwaqty/core/theme/app_colors.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/pressable_scale.dart';

/// Shared pieces of the approved Delwaqty auth look: pastel Nile scene,
/// genie logo, white pill fields, purple-to-teal action button.
///
/// The scene and logo files live in assets/auth/. Each one falls back to a
/// plain gradient or the old mark when the file is not bundled yet.
class AuthKit {
  AuthKit._();

  /// Scene sets are theme-bound: light scenes for the light theme, dark
  /// scenes for the dark theme, never mixed. One scene per set is picked per
  /// app launch (first ask in the process) and then stays for the session.
  static const List<String> lightScenes = [
    'assets/auth/auth_background.webp',
    'assets/auth/light_nile.webp',
    'assets/auth/light_dunes.webp',
    'assets/auth/light_siwa.webp',
    'assets/auth/light_rooftops.webp',
    'assets/auth/light_lotus.webp',
    'assets/auth/light_alex.webp',
  ];
  static const List<String> darkScenes = [
    'assets/auth/scene_1.webp',
    'assets/auth/scene_2.webp',
    'assets/auth/scene_3.webp',
    'assets/auth/scene_4.webp',
    'assets/auth/scene_5.webp',
    'assets/auth/scene_6.webp',
  ];
  static int _lightPick = -1;
  static int _darkPick = -1;
  static SharedPreferences? _prefs;
  static _SceneRotator? _rotator;
  static const String _lightKey = 'auth_scene_last_light';
  static const String _darkKey = 'auth_scene_last_dark';

  /// Call once from main() after SharedPreferences is ready. Picks the scene
  /// for this launch at random, never the one shown last time (stored), and
  /// picks a new one when the app comes back after being away, because the
  /// Android process often survives a "close" and would keep the old scene.
  static void init(SharedPreferences prefs, {Random? random}) {
    _prefs = prefs;
    _rotate(random);
    _rotator ??= _SceneRotator()..attach();
  }

  static int _next(int count, int last, Random r) {
    if (count <= 1) return 0;
    final n = r.nextInt(count - 1);
    return n >= last && last >= 0 ? n + 1 : n;
  }

  static void _rotate([Random? random]) {
    final r = random ?? Random();
    final p = _prefs;
    _lightPick = _next(lightScenes.length, p?.getInt(_lightKey) ?? -1, r);
    _darkPick = _next(darkScenes.length, p?.getInt(_darkKey) ?? -1, r);
    p?.setInt(_lightKey, _lightPick);
    p?.setInt(_darkKey, _darkPick);
  }

  /// Test hook: run one rotation now.
  static void debugRotate(Random random) => _rotate(random);

  static String sceneFor(Brightness b) {
    if (b == Brightness.dark) {
      _darkPick = _darkPick >= 0
          ? _darkPick
          : Random().nextInt(darkScenes.length);
      return darkScenes[_darkPick];
    }
    _lightPick = _lightPick >= 0
        ? _lightPick
        : Random().nextInt(lightScenes.length);
    return lightScenes[_lightPick];
  }

  /// Test hook: pin the scene of one theme.
  static void debugPickScene(Brightness b, int i) =>
      b == Brightness.dark ? _darkPick = i : _lightPick = i;

  // Approved V2 stacked logo; light variant on the dark scene.
  static const String logoAssetLight =
      'assets/branding/logo_splash_stacked.webp';
  static const String logoAssetDark =
      'assets/branding/logo_splash_stacked_light.webp';
  static const String fallbackLogoAsset = 'assets/branding/logo_icon.webp';

  static const Color teal = Color(0xFF0F8F8A);

  static const Color ink = Color(0xFF2A1B63);

  static const Color hint = Color(0xFF4B3F7A);
  static const Color gradientEnd = Color(0xFF14B8A6);
  static const double fieldRadius = 22;
  static const double buttonHeight = 58;
}

/// Text tones for whatever sits directly on the scene (not inside cards or
/// white fields). Follows the active theme's scene set.
class AuthTone extends InheritedWidget {
  const AuthTone({super.key, required this.dark, required super.child});

  final bool dark;

  Color get title => dark ? Colors.white : AuthKit.ink;
  Color get soft => dark ? const Color(0xE0FFFFFF) : AuthKit.hint;
  Color get link => dark ? const Color(0xFF5EEAD4) : AuthKit.teal;
  String get logo => dark ? AuthKit.logoAssetDark : AuthKit.logoAssetLight;

  static AuthTone of(BuildContext context) {
    final t = context.dependOnInheritedWidgetOfExactType<AuthTone>();
    // Called from a page's own build (above the backdrop): follow the theme.
    return t ??
        AuthTone(
          dark: Theme.of(context).brightness == Brightness.dark,
          child: const SizedBox.shrink(),
        );
  }

  @override
  bool updateShouldNotify(AuthTone old) => old.dark != dark;
}

class AuthBackdrop extends StatelessWidget {
  const AuthBackdrop({super.key, required this.child, this.contentScrim = 0});

  final Widget child;

  /// A local wash behind the content, 0 to 1, on top of the full-screen
  /// scrim and below everything the page draws: white in the light theme,
  /// deep violet in the dark theme, so the band behind the cards moves away
  /// from the text colour in both.
  ///
  /// It exists for screens whose cards carry secondary text over the
  /// photograph. At the shared 0.18 card fill, a light-theme secondary line
  /// over the darkest 5% of the scene measures 3.4:1 - it measured 4.7:1 at
  /// the old 0.40 fill - so the surface behind the cards has to be lifted
  /// there. In the dark theme the same thin fill sits over the brightest
  /// band of the dark scene, where the shared scrim is at its weakest
  /// (scene_2's mid stop), and secondary text needs the band deepened
  /// instead. Raising the fill again would flatten the photograph on every
  /// screen to fix one zone; this moves only the band where the cards sit,
  /// and it is off by default so no other auth screen changes.
  final double contentScrim;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scene = AuthKit.sceneFor(dark ? Brightness.dark : Brightness.light);
    return AuthTone(
      dark: dark,
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        backgroundColor: dark
            ? const Color(0xFF1A0B3D)
            : const Color(0xFFF1EBFF),
        body: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(
              scene,
              cacheWidth:
                  (MediaQuery.sizeOf(context).width *
                          MediaQuery.devicePixelRatioOf(context))
                      .round()
                      .clamp(480, 900),
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: dark
                        ? const [
                            Color(0xFF5B2BC0),
                            Color(0xFF2A1060),
                            Color(0xFF1A0B3D),
                          ]
                        : const [
                            Color(0xFFFCE9D6),
                            Color(0xFFE9E1FF),
                            Color(0xFFCDEFEA),
                          ],
                  ),
                ),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  // The shared scrim is master's, unchanged: this PR does not
                  // re-grade every auth screen to serve two captain screens.
                  // The captain screens lift their own card band with
                  // contentScrim instead, and the dark wash below is what
                  // keeps dark secondary text readable over the scene.
                  colors: dark
                      ? [
                          const Color(0x1A12062E),
                          Color(
                            scene.endsWith('scene_2.webp')
                                ? 0x4D12062E
                                : (scene.endsWith('scene_4.webp') ||
                                      scene.endsWith('scene_6.webp'))
                                ? 0xA612062E
                                : 0x8C12062E,
                          ),
                          const Color(0xB312062E),
                        ]
                      : const [
                          Color(0x66FFFFFF),
                          Color(0xB3FFFFFF),
                          Color(0xC7FFFFFF),
                        ],
                  stops: dark ? const [0.0, 0.45, 1.0] : null,
                ),
              ),
            ),
            if (contentScrim > 0)
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: dark
                        ? [
                            const Color(0x0012062E),
                            Color.fromRGBO(18, 6, 46, contentScrim),
                            Color.fromRGBO(18, 6, 46, contentScrim),
                            const Color(0x0012062E),
                          ]
                        : [
                            const Color(0x00FFFFFF),
                            Color.fromRGBO(255, 255, 255, contentScrim),
                            Color.fromRGBO(255, 255, 255, contentScrim),
                            const Color(0x00FFFFFF),
                          ],
                    // Feathered at both ends so the wash has no visible edge,
                    // and placed over the lower cards, which is where the
                    // photograph is dark: the first card sits over bright sky
                    // and measures 5.9:1 at the 0.18 fill without any help.
                    stops: const [0.38, 0.50, 0.80, 0.90],
                  ),
                ),
              ),
            SafeArea(child: child),
          ],
        ),
      ),
    );
  }
}

/// Scroll body that keeps the auth column centred, 440 wide at most.
class AuthColumn extends StatelessWidget {
  const AuthColumn({super.key, required this.children, this.onBack});

  final List<Widget> children;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (onBack != null)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: AuthBackButton(onTap: onBack!),
                      ),
                    ),
                  ...children,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AuthBackButton extends StatelessWidget {
  const AuthBackButton({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: MaterialLocalizations.of(context).backButtonTooltip,
      excludeSemantics: true,
      child: PressableScale(
        scale: 0.92,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.8),
            borderRadius: BorderRadius.circular(14),
          ),
          child: const Icon(
            Icons.arrow_back_rounded,
            color: AuthKit.ink,
            size: 18,
          ),
        ),
      ),
    );
  }
}

class AuthLogo extends StatelessWidget {
  const AuthLogo({super.key, this.height = 150});

  final double height;

  @override
  Widget build(BuildContext context) {
    return Hero(
      tag: 'app_logo',
      child: SizedBox(
        height: height,
        child: Image.asset(
          AuthTone.of(context).logo,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) =>
              Image.asset(AuthKit.fallbackLogoAsset, fit: BoxFit.contain),
        ),
      ),
    );
  }
}

class AuthTitle extends StatelessWidget {
  const AuthTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 30,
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

class AuthField extends StatelessWidget {
  const AuthField({
    super.key,
    required this.controller,
    required this.hint,
    required this.icon,
    this.obscure = false,
    this.onToggleObscure,
    this.keyboardType,
    this.validator,
    this.focusNode,
    this.textInputAction,
    this.onSubmitted,
    this.autofillHints,
    this.ltr = false,
  });

  final TextEditingController controller;
  final String hint;
  final IconData icon;
  final bool obscure;
  final VoidCallback? onToggleObscure;
  final TextInputType? keyboardType;
  final String? Function(String?)? validator;
  final FocusNode? focusNode;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final Iterable<String>? autofillHints;

  /// Latin input (email, phone, password) is typed left to right.
  final bool ltr;

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AuthKit.fieldRadius),
      borderSide: BorderSide.none,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AuthKit.fieldRadius),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1F5B3DF0),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: TextFormField(
        controller: controller,
        obscureText: obscure,
        keyboardType: keyboardType,
        validator: validator,
        focusNode: focusNode,
        textInputAction: textInputAction,
        onFieldSubmitted: onSubmitted,
        autofillHints: autofillHints,
        textDirection: ltr ? TextDirection.ltr : null,
        style: const TextStyle(
          color: AuthKit.ink,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
        decoration: InputDecoration(
          hintText: hint,
          hintMaxLines: 1,
          hintStyle: const TextStyle(
            color: AuthKit.hint,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
          prefixIcon: Icon(icon, color: AppColors.brandPurpleDeep, size: 24),
          suffixIcon: onToggleObscure == null
              ? null
              : IconButton(
                  onPressed: onToggleObscure,
                  // Without a tooltip the toggle is an unlabeled button to a
                  // screen reader.
                  tooltip: obscure
                      ? AppLocalizations.of(context).showPassword
                      : AppLocalizations.of(context).hidePassword,
                  icon: Icon(
                    obscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    color: AppColors.brandPurpleDeep,
                    size: 24,
                  ),
                ),
          filled: true,
          fillColor: Colors.white.withValues(alpha: 0.93),
          border: border,
          enabledBorder: border,
          focusedBorder: border.copyWith(
            borderSide: const BorderSide(
              color: AppColors.brandPurple,
              width: 1.6,
            ),
          ),
          errorBorder: border.copyWith(
            borderSide: BorderSide(color: Theme.of(context).colorScheme.error),
          ),
          focusedErrorBorder: border.copyWith(
            borderSide: BorderSide(
              color: Theme.of(context).colorScheme.error,
              width: 1.6,
            ),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 20,
          ),
        ),
      ),
    );
  }
}

class AuthGradientButton extends StatelessWidget {
  const AuthGradientButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.isLoading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Opacity(
      opacity: enabled || isLoading ? 1 : 0.55,
      child: Container(
        height: AuthKit.buttonHeight,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(30),
          gradient: const LinearGradient(
            colors: [AppColors.brandPurple, AuthKit.gradientEnd],
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x405B3DF0),
              blurRadius: 18,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(30),
            child: Center(
              child: isLoading
                  ? const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: Colors.white,
                      ),
                    )
                  : FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            label,
                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          if (icon != null) ...[
                            const SizedBox(width: 14),
                            Container(
                              width: 1,
                              height: 26,
                              color: Colors.white.withValues(alpha: 0.4),
                            ),
                            const SizedBox(width: 14),
                            Icon(icon, color: Colors.white, size: 26),
                          ],
                        ],
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Teal underlined link text used for "forgot password", "create account".
class AuthLink extends StatelessWidget {
  const AuthLink(this.text, {super.key, required this.onTap, this.size = 16});

  final String text;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Text(
          text,
          style: TextStyle(
            fontSize: size,
            fontWeight: FontWeight.w800,
            color: AuthTone.of(context).link,
            decoration: TextDecoration.underline,
            decorationColor: AuthTone.of(context).link,
          ),
        ),
      ),
    );
  }
}

/// White rounded secondary button (Google, "later", ...).
class AuthWhiteButton extends StatelessWidget {
  const AuthWhiteButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.leading,
  });

  final String label;
  final VoidCallback? onPressed;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.93),
      borderRadius: BorderRadius.circular(AuthKit.fieldRadius),
      elevation: 0,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(AuthKit.fieldRadius),
        child: Container(
          height: 54,
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 12)],
              Text(
                label,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: AuthKit.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SceneRotator with WidgetsBindingObserver {
  DateTime? _away;

  void attach() => WidgetsBinding.instance.addObserver(this);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _away = DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final t = _away;
      _away = null;
      if (t != null && DateTime.now().difference(t).inSeconds >= 15) {
        AuthKit._rotate();
      }
    }
  }
}
