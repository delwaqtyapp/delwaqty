abstract final class StorageKeys {
  static const String accessToken = 'access_token';
  static const String refreshToken = 'refresh_token';
  static const String locale = 'locale';
  static const String adminLocale = 'admin_locale';
  static const String customerLocale = 'customer_locale';
  static const String driverLocale = 'driver_locale';
  static const String providerLocale = 'provider_locale';

  /// A language the server refused to store, kept until the next attempt.
  static const String pendingLanguageSync = 'pending_language_sync';

  /// The account the parked language belongs to. A parked value is only ever
  /// pushed to this user, so it cannot follow whoever signs in next.
  static const String pendingLanguageSyncUser = 'pending_language_sync_user';
  static const String themeMode = 'theme_mode';
  static const String adminThemeMode = 'admin_theme_mode';
  static const String customerThemeMode = 'customer_theme_mode';
  static const String driverThemeMode = 'driver_theme_mode';
  static const String providerThemeMode = 'provider_theme_mode';
  static const String userId = 'user_id';
  static const String onboardingComplete = 'onboarding_complete';
  static const String firstUseTourCustomer = 'first_use_tour_customer_v1';
  static const String merchantProductGuideSeen =
      'merchant_product_guide_seen_v1';
  static const String savedAccounts = 'saved_accounts';
  static const String shareWithDrivers = 'share_with_drivers';
  static const String shareWithMerchants = 'share_with_merchants';
  static const String backgroundLocation = 'background_location';
  static const String deliveryUpdates = 'delivery_updates';
  static const String promotions = 'promotions';
  static const String securityAlerts = 'security_alerts';
  static const String chatMessages = 'chat_messages';
  static const String locationEnabled = 'location_enabled';
  static const String providerServices = 'provider_services';
}
