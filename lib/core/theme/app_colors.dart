import 'package:flutter/material.dart';

/// Comprehensive design token color system for the Delwaqty platform.
///
/// Contains semantic colors, surface variants, merchant type colors,
/// order status colors, and core brand colors used throughout the app.
abstract final class AppColors {
  /// Dark teal accent for admin service-pricing actions.
  static const Color brandTealDark = Color(0xFF0D9488);
  static const Color roleSceneAccent1 = Color(0xFFEC8A8A);
  static const Color roleSceneAccent2 = Color(0xFFEB9568);
  static const Color roleSceneAccent3 = Color(0xFF6ABF72);
  static const Color roleSceneAccent4 = Color(0xFFB3CD65);
  static const Color roleSceneAccent5 = Color(0xFFE9BB7E);
  static const Color roleSceneAccent6 = Color(0xFFC9955B);
  static const Color roleSceneAccent7 = Color(0xFFE4BA84);
  static const Color roleSceneAccent8 = Color(0xFFFFD979);
  static const Color roleSceneInk = Color(0xFF25243C);
  static const Color roleSceneSkin = Color(0xFFF5C7A5);
  static const Color roleTileBorder = Color(0xFFE8E8F0);
  static const Color roleTileChevron = Color(0xFFDFE1EC);
  // ---------------------------------------------------------------------------
  // Premium Brand Palette (V2)
  // ---------------------------------------------------------------------------

  /// Deep purple — the signature primary brand color.
  static const Color brandPurple = Color(0xFF5B3DF0);

  /// Even deeper purple used for gradient anchors / dark surfaces.
  static const Color brandPurpleDeep = Color(0xFF3B1DB0);

  /// Vibrant violet used at the light end of brand gradients.
  /// Darkened 2026-12-11 (support team, #1764): white labelLarge on
  /// the filled primary measures 5.70:1 on 7C3AED (was 4.23:1 on
  /// 8B5CF6, below AA 4.5 for 14sp w500 normal text).
  static const Color brandViolet = Color(0xFF7C3AED);

  /// Light violet (violet-300) for brand accents on dark surfaces.
  /// `brandViolet` measures 1.55:1 on the dark search-panel surface
  /// (#4A4A4C); this measures 4.79:1 there. Use it wherever brand
  /// violet text or icons sit on a dark surface (acceptance gate, #1764).
  static const Color brandVioletDark = Color(0xFFC4B5FD);

  /// Foreground violet for text and glyphs on dark surfaces (#1764).
  ///
  /// `brandViolet` served two roles — the fill (white on it is 5.70:1)
  /// and the glyph (as text it is 2.59:1-3.07:1 on dark surfaces) — so
  /// darkening the fill broke the glyph. This token is the glyph role
  /// alone: violet-300, the same hue as `brandViolet`, measured 4.5:1+
  /// on every dark glyph background (5.18:1 on the selected chip's
  /// primaryContainer at bg L 0.060; 8.0:1 on the share sheet's 0.021;
  /// 9.3:1 on the permission counter's 0.011). It shares violet-300's
  /// value with `brandVioletDark` by measurement, not by alias: the
  /// two tokens move independently, so the fill can darken again
  /// without touching a single glyph.
  static const Color brandVioletForeground = Color(0xFFC4B5FD);

  /// Soft lavender tint used for subtle brand backgrounds.
  static const Color brandLavender = Color(0xFFEDE9FE);

  /// Very light lavender for hover / tinted fills.
  static const Color brandLavenderSoft = Color(0xFFF5F3FF);

  /// Apple-style soft gray background for light mode.
  static const Color brandSoftGray = Color(0xFFF5F6F8);

  /// Start color of the primary brand gradient.
  static const Color brandGradientStart = Color(0xFF5B3DF0);

  /// End color of the primary brand gradient.
  static const Color brandGradientEnd = Color(0xFF8B5CF6);

  /// End color for softer / larger brand gradients.
  static const Color brandGradientEndSoft = Color(0xFFA78BFA);

  /// Premium soft shadow tint — `0 10 35 rgba(98,65,200,.10)`.
  static const Color shadowBrand = Color(0x1A6241C8);

  /// Dark premium shadow tint for floating surfaces.
  static const Color shadowFloat = Color(0x1F3B1DB0);

  /// Cyan accent for gradients and highlights.
  static const Color brandCyan = Color(0xFF06B6D4);

  /// Brand blue for "Qty" wordmark gradient and CTA gradients.
  static const Color brandBlue = Color(0xFF4057D8);

  /// Gold accent reserved for Egyptian identity touches (Egypt statement).
  static const Color brandGold = Color(0xFFD8A84E);

  /// Two-stop warm wash behind the checkout total bar, taken from the
  /// approved checkout mock. Surfaces only; text on it stays textPrimary.
  static const Color goldSurfaceStart = Color(0xFFFFF3D6);
  static const Color goldSurfaceEnd = Color(0xFFF9DFA8);

  /// Teal accent for secondary gradient endpoints.
  static const Color brandTeal = Color(0xFF14B8A6);

  /// Teal as text on a light tinted chip (12% alpha over white):
  /// `brandTeal` measures 2.22:1 there and `brandTealDark` 3.25:1;
  /// this measures 6.29:1. Dark mode keeps `brandTeal`, which
  /// measures 5.71:1 on the dark tint.
  static const Color brandTealTextLight = Color(0xFF115E59);

  /// Deep indigo text used for headlines / titles on light admin surfaces.
  static const Color textPrimary = Color(0xFF1A1035);

  /// Muted slate used for secondary / helper text.
  static const Color textMuted = Color(0xFF6B7280);

  /// Stronger muted slate for text on a light tinted chip (12%
  /// alpha over white), where `textMuted` measures 4.16:1; this
  /// measures 6.32:1. Dark mode follows onSurfaceVariant instead.
  static const Color textMutedStrong = Color(0xFF4B5563);

  /// Subtle border used on light input / card outlines.
  static const Color borderSubtle = Color(0xFFE5E7EB);

  // ---------------------------------------------------------------------------
  // Core Brand Colors
  // ---------------------------------------------------------------------------

  /// Primary brand color for dark theme.
  static const Color primaryDark = Color(0xFFD0BCFF);

  /// Secondary brand color for light theme.
  static const Color secondaryLight = Color(0xFF625B71);

  /// Secondary brand color for dark theme.
  static const Color secondaryDark = Color(0xFFCCC2DC);

  /// Tertiary brand color for light theme.
  static const Color tertiaryLight = Color(0xFF7D5260);

  /// Tertiary brand color for dark theme.
  static const Color tertiaryDark = Color(0xFFEFB8C8);

  /// Error color for light theme.
  static const Color errorLight = Color(0xFFB3261E);

  /// Error color for dark theme.
  static const Color errorDark = Color(0xFFF2B8B5);

  // ---------------------------------------------------------------------------
  // Semantic Colors
  // ---------------------------------------------------------------------------

  /// Foreground/fill pairs for member status chips. Success is active or
  /// approved (and online), warning is restricted or pending, error is
  /// suspended, banned or rejected, and neutral is unverified or unknown.
  /// Text and fill have separate light and dark tokens so both stay readable.
  static const Color memberStatusChipSuccessTextLight = Color(0xFF1B5E20);
  static const Color memberStatusChipSuccessFillLight = Color(0xFFE8F5E9);
  static const Color memberStatusChipSuccessTextDark = Color(0xFFA5D6A7);
  static const Color memberStatusChipSuccessFillDark = Color(0xFF1B5E20);

  static const Color memberStatusChipWarningTextLight = Color(0xFF8D2D00);
  static const Color memberStatusChipWarningFillLight = Color(0xFFFFF3E0);
  static const Color memberStatusChipWarningTextDark = Color(0xFFFFD180);
  static const Color memberStatusChipWarningFillDark = Color(0xFF8D2D00);

  static const Color memberStatusChipErrorTextLight = Color(0xFFB71C1C);
  static const Color memberStatusChipErrorFillLight = Color(0xFFFFEBEE);
  static const Color memberStatusChipErrorTextDark = Color(0xFFEF9A9A);
  static const Color memberStatusChipErrorFillDark = Color(0xFF7F0000);

  static const Color memberStatusChipNeutralTextLight = Color(0xFF424242);
  static const Color memberStatusChipNeutralFillLight = Color(0xFFEEEEEE);
  static const Color memberStatusChipNeutralTextDark = Color(0xFFE0E0E0);
  static const Color memberStatusChipNeutralFillDark = Color(0xFF424242);

  /// Success state color for light theme.
  static const Color successLight = Color(0xFF2E7D32);

  /// Success state color for dark theme.
  static const Color successDark = Color(0xFF81C784);

  /// Warning state color for light theme.
  static const Color warningLight = Color(0xFFF57C00);

  /// Warning text on a light tinted warning surface (4.5:1+ on the 14% tint).
  static const Color warningTextLight = Color(0xFF8A5A00);

  /// Warning state color for dark theme.
  static const Color warningDark = Color(0xFFFFB74D);

  /// Informational state color for light theme.
  static const Color infoLight = Color(0xFF0288D1);

  /// Informational state color for dark theme.
  static const Color infoDark = Color(0xFF4FC3F7);

  /// Hyperlink text color for light theme.
  static const Color linkLight = Color(0xFF1565C0);

  /// Hyperlink text color for dark theme.
  static const Color linkDark = Color(0xFF64B5F6);

  // ---------------------------------------------------------------------------
  // Surface Variants
  // ---------------------------------------------------------------------------

  /// Primary surface for light theme.
  static const Color surfaceLight = Color(0xFFFFFBFE);

  /// Primary surface for dark theme.
  static const Color surfaceDark = Color(0xFF1C1B1F);

  /// Dimmed surface for light theme.
  static const Color surfaceDimLight = Color(0xFFDED8E1);

  /// Dimmed surface for dark theme.
  static const Color surfaceDimDark = Color(0xFF141218);

  /// Neutral grey a granted member-permission chip fill is lerped toward when
  /// the chip is disabled (member management drawer).
  static const Color memberChipDisabledGrey = Color(0xFF8A8799);

  /// Bright surface for light theme.
  static const Color surfaceBrightLight = Color(0xFFFFFBFE);

  /// Bright surface for dark theme.
  static const Color surfaceBrightDark = Color(0xFF3B383E);

  /// Lowest container surface for light theme.
  static const Color surfaceContainerLowestLight = cardFillLight;

  /// Lowest container surface for dark theme.
  static const Color surfaceContainerLowestDark = Color(0xFF2A2830);

  /// Card fill in light mode.
  ///
  /// A lavender-white, measured rather than chosen: #FAF8FF against the white
  /// scaffold is 1.05:1, so it is neutral - it neither separates the card nor
  /// dirties it. The boundary is carried entirely by the 1dp hairline in
  /// PremiumCard, which is why that alpha is set from a measurement.
  ///
  /// The real fix is a page background a shade off white so that a card has a
  /// surface to sit on. That changes every plain screen at once and belongs to
  /// the design system, not here.
  static const Color cardFillLight = Color(0xFFFAF8FF);

  /// Low container surface for light theme.
  static const Color surfaceContainerLowLight = Color(0xFFF7F2FA);

  /// Low container surface for dark theme.
  static const Color surfaceContainerLowDark = Color(0xFF1D1B20);

  /// Mid container surface for light theme.
  static const Color surfaceContainerMidLight = Color(0xFFF1ECF4);

  /// Mid container surface for dark theme.
  static const Color surfaceContainerMidDark = Color(0xFF211F26);

  /// High container surface for light theme.
  static const Color surfaceContainerHighLight = Color(0xFFECE6F0);

  /// High container surface for dark theme.
  static const Color surfaceContainerHighDark = Color(0xFF2B2930);

  /// Highest container surface for light theme.
  static const Color surfaceContainerHighestLight = Color(0xFFE6E0E9);

  /// Highest container surface for dark theme.
  static const Color surfaceContainerHighestDark = Color(0xFF36343B);

  // ---------------------------------------------------------------------------
  // Category Colors (merchant + service — one table; the merchant fields
  // duplicated these exact values and were merged here, Batch 1)
  // ---------------------------------------------------------------------------

  /// Color representing the restaurants service.
  static const Color serviceRestaurant = Color(0xFFE65100);

  /// Color representing the grocery service.
  static const Color serviceGrocery = Color(0xFF2E7D32);

  /// Color representing the supermarket service.
  static const Color serviceSupermarket = Color(0xFF1565C0);

  /// Color representing the fruits & vegetables service.
  static const Color serviceFruits = Color(0xFF558B2F);

  /// Color representing the meat & poultry service.
  static const Color serviceMeat = Color(0xFFC62828);

  /// Color representing the seafood service.
  static const Color serviceSeafood = Color(0xFF00838F);

  /// Color representing the bakery service.
  static const Color serviceBakery = Color(0xFFEF6C00);

  /// Color representing the sweets & desserts service.
  static const Color serviceSweets = Color(0xFFD81B60);

  /// Color representing the flowers & gifts service.
  static const Color serviceFlowers = Color(0xFF7B1FA2);

  /// Color representing the clothing service.
  static const Color serviceClothing = Color(0xFFAD1457);

  /// Color representing the shoes service.
  static const Color serviceShoes = Color(0xFF4E342E);

  /// Color representing the electronics service.
  static const Color serviceElectronics = Color(0xFF512DA8);

  /// Color representing the mobile phones service.
  static const Color serviceMobile = Color(0xFF0277BD);

  /// Color representing the furniture service.
  static const Color serviceFurniture = Color(0xFF4E342E);

  /// Color representing the fashion service.
  static const Color serviceFashion = Color(0xFFAD1457);

  /// Color representing the home appliances service.
  static const Color serviceAppliances = Color(0xFF455A64);

  /// Color representing home services.
  static const Color serviceHome = Color(0xFF4E342E);

  /// Color representing the caf�s & drinks service.
  static const Color serviceCafe = Color(0xFF6D4C41);

  /// Color representing the pet shops service.
  static const Color servicePetShop = Color(0xFF827717);

  /// Color representing the fitness & gyms service.
  static const Color serviceFitness = Color(0xFFE53935);

  /// Color representing the gas stations service.
  static const Color serviceGas = Color(0xFF37474F);

  /// Color representing the car wash service.
  static const Color serviceCarwash = Color(0xFF0097A7);

  /// Color representing the ride / tawsila service.
  static const Color serviceRide = Color(0xFF512DA8);

  /// Color representing the delivery service.
  static const Color serviceDelivery = Color(0xFF00897B);

  /// Color representing the offers service.
  static const Color serviceOffers = Color(0xFFAD1457);

  /// Color representing the more / settings service.
  static const Color serviceMore = Color(0xFF616161);

  // ---------------------------------------------------------------------------
  // Order Status Colors
  // ---------------------------------------------------------------------------

  /// Color for pending orders.
  static const Color orderPending = Color(0xFFF57C00);

  /// Color for confirmed orders.
  static const Color orderConfirmed = Color(0xFF1565C0);

  /// Color for orders being prepared.
  static const Color orderPreparing = Color(0xFF7B1FA2);

  /// Color for orders ready for pickup / delivery.
  static const Color orderReady = Color(0xFF00897B);

  /// Color for orders in transit.
  static const Color orderInTransit = Color(0xFF0288D1);

  /// Color for delivered orders.
  static const Color orderDelivered = Color(0xFF2E7D32);

  /// Color for cancelled orders.
  static const Color orderCancelled = Color(0xFFC62828);

  // ---------------------------------------------------------------------------
  // Rating Colors
  // ---------------------------------------------------------------------------

  /// Amber color used for star ratings.
  static const Color rating = Color(0xFFFFC107);

  // ---------------------------------------------------------------------------
  // Feature Tour Colors
  // ---------------------------------------------------------------------------

  /// Teal accent for the tour welcome/storefront slides.
  static const Color tourTeal = Color(0xFF2E7D6B);

  /// Blue accent for the tour ordering/add-product slides.
  static const Color tourBlue = Color(0xFF1565C0);

  /// Purple accent for the tour tracking/photo slides.
  static const Color tourPurple = Color(0xFF6A3FB5);

  /// Orange accent for the tour wallet/pricing slides.
  static const Color tourOrange = Color(0xFFC25E10);

  /// Rose accent for the tour notifications slide.
  static const Color tourRose = Color(0xFFB03A5B);

  /// Green accent for the tour completion slide.
  static const Color tourGreen = Color(0xFF3E8E41);

  // Chat room palette from the approved chat redesign mockup.
  static const Color chatDriverAccent = Color(0xFF0284C7);
  static const Color chatDriverDeep = Color(0xFF0C4A6E);
  static const Color chatDriverDarkSurface = Color(0xFF102A43);
  static const Color chatDarkPurpleSurface = Color(0xFF281948);
  static const Color chatProviderDarkSurface = Color(0xFF3B240F);
  static const Color chatDeepPurple = Color(0xFF4C1D95);
  static const Color chatOwnBubble = Color(0xFF4F46E5);
  static const Color chatOwnBubbleBorder = Color(0xFF6366F1);
  static const Color chatReadTick = Color(0xFF67E8F9);
  static const Color chatProviderDeep = Color(0xFF78350F);
  static const Color chatBrandPurple = Color(0xFF7C3AED);
  static const Color chatOriginBannerFg = Color(0xFFB45309);
  static const Color chatProviderAccent = Color(0xFFD97706);
  static const Color chatDriverTint = Color(0xFFE0F2FE);
  static const Color chatLavender = Color(0xFFF3E8FF);
  static const Color chatOriginBannerBorder = Color(0xFFF59E0B);
  static const Color chatOriginBannerBg = Color(0xFFFEF3C7);
}

/// The violet a text or icon takes when it sits on a dark surface.
///
/// In light mode the primary itself is the glyph colour (brandPurple on
/// white passes); in dark mode the primary is the fill colour (7C3AED)
/// and a glyph in it fails, so dark glyphs take
/// [AppColors.brandVioletForeground]. Every `cs.primary` that colours
/// text or an icon goes through this — fills keep `cs.primary` (#1764).
extension DelwaqtyColorScheme on ColorScheme {
  Color get primaryForeground {
    if (brightness == Brightness.dark) {
      return AppColors.brandVioletForeground;
    }
    return primary;
  }
}
