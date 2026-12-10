import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_spacing.dart';
import 'app_text_styles.dart';
import '../../features/admin/floating_sidebar/sidebar_theme.dart';

/// Builds the complete [ThemeData] for both light and dark modes.
///
/// Consumes the design-token classes so that every themed widget references
/// the central system rather than hard-coded values.
abstract final class AppTheme {
  /// Creates the light [ThemeData].
  static ThemeData lightTheme({
    String? fontFamily,
    bool arabicFirstText = true,
  }) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: AppColors.brandPurple,
      primary: AppColors.brandPurple,
      secondary: AppColors.brandViolet,
      tertiary: AppColors.brandViolet,
      error: AppColors.errorLight,
      surface: Colors.white,
      onSurface: const Color(0xFF17161C),
      primaryContainer: AppColors.brandLavender,
      onPrimaryContainer: AppColors.brandPurpleDeep,
      secondaryContainer: AppColors.brandLavenderSoft,
      onSecondaryContainer: AppColors.brandPurpleDeep,
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: AppColors.brandLavenderSoft,
      surfaceContainerHighest: const Color(0xFFEFEFF3),
      outlineVariant: const Color(0xFFE4E4EC),
    );

    return _buildTheme(colorScheme, fontFamily, arabicFirstText);
  }

  /// Creates the dark [ThemeData].
  static ThemeData darkTheme({
    String? fontFamily,
    bool arabicFirstText = true,
  }) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: AppColors.brandViolet,
      brightness: Brightness.dark,
      primary: AppColors.brandViolet,
      // White labels on brandViolet measure 4.23:1, under the 4.5:1 floor,
      // so filled buttons in dark mode are painted with
      // [AppColors.brandVioletButton] (4.81:1). The accent stays brandViolet
      // and the label stays white, which is the brand look.
      onPrimary: Colors.white,
      secondary: AppColors.brandGradientEndSoft,
      tertiary: AppColors.tertiaryDark,
      error: AppColors.errorDark,
      surface: AppColors.surfaceDark,
    );

    return _buildTheme(colorScheme, fontFamily, arabicFirstText);
  }

  static ThemeData _buildTheme(
    ColorScheme colorScheme,
    String? fontFamily,
    bool arabicFirstText,
  ) {
    final resolvedFamily = fontFamily ?? _defaultFontFamily;
    // Fill of filled buttons. In dark mode the accent violet is too light to
    // carry a white label (4.23:1), so the fill uses the deeper button violet.
    final buttonFill = colorScheme.brightness == Brightness.dark
        ? AppColors.brandVioletButton
        : colorScheme.primary;
    // A disabled control is exempt from the 4.5:1 floor, but a label nobody
    // can read is still a label nobody can read. Measured as painted - the
    // label's own alpha over the fill - the default 38% label gives 3.11:1 on
    // the dark fill and 2.26:1 on the light one. Dark uses 55% (4.87:1), light
    // uses 70% (5.62:1). Measure the composite, not the label at full
    // strength: that mistake once reported the light state as 4.86:1.
    final disabledLabel = colorScheme.brightness == Brightness.dark
        ? Colors.white.withValues(alpha: 0.55)
        : colorScheme.onSurface.withValues(alpha: 0.70);
    final baseTextTheme =
        AppTextStyles.toTextTheme(arabicFirst: arabicFirstText).apply(
          bodyColor: colorScheme.onSurface,
          displayColor: colorScheme.onSurface,
        );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      fontFamily: resolvedFamily,
      textTheme: baseTextTheme,
      appBarTheme: AppBarTheme(
        centerTitle: true,
        elevation: AppElevationValues.none,
        scrolledUnderElevation: AppElevationValues.none,
        backgroundColor: colorScheme.surface,
        foregroundColor: colorScheme.onSurface,
        titleTextStyle: AppTextStyles.titleLarge.copyWith(
          color: colorScheme.onSurface,
          fontWeight: FontWeight.w800,
        ),
      ),
      scaffoldBackgroundColor: colorScheme.surface,
      cardTheme: CardThemeData(
        elevation: AppElevationValues.none,
        shape: const RoundedRectangleBorder(
          borderRadius: AppSpacing.borderRadiusCard,
        ),
        color: colorScheme.surfaceContainerLowest,
        margin: EdgeInsets.zero,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: AppElevationValues.none,
          backgroundColor: buttonFill,
          foregroundColor: colorScheme.onPrimary,
          disabledBackgroundColor: colorScheme.onSurface.withValues(
            alpha: 0.12,
          ),
          disabledForegroundColor: disabledLabel,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.d24,
            vertical: AppSpacing.d12,
          ),
          shape: const RoundedRectangleBorder(
            borderRadius: AppSpacing.borderRadiusButton,
          ),
          textStyle: baseTextTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w700,
            fontFamily: resolvedFamily,
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: AppElevationValues.none,
          backgroundColor: buttonFill,
          foregroundColor: colorScheme.onPrimary,
          disabledBackgroundColor: colorScheme.onSurface.withValues(
            alpha: 0.12,
          ),
          disabledForegroundColor: disabledLabel,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.buttonPaddingHorizontal,
            vertical: AppSpacing.buttonPaddingVertical,
          ),
          shape: const RoundedRectangleBorder(
            borderRadius: AppSpacing.borderRadiusButton,
          ),
          textStyle: baseTextTheme.labelLarge?.copyWith(
            fontFamily: resolvedFamily,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.buttonPaddingHorizontal,
            vertical: AppSpacing.buttonPaddingVertical,
          ),
          shape: const RoundedRectangleBorder(
            borderRadius: AppSpacing.borderRadiusButton,
          ),
          side: BorderSide(color: colorScheme.outlineVariant, width: 1.2),
          textStyle: baseTextTheme.labelLarge?.copyWith(
            fontFamily: resolvedFamily,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: const RoundedRectangleBorder(
            borderRadius: AppSpacing.borderRadiusButton,
          ),
          textStyle: baseTextTheme.labelLarge?.copyWith(
            fontFamily: resolvedFamily,
          ),
        ),
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        selectedTileColor: colorScheme.primaryContainer.withValues(alpha: 0.55),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? Colors.white
              : colorScheme.onSurfaceVariant,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? colorScheme.primary
              : colorScheme.surfaceContainerHighest,
        ),
        trackOutlineColor: const WidgetStatePropertyAll(null),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? colorScheme.primary
              : colorScheme.surface,
        ),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? colorScheme.primary
              : colorScheme.onSurfaceVariant,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppSpacing.radiusButton),
            ),
          ),
          side: WidgetStatePropertyAll(
            BorderSide(color: colorScheme.outlineVariant),
          ),
          textStyle: WidgetStatePropertyAll(
            baseTextTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w600,
              fontFamily: resolvedFamily,
            ),
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: colorScheme.surface,
        elevation: 8,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: colorScheme.inverseSurface,
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: TextStyle(color: colorScheme.onInverseSurface, fontSize: 12),
        waitDuration: const Duration(milliseconds: 400),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: colorScheme.primary,
        linearTrackColor: colorScheme.outlineVariant.withValues(alpha: 0.4),
        circularTrackColor: colorScheme.outlineVariant.withValues(alpha: 0.3),
      ),
      badgeTheme: BadgeThemeData(
        backgroundColor: colorScheme.primary,
        textColor: colorScheme.onPrimary,
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStatePropertyAll(
          colorScheme.onSurface.withValues(alpha: 0.22),
        ),
        radius: const Radius.circular(10),
        thickness: const WidgetStatePropertyAll(5),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
        border: const OutlineInputBorder(
          borderRadius: AppSpacing.borderRadiusSearch,
          borderSide: BorderSide.none,
        ),
        enabledBorder: const OutlineInputBorder(
          borderRadius: AppSpacing.borderRadiusSearch,
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppSpacing.borderRadiusSearch,
          borderSide: BorderSide(color: colorScheme.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: AppSpacing.borderRadiusSearch,
          borderSide: BorderSide(color: colorScheme.error),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.fieldPaddingHorizontal,
          vertical: AppSpacing.fieldPaddingVertical,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colorScheme.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: AppSpacing.borderRadiusDialog,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colorScheme.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppSpacing.radiusSheet),
          ),
        ),
        showDragHandle: true,
        dragHandleColor: colorScheme.outlineVariant,
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.65,
        ),
        selectedColor: colorScheme.primary,
        checkmarkColor: colorScheme.onPrimary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusFull),
          side: BorderSide(color: colorScheme.outlineVariant),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        labelStyle: AppTextStyles.labelLarge.copyWith(
          fontWeight: FontWeight.w600,
          color: colorScheme.onSurface,
        ),
        secondaryLabelStyle: AppTextStyles.labelLarge.copyWith(
          fontWeight: FontWeight.w700,
          color: colorScheme.onPrimary,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: colorScheme.outlineVariant.withValues(alpha: 0.5),
        thickness: 1,
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: colorScheme.surface,
        selectedItemColor: colorScheme.primary,
        unselectedItemColor: colorScheme.onSurfaceVariant,
        type: BottomNavigationBarType.fixed,
        elevation: AppElevationValues.none,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: _FastModernPageTransitionsBuilder(),
          TargetPlatform.iOS: _FastModernPageTransitionsBuilder(),
          TargetPlatform.linux: _FastModernPageTransitionsBuilder(),
          TargetPlatform.macOS: _FastModernPageTransitionsBuilder(),
          TargetPlatform.windows: _FastModernPageTransitionsBuilder(),
        },
      ),
      extensions: [
        if (colorScheme.brightness == Brightness.dark)
          SidebarTheme.dark
        else
          SidebarTheme.light,
      ],
    );
  }
}

/// Internal elevation constants used by [AppTheme].
///
/// Named to avoid clashing with [AppElevation] during the transition period.
abstract final class AppElevationValues {
  static const double none = 0;
  static const double xs = 1;
  static const double lg = 8;
}

/// The primary brand font family used across the app.
///
/// Cairo is loaded through `google_fonts` and provides a native Arabic
/// typeface with Latin support, improving legibility for both locales.
abstract final class AppFontFamily {
  static const String cairo = 'Cairo';
}

const String _defaultFontFamily = AppFontFamily.cairo;

class _FastModernPageTransitionsBuilder extends PageTransitionsBuilder {
  const _FastModernPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final secondaryCurved = CurvedAnimation(
      parent: secondaryAnimation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    return SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(0.0, 0.035),
        end: Offset.zero,
      ).animate(curved),
      child: ScaleTransition(
        scale: Tween<double>(begin: 0.965, end: 1.0).animate(curved),
        child: FadeTransition(
          opacity: Tween<double>(begin: 0.0, end: 1.0).animate(curved),
          child: ScaleTransition(
            scale: Tween<double>(
              begin: 1.0,
              end: 0.985,
            ).animate(secondaryCurved),
            child: child,
          ),
        ),
      ),
    );
  }
}
