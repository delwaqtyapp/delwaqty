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

  void showAppSnackBar(
    String message, {
    bool isError = false,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    showAppSnackBarSpan(
      TextSpan(text: message),
      semanticsLabel: message,
      isError: isError,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  /// The same snackbar, with the message as a span so one part of it can carry
  /// its own direction, font or break hints.
  ///
  /// Keep the policy in one place: duration, action, error colour, floating
  /// behaviour and the route-guard tracking all live in [showTrackedSnackBar],
  /// so a caller that needs a decorated message passes its span here rather than
  /// building a SnackBar of its own.
  ///
  /// The seam is a span and not a widget on purpose. A span cannot be shown
  /// selectable, so an address laid out for reading - which holds zero-width
  /// spaces - cannot end up in something a customer copies and pastes into a
  /// form that then validates it.
  void showAppSnackBarSpan(
    InlineSpan span, {
    required String semanticsLabel,
    bool isError = false,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    ScaffoldMessenger.of(this).showTrackedSnackBar(
      SnackBar(
        content: Text.rich(span, semanticsLabel: semanticsLabel),
        duration: (actionLabel != null && onAction != null)
            ? const Duration(seconds: 8)
            : const Duration(seconds: 4),
        action: (actionLabel != null && onAction != null)
            ? SnackBarAction(
                label: actionLabel,
                textColor: colorScheme.onError,
                onPressed: onAction,
              )
            : null,
        backgroundColor: isError ? colorScheme.error : null,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }
}

/// Every snackbar in the app goes through [showTrackedSnackBar] so the route
/// guard knows when the latest one was shown.
extension TrackedSnackBar on ScaffoldMessengerState {
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showTrackedSnackBar(
    SnackBar snackBar,
  ) {
    SnackBarRouteGuard.markShown(this);
    return showSnackBar(snackBar);
  }
}

/// The app-wide messenger keeps a snackbar alive across routes, so a message
/// from one screen used to hang over the next. On a route change this clears
/// all snackbars, unless the latest one was shown less than [grace] before
/// the navigation (a "saved" message followed by a pop must stay).
class SnackBarRouteGuard {
  SnackBarRouteGuard._();

  static const Duration grace = Duration(milliseconds: 1500);
  static ScaffoldMessengerState? _messenger;
  static DateTime? _shownAt;

  static void markShown(ScaffoldMessengerState messenger) {
    _messenger = messenger;
    _shownAt = DateTime.now();
  }

  static void onRouteChanged() {
    final messenger = _messenger;
    final at = _shownAt;
    if (messenger == null || at == null) return;
    if (DateTime.now().difference(at) < grace) return;
    _messenger = null;
    _shownAt = null;
    try {
      if (messenger.mounted) messenger.clearSnackBars();
    } catch (_) {}
  }
}
