import 'package:flutter/material.dart';

extension ContextExtensions on BuildContext {
  ThemeData get theme => Theme.of(this);
  TextTheme get textTheme => theme.textTheme;
  ColorScheme get colorScheme => theme.colorScheme;

  double get screenWidth => MediaQuery.sizeOf(this).width;
  double get screenHeight => MediaQuery.sizeOf(this).height;
  double get topPadding => MediaQuery.paddingOf(this).top;
  double get bottomPadding => MediaQuery.paddingOf(this).bottom;

  bool get isMobile => screenWidth < 600;
  bool get isTablet => screenWidth >= 600 && screenWidth < 1024;
  bool get isDesktop => screenWidth >= 1024;

  bool get isRTL =>
      Directionality.of(this) == TextDirection.rtl ||
      Localizations.localeOf(this).languageCode == 'ar';

  Locale get currentLocale => Localizations.localeOf(this);

  void showAppSnackBar(String message, {bool isError = false}) {
    SnackBarRouteGuard.track(
      ScaffoldMessenger.of(this).showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? colorScheme.error : null,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
    );
  }
}

/// The app-wide messenger keeps a snackbar alive across routes, so a message
/// from one screen used to hang over the next. This closes the last
/// [showAppSnackBar] message when the route changes, unless it was shown just
/// before the navigation (a "saved" message followed by a pop must stay).
class SnackBarRouteGuard {
  SnackBarRouteGuard._();

  static const Duration grace = Duration(milliseconds: 1500);
  static ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _last;
  static DateTime? _shownAt;

  static void track(
    ScaffoldFeatureController<SnackBar, SnackBarClosedReason> controller,
  ) {
    _last = controller;
    _shownAt = DateTime.now();
  }

  static void onRouteChanged() {
    final last = _last;
    final at = _shownAt;
    if (last == null || at == null) return;
    if (DateTime.now().difference(at) < grace) return;
    _last = null;
    _shownAt = null;
    try {
      last.close();
    } catch (_) {}
  }
}
